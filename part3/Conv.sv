module Conv #(
    parameter WIDTH = 24,
    parameter R = 16,
    parameter C = 17,
    parameter K = 9,
    localparam ACCW = $clog2(K*K*(128'd1 << (2*WIDTH-2)) + (1<<(WIDTH-1)))+1,
    localparam MAXS = ((R > C) ? R : C) - K + 1,
    localparam S_BITS = $clog2(MAXS+1)
)(
    input clk,
    input reset,
    input [WIDTH-1:0] INPUT_TDATA,
    input INPUT_TVALID,
    input [S_BITS+7:0] INPUT_TUSER,
    output INPUT_TREADY,
    output [WIDTH-1:0] OUTPUT_TDATA,
    output OUTPUT_TVALID,
    input OUTPUT_TREADY
);

    logic input_mem_loaded;

    mac_pipe # (

    ) mac_unit (

    );

    inputs_mems # (

    ) mem_unit (
        .AXIS_TDATA(INPUT_TDATA),
        .AXIS_TUSER(INPUT_TUSER),
        .AXIS_TVALID(INPUT_TVALID),
        .AXIS_TREADY(INPUT_TREADY),
        .inputs_loaded(input_mem_loaded)
    );

    fifo_out # (

    ) fifo_unit (

    );

    typedef enum logic [1:0] {
        IDLE_state, //not sure if this is needed yet
        Write_state,
        Read_and_Execute_state,
        Done_state
    } state_t;

    state_t state;




    always_ff @(posedge clk) begin
        if (reset) begin
            state <= Write_state;
        end else if (state == Write_state && input_mem_loaded) begin
            state <= Read_and_Execute_state;
        end
    end



    //I already have example logic of row major to address logic in inputs_mems
    //Just look at that for inspiration
