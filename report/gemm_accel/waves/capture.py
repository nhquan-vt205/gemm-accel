#!/usr/bin/env python3
"""Chụp waveform Questa Sim cho báo cáo gemm_accel.

Mỗi hình khai báo trong specs.py: testbench, testcase, danh sách tín hiệu,
khoảng thời gian và cursor. Script biên dịch bằng `make -C src/sim comp
SIM=questa`, mở vsim -gui trên một màn hình ảo Xvfb, chụp cửa sổ Wave bằng xwd
rồi cắt bỏ menu, thanh công cụ và phần trống.

Dùng:  python3 capture.py [tên_hình ...]      (không có tên: chụp tất cả)
Cần:   vsim (Questa), Xvfb, xwd, ImageMagick convert, python3-PIL.
"""
import os, sys, subprocess, time, shutil, re
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..', '..', '..'))
OUT = os.path.join(HERE, '..', 'graphics', 'waves')
WORK = os.environ.get('WAVE_WORK', '/tmp/gemm_waves')
VSIM = os.environ.get('VSIM', 'vsim')
DISP = ':93'
W, H = 1400, 900
ROW0, ROWH = 136, 16          # hàng tín hiệu đầu tiên và chiều cao mỗi hàng
HEAD = (115, 134)             # hàng tiêu đề cột
FOOT = (852, 889)             # dòng Now / Cursor và thang thời gian

sys.path.insert(0, HERE)
from specs import SPECS


def build_dir(s):
    tb, tc = s['tb'], s['tc']
    params = s.get('params', '')
    ptag = ('_' + '_'.join(p.replace('=', '-') for p in params.split())) if params else ''
    tcsv = os.path.join(ROOT, 'src/tc', tc, 'tc.sv')
    tag = tc.replace('/', '__') if os.path.exists(tcsv) else 'default'
    return os.path.join(ROOT, 'src/sim/out/questa', tb + ptag, 'build_' + tag)


def do_file(s, flag):
    L = ['onerror {resume}', 'onbreak {resume}',
         'configure wave -signalnamewidth 1',
         'configure wave -namecolwidth %d' % s.get('namew', 190),
         'configure wave -valuecolwidth %d' % s.get('valw', 90),
         'configure wave -timelineunits ns',
         'configure wave -gridperiod %s' % s.get('grid', '10ns')]
    for e in s['sig']:
        if e[0] == '-':
            L.append('add wave -noupdate -divider {%s}' % e[1:])
            continue
        path, opt = (e.split('|', 1) + [''])[:2]
        o = {k: v for k, v in (x.split('=', 1) for x in re.split(r',(?=[a-z]=)', opt) if x)}
        args = ['-noupdate']
        if 'r' in o: args += ['-radix', o['r']]
        args += ['-label', '{%s}' % o.get('l', path.rsplit('/', 1)[-1])]
        if o.get('a') == '1': args.append('-format Analog-Step')
        L.append('add wave %s %s' % (' '.join(args), s['scope'] + path))
    L.append('run %s' % s.get('run', '-all'))
    L.append('view -undock -x 0 -y 0 -width %d -height %d wave' % (W, H))
    L.append('wave zoom range %s %s' % (s['t0'], s['t1']))
    for i, (name, t) in enumerate(s.get('cur', [])):
        if i == 0:
            L.append('catch {wave cursor time -time {%s} 1}' % t)
            L.append('catch {wave cursor configure 1 -name {%s}}' % name)
        else:
            L.append('catch {wave cursor add -time {%s} -name {%s}}' % (t, name))
    L.append('catch {wave cursor see 1}')
    L.append('wave zoom range %s %s' % (s['t0'], s['t1']))
    L.append('set f [open %s w]; close $f' % flag)
    return '\n'.join(L) + '\n'


def capture(name, s, crop_only=False):
    rdir = os.path.join(WORK, name)
    if crop_only:
        return crop(name, s, rdir)
    shutil.rmtree(rdir, ignore_errors=True); os.makedirs(rdir)
    cmd = ['make', '-s', '-C', os.path.join(ROOT, 'src/sim'), 'comp', 'SIM=questa',
           'TB=' + s['tb'], 'TC=' + s['tc']]
    if s.get('params'): cmd.append('PARAMS=' + s['params'])
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL)
    flag = os.path.join(rdir, 'ready.flag')
    open(os.path.join(rdir, 'cap.do'), 'w').write(do_file(s, flag))
    gflags = ['-G' + p for p in s.get('params', '').split()]
    xv = subprocess.Popen(['Xvfb', DISP, '-screen', '0', '%dx%dx24' % (W, H), '-nolisten', 'tcp'],
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(1.5)
    env = dict(os.environ, DISPLAY=DISP)
    vs = subprocess.Popen([VSIM, '-gui', '-voptargs=+acc', '-onfinish', 'stop', '-sv_seed', str(s.get('seed', 1))]
                          + gflags + ['-lib', os.path.join(build_dir(s), 'work'), s['tb'],
                          '+TC_DIR=' + os.path.join(ROOT, 'src/tc', s['tc']), '+SEED=%d' % s.get('seed', 1),
                          '-do', 'cap.do', '-l', 'sim.log'], cwd=rdir, env=env,
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        for _ in range(600):
            if os.path.exists(flag): break
            time.sleep(0.5)
        else:
            raise RuntimeError(name + ': vsim không xong (xem %s/sim.log)' % rdir)
        time.sleep(4)
        xwd = os.path.join(rdir, 'full.xwd')
        subprocess.run(['xwd', '-root', '-silent', '-out', xwd], env=env, check=True)
        subprocess.run(['convert', xwd, os.path.join(rdir, 'full.png')], check=True)
    finally:
        vs.kill(); xv.kill(); vs.wait(); xv.wait()
    crop(name, s, rdir)


def crop(name, s, rdir):
    im = Image.open(os.path.join(rdir, 'full.png')).convert('RGB')
    n = len(s['sig'])
    bot = ROW0 + ROWH * n + 4
    x1 = W - 18
    sep = next(y for y in range(bot, H) if all(im.getpixel((x, y)) == (255, 255, 255) for x in (60, 150, 400, 900)))
    parts = [im.crop((0, HEAD[0], x1, bot)), im.crop((0, sep, x1, FOOT[1]))]
    out = Image.new('RGB', (x1, sum(p.height for p in parts)), 'white')
    y = 0
    for p in parts:
        out.paste(p, (0, y)); y += p.height
    os.makedirs(OUT, exist_ok=True)
    dst = os.path.join(OUT, name + '.png')
    out.save(dst)
    log = open(os.path.join(rdir, 'sim.log'), errors='replace').read()
    res = 'PASSED' if 'TEST PASSED' in log else ('FAILED' if 'TEST FAILED' in log else '?')
    print('%-28s %s  %dx%d  %s' % (name, res, out.width, out.height, dst))


if __name__ == '__main__':
    args = sys.argv[1:]
    co = '--crop' in args
    names = [a for a in args if a != '--crop'] or list(SPECS)
    for n in names:
        capture(n, SPECS[n], co)
