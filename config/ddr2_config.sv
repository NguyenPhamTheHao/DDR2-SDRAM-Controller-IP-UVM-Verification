import uvm_tb_udf_pkg::*;
class ddr2_config extends uvm_object;
    `uvm_object_utils(ddr2_config)

    //1.==========================================================================================
    //============================ TIMING RULES CONFIGURATION ====================================
    //============================================================================================

    // Clock relationship from the design specification.
    int unsigned clk_mhz = CLK_MHZ;
    int unsigned ck_mhz = DDR2_CK_MHZ;
    int unsigned ck_per_clk = CK_PER_CLK;

    // Device geometry and data path from the specification.
    int unsigned data_width = DATA_WIDTH;
    int unsigned dqs_width = DQS_WIDTH;
    int unsigned dm_width = DM_WIDTH;
    int unsigned bank_count = DDR2_BANK_COUNT;
    int unsigned row_count = DDR2_ROW_COUNT;
    int unsigned column_count = DDR2_COLUMN_COUNT;
    int unsigned rank_count = DDR2_RANK_COUNT;
    int unsigned model_mem_depth = DDR2_MODEL_MEM_DEPTH;

    // Mode-register configuration, stored as decoded values.
    int unsigned burst_len = BURST_LEN;
    int unsigned cas_latency = int'(CAS_LATENCY);
    int unsigned additive_latency = int'(ADDITIVE_LATENCY);
    int unsigned cas_write_latency = int'(CAS_W_LATENCY);
    bit          sequential_burst = (BURST_TYPE == 1'b0);

    // 1: A[0] is AP and A[9:1] is the column (legacy reference-model map).
    // 0: A[10] is AP and A[9:0] is the column 
    bit legacy_simple_mem_address_map = 1'b1;

    // Timing requirements in CK cycles. Turnaround values below represent
    // direct command-to-command spacing for BL=8, CL=4.
    int unsigned t_rcd_ck_cycles  = T_RCD_CK_CYCLES;
    int unsigned t_rp_ck_cycles   = T_RP_CK_CYCLES;
    int unsigned t_ras_ck_cycles  = T_RAS_CK_CYCLES;
    int unsigned t_rc_ck_cycles   = T_RC_CK_CYCLES;
    int unsigned t_rfc_ck_cycles  = T_RFC_CK_CYCLES;
    int unsigned t_mrd_ck_cycles  = T_MRD_CK_CYCLES;
    int unsigned t_wr_ck_cycles   = T_WR_CK_CYCLES;
    int unsigned t_rtp_ck_cycles  = T_RTP_CK_CYCLES;
    int unsigned t_wtr_ck_cycles  = T_WTR_CK_CYCLES; 
    int unsigned t_rtw_ck_cycles  = T_RTW_CK_CYCLES; 
    int unsigned t_faw_ck_cycles  = T_FAW_CK_CYCLES;
    int unsigned t_xsr_ck_cycles  = T_XSR_CK_CYCLES;
    int unsigned t_dllk_ck_cycles = T_DLLK_CK_CYCLES;

    // Controller-clock values explicitly documented in DDR2.md / timing config.
    int unsigned t_init_clk_cycles = T_INIT_CLK_CYCLES;
    int unsigned refresh_trigger_clk_cycles = REFRESH_TRIGGER_CLK_CYCLES;
    int unsigned refresh_max_interval_clk_cycles = REFRESH_MAX_INTERVAL_CLK_CYCLES;
    int unsigned t_rrd_clk_cycles = T_RRD_CLK_CYCLES;

    bit check_timing = 1'b1;

    //2.==========================================================================================
    //============================ COMMAND CONFIGURATION =========================================
    //============================================================================================

    // Access commands encoded as {RAS#, CAS#, WE#}, with the rank selected.
    // NONE uses the NOP encoding and means no READ/WRITE expectation.
    typedef enum logic [2:0] {
        DDR2_RW_WRITE = uvm_tb_udf_pkg::WRITE,
        DDR2_RW_READ  = uvm_tb_udf_pkg::READ,
        DDR2_RW_NONE  = uvm_tb_udf_pkg::DDR2_NOP
    } rw_command_e;

    // Full command decoding uses the same {RAS#, CAS#, WE#} bit order.
    // CS#/CKE/reset qualification remains the monitor's responsibility.
    typedef enum logic [2:0] {
        DDR2_CMD_MRS       = uvm_tb_udf_pkg::MRS,
        DDR2_CMD_REFRESH   = uvm_tb_udf_pkg::AUTO_REFRESH,
        DDR2_CMD_PRECHARGE = uvm_tb_udf_pkg::PRECHARGE,
        DDR2_CMD_ACTIVATE  = uvm_tb_udf_pkg::ACTIVATE,
        DDR2_CMD_WRITE     = DDR2_RW_WRITE,
        DDR2_CMD_READ      = DDR2_RW_READ,
        DDR2_CMD_NOP       = uvm_tb_udf_pkg::DDR2_NOP
    } ddr2_command_e;

    typedef struct packed {
        bit valid;
        rw_command_e command;
        int unsigned command_count;
    } command_expectation_t;


    function new(string name = "ddr2_config");
        super.new(name);
    endfunction

    //=====Input from Host: CMD; SZ => Output : CMD & Numbers of RW command
    function automatic command_expectation_t get_command_expectation(
        input logic [2:0] host_cmd,
        input logic [1:0] size
    );
        command_expectation_t expected;
        expected.valid = 1'b0;
        expected.command = DDR2_RW_NONE;
        expected.command_count = 0;

        case (host_cmd)
            SCR, SCW: begin
                expected.valid = 1'b1;
                expected.command = (host_cmd == SCR) ? DDR2_RW_READ : DDR2_RW_WRITE;
                expected.command_count = 1;
            end
            BLR, BLW: begin
                if ($isunknown(size)) return expected;
                expected.valid = 1'b1;
                expected.command = (host_cmd == BLR) ? DDR2_RW_READ : DDR2_RW_WRITE;
                expected.command_count = int'(size) + 1;
            end
            NOP: expected.valid = 1'b1;
            default: begin end
        endcase
        return expected;
    endfunction
    
    // Decode command pins sampled with a selected rank and valid CKE/reset.
    // Return 0 for unsupported 110 or X/Z; the output must then be ignored.
    // BA selects MR/EMR for MRS; A10 selects PRECHARGE ALL for PRECHARGE.
    function automatic bit decode_ddr2_command(
        input logic ras_n,
        input logic cas_n,
        input logic we_n,
        output ddr2_command_e command
    );
        command = DDR2_CMD_NOP;
        case ({ras_n, cas_n, we_n})
            DDR2_CMD_MRS:       command = DDR2_CMD_MRS;
            DDR2_CMD_REFRESH:   command = DDR2_CMD_REFRESH;
            DDR2_CMD_PRECHARGE: command = DDR2_CMD_PRECHARGE;
            DDR2_CMD_ACTIVATE:  command = DDR2_CMD_ACTIVATE;
            DDR2_CMD_WRITE:     command = DDR2_CMD_WRITE;
            DDR2_CMD_READ:      command = DDR2_CMD_READ;
            DDR2_CMD_NOP:       command = DDR2_CMD_NOP;
            default: return 1'b0;
        endcase
        return 1'b1;
    endfunction

    // READ/WRITE-only view for command-count comparison. Keep the existing API;
    // ACTIVATE/PRECHARGE/REFRESH/MRS/NOP are handled by other checking streams.
    function automatic bit decode_ddr2_rw(
        input logic ras_n,
        input logic cas_n,
        input logic we_n,
        output rw_command_e command
    );
        ddr2_command_e decoded;
        command = DDR2_RW_NONE;
        if (!decode_ddr2_command(ras_n, cas_n, we_n, decoded)) return 1'b0;
        case (decoded)
            DDR2_CMD_READ: begin
                command = DDR2_RW_READ;
                return 1'b1;
            end
            DDR2_CMD_WRITE: begin
                command = DDR2_RW_WRITE;
                return 1'b1;
            end
            default: return 1'b0;
        endcase
    endfunction

    //3.==========================================================================================
    //============================ ADDRESS CONFIGURATION =========================================
    //============================================================================================

    typedef struct packed {
        logic [ROW_ADDR_WIDTH-1:0] row;
        logic [BANK_ADDR_WIDTH-1:0] bank;
        logic [COL_ADDR_WIDTH-1:0] column;
    } address_fields_t;

    //============ ADDRESS FROM HOST =======================
    // Input Host : ADDR => ROW,BANK,COLUMN
    function automatic address_fields_t decode_host_address(
        input logic [ADDR_WIDTH-1:0] host_addr
    );
        address_fields_t address_fields;
        address_fields.row = host_addr[24:12];
        address_fields.bank = host_addr[4:3];
        address_fields.column = {host_addr[11:5], host_addr[2:0]};
        return address_fields;
    endfunction

    // Inverse Host mapping: ROW,BANK,COLUMN = > ADDRESS
    function automatic logic [ADDR_WIDTH-1:0] encode_host_address(
        input address_fields_t address_fields
    );
        return {address_fields.row, address_fields.column[9:3],
                address_fields.bank, address_fields.column[2:0]};
    endfunction

    // DDR2.md, Command Encoding and Address Mapping: advance the column
    // by one BL for every sub-burst. Row/bank remain those of the host request;
    // the column field wraps at COL_ADDR_WIDTH without carrying into the bank.
    // Keep this virtual so a separately specified interleaving policy can be
    // supplied through a config factory override, never inferred from actuals.
    virtual function automatic address_fields_t get_expected_burst_address(
        input logic [ADDR_WIDTH-1:0] host_addr,
        input int unsigned burst_index
    );
        address_fields_t expected;
        expected = decode_host_address(host_addr);
        expected.column = expected.column + (burst_index * burst_len);
        return expected;
    endfunction

    //========= DDR2 Address decoding
    // Call on ACTIVATE.
    function automatic logic [ROW_ADDR_WIDTH-1:0] decode_activate_row(
        input logic [ROW_ADDR_WIDTH-1:0] a
    );
        return a;
    endfunction

    // Call on READ/WRITE only
    function automatic logic [COL_ADDR_WIDTH-1:0] decode_rw_column(
        input logic [ROW_ADDR_WIDTH-1:0] a
    );
        if (legacy_simple_mem_address_map)
            return {1'b0, a[COL_ADDR_WIDTH-1:1]};
        return a[COL_ADDR_WIDTH-1:0];
    endfunction

    function automatic logic decode_rw_auto_precharge(
        input logic [ROW_ADDR_WIDTH-1:0] a
    );
        if (legacy_simple_mem_address_map) return a[0];
        return a[10];
    endfunction

    // PRECHARGE uses A10 for ALL regardless of the READ/WRITE legacy map.
    function automatic logic decode_precharge_all(
        input logic [ROW_ADDR_WIDTH-1:0] a
    );
        return a[10];
    endfunction

    //============ ADDRESS FROM DDR2 =========================
    function automatic address_fields_t decode_ddr2_address(
        input logic [ROW_ADDR_WIDTH-1:0] saved_row,
        input logic [BANK_ADDR_WIDTH-1:0] ba,
        input logic [ROW_ADDR_WIDTH-1:0] a
    );
        address_fields_t address_fields;
        address_fields.row = saved_row;
        address_fields.bank = ba;
        address_fields.column = decode_rw_column(a);
        return address_fields;
    endfunction

    //4.==========================================================================================
    //============================ DATA CONFIGURATION ============================================
    //============================================================================================

    // WRITE: host DIN -> controller -> DDR2 DQ.
    // READ : DDR2 DQ -> controller -> host DOUT.
    typedef enum logic [1:0] {
        DATA_NONE  = 2'b00,
        DATA_WRITE = 2'b01,
        DATA_READ  = 2'b10
    } data_direction_e;

    typedef logic [7:0] data_byte_t;

    typedef struct packed {
        bit valid;
        data_direction_e direction;
        int unsigned burst_count;
        int unsigned beat_count;
        int unsigned bytes_per_beat;
        int unsigned byte_count;
    } data_expectation_t;

    // One x16 beat contains two bytes. Reuse the configured/package data width.
    function automatic int unsigned bytes_per_beat();
        return data_width / $bits(data_byte_t);
    endfunction

    // Reuse COMMAND CONFIGURATION
    function automatic data_expectation_t get_data_expectation(
        input logic [2:0] host_cmd,
        input logic [1:0] size
    );
        command_expectation_t command_expected;
        data_expectation_t expected;
        expected = '0;
        expected.direction = DATA_NONE;
        command_expected = get_command_expectation(host_cmd, size);

        if (!command_expected.valid || data_width == 0 ||
            (data_width % $bits(data_byte_t)) != 0 || burst_len == 0)
            return expected;

        expected.valid = 1'b1;
        case (command_expected.command)
            DDR2_RW_WRITE: expected.direction = DATA_WRITE;
            DDR2_RW_READ:  expected.direction = DATA_READ;
            default:       expected.direction = DATA_NONE;
        endcase
        expected.burst_count = command_expected.command_count;
        expected.beat_count = expected.burst_count * burst_len;
        expected.bytes_per_beat = bytes_per_beat();
        expected.byte_count = expected.beat_count * expected.bytes_per_beat;
        return expected;
    endfunction

    // Shared byte order for DIN, DOUT and DQ:
    //   byte_lane 0 -> [7:0]  -> DQS[0]/DM[0] on the DDR2 side.
    //   byte_lane 1 -> [15:8] -> DQS[1]/DM[1] on the DDR2 side.
    function automatic data_byte_t get_data_byte(
        input logic [DATA_WIDTH-1:0] data,
        input int unsigned byte_lane
    );
        if (byte_lane >= (DATA_WIDTH / $bits(data_byte_t))) return 'x;
        return data[byte_lane * $bits(data_byte_t) +: $bits(data_byte_t)];
    endfunction

    // DM applies to WRITE only: 0 writes the byte; 1 masks it.
    function automatic logic write_byte_enabled(
        input logic [DM_WIDTH-1:0] dm,
        input int unsigned byte_lane
    );
        if (byte_lane >= DM_WIDTH) return 1'bx;
        return ~dm[byte_lane];
    endfunction

    //5.==========================================================================================
    //============================ INITIALIZATION BEHAVIOR FEATURE ================================
    //============================================================================================

    // Reference policies only. Monitors/checkers own the current phase, event
    // timestamps, observed refresh count and reset epoch; config stores no DUT state.
    bit check_initialization = 1'b1;
    bit init_requires_start_pulse = 1'b1;
    int unsigned init_start_pulse_clk_cycles = 1;
    bit init_restart_required_after_reset = 1'b1;
    bit init_host_commands_may_queue = 1'b1;
    bit init_require_precharge_all = 1'b1;
    bit init_require_final_precharge_all = 1'b1;
    int unsigned init_required_refresh_count = 2;
    logic init_powerup_cke = 1'b0;
    logic init_busy_ready = 1'b0;
    logic init_complete_ready = 1'b1;

    // Digital reference point for measuring the existing power-up wait.
    // INITDDR means the CLK edge that accepts INITDDR, not the UVM item's start.
    typedef enum bit {
        INIT_WAIT_FROM_INITDDR,
        INIT_WAIT_FROM_RESET_RELEASE
    } init_powerup_anchor_e;
    init_powerup_anchor_e init_powerup_anchor = INIT_WAIT_FROM_INITDDR;

    // The documents do not establish an unambiguous pin-level CKE-to-command
    // requirement. Do not substitute tXSR or the 199-CLK counter preload here.
    bit init_cke_wait_configured = 1'b0;
    int unsigned init_cke_wait_ck_cycles = 0;

    // Optional testbench timeout, not a device minimum. Supply a value before
    // enabling it; do not invent a maximum initialization time from counter loads.
    bit init_timeout_enabled = 1'b0;
    int unsigned init_timeout_clk_cycles = 0;

    typedef struct packed {
        int unsigned powerup_wait_clk_cycles;
        bit cke_wait_configured;
        int unsigned cke_wait_ck_cycles;
        int unsigned precharge_wait_ck_cycles;
        int unsigned mode_register_wait_ck_cycles;
        int unsigned refresh_wait_ck_cycles;
        int unsigned dll_lock_wait_ck_cycles;
    } init_timing_t;

    // Reuse TIMING RULES CONFIGURATION. Each field explicitly identifies its
    // clock domain. These are requirements, not internal FSM preload values.
    function automatic init_timing_t get_init_timing();
        init_timing_t timing;
        timing.powerup_wait_clk_cycles = t_init_clk_cycles;
        timing.cke_wait_configured = init_cke_wait_configured;
        timing.cke_wait_ck_cycles = init_cke_wait_ck_cycles;
        timing.precharge_wait_ck_cycles = t_rp_ck_cycles;
        timing.mode_register_wait_ck_cycles = t_mrd_ck_cycles;
        timing.refresh_wait_ck_cycles = t_rfc_ck_cycles;
        timing.dll_lock_wait_ck_cycles = t_dllk_ck_cycles;
        return timing;
    endfunction

    // Required mode-programming milestones, in the documented relative order.
    // This is not the complete init command log: PRECHARGE/REFRESH/NOP and waits
    // are checked separately. Do not require these writes in consecutive CKs.
    typedef enum int unsigned {
        INIT_MODE_EMRS2,
        INIT_MODE_EMRS3,
        INIT_MODE_EMRS1_INITIAL,
        INIT_MODE_MRS_DLL_RESET,
        INIT_MODE_MRS_FINAL,
        INIT_MODE_EMRS1_FINAL,
        INIT_MODE_STEP_COUNT
    } init_mode_step_e;

    typedef struct packed {
        bit valid;
        init_mode_step_e step;
        ddr2_command_e command;
        logic [BANK_ADDR_WIDTH-1:0] bank;
        bit check_dll_reset;
        logic dll_reset;
        bit address_reference_configured;
        logic [ROW_ADDR_WIDTH-1:0] address_value;
        logic [ROW_ADDR_WIDTH-1:0] address_mask;
    } init_mode_expectation_t;

    // Raw MRS/EMRS values must be confirmed because the supplied bit tables and
    // concatenations disagree. Zero defaults are NOT approved register values:
    // configured=0 and mask=0 explicitly mean that the raw reference is missing.
    logic [ROW_ADDR_WIDTH-1:0] init_mode_a_value [INIT_MODE_STEP_COUNT] = '{default: '0};
    logic [ROW_ADDR_WIDTH-1:0] init_mode_a_mask [INIT_MODE_STEP_COUNT] = '{default: '0};
    bit init_mode_a_configured [INIT_MODE_STEP_COUNT] = '{default: 1'b0};

    function automatic init_mode_expectation_t get_init_mode_expectation(
        input int unsigned step_index
    );
        init_mode_expectation_t expected;
        expected = '0;
        expected.step = INIT_MODE_STEP_COUNT;
        expected.command = DDR2_CMD_MRS;
        if (step_index >= INIT_MODE_STEP_COUNT) return expected;

        expected.valid = 1'b1;
        expected.step = init_mode_step_e'(step_index);
        case (expected.step)
            INIT_MODE_EMRS2: expected.bank = 2'b10;
            INIT_MODE_EMRS3: expected.bank = 2'b11;
            INIT_MODE_EMRS1_INITIAL,
            INIT_MODE_EMRS1_FINAL: expected.bank = 2'b01;
            INIT_MODE_MRS_DLL_RESET: begin
                expected.bank = 2'b00;
                expected.check_dll_reset = 1'b1;
                expected.dll_reset = 1'b1;
            end
            INIT_MODE_MRS_FINAL: begin
                expected.bank = 2'b00;
                expected.check_dll_reset = 1'b1;
                expected.dll_reset = 1'b0;
            end
            default: expected.valid = 1'b0;
        endcase
        expected.address_reference_configured = init_mode_a_configured[step_index];
        expected.address_value = init_mode_a_value[step_index];
        expected.address_mask = init_mode_a_mask[step_index];
        return expected;
    endfunction

    // Test setup supplies a confirmed value/mask; this never programs the DUT.
    // A partial mask checks only selected fields; use an all-ones mask for a
    // complete register-word comparison, including required reserved bits.
    function automatic bit set_init_mode_address_reference(
        input int unsigned step_index,
        input logic [ROW_ADDR_WIDTH-1:0] address_value,
        input logic [ROW_ADDR_WIDTH-1:0] address_mask = '1
    );
        if (step_index >= INIT_MODE_STEP_COUNT || $isunknown(address_mask) ||
            address_mask === '0 || $isunknown(address_value & address_mask))
            return 1'b0;
        init_mode_a_value[step_index] = address_value;
        init_mode_a_mask[step_index] = address_mask;
        init_mode_a_configured[step_index] = 1'b1;
        return 1'b1;
    endfunction

    // A missing reference is distinct from PASS and FAIL. A checker must test
    // the enum result explicitly; it must not treat every nonzero value as PASS.
    typedef enum logic [1:0] {
        INIT_REFERENCE_MISSING = 2'b00,
        INIT_COMPARE_PASS      = 2'b01,
        INIT_COMPARE_FAIL      = 2'b10
    } init_compare_result_e;

    function automatic init_compare_result_e compare_init_mode_write(
        input int unsigned step_index,
        input ddr2_command_e command,
        input logic [BANK_ADDR_WIDTH-1:0] ba,
        input logic [ROW_ADDR_WIDTH-1:0] a
    );
        init_mode_expectation_t expected;
        expected = get_init_mode_expectation(step_index);
        if (!expected.valid) return INIT_REFERENCE_MISSING;
        if (command !== expected.command || ba !== expected.bank)
            return INIT_COMPARE_FAIL;
        // DLL reset is A8 in the documented MRS field table.
        if (expected.check_dll_reset && a[8] !== expected.dll_reset)
            return INIT_COMPARE_FAIL;
        if (!expected.address_reference_configured ||
            $isunknown(expected.address_mask) || expected.address_mask === '0 ||
            $isunknown(expected.address_value & expected.address_mask))
            return INIT_REFERENCE_MISSING;
        if (((a ^ expected.address_value) & expected.address_mask) === '0)
            return INIT_COMPARE_PASS;
        return INIT_COMPARE_FAIL;
    endfunction

    // True only when every mode milestone has a complete, known raw reference.
    // This says nothing about whether the DUT has completed initialization.
    function automatic bit init_mode_reference_complete();
        for (int unsigned i = 0; i < INIT_MODE_STEP_COUNT; i++) begin
            if (!init_mode_a_configured[i] || init_mode_a_mask[i] !== '1 ||
                $isunknown(init_mode_a_value[i])) return 1'b0;
        end
        return 1'b1;
    endfunction

    // Coarse legality only; the monitor/checker still enforces phase and timing.
    // CKE-low samples are observed but do not execute these initialization commands.
    function automatic bit command_allowed_during_init(input ddr2_command_e command);
        case (command)
            DDR2_CMD_NOP, DDR2_CMD_PRECHARGE,
            DDR2_CMD_MRS, DDR2_CMD_REFRESH: return 1'b1;
            default: return 1'b0;
        endcase
    endfunction

    // Missing optional references are permitted during config construction.
    // They remain explicitly unavailable to the corresponding full checker.
    function automatic bit initialization_config_is_valid();
        if (init_start_pulse_clk_cycles == 0 || init_required_refresh_count == 0)
            return 1'b0;
        if (init_powerup_cke !== 1'b0 || init_busy_ready !== 1'b0 ||
            init_complete_ready !== 1'b1) return 1'b0;
        if (init_cke_wait_configured && init_cke_wait_ck_cycles == 0)
            return 1'b0;
        if (init_timeout_enabled && init_timeout_clk_cycles <= t_init_clk_cycles)
            return 1'b0;
        for (int unsigned i = 0; i < INIT_MODE_STEP_COUNT; i++) begin
            if (init_mode_a_configured[i] &&
                ($isunknown(init_mode_a_mask[i]) || init_mode_a_mask[i] === '0 ||
                 $isunknown(init_mode_a_value[i] & init_mode_a_mask[i]))) return 1'b0;
        end
        return 1'b1;
    endfunction

    function automatic int unsigned read_latency_ck_cycles();
        return additive_latency + cas_latency;
    endfunction

    function automatic int unsigned write_latency_ck_cycles();
        return additive_latency + cas_write_latency;
    endfunction

    function automatic int unsigned ck_to_clk(input int unsigned ck_cycles);
        return ck_cycles * ck_per_clk;
    endfunction

    function automatic int unsigned t_rcd_clk_cycles(); return ck_to_clk(t_rcd_ck_cycles); endfunction
    function automatic int unsigned t_rp_clk_cycles();  return ck_to_clk(t_rp_ck_cycles);  endfunction
    function automatic int unsigned t_ras_clk_cycles(); return ck_to_clk(t_ras_ck_cycles); endfunction
    function automatic int unsigned t_rc_clk_cycles();  return ck_to_clk(t_rc_ck_cycles);  endfunction
    function automatic int unsigned t_rfc_clk_cycles(); return ck_to_clk(t_rfc_ck_cycles); endfunction
    function automatic int unsigned t_mrd_clk_cycles(); return ck_to_clk(t_mrd_ck_cycles); endfunction
    function automatic int unsigned t_wr_clk_cycles();  return ck_to_clk(t_wr_ck_cycles);  endfunction
    function automatic int unsigned t_rtp_clk_cycles(); return ck_to_clk(t_rtp_ck_cycles); endfunction
    function automatic int unsigned t_wtr_clk_cycles(); return ck_to_clk(t_wtr_ck_cycles); endfunction
    function automatic int unsigned t_rtw_clk_cycles(); return ck_to_clk(t_rtw_ck_cycles); endfunction
    function automatic int unsigned t_faw_clk_cycles(); return ck_to_clk(t_faw_ck_cycles); endfunction
    function automatic int unsigned t_xsr_clk_cycles(); return ck_to_clk(t_xsr_ck_cycles); endfunction
    function automatic int unsigned t_dllk_clk_cycles();return ck_to_clk(t_dllk_ck_cycles);endfunction

    function automatic bit is_valid();
        if (clk_mhz != CLK_MHZ || ck_mhz != DDR2_CK_MHZ || ck_per_clk != CK_PER_CLK) return 1'b0;
        if (data_width != DATA_WIDTH || dqs_width != DQS_WIDTH || dm_width != DM_WIDTH) return 1'b0;
        // The x16 interface has one DQS and one DM bit for each 8-bit byte lane.
        if (data_width == 0 || (data_width % $bits(data_byte_t)) != 0 ||
            bytes_per_beat() != dqs_width || bytes_per_beat() != dm_width) return 1'b0;
        if (bank_count != DDR2_BANK_COUNT || row_count != DDR2_ROW_COUNT ||
            column_count != DDR2_COLUMN_COUNT || rank_count != DDR2_RANK_COUNT) return 1'b0;
        if (burst_len != BURST_LEN || cas_latency != int'(CAS_LATENCY) ||
            additive_latency != int'(ADDITIVE_LATENCY) ||
            cas_write_latency != int'(CAS_W_LATENCY) ||
            sequential_burst != (BURST_TYPE == 1'b0)) return 1'b0;
        // The driver memory array has a compile-time size, so config must match it.
        if (model_mem_depth != DDR2_MODEL_MEM_DEPTH || model_mem_depth == 0 ||
            (model_mem_depth & (model_mem_depth - 1)) != 0) return 1'b0;
        if (t_rcd_ck_cycles != T_RCD_CK_CYCLES || t_rp_ck_cycles != T_RP_CK_CYCLES ||
            t_ras_ck_cycles != T_RAS_CK_CYCLES) return 1'b0;
        if (t_rc_ck_cycles != T_RC_CK_CYCLES || t_rfc_ck_cycles != T_RFC_CK_CYCLES ||
            t_mrd_ck_cycles != T_MRD_CK_CYCLES) return 1'b0;
        if (t_wr_ck_cycles != T_WR_CK_CYCLES || t_rtp_ck_cycles != T_RTP_CK_CYCLES ||
            t_wtr_ck_cycles != T_WTR_CK_CYCLES) return 1'b0;
        if (t_rtw_ck_cycles != T_RTW_CK_CYCLES || t_faw_ck_cycles != T_FAW_CK_CYCLES ||
            t_xsr_ck_cycles != T_XSR_CK_CYCLES) return 1'b0;
        if (t_dllk_ck_cycles != T_DLLK_CK_CYCLES || t_init_clk_cycles != T_INIT_CLK_CYCLES) return 1'b0;
        if (refresh_trigger_clk_cycles != REFRESH_TRIGGER_CLK_CYCLES ||
            refresh_max_interval_clk_cycles != REFRESH_MAX_INTERVAL_CLK_CYCLES ||
            t_rrd_clk_cycles != T_RRD_CLK_CYCLES) return 1'b0;
        if (!initialization_config_is_valid()) return 1'b0;
        return 1'b1;
    endfunction
endclass
