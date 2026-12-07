class host_driver #(type REQ = uvm_sequence_item) extends uvm_driver #(REQ);
    `uvm_component_param_utils(host_driver #(REQ))

    virtual host_if vif;
    int unsigned reset_epoch;

    function new(string name = "host_driver", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual host_if)::get(this, "", "host_vif", vif))
            `uvm_fatal("HOST_NO_VIF", "host_if was not configured for host_driver")
    endfunction

    task run_phase(uvm_phase phase);
        reset_epoch = 0;
        drive_idle();
        fork
            drive_items();
            monitor_reset();
        join
    endtask

    // Poll once per host cycle so strobes return to idle even when no sequence
    // is running. Each non-null item is paired with exactly one item_done().
    task drive_items();
        REQ item;
        int unsigned item_epoch;

        forever begin
            @(negedge vif.CLK);
            if (vif.RST !== 1'b0) begin
                drive_idle();
                continue;
            end

            item = null;
            seq_item_port.try_next_item(item);
            if (item == null) begin
                drive_idle();
                continue;
            end

            item_epoch = reset_epoch;
            // RST is an input owned by the testbench reset source. A reset
            // item requests idle host inputs; it does not drive the RST pin.
            if (item.to_reset || vif.RST !== 1'b0)
                drive_idle();
            else
                drive_request(item);

            // Inputs are stable before the accepting rising edge. The clocking
            // block samples outputs after the DUT's nonblocking assignments.
            @(vif.driver_cb);
            sample_response(item);
            if (vif.driver_cb.RST !== 1'b0 || item_epoch != reset_epoch) begin
                item.VALIDOUT = 1'b0;
                if (!item.to_reset)
                    `uvm_warning("HOST_RESET_DURING_ITEM",
                                 "Reset interrupted a host item; inputs were released to idle. Reinitialize before sending further traffic.")
            end
            seq_item_port.item_done();
        end
    endtask

    // Respond to reset immediately, including while the sequencer is idle.
    task monitor_reset();
        forever begin
            @(posedge vif.RST);
            reset_epoch++;
            drive_idle();
        end
    endtask

    function void drive_idle();
        vif.INITDDR      = 1'b0;
        vif.cmd_put      = 1'b0;
        vif.put_dataFIFO = 1'b0;
        vif.CMD          = NOP;
        vif.SZ           = '0;
        vif.ADDR         = '0;
        vif.DIN          = '0;
        vif.FETCHING     = 1'b0;

        // Optional requests have no fields in host_tlm yet.
        vif.SELFREF_REQ  = 1'b0;
        vif.SELFREF_EXIT = 1'b0;
        vif.PWRDOWN_REQ  = 1'b0;
        vif.PWRDOWN_EXIT = 1'b0;
        vif.RANK_SEL     = '0;
        vif.DLL_REQ      = 1'b0;
        vif.DLL_MODE     = 1'b0;
    endfunction

    function void drive_request(input REQ item);
        drive_idle();
        vif.INITDDR      = item.INITDDR;
        vif.cmd_put      = item.cmd_put;
        vif.put_dataFIFO = item.put_dataFIFO;
        vif.CMD          = item.CMD;
        vif.SZ           = item.SZ;
        vif.ADDR         = item.ADDR;
        vif.DIN          = item.DIN;
        vif.FETCHING     = item.FETCHING;
    endfunction

    // Update the same request handle before item_done(), allowing the existing
    // base sequence to read status/data immediately after finish_item() returns.
    function void sample_response(input REQ item);
        item.READY     = vif.driver_cb.READY;
        item.NOTFULL   = vif.driver_cb.NOTFULL;
        item.FILLCOUNT = vif.driver_cb.FILLCOUNT;
        item.VALIDOUT  = vif.driver_cb.VALIDOUT;
        item.DOUT      = vif.driver_cb.DOUT;
        item.RADDR     = vif.driver_cb.RADDR;
    endfunction
endclass
