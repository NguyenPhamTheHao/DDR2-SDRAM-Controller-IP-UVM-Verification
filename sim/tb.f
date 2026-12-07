+incdir+${DDR2_IP_VERIF_PATH}/tb
+incdir+${DDR2_IP_VERIF_PATH}/config
+incdir+${DDR2_IP_VERIF_PATH}/tlm
+incdir+${DDR2_IP_VERIF_PATH}/sequences
+incdir+${DDR2_IP_VERIF_PATH}/testcases

// Base Packages
${DDR2_IP_VERIF_PATH}/tb/uvm_tb_udf_pkg.sv
${DDR2_IP_VERIF_PATH}/tlm/tlm_pkg.sv
${DDR2_IP_VERIF_PATH}/config/ddr2_config_pkg.sv

// Compilation VIP design (agent) list
-f ${DDR2_VIP_ROOT}/ddr2_vip.f
-f ${HOST_VIP_ROOT}/host_vip.f

// Global Interface & Compilation Environment
${DDR2_IP_VERIF_PATH}/tb/global_if.sv
${DDR2_IP_VERIF_PATH}/tb/env_pkg.sv
${DDR2_IP_VERIF_PATH}/sequences/seq_pkg.sv
${DDR2_IP_VERIF_PATH}/testcases/test_pkg.sv
${DDR2_IP_VERIF_PATH}/tb/testbench.sv
