// Start this sequence after the test has completed reset.
class init_seq #(type REQ = uvm_sequence_item) extends host_base_seq #(REQ);
    `uvm_object_param_utils(init_seq #(REQ))

    function new(string name = "init_seq");
        super.new(name);
    endfunction

    virtual task body();
        `uvm_info("HOST_INIT_START", "Starting basic DDR2 initialization", UVM_LOW)

        // The base task sends INITDDR, polls READY, and reports either a
        // successful observation or a non-fatal timeout for waveform review.
        initialize_ddr();
    endtask
endclass
