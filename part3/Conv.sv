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

//mac_pipe internal signal and instantiations
logic signed [WIDTH-1:0] out;

mac_pipe # (.WIDTH(WIDTH), .ACCW(ACCW) )
u_mac_pipe (
.input0(X_data),
.input1(W_data),
.init_value(B),
.Q(Q),
.out(out),
.clk(clk),
.reset(reset),
.init_acc(init_acc),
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

localparam R_BITS = $clog2(R);
localparam C_BITS = $clog2(C);
localparam K_BITS = $clog2(K);

logic [R_BITS-1:0] r;
logic [C_BITS-1:0] c;
logic [K_BITS-1:0] i, j;

assign X_read_addr = (r*S + i)*C + (c*S+j);	  //the read input addresses calculation
assign W_read_addr = i*K + j; //read kernel addresses calculation
logic advance_kernel;  //controls when the i and j counters increment	 
logic reset_kernel;	  //resets both i and j counters before processing another output
logic advance_output;	//counter when the r and c counters
logic reset_output; //reset both r and c counters before processing another output

//convolution output dimension equations
logic [31:0] Rout, Cout;	  
//check if S is 0/X, if it is  divisor temp set to 1 to prevent division by zero before a valid stride value is received
assign Rout = (R-K)/((S > 0) === 1'b1 ? S : 1) + 1;
assign Cout = (C-K)/((S > 0) === 1'b1 ? S : 1) + 1;


typedef enum logic [2:0] {	//defines the states fsm
    IDLE_STATE,
    INIT_MAC,
    READ_MEM,
    MAC_CALC,
    WAIT_MAC,
    WRITE_FIFO,
    DONE
} state_t;	

state_t state, next_state;	 //declares two variables of that type	 


always_ff @(posedge clk) begin	 //this block help traverse through the kernel
		if (reset == 1) begin   //reset highest prio
		i <= 0;
		j <= 0;
	end 
		else if (reset_kernel) begin
			i <= 0;
			j <= 0;
		end
			else if (advance_kernel) begin	//determines when the counters increment
				if (j < K-1) begin
				j <= j + 1;	 
		end 
			else if (j == K-1 && i < K-1) begin 
				j <= 0;
				i <= i + 1;
		end
	end
end 	

always_ff @(posedge clk) begin	  //this block help traverse through the output matrix
    if (reset) begin
        r <= 0;
        c <= 0;
    end
    else if (reset_output) begin
        r <= 0;
        c <= 0;
    end
    else if (advance_output) begin
        if (c < Cout-1) begin
            c <= c + 1;
        end
        else if (r < Rout-1) begin
            c <= 0;
            r <= r + 1;
        end
    end
end


always_comb begin
	next_state = state; 
	input_valid = 0;
	advance_kernel = 0;			//default assignment 	 
	IN_AXIS_TVALID = 0;
	reset_kernel = 0;
	advance_output = 0;	 
	init_acc = 0;
	compute_finished = 0;
	reset_output = 0;
	
	
	case (state) 
		IDLE_STATE : begin 			 //waiting for input loaded state to be asserted 
			if (inputs_loaded)  
				next_state = INIT_MAC;
	end 
	INIT_MAC : begin  
		init_acc = 1;	// initalize accum with b
		input_valid = 0;	// prevents the MAC from accumulating a new product 
		next_state = READ_MEM;
	end
	
	READ_MEM: begin		 	//give the memories enough to produce the operand corresponding to current addresses
    	next_state = MAC_CALC; // 	
	end	  
	
	MAC_CALC: begin			  //	current operands are being issued to the MAC
    input_valid = 1;

    if (i == K-1 && j == K-1) begin
        next_state = WAIT_MAC;
    end
    else begin
        advance_kernel = 1;
        next_state = READ_MEM; //keep going back to read_mem until reaching final kernel	element
    end
end
	
	WAIT_MAC : begin  //waiting for final accum	before sending the completed convolution result to the FIFO.
		input_valid = 0;	 // remain zero, prevent new products from entering the pipeline, while the previous product completes its accumulation
		next_state = WRITE_FIFO;
	end 
	
WRITE_FIFO: begin
    IN_AXIS_TVALID = 1;

    if (IN_AXIS_TREADY) begin
        reset_kernel = 1;

        if (r == Rout-1 && c == Cout-1)
            next_state = DONE;
        else begin
            advance_output = 1;
            next_state = INIT_MAC;
        end
    end
end

DONE: begin
    compute_finished = 1;
    reset_output = 1;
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
