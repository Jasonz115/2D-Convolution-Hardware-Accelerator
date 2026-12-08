module fifo_out #(
    parameter WIDTH = 16,
    parameter R = 9,
    parameter C = 8,
    parameter K = 5,

    localparam DEPTH = (R-K+1)*(C-K+1),
    localparam LOGDEPTH = (DEPTH > 1) ? $clog2(DEPTH) : 1,
    localparam COUNT_BITS = $clog2(DEPTH+1)
)(
    input clk,
    input reset,

    input signed [WIDTH-1:0] IN_AXIS_TDATA [0:DEPTH-1],
    input [COUNT_BITS-1:0] IN_AXIS_COUNT,

    output logic IN_AXIS_TREADY,

    output logic [WIDTH-1:0] OUT_AXIS_TDATA,
    output logic OUT_AXIS_TVALID,
    input OUT_AXIS_TREADY
);

logic [COUNT_BITS-1:0] capacity;

logic [LOGDEPTH-1:0] head;
logic [LOGDEPTH-1:0] tail;
logic [LOGDEPTH-1:0] tail_plus_one;

logic [LOGDEPTH-1:0] rd_addr;

logic rd_en, wr_en;

// Extra width prevents overflow before wraparound
logic [COUNT_BITS:0] head_sum;


// FIFO handshaking
assign IN_AXIS_TREADY =
    (capacity >= IN_AXIS_COUNT);

assign wr_en =
    (IN_AXIS_COUNT != 0) && IN_AXIS_TREADY;

assign OUT_AXIS_TVALID =
    (capacity != DEPTH);

assign rd_en =
    OUT_AXIS_TREADY && OUT_AXIS_TVALID;


// Parallel-write memory
memory_dual_port #(
    .WIDTH(WIDTH),
    .SIZE(DEPTH)
) mem (
    .clk(clk),
    .data_in(IN_AXIS_TDATA),
    .data_out(OUT_AXIS_TDATA),
    .write_addr(head),
    .read_addr(rd_addr),
    .wr_en(wr_en),
    .data_count(IN_AXIS_COUNT)
);


// Head address calculation without modulo
assign head_sum =
    {1'b0, head} + {1'b0, IN_AXIS_COUNT};

always_ff @(posedge clk) begin

    if (reset)
        head <= '0;

    else if (wr_en) begin

        if (head_sum >= DEPTH)
            head <= head_sum - DEPTH;
        else
            head <= head_sum;

    end
end


// Tail address calculation
assign tail_plus_one =
    (tail == DEPTH-1) ? '0 : tail + 1'b1;

always_ff @(posedge clk) begin

    if (reset)
        tail <= '0;

    else if (rd_en)
        tail <= tail_plus_one;

end


// Prefetch next output
assign rd_addr =
    rd_en ? tail_plus_one : tail;


// Available FIFO capacity
always_ff @(posedge clk) begin

    if (reset) begin

        capacity <= DEPTH;

    end else begin

        case ({wr_en, rd_en})

            2'b10:
                capacity <= capacity - IN_AXIS_COUNT;

            2'b01:
                capacity <= capacity + 1'b1;

            2'b11:
                capacity <= capacity - IN_AXIS_COUNT + 1'b1;

            default:
                capacity <= capacity;

        endcase
    end
end

endmodule



module memory_dual_port #(
    parameter WIDTH = 16,
    parameter SIZE = 64,

    localparam LOGSIZE = (SIZE > 1) ? $clog2(SIZE) : 1,
    localparam COUNT_BITS = $clog2(SIZE+1)
)(
    input signed [WIDTH-1:0] data_in [0:SIZE-1],

    output logic [WIDTH-1:0] data_out,

    input [LOGSIZE-1:0] write_addr,
    input [LOGSIZE-1:0] read_addr,

    input clk,
    input wr_en,

    input [COUNT_BITS-1:0] data_count
);

logic [WIDTH-1:0] mem [0:SIZE-1];

// Precomputed wrapped addresses
logic [LOGSIZE-1:0] wrapped_addr [0:SIZE-1];

genvar g;

generate

    for (g = 0; g < SIZE; g++) begin: addr_gen

        logic [COUNT_BITS:0] addr_sum;

        assign addr_sum =
            {1'b0, write_addr} + g;

        assign wrapped_addr[g] =
            (addr_sum >= SIZE)
            ? addr_sum - SIZE
            : addr_sum;

    end

endgenerate


always_ff @(posedge clk) begin

    // Registered memory read
    data_out <= mem[read_addr];

    if (wr_en) begin

        // Parallel writes
        for (int i = 0; i < SIZE; i++) begin

            if (i < data_count)
                mem[wrapped_addr[i]] <= data_in[i];

        end

        // Forward newly written data if the read
        // address matches one of the write addresses
        for (int i = 0; i < SIZE; i++) begin

            if (i < data_count &&
                read_addr == wrapped_addr[i])

                data_out <= data_in[i];

        end
    end
end

endmodule