// Passive observer for host command, write data and read response streams.
class host_monitor #(type HOST_CFG = uvm_sequence_item,
                     type DATA = uvm_sequence_item) extends uvm_monitor;
    `uvm_component_param_utils(host_monitor #(HOST_CFG,DATA))

    virtual host_if vif;

    uvm_analysis_port #(HOST_CFG) exp_host_cfg_port;
    uvm_analysis_port #(DATA) exp_host_write_port;
    uvm_analysis_port #(DATA) act_controller_rx_port;

    longint unsigned cycle_count = 0;
    int unsigned reset_epoch = 0;
    bit in_reset;

    function new(string name = "host_monitor", uvm_component parent = null);
        super.new(name, parent);
        exp_host_cfg_port = new("exp_host_cfg_port", this);
        exp_host_write_port = new("exp_host_write_port", this);
        act_controller_rx_port = new("act_controller_rx_port", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual host_if)::get(this, "", "host_vif", vif))
            `uvm_fatal("HOST_MON_NO_VIF", "host_if was not configured for host_monitor")
    endfunction

    task run_phase(uvm_phase phase);
        forever begin
            @(vif.monitor_cb);
            cycle_count++;

            // RST is synchronous to CLK: count one epoch per sampled assertion.
            if (vif.monitor_cb.RST === 1'b1) begin
                if (!in_reset) begin
                    reset_epoch++;
                    in_reset = 1'b1;
                end
                continue;
            end
            if (vif.monitor_cb.RST !== 1'b0) begin
                `uvm_error("HOST_MON_RESET_UNKNOWN", "RST is X/Z at the sampling edge; host transfers cannot be classified")
                continue;
            end
            in_reset = 1'b0;

            // Publish observations for the command and data streams.
            capture_command();
            capture_write_data();
            capture_read_data();
        end
    endtask

    function void capture_command();
        HOST_CFG packet;
        if (vif.monitor_cb.cmd_put === 1'b0) return;
        if (vif.monitor_cb.cmd_put !== 1'b1) begin
            `uvm_error("HOST_CMD_PUT_UNKNOWN", "cmd_put is X/Z; command acceptance is unknown")
            return;
        end
        if (vif.monitor_cb.NOTFULL === 1'b0) return;
        if (vif.monitor_cb.NOTFULL !== 1'b1) begin
            `uvm_error("HOST_NOTFULL_UNKNOWN", "NOTFULL is X/Z during cmd_put; command acceptance is unknown")
            return;
        end

        packet = HOST_CFG::type_id::create("host_command_packet");
        packet.to_reset = 1'b0;
        packet.CMD = vif.monitor_cb.CMD;
        packet.SZ = vif.monitor_cb.SZ;
        packet.ADDR = vif.monitor_cb.ADDR;
        packet.RANK_SEL = vif.monitor_cb.RANK_SEL;
        packet.cmd_put = vif.monitor_cb.cmd_put;
        packet.NOTFULL = vif.monitor_cb.NOTFULL;
        packet.observed_at = $time;
        packet.cycle_count = cycle_count;
        packet.reset_epoch = reset_epoch;
        exp_host_cfg_port.write(packet);
    endfunction

    function void capture_write_data();
        DATA packet;
        if (vif.monitor_cb.put_dataFIFO === 1'b0) return;
        if (vif.monitor_cb.put_dataFIFO !== 1'b1) begin
            `uvm_error("HOST_DATA_PUT_UNKNOWN", "put_dataFIFO is X/Z; write-data acceptance is unknown")
            return;
        end
        if ($isunknown(vif.monitor_cb.FILLCOUNT)) begin
            `uvm_error("HOST_FILLCOUNT_UNKNOWN", "FILLCOUNT is X/Z during put_dataFIFO; write-data acceptance is unknown")
            return;
        end
        // Acceptance at full with a simultaneous internal FIFO pop is not
        // defined by the host spec. Do not silently classify it as accepted.
        if (vif.monitor_cb.FILLCOUNT >= FIFO_DEPTH) begin
            `uvm_error("HOST_WRITE_FIFO_FULL", "put_dataFIFO asserted with no visible FIFO space; write acceptance is unspecified")
            return;
        end
        packet = DATA::type_id::create("host_write_packet");
        packet.direction = DATA_DIR_WRITE;
        packet.data = vif.monitor_cb.DIN;
        // DIN has no address, mask or request-relative beat index on its pins.
        packet.address_valid = 1'b0;
        packet.mask_valid = 1'b0;
        packet.beat_index_valid = 1'b0;
        packet.observed_at = $time;
        packet.cycle_count = cycle_count;
        packet.reset_epoch = reset_epoch;
        exp_host_write_port.write(packet);
    endfunction

    function void capture_read_data();
        DATA packet;
        if (vif.monitor_cb.VALIDOUT === 1'b0) return;
        if (vif.monitor_cb.VALIDOUT !== 1'b1) begin
            `uvm_error("HOST_VALIDOUT_UNKNOWN", "VALIDOUT is X/Z after the sampling edge")
            return;
        end
        packet = DATA::type_id::create("host_read_packet");
        packet.direction = DATA_DIR_READ;
        packet.data = vif.monitor_cb.DOUT;
        packet.address = vif.monitor_cb.RADDR;
        packet.address_valid = 1'b1;
        packet.mask_valid = 1'b0;
        packet.beat_index_valid = 1'b0;
        packet.observed_at = $time;
        packet.cycle_count = cycle_count;
        packet.reset_epoch = reset_epoch;
        act_controller_rx_port.write(packet);
    endfunction
endclass
