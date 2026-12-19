# Capture the visible window whose title contains $Title (a WSLg window shown on Windows), crop CL/CT/CR/CB px, save PNG to $Out.
param([string]$Title, [string]$Out, [int]$CL = 0, [int]$CT = 0, [int]$CR = 0, [int]$CB = 0)
Add-Type @"
using System; using System.Runtime.InteropServices; using System.Text;
public class W {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint f);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
}
"@
Add-Type -AssemblyName System.Drawing
[W]::SetProcessDPIAware() | Out-Null
$script:found = [IntPtr]::Zero
$enumCb = [W+EnumProc]{ param($h, $l)
  $sb = New-Object Text.StringBuilder 512
  [W]::GetWindowText($h, $sb, 512) | Out-Null
  if ([W]::IsWindowVisible($h) -and $sb.ToString() -like "*$Title*") { $script:found = $h; return $false }
  return $true }
[W]::EnumWindows($enumCb, [IntPtr]::Zero) | Out-Null
if ($script:found -eq [IntPtr]::Zero) { Write-Output "NOTFOUND"; exit 1 }
$h = $script:found
[W]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 700
$r = New-Object W+RECT
[W]::GetWindowRect($h, [ref]$r) | Out-Null
$w = $r.R - $r.L; $hg = $r.B - $r.T
$bmp = New-Object Drawing.Bitmap $w, $hg
$g = [Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size)
$g.Dispose()
$rect = New-Object Drawing.Rectangle $CL, $CT, ($w - $CL - $CR), ($hg - $CT - $CB)
$crop = $bmp.Clone($rect, $bmp.PixelFormat)
$crop.Save($Out, [Drawing.Imaging.ImageFormat]::Png)
Write-Output "OK window $w x $hg at $($r.L),$($r.T); saved $($rect.Width) x $($rect.Height)"
