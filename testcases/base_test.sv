// This is the base test layer. It instantiates the environment.
//******************************************************************
class base_test extends uvm_test;

    `uvm_component_utils(base_test)

    string        my_name = "base_test";

    typedef ddr2_environment env_t;
    env_t    env_h;
    ddr2_config default_cfg;

    //
    // NEW
    //
    function new(string name, uvm_component parent);
        super.new(name,parent);
    endfunction

    //
    // BUILD phase
    // Create an instance of the environment
    //
    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        //
        // Create one project-default configuration and pass the same object
        // to the environment before the environment enters build_phase.
        default_cfg = ddr2_config::type_id::create("default_cfg");
        uvm_config_db#(ddr2_config)::set(
            this, "ddr2_environment", "ddr2_cfg", default_cfg);

        env_h = env_t::type_id::create("ddr2_environment",this);
    endfunction

endclass
