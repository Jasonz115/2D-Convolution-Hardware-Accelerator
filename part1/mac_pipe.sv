module mac_pipe #(
	parameter WIDTH = 16,
	parameter ACCW = 48
)(
	input signed [WIDTH-1:0] input0, input1, init_value,
	input [6:0] Q,
	output logic signed [WIDTH-1:0] out,
	input clk, reset, init_acc, input_valid		  
	  
);	 

logic signed [ACCW-1:0] accumulator;	//the accum memory 
logic signed [2*WIDTH-1:0] product;	 //product memory  cause it has to be 2*WIDTH

always_comb begin
	product = input0 * input1;  //calculate the product of MAC operation
end

logic signed[2*WIDTH-1:0] pipe_reg;
always_ff @(posedge clk) begin //pipeline reg
	if (reset)
		pipe_reg <= 0;
	else 
		pipe_reg <= product;
end

//since values need to be delayed since we added another cycle
//aka now there is an extra Q_reg2 and a pipe_reg for products
//we need to delay the timings for the input_valid a cycle too
logic input_valid_reg;
always_ff @(posedge clk) begin
    if (reset)
        input_valid_reg <= 1'b0;
    else
        input_valid_reg <= input_valid;
end
				
always_ff @(posedge clk) begin //accumm	 
	
	if (reset == 1)			 //reset is 1 than accum is 0
		accumulator <= 0;
	else if (init_acc == 1)  //init_acc then accum is whatever value init_value is
		accumulator <= init_value;
	else if (input_valid_reg == 1)		//if input_valid is then calculate the new accumulator using product and add previous accumm
		accumulator <= pipe_reg + accumulator;	//add previous accum to product to get new accum value
	
end

logic [6:0] Q_reg;	//stores the Q value assiocated with the value in pipe_reg
	logic [6:0] Q_reg2;	//stores the delayed shift amount to synchronize it with the updated accumulator result.

always_ff @(posedge clk) begin // Q register
	if (reset == 1) 
		Q_reg <= 0;		   //if reset is high then q is 0
	else if (input_valid == 1) 
		Q_reg <= Q;		   //if input_valid is 1 then Q_reg update new value  						 
end		

always_ff @(posedge clk) begin		//Q_reg2 register
	if (reset == 1)  
		Q_reg2 <= 0;				// if reset is high then Q_reg2 is 0
	else if (input_valid_reg ==1)
		Q_reg2 <= Q_reg;			// if input_valid_reg is 1 then Q_reg2 updates with Q_reg
end 

logic signed [ACCW-1:0] shifted_value;

always_comb begin
	shifted_value = accumulator >>> Q_reg2; 	 //the accumulator shifted right by  Q value   
end 

localparam signed [ACCW-1:0] MAXOUT = (1 <<< (WIDTH-1)) - 1;
localparam signed [ACCW-1:0] MINOUT = -(1 <<< (WIDTH-1));

always_comb begin //shift and saturation
	if (shifted_value > MAXOUT)
		out = MAXOUT; 	   // if shifted_value is greater than 127, out maxout at 127 
		
	else if (shifted_value < MINOUT)
		out = MINOUT;	 // if it less than -128 than out is minout at -128  
	else 
		out = shifted_value;   //otherwise shifted_value = out
end			   



endmodule
