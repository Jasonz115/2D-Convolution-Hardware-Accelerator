// (PARALLEL ONLY)
module Conv #(
    parameter WIDTH = 12,
    parameter R = 9,
    parameter C = 8,
    parameter K = 5,
    parameter NUM_MACS = 5,
    localparam ACCW = $clog2(K*K*(128'd1 << (2*WIDTH-2)) + (1<<(WIDTH-1)))+1,
    localparam MAXS = ((R > C) ? R : C) - K + 1,  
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
localparam NUM_BATCHES = (MAX_OUTPUTS + NUM_MACS - 1) / NUM_MACS;

logic inputs_loaded, compute_finished;
logic [S_BITS-1:0] S;
logic signed [WIDTH-1:0] B;
logic [6:0] Q;

logic [X_ADDR_BITS-1:0] X_read_addr;
logic [W_ADDR_BITS-1:0] W_read_addr;
assign X_read_addr = '0;
assign W_read_addr = '0;

logic signed [WIDTH-1:0] X_data [R*C-1:0];
logic signed [WIDTH-1:0] W_data [K*K-1:0];
logic signed [WIDTH-1:0] X_mac [0:NUM_MACS-1][0:K*K-1];
logic signed [WIDTH-1:0] W_mac [0:K*K-1];

logic init_acc, input_valid;
//logic signed [WIDTH-1:0] out     [0:MAX_ROUT*MAX_COUT-1];
//logic signed [WIDTH-1:0] out_reg [0:MAX_ROUT*MAX_COUT-1];
//logic output_valid [0:MAX_ROUT*MAX_COUT-1];

logic signed [WIDTH-1:0] out [0:NUM_MACS-1];
logic output_valid [0:NUM_MACS-1];
logic signed [WIDTH-1:0] out_reg [0:MAX_OUTPUTS-1];

logic IN_AXIS_TREADY;
logic start_output;
// output_taken, last_output;
//logic [$clog2(MAX_ROUT+1)-1:0] out_row;
//logic [$clog2(MAX_COUT+1)-1:0] out_col;
//logic signed [WIDTH-1:0] selected_out;
logic signed [WIDTH-1:0] selected_out [0:MAX_ROUT*MAX_COUT-1];

logic [31:0] Rout, Cout;
assign Rout = (R-K)/((S > 0) === 1'b1 ? S : 1) + 1;
assign Cout = (C-K)/((S > 0) === 1'b1 ? S : 1) + 1;



logic [$clog2(NUM_BATCHES+1)-1:0] batch;


typedef enum logic [2:0] {
    IDLE_STATE, START_MAC, WAIT_MAC, WRITE_FIFO, DONE
} state_t;
state_t state, next_state;

input_mems # ( .WIDTH(WIDTH), .R(R), .K(K), .C(C) ) 
u_input_mems (
	.clk(clk),
	.B(B),				 
	.Q(Q),	
	.reset(reset),
	.S(S),
	.inputs_loaded(inputs_loaded),
	.compute_finished(compute_finished), 
	.X_read_addr(X_read_addr),
	.W_read_addr(W_read_addr),
	.X_data(X_data),
	.W_data(W_data),
	.AXIS_TDATA(INPUT_TDATA),	 //carry input data
	.AXIS_TUSER(INPUT_TUSER),		 //carry additional info
	.AXIS_TREADY(INPUT_TREADY),	// ready to accept data
	.AXIS_TVALID(INPUT_TVALID)	  // ensure input data is valid	  
);

// copy element by element so index order is preserved
genvar b, kr, kc, w;

generate
    for (b = 0; b < NUM_MACS; b++) begin: mac_window
        for (kr = 0; kr < K; kr++) begin: kernel_row
            for (kc = 0; kc < K; kc++) begin: kernel_col
                assign X_mac[b][kr*K + kc] =
                    (batch*NUM_MACS + b < MAX_OUTPUTS)
                        ? X_data[
                            ((((batch*NUM_MACS + b) / MAX_COUT) + kr) * C)
                            + ((batch*NUM_MACS + b) % MAX_COUT)
                            + kc
                        ]
                        : '0;
            end
        end
    end

    for (w = 0; w < K*K; w++) begin: weight_copy
        assign W_mac[w] = W_data[w];
    end
endgenerate

mac_gen #(
    .WIDTH(WIDTH),
    .ACCW(ACCW),
    .K(K),
    .NUM_MACS(NUM_MACS)
) u_mac_gen (
    .init_value(B),
    .input0(X_mac),
    .input1(W_mac),
    .Q(Q),
    .out(out),
    .output_valid(output_valid),
    .clk(clk),
    .reset(reset),
    .init_acc(init_acc),
    .input_valid(input_valid)
);

fifo_out # (.WIDTH(WIDTH), 
			.R(R),
			.C(C),
			.K(K)
			)
u_fifo_out (	
.clk(clk),
.reset(reset),
.IN_AXIS_TDATA(selected_out), //change to selected_out from out cause fifo receives one convolution result per cycle, not the entire output array
.IN_AXIS_COUNT((state == WRITE_FIFO) ? Rout*Cout : 0),
.IN_AXIS_TREADY(IN_AXIS_TREADY),
.OUT_AXIS_TDATA(OUTPUT_TDATA),
.OUT_AXIS_TVALID(OUTPUT_TVALID),
.OUT_AXIS_TREADY(OUTPUT_TREADY)
);	 


assign start_output = (state == WAIT_MAC) && output_valid[0];

always_ff @(posedge clk) begin
    if (start_output)
        for (int k = 0; k < NUM_MACS; k++) begin
            if (batch*NUM_MACS + k < MAX_OUTPUTS)
                out_reg[batch*NUM_MACS + k] <= out[k];
        end
end

always_ff @(posedge clk) begin
    if (reset || state == IDLE_STATE)
        batch <= 0;
    else if (state == WAIT_MAC && output_valid[0])
        batch <= batch + 1'b1;
end

always_comb begin
    for (int p = 0; p < MAX_ROUT*MAX_COUT; p++) begin
        selected_out[p] = '0;

        if (p < Rout*Cout) begin
            selected_out[p] =
                out_reg[((p / Cout) * S) * MAX_COUT +
                        (p % Cout) * S];
        end
    end
end


// fsm
always_comb begin
    next_state       = state;
    init_acc         = 0;
    input_valid      = 0;
    compute_finished = 0;

    case (state)
        IDLE_STATE: if (inputs_loaded) next_state = START_MAC;

        START_MAC: begin        // mac_optimized needs both high together
            init_acc    = 1;
            input_valid = 1;
            next_state  = WAIT_MAC;
        end

        WAIT_MAC: begin
            if (output_valid[0]) begin
                if (batch == NUM_BATCHES-1)
                    next_state = WRITE_FIFO;
                else
                    next_state = START_MAC;
            end
        end

        WRITE_FIFO: begin
            //if (IN_AXIS_TREADY && last_output) next_state = DONE;
            if (IN_AXIS_TREADY)
                next_state = DONE;
        end

        DONE: begin
            compute_finished = 1;
            next_state = IDLE_STATE;
        end

        default: next_state = IDLE_STATE;
    endcase
end

always_ff @(posedge clk) begin
    if (reset) state <= IDLE_STATE;
    else       state <= next_state;
end

endmodule 