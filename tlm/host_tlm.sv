class host_tlm extends uvm_sequence_item;
    string my_name;
    function new(string name = "host_tlm");
        super.new(name);
        my_name = name;
    endfunction

    //External objects of interface
    // Initialization is controlled explicitly by the initialization sequence,
    // not randomized with normal host memory transactions.
    logic INITDDR = 1'b0;
    logic cmd_put = 1'b0;
    logic put_dataFIFO = 1'b0;
    rand logic [2:0] CMD;
    rand logic [1:0] SZ;
    rand logic [ADDR_WIDTH-1:0] ADDR;
    rand logic [DATA_WIDTH-1:0] DIN;
    logic FETCHING = 1'b0;
    logic [RANK_BITS-1:0] RANK_SEL = '0;
    logic [DATA_WIDTH-1:0] DOUT;
    logic [ADDR_WIDTH-1:0] RADDR;
    logic [FIFO_DEPTH_LOG2:0] FILLCOUNT;
    logic READY;
    logic VALIDOUT;
    logic NOTFULL;

    // Monitor observation metadata; not part of the host stimulus.
    time observed_at;
    longint unsigned cycle_count;
    int unsigned reset_epoch;
    
    //Global signals
    bit to_reset=1;

    constraint valid_command {
        CMD inside {NOP, SCR, SCW, BLR, BLW};
    }
    constraint valid_size {
        if (CMD inside {NOP, SCR, SCW}) SZ == 2'b00;
    }
    
    `uvm_object_utils_begin(host_tlm)
        `uvm_field_int(INITDDR, UVM_ALL_ON)
        `uvm_field_int(cmd_put, UVM_ALL_ON)
        `uvm_field_int(put_dataFIFO, UVM_ALL_ON)
        `uvm_field_int(CMD, UVM_ALL_ON)
        `uvm_field_int(SZ, UVM_ALL_ON)
        `uvm_field_int(ADDR, UVM_ALL_ON)
        `uvm_field_int(DIN, UVM_ALL_ON)
        `uvm_field_int(FETCHING, UVM_ALL_ON)
        `uvm_field_int(RANK_SEL, UVM_ALL_ON)
        `uvm_field_int(DOUT, UVM_ALL_ON)
        `uvm_field_int(RADDR, UVM_ALL_ON)
        `uvm_field_int(FILLCOUNT, UVM_ALL_ON)
        `uvm_field_int(READY, UVM_ALL_ON)
        `uvm_field_int(VALIDOUT, UVM_ALL_ON)
        `uvm_field_int(NOTFULL, UVM_ALL_ON)
        `uvm_field_int(to_reset, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(observed_at, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(cycle_count, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(reset_epoch, UVM_ALL_ON | UVM_NOCOMPARE)
    `uvm_object_utils_end


endclass
