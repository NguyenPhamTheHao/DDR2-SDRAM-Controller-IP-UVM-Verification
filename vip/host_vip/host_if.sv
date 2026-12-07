
import uvm_tb_udf_pkg::*;
interface host_if (input logic CLK, input logic RST);
    
    // External signal from Master
    logic         INITDDR;
    logic [2:0]   CMD;
    logic [1:0]   SZ;
    logic [ADDR_WIDTH-1:0]  ADDR;
    logic [DATA_WIDTH-1:0]  DIN;
    logic         FETCHING;
    logic [DATA_WIDTH-1:0]  DOUT;
    logic [ADDR_WIDTH-1:0]  RADDR;
    logic [FIFO_DEPTH_LOG2:0]   FILLCOUNT;
    logic         READY;
    logic         VALIDOUT;
    logic         NOTFULL;

    //Optional interface
    logic         SELFREF_REQ;
    logic         SELFREF_EXIT;
    logic         PWRDOWN_REQ;
    logic         PWRDOWN_EXIT;
    logic [RANK_BITS-1:0]   RANK_SEL;
    logic         cmd_put; 
    logic         put_dataFIFO;
    logic         DLL_REQ;
    logic         DLL_MODE;
    logic         DLL_BUSY;
    logic         SELFREF_ACTIVE;
    logic         PWRDOWN_ACTIVE;

    // Sample status after the accepting CLK edge and DUT NBA updates.
    // The driver sets host request inputs on the preceding falling edge.
    clocking driver_cb @(posedge CLK);
        default input #0;
        input RST;
        input READY, NOTFULL, FILLCOUNT;
        input VALIDOUT, DOUT, RADDR;
    endclocking

    // Inputs/status sampled before the edge decide what the DUT can accept.
    // Registered response/status outputs are sampled after that edge's NBA.
    clocking monitor_cb @(posedge CLK);
        input #1step RST, INITDDR, CMD, SZ, ADDR, RANK_SEL;
        input #1step cmd_put, put_dataFIFO, DIN, FETCHING;
        input #1step NOTFULL, FILLCOUNT;
        input #0 READY, VALIDOUT, DOUT, RADDR;
    endclocking
endinterface
