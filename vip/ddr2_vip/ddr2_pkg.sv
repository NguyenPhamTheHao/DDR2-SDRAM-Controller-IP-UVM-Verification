package ddr2_pkg;
    import uvm_pkg::*;
    import tlm_pkg::*;
    import uvm_tb_udf_pkg::*;
    import ddr2_config_pkg::*;

    `include "uvm_macros.svh"
    `include "ddr2_driver.sv"
    `include "ddr2_monitor.sv"
    `include "ddr2_agent.sv"
endpackage
