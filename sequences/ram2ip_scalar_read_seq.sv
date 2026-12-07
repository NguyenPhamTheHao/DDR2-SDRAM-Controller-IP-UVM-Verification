class ram2ip_scalar_read_seq #(type REQ = uvm_sequence_item)
    extends host_base_seq #(REQ);
    `uvm_object_param_utils(ram2ip_scalar_read_seq #(REQ))

    // First smoke-test address. The DDR2 model initializes its memory to zero.
    bit [ADDR_WIDTH-1:0] read_addr;
    bit [DATA_WIDTH-1:0] read_data [0:BURST_LEN-1];

    function new(string name = "ram2ip_scalar_read_seq");
        super.new(name);
    endfunction

    virtual task body();
        REQ status_req;

        read_addr = '0;

        `uvm_info("SCALAR_READ_START",
                  $sformatf("Starting scalar READ at host address 0x%0h; expected beats=%0d",
                            read_addr, BURST_LEN),
                  UVM_LOW)

        // Assumes the test applies system reset before starting this sequence.
        initialize_ddr();

        // Confirm READY before issuing the memory request. initialize_ddr reports
        // a timeout, but returns so the test can retain its waveform.
        idle_cycle(status_req);
        if (status_req.READY !== 1'b1)
            `uvm_fatal("SCALAR_READ_NOT_READY",
                       "DDR2 controller is not READY; scalar READ was not issued")

        // SCR is one host scalar request. With BL=8, collect all eight x16 beats.
        scalar_read(read_addr, read_data);

        foreach (read_data[i]) begin
            `uvm_info("SCALAR_READ_BEAT",
                      $sformatf("Beat %0d/%0d: DOUT=0x%0h",
                                i, BURST_LEN-1, read_data[i]),
                      UVM_LOW)
        end

        `uvm_info("SCALAR_READ_DONE",
                  $sformatf("Collected all %0d beats for scalar READ at 0x%0h",
                            BURST_LEN, read_addr),
                  UVM_LOW)
    endtask
endclass