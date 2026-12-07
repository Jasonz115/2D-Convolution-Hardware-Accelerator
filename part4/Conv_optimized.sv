module Conv #(
    parameter WIDTH = 12,
    parameter R = 9,
    parameter C = 8,
    parameter K = 5,
    localparam ACCW = $clog2(K*K*(128'd1 << (2*WIDTH-2)) + (1<<(WIDTH-1)))+1,
    localparam MAXS = ((R > C) ? R : C) - K + 1,  
	localparam DEPTH = C-K+1,
    localparam S_BITS = $clog2(MAXS+1),
    localparam X_ADDR_BITS = $clog2(R*C),
	localparam W_ADDR_BITS = $clog2(K*K),
    localparam Rout = (R-K)/((S > 0) === 1'b1 ? S : 1) + 1,
    localparam Cout = (C-K)/((S > 0) === 1'b1 ? S : 1) + 1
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

logic inputs_loaded;
logic compute_finished;	

logic [S_BITS-1:0] S;
logic signed [WIDTH-1:0] B; 
logic [6:0] Q; 		 

//Not needed for this optimized version
//logic [X_ADDR_BITS-1:0] X_read_addr;
//logic [W_ADDR_BITS-1:0] W_read_addr;  

logic signed [WIDTH-1:0] X_data [R*C-1:0];
logic signed [WIDTH-1:0] W_data [K*K-1:0];

logic init_acc, input_valid;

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

logic signed [WIDTH-1:0] out [0:Rout*Cout-1];

mac_gen #  (.WIDTH(WIDTH), 
            .ACCW(ACCW),
            .K(K),
            .R(R),
            .C(C),
            .S(S)
            ) 
u_mac_gen (
    .init_value(),
    .input0(),
    .input1(),
    .Q(),
    .out(),
    .output_valid(),
    .clk(),
    .reset(),
    .init_acc(),
    .input_valid()
);


endmodule