// Top-level verification environment. The test starts host sequences through
// host_agent_0.host_sequencer; the DDR2 driver reacts as the memory device.
class ddr2_environment extends uvm_env;
    `uvm_component_utils(ddr2_environment)

    // Use identical transaction types at both ends of every analysis stream.
    typedef host_agent host_agent_t;
    typedef ddr2_agent ddr2_agent_t;
    typedef ddr2_scoreboard ddr2_scoreboard_t;

    host_agent_t host_agent_0;
    ddr2_agent_t ddr2_agent_0;
    ddr2_scoreboard_t ddr2_scoreboard_0;

    ddr2_config env_cfg;
    virtual host_if host_vif;
    virtual ddr2_if ddr2_vif;

    function new(string name = "ddr2_environment", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // The top/test supplies the two virtual interfaces at environment
        // scope (or a matching wildcard scope) before this phase executes.
        if (!uvm_config_db#(virtual host_if)::get(this, "", "host_vif", host_vif))
            `uvm_fatal("DDR2_ENV_NO_HOST_VIF", "Set host_vif for ddr2_environment before build_phase")
        if (host_vif == null)
            `uvm_fatal("DDR2_ENV_NULL_HOST_VIF", "Configured host_vif is null")
        if (!uvm_config_db#(virtual ddr2_if)::get(this, "", "ddr2_vif", ddr2_vif))
            `uvm_fatal("DDR2_ENV_NO_DDR2_VIF", "Set ddr2_vif for ddr2_environment before build_phase")
        if (ddr2_vif == null)
            `uvm_fatal("DDR2_ENV_NULL_DDR2_VIF", "Configured ddr2_vif is null")

        // Reuse a test-supplied config object, including factory overrides.
        // Otherwise construct one shared project-default configuration.
        if (!uvm_config_db#(ddr2_config)::get(this, "", "ddr2_cfg", env_cfg)) begin
            env_cfg = ddr2_config::type_id::create("env_cfg");
            `uvm_info("DDR2_ENV_DEFAULT_CFG", "Created shared project-default ddr2_config", UVM_LOW)
        end
        if (env_cfg == null)
            `uvm_fatal("DDR2_ENV_NO_CFG", "Configured ddr2_cfg is null")
        if (!env_cfg.is_valid())
            `uvm_fatal("DDR2_ENV_BAD_CFG", "ddr2_cfg does not match the supported project configuration")

        // Configure descendants before UVM builds the agents and scoreboard.
        // The same handle gives the device model, monitor and scoreboard one
        // reference for command mapping, geometry and timing configuration.
        uvm_config_db#(ddr2_config)::set(this, "ddr2_agent_0.*", "ddr2_cfg", env_cfg);
        uvm_config_db#(ddr2_config)::set(this, "ddr2_scoreboard_0", "ddr2_cfg", env_cfg);

        uvm_config_db#(virtual host_if)::set(this, "host_agent_0.*", "host_vif", host_vif);
        uvm_config_db#(virtual host_if)::set(this, "ddr2_scoreboard_0", "host_vif", host_vif);
        uvm_config_db#(virtual ddr2_if)::set(this, "ddr2_agent_0.*", "ddr2_vif", ddr2_vif);

        host_agent_0 = host_agent_t::type_id::create("host_agent_0", this);
        ddr2_agent_0 = ddr2_agent_t::type_id::create("ddr2_agent_0", this);
        ddr2_scoreboard_0 = ddr2_scoreboard_t::type_id::create("ddr2_scoreboard_0", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);

        // COMMAND / ADDRESS: accepted host requests versus DDR2 accesses.
        host_agent_0.exp_host_cfg_port.connect(
            ddr2_scoreboard_0.exp_host_cfg_fifo.analysis_export);
        ddr2_agent_0.act_ddr2_cfg_port.connect(
            ddr2_scoreboard_0.act_ddr2_cfg_fifo.analysis_export);

        // WRITE: expected host DIN versus data observed on the DDR2 bus.
        host_agent_0.exp_host_write_port.connect(
            ddr2_scoreboard_0.exp_host_write_fifo.analysis_export);
        ddr2_agent_0.act_ddr2_write_port.connect(
            ddr2_scoreboard_0.act_ddr2_write_fifo.analysis_export);

        // READ: data observed from RAM versus the controller's host DOUT.
        ddr2_agent_0.exp_ram_tx_port.connect(
            ddr2_scoreboard_0.exp_ram_tx_fifo.analysis_export);
        host_agent_0.act_controller_rx_port.connect(
            ddr2_scoreboard_0.act_controller_rx_fifo.analysis_export);

        `uvm_info("DDR2_ENV_CONNECTED", "Connected all six analysis streams: command/address, host-to-DDR2 WRITE and DDR2-to-host READ", UVM_LOW)
    endfunction
endclass
