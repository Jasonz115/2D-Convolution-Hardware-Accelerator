module memory_optimized #(
    parameter WIDTH=16, SIZE=64,
    localparam LOGSIZE=$clog2(SIZE)
)(
    input [WIDTH-1:0]           data_in,
    output logic signed [WIDTH-1:0]    data_out[SIZE-1:0],
    input [LOGSIZE-1:0]         addr,
    input                       clk, wr_en
);

    logic [SIZE-1:0][WIDTH-1:0] mem;

    always_ff @(posedge clk) begin
        for (int i = 0; i < SIZE; i++) begin
            data_out[i] <= mem[i];
        end
        if (wr_en)
            mem[addr] <= data_in;
    end
endmodule