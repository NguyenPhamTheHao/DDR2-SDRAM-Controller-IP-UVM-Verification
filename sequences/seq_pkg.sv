package seq_pkg;
 import uvm_pkg::*;
  import tlm_pkg::*;
  import uvm_tb_udf_pkg::*;
  import ddr2_config_pkg::*;

  `include "uvm_macros.svh"
  `include "host_base_seq.sv"
  `include "init_seq.sv"
  `include "ram2ip_scalar_read_seq.sv"
endpackage
