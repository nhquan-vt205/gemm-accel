// =============================================================================
// env/spm_tb_data.svh — TC data from the Python generator
// Included inside module tb_gemm_local_sram
//
// Files in TC_DIR (format_version 1, model/gen/gen_local_sram_tc.py), all fields hex,
// line n of both files = stimulus cycle n, lines starting with '#' are comments:
//   stim.txt  rst clr dw_v dw_buf dw_bank dw_addr dw_data dr_v dr_bank dr_addr
//             cb_a cb_b cb_bias cb_c act a_en a_row a_k b_en b_k b_col bias_en bias_col
//             c_en c_fmt c_row c_col c_mask c_data xc
//   exp.txt   a_mask a_data b_mask b_data bias_mask bias_data rvalid dr_mask dr_data
// =============================================================================

  spm_cmd_t stim[$];
  spm_exp_t expq[$];

  task automatic load_stim();
    int           fd, rc, n;
    string        line, path;
    logic [255:0] v[30];
    spm_cmd_t     c;
    spm_exp_t     e;

    path = {tc_dir, "/stim.txt"};
    fd = $fopen(path, "r");
    if (fd == 0) $fatal(1, "TEST FAILED: cannot open %s", path);
    n = 0;
    while ($fgets(line, fd) != 0) begin
      if (line.len() == 0 || line[0] == "#" || line[0] == "\n") continue;
      n++;
      rc = $sscanf(line, "%h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h",
                   v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9],
                   v[10], v[11], v[12], v[13], v[14], v[15], v[16], v[17], v[18], v[19],
                   v[20], v[21], v[22], v[23], v[24], v[25], v[26], v[27], v[28], v[29]);
      if (rc != 30) $fatal(1, "TEST FAILED: malformed stim.txt line %0d", n);
      c.rst      = v[0][0];   c.clr     = v[1][0];
      c.dw_v     = v[2][0];   c.dw_buf  = v[3][1:0];  c.dw_bank = v[4][0];
      c.dw_addr  = v[5][9:0]; c.dw_data = v[6][31:0];
      c.dr_v     = v[7][0];   c.dr_bank = v[8][0];    c.dr_addr = v[9][9:0];
      c.cb_a     = v[10][0];  c.cb_b    = v[11][0];   c.cb_bias = v[12][0]; c.cb_c = v[13][0];
      c.act      = v[14][0];
      c.a_en     = v[15][0];  c.a_row   = v[16][4:0]; c.a_k     = v[17][4:0];
      c.b_en     = v[18][0];  c.b_k     = v[19][4:0]; c.b_col   = v[20][4:0];
      c.bias_en  = v[21][0];  c.bias_col = v[22][4:0];
      c.c_en     = v[23][0];  c.c_fmt   = v[24][0];   c.c_row   = v[25][4:0];
      c.c_col    = v[26][4:0]; c.c_mask = v[27][7:0]; c.c_data  = v[28];
      c.xc       = v[29][0];
      stim.push_back(c);
    end
    $fclose(fd);

    path = {tc_dir, "/exp.txt"};
    fd = $fopen(path, "r");
    if (fd == 0) $fatal(1, "TEST FAILED: cannot open %s", path);
    n = 0;
    while ($fgets(line, fd) != 0) begin
      if (line.len() == 0 || line[0] == "#" || line[0] == "\n") continue;
      n++;
      rc = $sscanf(line, "%h %h %h %h %h %h %h %h %h",
                   v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8]);
      if (rc != 9) $fatal(1, "TEST FAILED: malformed exp.txt line %0d", n);
      e.a_m    = v[0][7:0];  e.a_d    = v[1][63:0];
      e.b_m    = v[2][7:0];  e.b_d    = v[3][63:0];
      e.bias_m = v[4][7:0];  e.bias_d = v[5];
      e.rv     = v[6][0];
      e.dr_m   = v[7][3:0];  e.dr_d   = v[8][31:0];
      expq.push_back(e);
    end
    $fclose(fd);

    if (stim.size() == 0) $fatal(1, "TEST FAILED: no cycles in stim.txt");
    if (stim.size() != expq.size())
      $fatal(1, "TEST FAILED: stim.txt has %0d cycles, exp.txt %0d", stim.size(), expq.size());
  endtask
