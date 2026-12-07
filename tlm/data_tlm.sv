// One observed 16-bit data beat from a host or DDR2 interface.
// The analysis port identifies the source and expected/actual stream.
typedef enum logic [1:0] {
    DATA_DIR_UNKNOWN = 2'b00,
    DATA_DIR_WRITE   = 2'b01,
    DATA_DIR_READ    = 2'b10
} data_direction_t;

class data_tlm extends uvm_sequence_item;
    // Four-state values preserve X/Z observed on the interface.
    logic [DATA_WIDTH-1:0] data;
    data_direction_t direction = DATA_DIR_UNKNOWN;

    // Host DIN has no associated address on its data cycle. Set address_valid
    // only after the source or scoreboard can associate a definite address.
    bit address_valid = 1'b0;
    logic [ADDR_WIDTH-1:0] address;

    // DDR2 WRITE: 1 means the byte is enabled (the inverse of DM).
    // mask_valid=0 means no byte-enable observation/expectation is available;
    // it must not be interpreted as all bytes enabled or all bytes masked.
    bit mask_valid = 1'b0;
    logic [DM_WIDTH-1:0] byte_enable;

    // Set only when the source can identify the beat within a request/burst.
    bit beat_index_valid = 1'b0;
    int unsigned burst_index;
    int unsigned beat_index;

    // Observation metadata supports diagnostics/correlation, not value compare.
    time observed_at;
    longint unsigned cycle_count;
    int unsigned reset_epoch;

    `uvm_object_utils_begin(data_tlm)
        `uvm_field_int(data, UVM_ALL_ON)
        `uvm_field_enum(data_direction_t, direction, UVM_ALL_ON)
        `uvm_field_int(address_valid, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(address, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(mask_valid, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(byte_enable, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(beat_index_valid, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(burst_index, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(beat_index, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(observed_at, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(cycle_count, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(reset_epoch, UVM_ALL_ON | UVM_NOCOMPARE)
    `uvm_object_utils_end

    // Default UVM compare covers full data and direction only. The scoreboard
    // must validate masks and compare enabled bytes explicitly for masked WRITE.
    function new(string name = "data_tlm");
        super.new(name);
    endfunction
endclass
