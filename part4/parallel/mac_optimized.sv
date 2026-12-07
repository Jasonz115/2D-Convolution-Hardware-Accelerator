module mac_optimized #(
	parameter WIDTH = 16,
	parameter ACCW = 48,
	parameter K = 5,
	localparam ADDER_LEVELS = $clog2(K*K),
	//localparam ADDER_REGISTER_COUNT = (K*K+1)/2
	localparam ADDER_REGISTER_COUNT = 2**ADDER_LEVELS
)(
	input signed [WIDTH-1:0] init_value,
	input signed [WIDTH-1:0] input0 [K*K], input1 [K*K],
	input [6:0] Q,
	output logic signed [WIDTH-1:0] out,
	output logic output_valid,
	input clk, reset, init_acc, input_valid
	//init_acc is no longer needed ig
);

	logic signed [ACCW-1:0] ADDER_REG [0:ADDER_REGISTER_COUNT-1] [0:ADDER_LEVELS];

	logic [6:0] Q_reg [0:ADDER_LEVELS];

	logic signed [WIDTH-1:0] BIAS [0:ADDER_LEVELS];

	logic input_valid_reg [0:ADDER_LEVELS];

	logic signed [2*WIDTH-1:0] product [0:K*K-1];
	always_comb begin
		for (int j = 0; j < K*K; j++)
			product[j] = input0[j] * input1[j];
	end

	always_ff @(posedge clk) begin
		if (reset) begin
			for (int i = 0; i <= ADDER_LEVELS; i++) begin
				Q_reg[i] <= '0;
				BIAS[i] <= '0;
				input_valid_reg[i] <= '0;
				for (int j = 0; j < ADDER_REGISTER_COUNT; j++) begin
					ADDER_REG[j][i] <= '0;
				end
			end
		end else begin
			if (init_acc && input_valid) begin
				for (int j = 0; j < K*K; j++) begin
					ADDER_REG[j][0] <= product[j];
				end
				BIAS[0] <= init_value;
				Q_reg[0] <= Q;
				input_valid_reg[0] <= 1'b1;
			end else begin
				for (int j = 0; j < ADDER_REGISTER_COUNT; j++) begin
					ADDER_REG[j][0] <= 0;
				end
				BIAS[0] <= 0;
				Q_reg[0] <= 0;
				input_valid_reg[0] <= 1'b0;
			end

			//Now pipeline reduction tree calculation
			for (int i = 1; i <= ADDER_LEVELS; i++) begin
				for (int j = 0; j < ADDER_REGISTER_COUNT >> i; j++) begin
					ADDER_REG[j][i] <= ADDER_REG[2*j][i-1] + ADDER_REG[2*j+1][i-1];
				end
				BIAS[i] <= BIAS[i-1];
				Q_reg[i] <= Q_reg[i-1];
				input_valid_reg[i] <= input_valid_reg[i-1];
			end
		end
	end

	logic signed [ACCW-1:0] shifted_value;

	always_comb begin
		shifted_value = (BIAS[ADDER_LEVELS] + ADDER_REG[0][ADDER_LEVELS]) >>> Q_reg[ADDER_LEVELS];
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

	always_comb begin
		output_valid = input_valid_reg[ADDER_LEVELS];
	end



endmodule