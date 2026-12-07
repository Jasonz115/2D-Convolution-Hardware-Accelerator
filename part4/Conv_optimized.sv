module Conv #(
    parameter WIDTH = 12,
    parameter R = 9,
    parameter C = 8,
    parameter K = 5,
    localparam ACCW = $clog2(K*K*(128'd1 << (2*WIDTH-2))
                            + (1<<(WIDTH-1)))+1,
    localparam MAXS = ((R > C) ? R : C) - K + 1,
    localparam DEPTH = C-K+1,
    localparam S_BITS = $clog2(MAXS+1),
    localparam X_ADDR_BITS = $clog2(R*C),
    localparam W_ADDR_BITS = $clog2(K*K)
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

localparam MAX_ROUT = R-K+1;
localparam MAX_COUT = C-K+1;
localparam MAX_OUTPUTS = MAX_ROUT*MAX_COUT;
localparam COUNT_BITS = $clog2(MAX_OUTPUTS+1);

logic inputs_loaded, compute_finished;

logic [S_BITS-1:0] S;
logic signed [WIDTH-1:0] B;
logic [6:0] Q;

logic signed [WIDTH-1:0] X_data [R*C-1:0];
logic signed [WIDTH-1:0] W_data [K*K-1:0];

logic signed [WIDTH-1:0] X_mac [0:K*K-1];
logic signed [WIDTH-1:0] W_mac [0:K*K-1];

logic signed [WIDTH-1:0] mac_out;
logic mac_output_valid;
logic mac_input_valid;

logic signed [WIDTH-1:0] out_reg [0:MAX_OUTPUTS-1];

logic IN_AXIS_TVALID, IN_AXIS_TREADY;
logic signed [WIDTH-1:0] selected_out;

logic [31:0] Rout, Cout;

assign Rout = (R-K)/((S > 0) === 1'b1 ? S : 1) + 1;
assign Cout = (C-K)/((S > 0) === 1'b1 ? S : 1) + 1;

// Counters for issuing convolution windows
logic [$clog2(MAX_ROUT+1)-1:0] out_row;
logic [$clog2(MAX_COUT+1)-1:0] out_col;

// Sequential window address generation
logic [X_ADDR_BITS-1:0] row_base;
logic [X_ADDR_BITS-1:0] col_offset;
logic [X_ADDR_BITS-1:0] window_base;
logic [X_ADDR_BITS-1:0] row_step;

assign window_base = row_base + col_offset;
assign row_step = S*C;

// Track issued, received and transmitted results
logic [COUNT_BITS-1:0] issued_count;
logic [COUNT_BITS-1:0] received_count;
logic [COUNT_BITS-1:0] write_count;

logic issue_done;

typedef enum logic [2:0] {
    IDLE_STATE,
    COMPUTE,
    WRITE_FIFO,
    DONE
} state_t;

state_t state, next_state;

// Input memories
input_mems #(
    .WIDTH(WIDTH),
    .R(R),
    .K(K),
    .C(C)
) u_input_mems (
    .clk(clk),
    .reset(reset),
    .B(B),
    .Q(Q),
    .S(S),
    .inputs_loaded(inputs_loaded),
    .compute_finished(compute_finished),
    .X_read_addr({X_ADDR_BITS{1'b0}}),
    .W_read_addr({W_ADDR_BITS{1'b0}}),
    .X_data(X_data),
    .W_data(W_data),
    .AXIS_TDATA(INPUT_TDATA),
    .AXIS_TUSER(INPUT_TUSER),
    .AXIS_TREADY(INPUT_TREADY),
    .AXIS_TVALID(INPUT_TVALID)
);

// Select one K x K convolution window
genvar i, j;

generate
    for (i = 0; i < K; i++) begin: window_row
        for (j = 0; j < K; j++) begin: window_col

            assign X_mac[i*K+j] =
                X_data[window_base + i*C + j];

            assign W_mac[i*K+j] =
                W_data[i*K+j];

        end
    end
endgenerate

// Single reusable parallel MAC
mac_optimized #(
    .WIDTH(WIDTH),
    .ACCW(ACCW),
    .K(K)
) u_mac (
    .clk(clk),
    .reset(reset),
    .init_value(B),
    .input0(X_mac),
    .input1(W_mac),
    .Q(Q),
    .init_acc(mac_input_valid),
    .input_valid(mac_input_valid),
    .out(mac_out),
    .output_valid(mac_output_valid)
);

// Issue one convolution window per cycle
assign mac_input_valid =
    (state == COMPUTE) && !issue_done;

// Release input memory after computation and output
assign compute_finished = (state == DONE);

// Issue counters and window address generation
always_ff @(posedge clk) begin
    if (reset || state == IDLE_STATE) begin

        out_row      <= '0;
        out_col      <= '0;
        row_base     <= '0;
        col_offset   <= '0;
        issued_count <= '0;
        issue_done   <= 1'b0;

    end else if (mac_input_valid) begin

        issued_count <= issued_count + 1'b1;

        if (out_col == Cout-1) begin

            if (out_row == Rout-1) begin
                issue_done <= 1'b1;
            end else begin
                out_row    <= out_row + 1'b1;
                out_col    <= '0;
                row_base   <= row_base + row_step;
                col_offset <= '0;
            end

        end else begin
            out_col    <= out_col + 1'b1;
            col_offset <= col_offset + S;
        end
    end
end

// Capture results from the MAC pipeline
always_ff @(posedge clk) begin
    if (reset || state == IDLE_STATE) begin

        received_count <= '0;

    end else if (state == COMPUTE &&
                 mac_output_valid) begin

        out_reg[received_count] <= mac_out;
        received_count <= received_count + 1'b1;

    end
end

// Output selection
assign selected_out = out_reg[write_count];

always_ff @(posedge clk) begin
    if (reset || state == IDLE_STATE) begin

        write_count <= '0;

    end else if (IN_AXIS_TVALID &&
                 IN_AXIS_TREADY) begin

        if (write_count != received_count-1)
            write_count <= write_count + 1'b1;

    end
end

// Output FIFO
fifo_out #(
    .WIDTH(WIDTH),
    .DEPTH(DEPTH)
) u_fifo_out (
    .clk(clk),
    .reset(reset),
    .IN_AXIS_TDATA(selected_out),
    .IN_AXIS_TVALID(IN_AXIS_TVALID),
    .IN_AXIS_TREADY(IN_AXIS_TREADY),
    .OUT_AXIS_TDATA(OUTPUT_TDATA),
    .OUT_AXIS_TVALID(OUTPUT_TVALID),
    .OUT_AXIS_TREADY(OUTPUT_TREADY)
);

// Main controller
always_comb begin

    next_state = state;
    IN_AXIS_TVALID = 1'b0;

    case (state)

        IDLE_STATE: begin
            if (inputs_loaded)
                next_state = COMPUTE;
        end

        COMPUTE: begin
            // all remaining pipeline results received
            if (issue_done && mac_output_valid &&
                received_count == issued_count-1)
                next_state = WRITE_FIFO;

        end

        WRITE_FIFO: begin

            IN_AXIS_TVALID = 1'b1;

            if (IN_AXIS_TREADY &&
                write_count == received_count-1)
                next_state = DONE;

        end

        DONE: begin
            next_state = IDLE_STATE;
        end

        default: next_state = IDLE_STATE;

    endcase
end

always_ff @(posedge clk) begin
    if (reset)
        state <= IDLE_STATE;
    else
        state <= next_state;
end

endmodule
