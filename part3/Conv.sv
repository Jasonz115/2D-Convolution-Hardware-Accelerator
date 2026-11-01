module Conv #(
    parameter WIDTH = 24,
    parameter R = 16,
    parameter C = 17,
    parameter K = 9,
    localparam ACCW = $clog2(K*K*(128'd1 << (2*WIDTH-2)) + (1<<(WIDTH-1)))+1,
    localparam MAXS = ((R > C) ? R : C) - K + 1,
    localparam S_BITS = $clog2(MAXS+1)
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
//input_mem internal signal and instantiations 

logic inputs_loaded;
logic compute_finished;	

logic [S_BITS-1:0] S;
logic signed [WIDTH-1:0] B; 
logic [6:0] Q; 		 

logic [X_ADDR_BITS-1:0] X_read_addr;
logic [W_ADDR_BITS-1:0] W_read_addr;  

logic signed [WIDTH-1:0] X_data;
logic signed [WIDTH-1:0] W_data; 		  

logic init_acc, input_valid;

input_mems # ( .WIDTH(WIDTH), .R(R), .K(K), .C(C) ) 
u_input_mems (
	.clk(clk),
	.rst(rst),
	.B(B),				 
	.C(C),
	.Q(Q),	
	.input_loaded(input_loaded)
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

//mac_pipe internal signal and instantiations
logic signed [WIDTH-1:0] input0, input1, init_value;
logic signed [WIDTH-1:0] out;
logic clk, reset, init_acc, input_valid;

mac_pipe # (.WIDTH(WIDTH), .ACCW(ACCW) )
u_mac_pipe (
.input0(input0),
.input1(input1),
.init_value(init_value),
.Q(Q),
.out(out),
.clk(clk),
.reset(reset),
.init_acc(B),
.input_valid(input_valid)
);	   	


//fifo_out internal signal and instantiations

logic [WIDTH-1:0]IN_AXIS_TDATA;
logic IN_AXIS_TVALID;
logic IN_AXIS_TREADY;
logic [WIDTH-1:0] OUT_AXIS_TDATA;
logic OUT_AXIS_TVALID;
logic OUT_AXIS_TREADY;  
		
fifo_out # (.WIDTH(WIDTH), 
			.DEPTH(DEPTH) 
			)
u_fifo_out (	
.clk(clk),
.reset(reset),
.IN_AXIS_TDATA(out),
.IN_AXIS_TVALID(IN_AXIS_TVALID),
.IN_AXIS_TREADY(IN_AXIS_TREADY),
.OUT_AXIS_TDATA(OUTPUT_TDATA),
.OUT_AXIS_TVALID(OUTPUT_TVALID),
.OUT_AXIS_TREADY(OUTPUT_TREADY)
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
