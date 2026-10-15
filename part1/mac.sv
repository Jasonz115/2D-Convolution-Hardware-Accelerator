module mac #(
	parameter WIDTH = 16,
	parameter ACCW = 48
)(
	input signed [WIDTH-1:0] input0, input1, init_value,
	input [6:0] Q,
	output logic signed [WIDTH-1:0] out,
	input clk, reset, init_acc, input_valid		  
	  
);	 

logic signed [ACCW-1:0] accumulator;
logic signed [2*WIDTH-1:0] product;
assign product = input0 * input1;  //mult

always_ff @(posedge clk) begin //accumm	 
	
	if (reset == 1)
		accumulator <= 0;
	else if (init_acc == 1) 
		accumulator <= init_value;
	else if (input_valid == 1)
		accumulator <= product + accumulator;	//add
	
end

		

										
logic [6:0] Q_reg;	//stores the previous Q value

always_ff @(posedge clk) begin // Q register
	if (reset == 1)
		Q_reg <= 0;
	else if (input_valid == 1) 
		Q_reg <= Q;
	else if (input_valid == 0)
		Q_reg <= Q_reg;
	
end


always_comb //shift and saturation






end module
