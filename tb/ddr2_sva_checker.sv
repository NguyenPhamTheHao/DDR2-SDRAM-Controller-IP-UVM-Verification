`ifndef DDR2_SVA_CHECKER_SV
`define DDR2_SVA_CHECKER_SV

import uvm_tb_udf_pkg::*;

module ddr2_sva_checker #(
    parameter integer ADDR_WIDTH = 25,
    parameter integer RANK_BITS  = 1
) (
    input  logic         CLK,
    input  logic         RESET,
    input  logic         INITDDR,
    // Optional host-driven power-management controls:
    input  logic         SELFREF_REQ,
    input  logic         SELFREF_EXIT,
    input  logic         PWRDOWN_REQ,
    input  logic         PWRDOWN_EXIT,
    input  logic [2:0]   CMD,
    input  logic [1:0]   SZ,
    input  logic [ADDR_WIDTH-1:0]  ADDR,
    // Optional rank select from the higher-level wrapper. 
    input  logic [RANK_BITS-1:0]   RANK_SEL,
    input  logic         cmd_put,     
    input  logic [15:0]  DIN,
    input  logic         put_dataFIFO,
    input  logic         FETCHING,
    input  logic         DLL_REQ,
    input  logic         DLL_MODE,
    output logic [15:0]  DOUT,
    output logic [ADDR_WIDTH-1:0]  RADDR,
    output logic [6:0]   FILLCOUNT,
    output logic         READY,
    output logic         VALIDOUT,
    output logic         NOTFULL,
    output logic         SELFREF_ACTIVE,
    output logic         PWRDOWN_ACTIVE,
    output logic         DLL_BUSY,
    output logic [(1<<RANK_BITS)-1:0]   C0_CSBAR_PAD,
    output logic         C0_RASBAR_PAD,
    output logic         C0_CASBAR_PAD,
    output logic         C0_WEBAR_PAD,
    output logic [1:0]   C0_BA_PAD,
    output logic [12:0]  C0_A_PAD,
    output logic [1:0]   C0_DM_PAD,
    output logic         C0_ODT_PAD,
    output logic         C0_CK_PAD,
    output logic         C0_CKBAR_PAD,
    output logic         C0_CKE_PAD,
    inout  logic [15:0]  C0_DQ_PAD,
    inout  logic [1:0]   C0_DQS_PAD,
    inout  logic [1:0]   C0_DQSBAR_PAD,

    //============== SVA FAIL SUMMARY REPORT ======================
    
    // Initialization
    output int unsigned sva_fail_initialization
);

    initial begin
        sva_fail_initialization     =0;
    end

    // ============ LIST OF PROPERTY ===============================
    
    //1. Power up wait & Asserting CKE
    property initialization_power_up_wait;
        @(posedge CLK) disable iff (RESET)
        $rose(INITDDR)
        |-> (!C0_CKE_PAD)[*100000] ##[1:10] C0_CKE_PAD;
    endproperty

    //2. Mode Register Program Ordering
    sequence emrs2_prog;
        (C0_CKE_PAD && !C0_CSBAR_PAD //Clock enable && Chip Select
         && {C0_CASBAR_PAD,C0_RASBAR_PAD,C0_WEBAR_PAD} == MRS // MRS Command
         && C0_BA_PAD==2'b10); //EMRS2
    endsequence

    sequence emrs3_prog;
        (C0_CKE_PAD && !C0_CSBAR_PAD //Clock enable && Chip Select
         && {C0_CASBAR_PAD,C0_RASBAR_PAD,C0_WEBAR_PAD} == MRS // MRS Command
         && C0_BA_PAD==2'b11); //EMRS3
    endsequence

    sequence emrs1_prog;
        (C0_CKE_PAD && !C0_CSBAR_PAD //Clock enable && Chip Select
         && {C0_CASBAR_PAD,C0_RASBAR_PAD,C0_WEBAR_PAD} == MRS // MRS Command
         && C0_BA_PAD==2'b01); //EMRS1
    endsequence

    sequence mrs_prog;
        (C0_CKE_PAD && !C0_CSBAR_PAD //Clock enable && Chip Select
         && {C0_CASBAR_PAD,C0_RASBAR_PAD,C0_WEBAR_PAD} == MRS // MRS Command
         && C0_BA_PAD==2'b00); //MRS
    endsequence

    //EMRS2->EMRS3->EMRS1->MRS
    property initialization_mode_register_ordering;
        @(posedge C0_CK_PAD) disable iff (RESET)
        emrs2_prog |-> ##[2:10] emrs3_prog ##[2:10] emrs1_prog ##[2:10] mrs_prog;
    endproperty
    
    //3. Two AUTO REFRESH issue
    sequence auto_refresh_cmd;
        (C0_CKE_PAD && !C0_CSBAR_PAD //Clock enable && Chip Select
         && {C0_CASBAR_PAD,C0_RASBAR_PAD,C0_WEBAR_PAD} == AUTO_REFRESH // AUTO REFRESH Command
        );
    endsequence

    property initialization_two_auto_refreshes;
        @(posedge CLK) disable iff (RESET)
            $rose(INITDDR)
            |-> ##[1:MAX_INIT_TO_REFRESH_FROM_INIT_CLK] auto_refresh_cmd
                ##[T_RFC_CLK_CYCLES:MAX_INIT_TO_REFRESH_FROM_INIT_CLK] auto_refresh_cmd;
    endproperty


    // =================== ASSERT PROPERTY ======================================
    assert property (initialization_two_auto_refreshes)
        else begin
             $error("Two initialization AUTO REFRESH commands were missing or mistimed");
             sva_fail_initialization++;
        end
    assert property (initialization_power_up_wait)
        else begin
             $error("Initialization Power up waits mistimed");
             sva_fail_initialization++;
        end
endmodule
