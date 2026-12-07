#!/bin/bash -f

#setup_dva

## UVM library path
#export UVM_HOME=/ictc/other/tools/QuestaDVA/questasim/verilog_src/uvm-1.2

## Verify root path
export DDR2_IP_VERIF_PATH=./..

export HOST_VIP_ROOT=$DDR2_IP_VERIF_PATH/vip/host_vip
export DDR2_VIP_ROOT=$DDR2_IP_VERIF_PATH/vip/ddr2_vip
