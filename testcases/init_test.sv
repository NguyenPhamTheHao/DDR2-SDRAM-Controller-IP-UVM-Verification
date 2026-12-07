class init_test extends base_test;

  `uvm_component_utils(init_test)
  typedef init_seq #(host_tlm) init_seq_t;
  init_seq_t init_seq;
  virtual global_if global_vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    if (!uvm_config_db#(virtual global_if)::get(this, "", "global_vif", global_vif))
      `uvm_fatal("INIT_TEST_NO_GLOBAL_VIF", "global_vif was not configured for init_test")
    if (global_vif == null)
      `uvm_fatal("INIT_TEST_NULL_GLOBAL_VIF", "global_vif is null")

    init_seq = init_seq_t::type_id::create("init_seq");
  endfunction

  task run_phase(uvm_phase phase);
    phase.raise_objection(this, "Objection raised by init_test");

    // Apply a short testbench reset pulse before the host driver starts taking
    // sequence items. The global interface owns the physical reset signal.
    global_vif.do_reset(5);

    `uvm_info(get_type_name(), "Starting init_seq", UVM_LOW)
    init_seq.start(env_h.host_agent_0.host_sequencer);

    // Keep the run phase alive briefly after the sequence returns so the final
    // READY/state values remain visible in the waveform.
    repeat (10) @(posedge global_vif.CLK);

    phase.drop_objection(this, "Objection dropped by init_test");
  endtask
endclass
