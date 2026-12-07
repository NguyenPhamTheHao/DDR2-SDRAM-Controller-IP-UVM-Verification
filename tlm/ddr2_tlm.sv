class ddr2_tlm extends uvm_sequence_item;
    string my_name;
    function new(string name = "ddr2_tlm");
        super.new(name);
        my_name = name;
    endfunction

    logic [(1<<RANK_BITS)-1:0] C0_CSBAR_PAD;
    logic C0_RASBAR_PAD;
    logic C0_CASBAR_PAD;
    logic C0_WEBAR_PAD;
    logic [BANK_ADDR_WIDTH-1:0] C0_BA_PAD;
    logic [ROW_ADDR_WIDTH-1:0] C0_A_PAD;
    logic [DM_WIDTH-1:0] C0_DM_PAD;
    logic C0_ODT_PAD;
    logic C0_CK_PAD;
    logic C0_CKBAR_PAD;
    logic C0_CKE_PAD;
    // Captured bus value; this transaction is populated by the DDR2 monitor.
    logic [DATA_WIDTH-1:0] C0_DQ_PAD;
    logic [DQS_WIDTH-1:0] C0_DQS_PAD;
    logic [DQS_WIDTH-1:0] C0_DQSBAR_PAD;

    // Four-state {RAS#,CAS#,WE#} decoded by the monitor with the config
    // helper. command_valid=0 indicates no valid decoded command.
    logic [2:0] command_code;
    bit command_valid = 1'b0;

    // Rank is valid only after CS# is decoded unambiguously.
    logic [RANK_BITS-1:0] rank;
    bit rank_valid = 1'b0;

    // Row is the saved ACTIVATE row for this rank/bank; column is decoded
    // from A[] on READ/WRITE. A missing open row leaves address_valid=0.
    logic [ROW_ADDR_WIDTH-1:0] row;
    logic [BANK_ADDR_WIDTH-1:0] bank;
    logic [COL_ADDR_WIDTH-1:0] column;
    bit address_valid = 1'b0;

    time observed_at;
    longint unsigned ck_cycle;
    int unsigned reset_epoch;

    `uvm_object_utils_begin(ddr2_tlm)
        `uvm_field_int(C0_CSBAR_PAD, UVM_ALL_ON)
        `uvm_field_int(C0_RASBAR_PAD, UVM_ALL_ON)
        `uvm_field_int(C0_CASBAR_PAD, UVM_ALL_ON)
        `uvm_field_int(C0_WEBAR_PAD, UVM_ALL_ON)
        `uvm_field_int(C0_BA_PAD, UVM_ALL_ON)
        `uvm_field_int(C0_A_PAD, UVM_ALL_ON)
        `uvm_field_int(C0_DM_PAD, UVM_ALL_ON)
        `uvm_field_int(C0_ODT_PAD, UVM_ALL_ON)
        `uvm_field_int(C0_CK_PAD, UVM_ALL_ON)
        `uvm_field_int(C0_CKBAR_PAD, UVM_ALL_ON)
        `uvm_field_int(C0_CKE_PAD, UVM_ALL_ON)
        `uvm_field_int(C0_DQ_PAD, UVM_ALL_ON)
        `uvm_field_int(C0_DQS_PAD, UVM_ALL_ON)
        `uvm_field_int(C0_DQSBAR_PAD, UVM_ALL_ON)
        `uvm_field_int(command_code, UVM_ALL_ON)
        `uvm_field_int(command_valid, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(rank, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(rank_valid, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(row, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(bank, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(column, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(address_valid, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(observed_at, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(ck_cycle, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(reset_epoch, UVM_ALL_ON | UVM_NOCOMPARE)
    `uvm_object_utils_end


endclass
