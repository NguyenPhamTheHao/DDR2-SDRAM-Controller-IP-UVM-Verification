// Internal capture context for one physical DDR2 burst. No memory-model state
// or host request/SZ is used to construct this observed data stream.
class ddr2_monitor_burst;
    bit is_write;
    bit address_valid;
    logic [ROW_ADDR_WIDTH-1:0] row;
    logic [BANK_ADDR_WIDTH-1:0] bank;
    logic [COL_ADDR_WIDTH-1:0] column;
    longint unsigned start_ck;
    longint unsigned burst_index;
    int unsigned epoch;
    int unsigned published;
    int unsigned lane_count[DQS_WIDTH];
    bit [DQS_WIDTH-1:0] lane_seen[BURST_LEN];
    logic [DATA_WIDTH-1:0] data[BURST_LEN];
    logic [DM_WIDTH-1:0] byte_enable[BURST_LEN];

    function new();
        published = 0;
        foreach (lane_count[i]) lane_count[i] = 0;
        foreach (lane_seen[i]) begin
            lane_seen[i] = '0;
            data[i] = 'x;
            byte_enable[i] = 'x;
        end
    endfunction
endclass

class ddr2_monitor #(
    type DDR2_PKT = uvm_sequence_item,
    type DATA = uvm_sequence_item
) extends uvm_monitor;
    `uvm_component_param_utils(ddr2_monitor #(DDR2_PKT,DATA))

    virtual ddr2_if vif;
    ddr2_config cfg;

    uvm_analysis_port #(DDR2_PKT) act_ddr2_cfg_port;
    uvm_analysis_port #(DATA) act_ddr2_write_port;
    uvm_analysis_port #(DATA) exp_ram_tx_port;

    logic [ROW_ADDR_WIDTH-1:0] open_row[DDR2_RANK_COUNT][DDR2_BANK_COUNT];
    bit row_known[DDR2_RANK_COUNT][DDR2_BANK_COUNT];
    ddr2_monitor_burst pending[$];
    longint unsigned ck_cycle = 0;
    longint unsigned next_burst_index = 0;
    int unsigned reset_epoch = 0;
    bit in_reset;

    function new(string name = "ddr2_monitor", uvm_component parent = null);
        super.new(name, parent);
        act_ddr2_cfg_port = new("act_ddr2_cfg_port", this);
        act_ddr2_write_port = new("act_ddr2_write_port", this);
        exp_ram_tx_port = new("exp_ram_tx_port", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual ddr2_if)::get(this, "", "ddr2_vif", vif))
            `uvm_fatal("DDR2_MON_NO_VIF", "ddr2_if was not configured for ddr2_monitor")
        if (!uvm_config_db#(ddr2_config)::get(this, "", "ddr2_cfg", cfg))
            cfg = ddr2_config::type_id::create("cfg");
        if (!cfg.is_valid())
            `uvm_fatal("DDR2_MON_BAD_CFG", "DDR2 capture configuration does not match the project profile")
    endfunction

    task run_phase(uvm_phase phase);
        clear_observation_state();
        fork
            count_ck_edges();
            observe_reset();
            observe_commands();
            begin
                for (int lane = 0; lane < DQS_WIDTH; lane++) begin
                    automatic int lane_id = lane;
                    fork
                        observe_lane(lane_id);
                    join_none
                end
                wait fork;
            end
        join
    endtask

    // Count all CK edges, including CKE-low periods. Relative command latency
    // stays in the CK domain; the count need not restart at reset.
    task count_ck_edges();
        forever begin
            @(posedge vif.C0_CK_PAD);
            ck_cycle++;
        end
    endtask

    task observe_reset();
        forever begin
            @(vif.reset_cb);
            if (vif.reset_cb.RST === 1'b1) begin
                if (!in_reset) begin
                    reset_epoch++;
                    clear_observation_state();
                end
                in_reset = 1'b1;
            end else if (vif.reset_cb.RST === 1'b0) begin
                in_reset = 1'b0;
            end else begin
                `uvm_error("DDR2_MON_RESET_UNKNOWN", "RST is X/Z; DDR2 observations cannot be trusted")
            end
        end
    endtask

    function void clear_observation_state();
        pending.delete();
        next_burst_index = 0;
        foreach (row_known[r,b]) begin
            row_known[r][b] = 1'b0;
            open_row[r][b] = 'x;
        end
    endfunction

    task observe_commands();
        forever begin
            @(vif.command_cb);
            if (vif.command_cb.RST !== 1'b0 || in_reset) continue;
            expire_bursts();
            sample_command();
        end
    endtask

    function void sample_command();
        ddr2_config::ddr2_command_e command;
        int selected_count;
        int selected_rank;
        int bank_id;
        bit bank_valid;
        logic ap;
        DDR2_PKT packet;
        ddr2_monitor_burst burst;

        if (vif.command_cb.C0_CKE_PAD === 1'b0) return;
        if (vif.command_cb.C0_CKE_PAD !== 1'b1 ||
            $isunknown(vif.command_cb.C0_CSBAR_PAD)) begin
            `uvm_error("DDR2_MON_SELECT_UNKNOWN", "CKE or CS# is X/Z; command acceptance is unknown")
            return;
        end
        selected_count = 0;
        selected_rank = -1;
        for (int r = 0; r < DDR2_RANK_COUNT; r++) begin
            if (vif.command_cb.C0_CSBAR_PAD[r] === 1'b0) begin
                selected_count++;
                selected_rank = r;
            end
        end
        if (selected_count == 0) return;
        if (!cfg.decode_ddr2_command(vif.command_cb.C0_RASBAR_PAD,
                                    vif.command_cb.C0_CASBAR_PAD,
                                    vif.command_cb.C0_WEBAR_PAD, command)) begin
            `uvm_error("DDR2_MON_COMMAND_UNKNOWN", "Unsupported or X/Z command encoding at a selected CK edge")
            return;
        end
        bank_valid = !$isunknown(vif.command_cb.C0_BA_PAD);
        bank_id = bank_valid ? int'(vif.command_cb.C0_BA_PAD) : 0;

        case (command)
            ddr2_config::DDR2_CMD_ACTIVATE: begin
                for (int r = 0; r < DDR2_RANK_COUNT; r++) begin
                    if (vif.command_cb.C0_CSBAR_PAD[r] !== 1'b0) continue;
                    if (!bank_valid) begin
                        for (int b = 0; b < DDR2_BANK_COUNT; b++) row_known[r][b] = 1'b0;
                    end else begin
                        open_row[r][bank_id] = cfg.decode_activate_row(vif.command_cb.C0_A_PAD);
                        row_known[r][bank_id] = !$isunknown(open_row[r][bank_id]);
                    end
                end
                return;
            end
            ddr2_config::DDR2_CMD_PRECHARGE: begin
                ap = cfg.decode_precharge_all(vif.command_cb.C0_A_PAD);
                for (int r = 0; r < DDR2_RANK_COUNT; r++) begin
                    if (vif.command_cb.C0_CSBAR_PAD[r] !== 1'b0) continue;
                    if (ap !== 1'b0 || !bank_valid) begin
                        for (int b = 0; b < DDR2_BANK_COUNT; b++) row_known[r][b] = 1'b0;
                    end else row_known[r][bank_id] = 1'b0;
                end
                return;
            end
            ddr2_config::DDR2_CMD_READ,
            ddr2_config::DDR2_CMD_WRITE: begin end
            default: return; // Initialization and protocol checks are separate.
        endcase

        packet = DDR2_PKT::type_id::create("ddr2_access_packet");
        packet.C0_CSBAR_PAD = vif.command_cb.C0_CSBAR_PAD;
        packet.C0_RASBAR_PAD = vif.command_cb.C0_RASBAR_PAD;
        packet.C0_CASBAR_PAD = vif.command_cb.C0_CASBAR_PAD;
        packet.C0_WEBAR_PAD = vif.command_cb.C0_WEBAR_PAD;
        packet.C0_BA_PAD = vif.command_cb.C0_BA_PAD;
        packet.C0_A_PAD = vif.command_cb.C0_A_PAD;
        packet.C0_DM_PAD = vif.command_cb.C0_DM_PAD;
        packet.C0_ODT_PAD = vif.command_cb.C0_ODT_PAD;
        packet.C0_CKE_PAD = vif.command_cb.C0_CKE_PAD;
        packet.C0_CK_PAD = vif.C0_CK_PAD;
        packet.C0_CKBAR_PAD = vif.C0_CKBAR_PAD;
        packet.C0_DQ_PAD = vif.command_cb.C0_DQ_PAD;
        packet.C0_DQS_PAD = vif.command_cb.C0_DQS_PAD;
        packet.C0_DQSBAR_PAD = vif.command_cb.C0_DQSBAR_PAD;
        packet.command_code = command;
        packet.command_valid = 1'b1;
        packet.rank_valid = (selected_count == 1);
        packet.rank = packet.rank_valid ? selected_rank : 'x;
        packet.bank = vif.command_cb.C0_BA_PAD;
        packet.row = 'x;
        packet.column = cfg.decode_rw_column(vif.command_cb.C0_A_PAD);
        if (packet.rank_valid && bank_valid) begin
            packet.row = open_row[selected_rank][bank_id];
            packet.address_valid = row_known[selected_rank][bank_id] &&
                                   !$isunknown({packet.row, packet.column});
        end
        packet.observed_at = $time;
        packet.ck_cycle = ck_cycle;
        packet.reset_epoch = reset_epoch;

        // Keep the observed access even if its rank/row/address is invalid.
        // Do not invent a row or silently drop a command the scoreboard needs.
        burst = new();
        burst.is_write = (command == ddr2_config::DDR2_CMD_WRITE);
        burst.address_valid = packet.address_valid;
        burst.row = packet.row;
        burst.bank = packet.bank;
        burst.column = packet.column;
        burst.start_ck = ck_cycle + (burst.is_write ? cfg.write_latency_ck_cycles()
                                                  : cfg.read_latency_ck_cycles());
        burst.burst_index = next_burst_index++;
        burst.epoch = reset_epoch;
        pending.push_back(burst);

        ap = cfg.decode_rw_auto_precharge(vif.command_cb.C0_A_PAD);
        // Preserve this burst's row in its context, but require a new ACTIVATE
        // for a future access following auto-precharge. Timing is checked elsewhere.
        if (ap !== 1'b0) begin
            for (int r = 0; r < DDR2_RANK_COUNT; r++) begin
                if (vif.command_cb.C0_CSBAR_PAD[r] !== 1'b0) continue;
                if (bank_valid) row_known[r][bank_id] = 1'b0;
                else for (int b = 0; b < DDR2_BANK_COUNT; b++) row_known[r][b] = 1'b0;
            end
        end
        act_ddr2_cfg_port.write(packet);
    endfunction

    // Current digital model presents DQ before toggling DQS. Settle same-time
    // NBA updates before reading the resolved pins. No arbitrary time delay or
    // driver mem_dq_data/mem_dq_oe is used as the data source.
    task observe_lane(input int lane);
        logic previous_strobe;
        logic current_strobe;
        previous_strobe = vif.C0_DQS_PAD[lane];
        forever begin
            @(vif.C0_DQS_PAD[lane]);
            current_strobe = vif.C0_DQS_PAD[lane];
            if ((previous_strobe === 1'b0 && current_strobe === 1'b1) ||
                (previous_strobe === 1'b1 && current_strobe === 1'b0)) begin
                previous_strobe = current_strobe;
                uvm_wait_for_nba_region();
                if (vif.RST === 1'b0 && !in_reset)
                    capture_byte(lane);
            end else begin
                // Z-to-preamble and postamble-to-Z changes are not data edges.
                previous_strobe = current_strobe;
            end
        end
    endtask

    function void capture_byte(input int lane);
        ddr2_monitor_burst burst;
        int beat;
        burst = null;
        // Select the earliest pending context that still needs this byte lane.
        // One CK of look-back frames a first DQS edge just ahead of nominal CK;
        // this is a capture allowance, not a JEDEC timing limit. SVA checks timing.
        foreach (pending[i]) begin
            if (pending[i].epoch != reset_epoch ||
                pending[i].lane_count[lane] >= cfg.burst_len) continue;
            if (ck_cycle + 1 < pending[i].start_ck ||
                ck_cycle >= pending[i].start_ck + cfg.burst_len / 2) continue;
            burst = pending[i];
            break;
        end
        if (burst == null) begin
            `uvm_error("DDR2_MON_UNFRAMED_DQS", $sformatf("DQS lane %0d has a data-like edge with no matching burst at CK=%0d", lane, ck_cycle))
            return;
        end
        beat = burst.lane_count[lane];
        burst.data[beat][lane*8 +: 8] = vif.C0_DQ_PAD[lane*8 +: 8];
        if (burst.is_write)
            burst.byte_enable[beat][lane] = cfg.write_byte_enabled(vif.C0_DM_PAD, lane);
        burst.lane_seen[beat][lane] = 1'b1;
        burst.lane_count[lane]++;
        // Different lane edges may be skewed; publish only complete 16-bit beats
        // in order, never fill a missing lane with zero or a previous byte.
        while (burst.published < cfg.burst_len) begin
            if (burst.lane_seen[burst.published] != '1) break;
            publish_beat(burst, burst.published);
            burst.published++;
        end
        if (burst.published == cfg.burst_len) begin
            foreach (pending[i]) begin
                if (pending[i] == burst) begin
                    pending.delete(i);
                    break;
                end
            end
        end
    endfunction

    function void publish_beat(input ddr2_monitor_burst burst, input int unsigned beat);
        DATA packet;
        ddr2_config::address_fields_t address_fields;
        int unsigned column_mask;
        int unsigned start_column;
        packet = DATA::type_id::create("ddr2_data_packet");
        packet.direction = burst.is_write ? DATA_DIR_WRITE : DATA_DIR_READ;
        packet.data = burst.data[beat];
        packet.address_valid = burst.address_valid;
        if (packet.address_valid) begin
            // The selected legacy reference model increments columns linearly.
            // With the standard pin convention, apply the DDR2 BL-group wrap.
            // Both use the observed command address, never memory_index() or
            // a host-predicted address.
            column_mask = cfg.burst_len - 1;
            start_column = int'(burst.column);
            address_fields.row = burst.row;
            address_fields.bank = burst.bank;
            if (cfg.legacy_simple_mem_address_map)
                address_fields.column = start_column + beat;
            else if (cfg.sequential_burst)
                address_fields.column = (start_column & ~column_mask) |
                                        ((start_column + beat) & column_mask);
            else
                address_fields.column = (start_column & ~column_mask) |
                                        ((start_column ^ beat) & column_mask);
            packet.address = cfg.encode_host_address(address_fields);
        end
        packet.mask_valid = burst.is_write;
        if (burst.is_write) packet.byte_enable = burst.byte_enable[beat];
        packet.beat_index_valid = 1'b1;
        // burst_index is local to DDR2 observations, not a host request ID/SZ.
        packet.burst_index = burst.burst_index;
        packet.beat_index = beat;
        packet.observed_at = $time;
        packet.cycle_count = ck_cycle;
        packet.reset_epoch = burst.epoch;
        if (burst.is_write) act_ddr2_write_port.write(packet);
        else exp_ram_tx_port.write(packet);
    endfunction

    function void expire_bursts();
        for (int i = pending.size()-1; i >= 0; i--) begin
            if (pending[i].epoch != reset_epoch) begin
                pending.delete(i);
            end else if (ck_cycle >= pending[i].start_ck + cfg.burst_len / 2) begin
                `uvm_error("DDR2_MON_INCOMPLETE_BURST", $sformatf("Burst %0d expired at CK=%0d: published %0d/%0d complete beats; lane counts %p", pending[i].burst_index, ck_cycle, pending[i].published, cfg.burst_len, pending[i].lane_count))
                pending.delete(i);
            end
        end
    endfunction

    function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        if (pending.size() != 0)
            `uvm_error("DDR2_MON_PENDING_BURSTS", $sformatf("Simulation ended with %0d incomplete DDR2 bursts; drain traffic or reset before ending", pending.size()))
    endfunction
endclass
