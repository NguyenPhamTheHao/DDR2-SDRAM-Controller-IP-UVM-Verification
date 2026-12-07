// In-order comparisons of interface observations; no access to DUT internals.
// Connect the six agent ports to the corresponding FIFO.analysis_export.
class ddr2_scoreboard #(type HOST_PKT = host_tlm,
                        type DDR2_PKT = ddr2_tlm ,
                        type DATA = data_tlm ) extends uvm_scoreboard;
    `uvm_component_param_utils(ddr2_scoreboard #(HOST_PKT,DDR2_PKT,DATA))

    ddr2_config cfg;
    // Optional: observe the public reset pin to flush even if no packet follows
    // reset. Otherwise reset_epoch in each packet provides reset correlation.
    virtual host_if reset_vif;

    uvm_tlm_analysis_fifo #(HOST_PKT) exp_host_cfg_fifo;
    uvm_tlm_analysis_fifo #(DDR2_PKT) act_ddr2_cfg_fifo;
    uvm_tlm_analysis_fifo #(DATA) exp_host_write_fifo;
    uvm_tlm_analysis_fifo #(DATA) act_ddr2_write_fifo;
    uvm_tlm_analysis_fifo #(DATA) exp_ram_tx_fifo;
    uvm_tlm_analysis_fifo #(DATA) act_controller_rx_fifo;

    typedef struct packed {
        longint unsigned request_id;
        int unsigned epoch;
        logic [2:0] host_command;
        logic [1:0] size;
        ddr2_config::rw_command_e command;
        ddr2_config::address_fields_t address;
        logic [RANK_BITS-1:0] rank;
        int unsigned burst_index;
        int unsigned burst_count;
    } access_expectation_t;

    typedef struct packed {
        longint unsigned request_id;
        int unsigned epoch;
        int unsigned beat_index; // Within the complete host request.
        int unsigned beat_count;
    } beat_expectation_t;

    // A single consumer owns each input FIFO. The host command creates both
    // command/address expectations and separate READ/WRITE beat budgets.
    protected access_expectation_t expected_access_q[$];
    protected DDR2_PKT actual_access_q[$];
    protected beat_expectation_t write_budget_q[$], read_budget_q[$];
    protected DATA expected_write_q[$], actual_write_q[$];
    protected DATA expected_read_q[$], actual_read_q[$];
    protected bit epoch_known, reset_active;
    protected int unsigned current_epoch = 0, sampled_reset_epoch = 0;
    protected bit write_request_failed, read_request_failed;

    longint unsigned requests_seen = 0, command_matches = 0, command_mismatches = 0;
    longint unsigned address_matches = 0, address_mismatches = 0;
    longint unsigned write_matches = 0, write_mismatches = 0, read_matches = 0, read_mismatches = 0;
    longint unsigned input_errors = 0, pending_errors = 0, reset_flushes = 0, stale_packets = 0;
    longint unsigned aborted_accesses = 0, aborted_write_beats = 0, aborted_read_beats = 0;

    function new(string name = "ddr2_scoreboard", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(ddr2_config)::get(this, "", "ddr2_cfg", cfg))
            cfg = ddr2_config::type_id::create("cfg");
        if (cfg == null)
            `uvm_fatal("SB_NO_CFG", "ddr2_cfg is null")
        if (cfg.burst_len != BURST_LEN || cfg.data_width != DATA_WIDTH ||
            cfg.bytes_per_beat() != DM_WIDTH)
            `uvm_fatal("SB_BAD_CFG", "Scoreboard requires the shared BL/x16/byte-lane configuration")

        exp_host_cfg_fifo      = new("exp_host_cfg_fifo", this);
        act_ddr2_cfg_fifo      = new("act_ddr2_cfg_fifo", this);
        exp_host_write_fifo    = new("exp_host_write_fifo", this);
        act_ddr2_write_fifo    = new("act_ddr2_write_fifo", this);
        exp_ram_tx_fifo        = new("exp_ram_tx_fifo", this);
        act_controller_rx_fifo = new("act_controller_rx_fifo", this);
        if (!uvm_config_db#(virtual host_if)::get(this, "", "host_vif", reset_vif))
            `uvm_info("SB_RESET_MODE", "Packet-epoch reset mode. Set host_vif on this scoreboard to also flush a reset with no subsequent traffic.", UVM_LOW)
        `uvm_info("SB_ADDRESS_RULE", $sformatf("Block address reference: column += BL (%0d) per burst; row/bank unchanged; pin map legacy=%0b", cfg.burst_len, cfg.legacy_simple_mem_address_map), UVM_LOW)
    endfunction

    task run_phase(uvm_phase phase);
        fork
            collect_host_configuration();
            collect_ddr2_configuration();
            collect_expected_write();
            collect_actual_write();
            collect_expected_read();
            collect_actual_read();
            observe_reset();
        join
    endtask

    task collect_host_configuration();
        HOST_PKT packet;
        forever begin
            exp_host_cfg_fifo.get(packet);
            accept_host_configuration(packet);
        end
    endtask

    task collect_ddr2_configuration();
        DDR2_PKT packet;
        forever begin
            act_ddr2_cfg_fifo.get(packet);
            accept_ddr2_configuration(packet);
        end
    endtask

    task collect_expected_write();
        DATA packet;
        forever begin
            exp_host_write_fifo.get(packet);
            accept_data(packet, 0);
        end
    endtask

    task collect_actual_write();
        DATA packet;
        forever begin
            act_ddr2_write_fifo.get(packet);
            accept_data(packet, 1);
        end
    endtask

    task collect_expected_read();
        DATA packet;
        forever begin
            exp_ram_tx_fifo.get(packet);
            accept_data(packet, 2);
        end
    endtask

    task collect_actual_read();
        DATA packet;
        forever begin
            act_controller_rx_fifo.get(packet);
            accept_data(packet, 3);
        end
    endtask

    task observe_reset();
        if (reset_vif == null) return;
        forever begin
            @(reset_vif.monitor_cb);
            if (reset_vif.monitor_cb.RST === 1'b1) begin
                if (!reset_active) begin
                    sampled_reset_epoch++;
                    select_epoch(sampled_reset_epoch);
                end
                reset_active = 1'b1;
            end else if (reset_vif.monitor_cb.RST === 1'b0)
                reset_active = 1'b0;
        end
    endtask

    // Do not flush input FIFOs here: they can already contain new-epoch items.
    // Their consumers discard stale items individually. No blocking pair of
    // get() calls can survive reset with half of a comparison held locally.
    function void select_epoch(input int unsigned epoch);
        if (epoch_known && epoch <= current_epoch) return;
        if (epoch_known) begin
            `uvm_info("SB_RESET_FLUSH", $sformatf("epoch %0d -> %0d: cancel accesses=%0d write_beats=%0d read_beats=%0d; buffered cfg=%0d write(exp/act)=%0d/%0d read(exp/act)=%0d/%0d", current_epoch, epoch, expected_access_q.size(), write_budget_q.size(), read_budget_q.size(), actual_access_q.size(), expected_write_q.size(), actual_write_q.size(), expected_read_q.size(), actual_read_q.size()), UVM_LOW)
            reset_flushes++;
            aborted_accesses += expected_access_q.size();
            aborted_write_beats += write_budget_q.size();
            aborted_read_beats += read_budget_q.size();
        end
        expected_access_q.delete();
        actual_access_q.delete();
        write_budget_q.delete();
        read_budget_q.delete();
        expected_write_q.delete();
        actual_write_q.delete();
        expected_read_q.delete();
        actual_read_q.delete();
        write_request_failed = 1'b0;
        read_request_failed = 1'b0;
        current_epoch = epoch;
        epoch_known = 1'b1;
    endfunction

    function bit accept_epoch(input int unsigned epoch);
        if ($isunknown(epoch)) begin
            input_errors++;
            `uvm_error("SB_UNKNOWN_EPOCH", "Packet reset_epoch contains X/Z; reset correlation is unavailable")
            return 1'b0;
        end
        select_epoch(epoch);
        if (epoch == current_epoch) return 1'b1;
        stale_packets++;
        `uvm_info("SB_STALE_PACKET", $sformatf("Discard packet epoch=%0d; active epoch=%0d", epoch, current_epoch), UVM_HIGH)
        return 1'b0;
    endfunction

    function void accept_host_configuration(input HOST_PKT packet);
        ddr2_config::command_expectation_t command;
        ddr2_config::data_expectation_t data_expected;
        access_expectation_t access;
        beat_expectation_t beat;
        if (packet == null) begin
            input_errors++;
            `uvm_error("SB_NULL_HOST_CFG", "Null host configuration packet")
            return;
        end
        if (!accept_epoch(packet.reset_epoch)) return;
        requests_seen++;
        command = cfg.get_command_expectation(packet.CMD, packet.SZ);
        data_expected = cfg.get_data_expectation(packet.CMD, packet.SZ);
        if (!command.valid || !data_expected.valid || packet.cmd_put !== 1'b1 ||
            packet.NOTFULL !== 1'b1) begin
            input_errors++;
            `uvm_error("SB_HOST_CFG_INVALID", $sformatf("epoch=%0d req=%0d CMD=%b SZ=%b cmd_put=%b NOTFULL=%b: cannot form an accepted request", packet.reset_epoch, requests_seen, packet.CMD, packet.SZ, packet.cmd_put, packet.NOTFULL))
            return;
        end
        `uvm_info("SB_HOST_REQUEST", $sformatf("epoch=%0d req=%0d CMD=%b SZ=%b ADDR=0x%h rank=%b expected_commands=%0d expected_beats=%0d bytes=%0d", packet.reset_epoch, requests_seen, packet.CMD, packet.SZ, packet.ADDR, packet.RANK_SEL, command.command_count, data_expected.beat_count, data_expected.byte_count), UVM_MEDIUM)
        for (int unsigned b = 0; b < command.command_count; b++) begin
            access.request_id = requests_seen;
            access.epoch = packet.reset_epoch;
            access.host_command = packet.CMD;
            access.size = packet.SZ;
            access.command = command.command;
            access.address = cfg.get_expected_burst_address(packet.ADDR, b);
            access.rank = packet.RANK_SEL;
            access.burst_index = b;
            access.burst_count = command.command_count;
            expected_access_q.push_back(access);
        end
        for (int unsigned n = 0; n < data_expected.beat_count; n++) begin
            beat.request_id = requests_seen;
            beat.epoch = packet.reset_epoch;
            beat.beat_index = n;
            beat.beat_count = data_expected.beat_count;
            if (data_expected.direction == ddr2_config::DATA_WRITE)
                write_budget_q.push_back(beat);
            else
                read_budget_q.push_back(beat);
        end
        compare_available();
    endfunction

    function void accept_ddr2_configuration(input DDR2_PKT packet);
        if (packet == null) begin
            input_errors++;
            `uvm_error("SB_NULL_DDR2_CFG", "Null DDR2 configuration packet")
            return;
        end
        if (!accept_epoch(packet.reset_epoch)) return;
        actual_access_q.push_back(packet);
        compare_available();
    endfunction

    // Stream: 0=host DIN, 1=DDR2 WRITE, 2=DDR2 READ, 3=host DOUT.
    function void accept_data(input DATA packet, input int unsigned stream);
        if (packet == null) begin
            input_errors++;
            `uvm_error("SB_NULL_DATA", $sformatf("Null data packet on stream=%0d", stream))
            return;
        end
        if (!accept_epoch(packet.reset_epoch)) return;
        case (stream)
            0: expected_write_q.push_back(packet);
            1: actual_write_q.push_back(packet);
            2: expected_read_q.push_back(packet);
            3: actual_read_q.push_back(packet);
            default: begin
                input_errors++;
                `uvm_error("SB_BAD_STREAM", $sformatf("Unknown data stream=%0d", stream))
            end
        endcase
        compare_available();
    endfunction

    // COMMAND and ADDRESS share the same access pair so that parallel
    // consumers cannot take different packets out of the configuration FIFO.
    function void compare_available();
        access_expectation_t access;
        beat_expectation_t beat;
        DDR2_PKT actual_access;
        DATA expected_data, actual_data;
        bit matched;
        while (expected_access_q.size() != 0 && actual_access_q.size() != 0) begin
            access = expected_access_q.pop_front();
            actual_access = actual_access_q.pop_front();
            compare_command(access, actual_access);
            compare_address(access, actual_access);
        end
        while (write_budget_q.size() != 0 && expected_write_q.size() != 0 && actual_write_q.size() != 0) begin
            beat = write_budget_q.pop_front();
            expected_data = expected_write_q.pop_front();
            actual_data = actual_write_q.pop_front();
            matched = compare_data_beat(beat, expected_data, actual_data, 1'b1);
            if (beat.beat_index == 0) write_request_failed = 1'b0;
            if (matched) write_matches++;
            else begin write_mismatches++; write_request_failed = 1'b1; end
            if (beat.beat_index + 1 == beat.beat_count)
                `uvm_info("SB_WRITE_REQUEST", $sformatf("%s epoch=%0d req=%0d compared=%0d beats/%0d bytes", write_request_failed ? "FAIL" : "PASS", beat.epoch, beat.request_id, beat.beat_count, beat.beat_count * cfg.bytes_per_beat()), UVM_MEDIUM)
        end
        while (read_budget_q.size() != 0 && expected_read_q.size() != 0 && actual_read_q.size() != 0) begin
            beat = read_budget_q.pop_front();
            expected_data = expected_read_q.pop_front();
            actual_data = actual_read_q.pop_front();
            matched = compare_data_beat(beat, expected_data, actual_data, 1'b0);
            if (beat.beat_index == 0) read_request_failed = 1'b0;
            if (matched) read_matches++;
            else begin read_mismatches++; read_request_failed = 1'b1; end
            if (beat.beat_index + 1 == beat.beat_count)
                `uvm_info("SB_READ_REQUEST", $sformatf("%s epoch=%0d req=%0d compared=%0d beats/%0d bytes", read_request_failed ? "FAIL" : "PASS", beat.epoch, beat.request_id, beat.beat_count, beat.beat_count * cfg.bytes_per_beat()), UVM_MEDIUM)
        end
    endfunction

    function void compare_command(input access_expectation_t expected, input DDR2_PKT actual);
        ddr2_config::rw_command_e decoded;
        bit matched;
        string context_string;
        matched = cfg.decode_ddr2_rw(actual.C0_RASBAR_PAD, actual.C0_CASBAR_PAD,
                                     actual.C0_WEBAR_PAD, decoded);
        matched &= actual.command_valid && (actual.command_code === decoded) &&
                   (decoded === expected.command);
        context_string = $sformatf("epoch=%0d req=%0d host_CMD=%b SZ=%b burst=%0d/%0d expected=%s(%b) actual=%b raw_RAS_CAS_WE=%b CK=%0d", expected.epoch, expected.request_id, expected.host_command, expected.size, expected.burst_index+1, expected.burst_count, expected.command.name(), expected.command, actual.command_code, {actual.C0_RASBAR_PAD, actual.C0_CASBAR_PAD, actual.C0_WEBAR_PAD}, actual.ck_cycle);
        if (matched) begin
            command_matches++;
            `uvm_info("SB_COMMAND_MATCH", context_string, UVM_MEDIUM)
        end else begin
            command_mismatches++;
            `uvm_error("SB_COMMAND_MISMATCH", context_string)
        end
    endfunction

    function void compare_address(input access_expectation_t expected, input DDR2_PKT actual);
        ddr2_config::address_fields_t actual_address;
        bit matched;
        string context_string;
        actual_address = cfg.decode_ddr2_address(actual.row, actual.C0_BA_PAD, actual.C0_A_PAD);
        matched = actual.address_valid && actual.rank_valid &&
                  !$isunknown({expected.rank, expected.address, actual.rank, actual_address}) &&
                  (expected.rank === actual.rank) && (expected.address === actual_address);
        context_string = $sformatf("epoch=%0d req=%0d burst=%0d/%0d expected(rank,row,bank,col)=(%h,%h,%h,%h) actual=(%h,%h,%h,%h) rank_valid=%0b address_valid=%0b raw_A=%h raw_BA=%b", expected.epoch, expected.request_id, expected.burst_index+1, expected.burst_count, expected.rank, expected.address.row, expected.address.bank, expected.address.column, actual.rank, actual_address.row, actual_address.bank, actual_address.column, actual.rank_valid, actual.address_valid, actual.C0_A_PAD, actual.C0_BA_PAD);
        if (matched) begin
            address_matches++;
            `uvm_info("SB_ADDRESS_MATCH", context_string, UVM_MEDIUM)
        end else begin
            address_mismatches++;
            `uvm_error("SB_ADDRESS_MISMATCH", context_string)
        end
    endfunction

    function bit compare_data_beat(input beat_expectation_t budget,
                                  input DATA expected, input DATA actual,
                                  input bit is_write);
        bit matched;
        data_direction_t direction;
        logic [DM_WIDTH-1:0] expected_enable;
        ddr2_config::data_byte_t expected_byte, actual_byte;
        DATA ddr2_beat;
        string stream_name, position;
        matched = 1'b1;
        direction = is_write ? DATA_DIR_WRITE : DATA_DIR_READ;
        stream_name = is_write ? "WRITE" : "READ";
        position = $sformatf("epoch=%0d req=%0d request_beat=%0d/%0d burst=%0d burst_beat=%0d", budget.epoch, budget.request_id, budget.beat_index, budget.beat_count, budget.beat_index/cfg.burst_len, budget.beat_index%cfg.burst_len);
        if (expected.direction !== direction || actual.direction !== direction) begin
            matched = 1'b0;
            `uvm_error("SB_DATA_DIRECTION", $sformatf("%s %s expected_direction=%b observed(exp/act)=%b/%b", stream_name, position, direction, expected.direction, actual.direction))
        end

        // Only the DDR2 monitor promises a burst-local beat index. Its local
        // burst_index is deliberately not compared to the host request ID.
        ddr2_beat = is_write ? actual : expected;
        if (!ddr2_beat.beat_index_valid || ddr2_beat.beat_index != (budget.beat_index % cfg.burst_len)) begin
            matched = 1'b0;
            `uvm_error("SB_DATA_BEAT_INDEX", $sformatf("%s %s DDR2 beat_valid=%0b beat_index=%0d", stream_name, position, ddr2_beat.beat_index_valid, ddr2_beat.beat_index))
        end

        // Host SCW/BLW transfers a full burst and has no per-byte mask input.
        // Consequently all host bytes are expected enabled unless an explicit
        // expected mask is supplied. Never use actual DM to hide bad bytes.
        expected_enable = '1;
        if (is_write) begin
            if (expected.mask_valid) expected_enable = expected.byte_enable;
            if ($isunknown(expected_enable) || !actual.mask_valid ||
                actual.byte_enable !== expected_enable) begin
                matched = 1'b0;
                `uvm_error("SB_WRITE_MASK", $sformatf("%s expected_byte_enable=%b actual=%b mask_valid=%0b", position, expected_enable, actual.byte_enable, actual.mask_valid))
            end
        end
        for (int unsigned lane = 0; lane < cfg.bytes_per_beat(); lane++) begin
            if (expected_enable[lane] !== 1'b1) continue;
            expected_byte = cfg.get_data_byte(expected.data, lane);
            actual_byte = cfg.get_data_byte(actual.data, lane);
            if ($isunknown({expected_byte, actual_byte}) || expected_byte !== actual_byte) begin
                matched = 1'b0;
                `uvm_error("SB_DATA_BYTE_MISMATCH", $sformatf("%s %s byte_lane=%0d expected=0x%h actual=0x%h full_exp=0x%h full_act=0x%h exp_time=%0t act_time=%0t", stream_name, position, lane, expected_byte, actual_byte, expected.data, actual.data, expected.observed_at, actual.observed_at))
            end
        end
        // The READ expected address is reconstructed from observed DDR2 pins;
        // RADDR must identify that same word. Host DIN has no address tag.
        if (!is_write && (!expected.address_valid || !actual.address_valid ||
            $isunknown({expected.address, actual.address}) || expected.address !== actual.address)) begin
            matched = 1'b0;
            `uvm_error("SB_READ_RETURN_ADDRESS", $sformatf("%s expected_RADDR=0x%h actual_RADDR=0x%h exp_valid=%0b act_valid=%0b", position, expected.address, actual.address, expected.address_valid, actual.address_valid))
        end
        if (matched)
            `uvm_info("SB_DATA_BEAT_MATCH", $sformatf("%s %s expected=0x%h actual=0x%h", stream_name, position, expected.data, actual.data), UVM_HIGH)
        return matched;
    endfunction

    function bit is_empty();
        return expected_access_q.size() == 0 && actual_access_q.size() == 0 &&
               write_budget_q.size() == 0 && read_budget_q.size() == 0 &&
               expected_write_q.size() == 0 && actual_write_q.size() == 0 &&
               expected_read_q.size() == 0 && actual_read_q.size() == 0 &&
               exp_host_cfg_fifo.used() == 0 && act_ddr2_cfg_fifo.used() == 0 &&
               exp_host_write_fifo.used() == 0 && act_ddr2_write_fifo.used() == 0 &&
               exp_ram_tx_fifo.used() == 0 && act_controller_rx_fifo.used() == 0;
    endfunction

    function void check_phase(uvm_phase phase);
        HOST_PKT host_packet;
        DDR2_PKT ddr2_packet;
        DATA data_packet;
        super.check_phase(phase);
        // Process items delivered at the final simulation instant, even if
        // the run-phase collectors were killed before consuming them.
        while (exp_host_cfg_fifo.try_get(host_packet)) accept_host_configuration(host_packet);
        while (act_ddr2_cfg_fifo.try_get(ddr2_packet)) accept_ddr2_configuration(ddr2_packet);
        while (exp_host_write_fifo.try_get(data_packet)) accept_data(data_packet, 0);
        while (act_ddr2_write_fifo.try_get(data_packet)) accept_data(data_packet, 1);
        while (exp_ram_tx_fifo.try_get(data_packet)) accept_data(data_packet, 2);
        while (act_controller_rx_fifo.try_get(data_packet)) accept_data(data_packet, 3);
        compare_available();
        if (expected_access_q.size() != 0 || actual_access_q.size() != 0) begin
            pending_errors++;
            `uvm_error("SB_COMMAND_COUNT", $sformatf("epoch=%0d unmatched expected READ/WRITE=%0d unexpected actual READ/WRITE=%0d", current_epoch, expected_access_q.size(), actual_access_q.size()))
            if (expected_access_q.size() != 0)
                `uvm_info("SB_FIRST_MISSING_COMMAND", $sformatf("req=%0d burst=%0d/%0d expected=%s", expected_access_q[0].request_id, expected_access_q[0].burst_index+1, expected_access_q[0].burst_count, expected_access_q[0].command.name()), UVM_LOW)
            if (actual_access_q.size() != 0)
                `uvm_info("SB_FIRST_EXTRA_COMMAND", $sformatf("command=%b CK=%0d row=%h bank=%h col=%h", actual_access_q[0].command_code, actual_access_q[0].ck_cycle, actual_access_q[0].row, actual_access_q[0].bank, actual_access_q[0].column), UVM_LOW)
        end
        if (write_budget_q.size() != 0 || expected_write_q.size() != 0 || actual_write_q.size() != 0) begin
            pending_errors++;
            `uvm_error("SB_WRITE_COUNT", $sformatf("epoch=%0d remaining beat budget=%0d unpaired DIN=%0d unpaired DDR2 WRITE=%0d", current_epoch, write_budget_q.size(), expected_write_q.size(), actual_write_q.size()))
            if (write_budget_q.size() != 0)
                `uvm_info("SB_FIRST_MISSING_WRITE", $sformatf("req=%0d next_request_beat=%0d/%0d", write_budget_q[0].request_id, write_budget_q[0].beat_index, write_budget_q[0].beat_count), UVM_LOW)
        end
        if (read_budget_q.size() != 0 || expected_read_q.size() != 0 || actual_read_q.size() != 0) begin
            pending_errors++;
            `uvm_error("SB_READ_COUNT", $sformatf("epoch=%0d remaining beat budget=%0d unpaired DDR2 READ=%0d unpaired DOUT=%0d", current_epoch, read_budget_q.size(), expected_read_q.size(), actual_read_q.size()))
            if (read_budget_q.size() != 0)
                `uvm_info("SB_FIRST_MISSING_READ", $sformatf("req=%0d next_request_beat=%0d/%0d", read_budget_q[0].request_id, read_budget_q[0].beat_index, read_budget_q[0].beat_count), UVM_LOW)
        end
        if (command_matches + command_mismatches == 0)
            `uvm_warning("SB_NO_TRAFFIC", "No READ/WRITE access was compared (NOP-only or reset-cancelled traffic is not a passing access test)")
    endfunction

    function void report_phase(uvm_phase phase);
        longint unsigned failures;
        super.report_phase(phase);
        failures = command_mismatches + address_mismatches + write_mismatches +
                   read_mismatches + input_errors + pending_errors;
        `uvm_info("SB_SUMMARY", $sformatf("%s requests=%0d COMMAND(match/fail)=%0d/%0d ADDRESS=%0d/%0d WRITE_BEATS=%0d/%0d READ_BEATS=%0d/%0d input_errors=%0d pending_errors=%0d reset_flushes=%0d aborted(access/write/read)=%0d/%0d/%0d stale_packets=%0d", failures != 0 ? "FAIL" : (command_matches + command_mismatches == 0 ? "NO_TRAFFIC" : "PASS"), requests_seen, command_matches, command_mismatches, address_matches, address_mismatches, write_matches, write_mismatches, read_matches, read_mismatches, input_errors, pending_errors, reset_flushes, aborted_accesses, aborted_write_beats, aborted_read_beats, stale_packets), UVM_LOW)
    endfunction
endclass
