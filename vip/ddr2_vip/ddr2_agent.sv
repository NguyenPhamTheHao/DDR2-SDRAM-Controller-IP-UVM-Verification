class ddr2_agent #(
    type DDR2_PKT = ddr2_tlm,
    type DATA = data_tlm 
) extends uvm_agent;
    
    `uvm_component_param_utils(ddr2_agent #(DDR2_PKT,DATA))

    typedef ddr2_driver ddr2_driver_t;
    typedef ddr2_monitor #(DDR2_PKT,DATA) ddr2_monitor_t;

    string my_name;

    ddr2_driver_t ddr2_driver;
    ddr2_monitor_t ddr2_monitor;

    // Actual DDR2 READ/WRITE command and reconstructed address.
    uvm_analysis_port #(DDR2_PKT) act_ddr2_cfg_port;

    // Actual write beats transmitted by the controller.
    uvm_analysis_port #(DATA) act_ddr2_write_port;
    
    //Expected data transfer from RAM to Controller
    uvm_analysis_port #(DATA) exp_ram_tx_port;

    function new(string name = "ddr2_agent", uvm_component parent = null);
        super.new(name,parent);
        my_name = name;
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ddr2_driver = ddr2_driver_t::type_id::create("ddr2_driver",this);
        ddr2_monitor= ddr2_monitor_t::type_id::create("ddr2_monitor",this);
        act_ddr2_cfg_port = new("act_ddr2_cfg_port",this);
        act_ddr2_write_port = new("act_ddr2_write_port",this);
        exp_ram_tx_port = new("exp_ram_tx_port",this);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        ddr2_monitor.act_ddr2_cfg_port.connect(this.act_ddr2_cfg_port);
        ddr2_monitor.act_ddr2_write_port.connect(this.act_ddr2_write_port);
        ddr2_monitor.exp_ram_tx_port.connect(this.exp_ram_tx_port);
    endfunction
endclass
