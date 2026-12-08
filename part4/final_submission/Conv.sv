module Conv #(
    parameter WIDTH = 12,
    parameter R = 9,
    parameter C = 8,
    parameter K = 5,
    parameter NUM_MACS = 5,

    localparam ACCW =
        $clog2(K*K*(128'd1 << (2*WIDTH-2))
               + (128'd1 << (WIDTH-1)))+1,

    localparam MAXS = ((R > C) ? R : C)-K+1,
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

localparam MAX_OUTPUTS =
    MAX_ROUT*MAX_COUT;

localparam NUM_BATCHES =
    (MAX_OUTPUTS + NUM_MACS-1)/NUM_MACS;

localparam BATCH_BITS =
    $clog2(NUM_BATCHES+1);

localparam COUNT_BITS =
    $clog2(MAX_OUTPUTS+1);


// Input memory signals
logic inputs_loaded, compute_finished;

logic [S_BITS-1:0] S, S_out;

logic signed [WIDTH-1:0] B;
logic [6:0] Q;

logic [X_ADDR_BITS-1:0] X_read_addr;
logic [W_ADDR_BITS-1:0] W_read_addr;

assign X_read_addr = '0;
assign W_read_addr = '0;

logic signed [WIDTH-1:0]
    X_data [R*C-1:0];

logic signed [WIDTH-1:0]
    W_data [K*K-1:0];


// Window selection
logic signed [WIDTH-1:0]
    X_window [0:NUM_MACS-1][0:K*K-1];


// Registered MAC inputs
logic signed [WIDTH-1:0]
    X_mac [0:NUM_MACS-1][0:K*K-1];

logic signed [WIDTH-1:0]
    W_mac [0:K*K-1];

logic signed [WIDTH-1:0] B_mac;
logic [6:0] Q_mac;

logic issue_valid;
logic mac_input_valid;
logic mac_finished;


// MAC outputs
logic signed [WIDTH-1:0]
    out [0:NUM_MACS-1];

logic output_valid [0:NUM_MACS-1];

logic signed [WIDTH-1:0]
    out_reg [0:MAX_OUTPUTS-1];


// Separate batch counters
logic [BATCH_BITS-1:0] issue_batch;
logic [BATCH_BITS-1:0] receive_batch;


// Parallel FIFO interface
logic IN_AXIS_TREADY;

logic [COUNT_BITS-1:0] IN_AXIS_COUNT;
logic [COUNT_BITS-1:0] output_count;

logic signed [WIDTH-1:0]
    selected_out [0:MAX_OUTPUTS-1];


// FSM
typedef enum logic [2:0] {
    IDLE_STATE,
    COMPUTE,
    WRITE_FIFO,
    DONE
} state_t;

state_t state, next_state;


// Single-buffer input memory
input_mems #(
    .WIDTH(WIDTH),
    .R(R),
    .C(C),
    .K(K)
) u_input_mems (
    .clk(clk),
    .reset(reset),

    .B(B),
    .Q(Q),
    .S(S),

    .inputs_loaded(inputs_loaded),
    .compute_finished(compute_finished),

    .X_read_addr(X_read_addr),
    .W_read_addr(W_read_addr),

    .X_data(X_data),
    .W_data(W_data),

    .AXIS_TDATA(INPUT_TDATA),
    .AXIS_TUSER(INPUT_TUSER),
    .AXIS_TREADY(INPUT_TREADY),
    .AXIS_TVALID(INPUT_TVALID)
);


// Capture stride
always_ff @(posedge clk) begin

    if (reset)
        S_out <= 1;

    else if (state == IDLE_STATE && inputs_loaded)
        S_out <= S;

end


// Precompute number of valid outputs for each stride
logic [COUNT_BITS-1:0]
    count_table [0:MAXS];

assign count_table[0] = MAX_OUTPUTS;

genvar s;

generate

    for (s = 1; s <= MAXS; s++) begin: count_gen

        localparam ROUT_S = (R-K)/s + 1;
        localparam COUT_S = (C-K)/s + 1;

        assign count_table[s] = ROUT_S*COUT_S;

    end

endgenerate

assign output_count = count_table[S_out];


// Precompute convolution window addresses
// All division and modulo below use constants
genvar b, kr, kc, t;

generate

    for (b = 0; b < NUM_MACS; b++) begin: mac_window

        for (kr = 0; kr < K; kr++) begin: kernel_row

            for (kc = 0; kc < K; kc++) begin: kernel_col

                logic signed [WIDTH-1:0]
                    window_options [0:NUM_BATCHES-1];

                for (t = 0; t < NUM_BATCHES; t++)
                    begin: batch_option

                    localparam POS = t*NUM_MACS+b;
                    localparam ROW = POS/MAX_COUT;
                    localparam COL = POS%MAX_COUT;

                    if (POS < MAX_OUTPUTS) begin

                        assign window_options[t] =
                            X_data[(ROW+kr)*C+COL+kc];

                    end else begin

                        assign window_options[t] = '0;

                    end
                end

                assign X_window[b][kr*K+kc] =
                    (issue_batch < NUM_BATCHES)
                    ? window_options[issue_batch]
                    : '0;

            end
        end
    end

endgenerate


// Issue a new batch every cycle
assign issue_valid =
    (state == COMPUTE) &&
    (issue_batch < NUM_BATCHES);


// Pipeline window selection
always_ff @(posedge clk) begin

    if (reset)
        mac_input_valid <= 1'b0;

    else
        mac_input_valid <= issue_valid;

    if (issue_valid) begin

        for (int m = 0; m < NUM_MACS; m++) begin

            for (int j = 0; j < K*K; j++) begin

                X_mac[m][j] <= X_window[m][j];

            end
        end

        for (int j = 0; j < K*K; j++) begin

            W_mac[j] <= W_data[j];

        end

        B_mac <= B;
        Q_mac <= Q;

    end
end


// Configurable MAC generator
mac_gen #(
    .WIDTH(WIDTH),
    .ACCW(ACCW),
    .K(K),
    .NUM_MACS(NUM_MACS)
) u_mac_gen (
    .init_value(B_mac),

    .input0(X_mac),
    .input1(W_mac),

    .Q(Q_mac),

    .out(out),
    .output_valid(output_valid),

    .clk(clk),
    .reset(reset),

    .init_acc(mac_input_valid),
    .input_valid(mac_input_valid)
);


// Track issued batches
always_ff @(posedge clk) begin

    if (reset || state == IDLE_STATE)
        issue_batch <= '0;

    else if (issue_valid)
        issue_batch <= issue_batch + 1'b1;

end


// Track completed batches
always_ff @(posedge clk) begin

    if (reset || state == IDLE_STATE)
        receive_batch <= '0;

    else if (state == COMPUTE && output_valid[0])
        receive_batch <= receive_batch + 1'b1;

end


// Store completed results using constant addresses
genvar r;

generate

    for (r = 0; r < MAX_OUTPUTS; r++)
        begin: result_storage

        localparam RESULT_BATCH = r/NUM_MACS;
        localparam RESULT_MAC = r%NUM_MACS;

        always_ff @(posedge clk) begin

            if (!reset &&
                state == COMPUTE &&
                output_valid[0] &&
                receive_batch == RESULT_BATCH)

                out_reg[r] <= out[RESULT_MAC];

        end
    end

endgenerate


// Final arithmetic batch has completed
assign mac_finished =
    (state == COMPUTE) &&
    output_valid[0] &&
    (receive_batch == NUM_BATCHES-1);


// Precompute output selection for each stride
// No runtime division or modulo
genvar p, st;

generate

    for (p = 0; p < MAX_OUTPUTS; p++)
        begin: output_select

        logic signed [WIDTH-1:0]
            stride_options [0:MAXS];

        assign stride_options[0] = out_reg[p];

        for (st = 1; st <= MAXS; st++)
            begin: stride_option

            localparam ROUT_S = (R-K)/st + 1;
            localparam COUT_S = (C-K)/st + 1;

            localparam OUTPUTS_S =
                ROUT_S*COUT_S;

            localparam SOURCE_ROW =
                (p/COUT_S)*st;

            localparam SOURCE_COL =
                (p%COUT_S)*st;

            localparam SOURCE_INDEX =
                SOURCE_ROW*MAX_COUT + SOURCE_COL;

            if (p < OUTPUTS_S) begin

                assign stride_options[st] =
                    out_reg[SOURCE_INDEX];

            end else begin

                assign stride_options[st] = '0;

            end

        end

        assign selected_out[p] =
            stride_options[S_out];

    end

endgenerate


// Send all valid results to the FIFO together
assign IN_AXIS_COUNT =
    (state == WRITE_FIFO)
    ? output_count
    : '0;


// Optimized parallel-write FIFO
fifo_out #(
    .WIDTH(WIDTH),
    .R(R),
    .C(C),
    .K(K)
) u_fifo_out (
    .clk(clk),
    .reset(reset),

    .IN_AXIS_TDATA(selected_out),
    .IN_AXIS_COUNT(IN_AXIS_COUNT),
    .IN_AXIS_TREADY(IN_AXIS_TREADY),

    .OUT_AXIS_TDATA(OUTPUT_TDATA),
    .OUT_AXIS_TVALID(OUTPUT_TVALID),
    .OUT_AXIS_TREADY(OUTPUT_TREADY)
);


// Release input memory after FIFO accepts results
assign compute_finished = (state == DONE);


// FSM
always_comb begin

    next_state = state;

    case (state)

        IDLE_STATE: begin

            if (inputs_loaded)
                next_state = COMPUTE;

        end

        COMPUTE: begin

            if (mac_finished)
                next_state = WRITE_FIFO;

        end

        WRITE_FIFO: begin

            if (IN_AXIS_TREADY)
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
