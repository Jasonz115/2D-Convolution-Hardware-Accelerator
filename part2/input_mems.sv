module input_mems #(
	parameter WIDTH = 24,
	parameter R = 9,
	parameter C = 8,
	parameter K = 4,
	localparam MAXS = ((R > C) ? R : C) - K + 1,
	localparam S_BITS = $clog2(MAXS+1),
	localparam X_ADDR_BITS = $clog2(R*C),
	localparam W_ADDR_BITS = $clog2(K*K)
)(
	input clk, reset,
	input [WIDTH-1:0] AXIS_TDATA,
	input AXIS_TVALID,
	input [S_BITS+7:0] AXIS_TUSER,
	output logic AXIS_TREADY, 
	output logic inputs_loaded,
	input compute_finished,
	output logic [S_BITS-1:0] S,
	output logic signed [WIDTH-1:0] B,
	output logic [6:0] Q,
	input [X_ADDR_BITS-1:0] X_read_addr,
	output logic signed [WIDTH-1:0] X_data,
	input [W_ADDR_BITS-1:0] W_read_addr,
	output logic signed [WIDTH-1:0] W_data
);


    logic [WIDTH-1:0] W_reg [K-1:0][K-1:0];
    logic [WIDTH-1:0] X_reg [R-1:0][C-1:0];
  	logic [WIDTH-1:0] B_reg;
  
  	
  	typedef enum logic [2:0] {
		IDLE_state,
      	W_state,
      	B_state,
      	X_state,
      	Done_state
    } state_t;
  
  	//fix the 32:0 to something that scales with some parameter or something
  	//idk
    logic [32:0] row_count;
    logic [32:0] col_count;
  
  	state_t state;


    logic [S_BITS-1:0] 	TUSER_S;
    assign 				TUSER_S = AXIS_TUSER[S_BITS:1]
    logic [6:0] 		TUSER_Q;
    assign 				TUSER_Q = AXIS_TUSER[S_BITS+7:S_BITS+1]
    logic 				new_W;
    assign 				new_W = AXIS_TUSER[0];
  
  
    always_ff @(posedge clk) begin
		
		if (reset) begin
			row_count <= 0;
			col_count <= 0;

			S <= 0;
			B <= 0;
			Q <= 0;
			
			for (int i = 0; i < K; i++) begin
			for (int j = 0; i < K; j++) begin
				K[i][j] <= 0; 
			end
			end
			
			for (int i = 0; i < R; i++) begin
			for (int j = 0; j < C; j++) begin
				X[i][j] <= 0;
			end
			end
		
		end else if (AXIS_TVALID && AXIS_TREADY) begin

			if ((state == IDLE_State && new_W) || (state == W_state)) begin

				state <= W_state;
				W_reg[row_count][col_count] <= AXIS_TData;

				if (row_count == K-1 && col_count == K-1) begin
					state <= B_state;
					row_count <= 0;
					col_count <= 0;
				end else if (col_count == K-1) begin
					row_count++;
					col_count <= 0;
				end else
					col_count++;

				if (row_count == 0 && col_count == 0 && new_W) begin
					S <= TUSER_S;
					Q <= TUSER_Q;
				end
			end
			
			//Technically !new_W is redundant
			else if ((state == IDLE_State && !new_W) || (state == X_state)) begin
				state <= X_state;
				X_reg[row_count][col_count] <= AXIS_TData;
				if (row_count == R-1 && col_count == C-1) begin
					state <= DONE_state;
					row_count <= 0;
					col_count <= 0;
				end else if (col_count == C-1) begin
					row_count++;
					col_count <= 0;
				end else
					col_count++;      
			end

			else if (state == B_state) begin
				state <= X_state;
				B_reg[row_count][col_count] <= AXIS_TData;
			end
		
			
		end
		
		
	end
	
	
	
endmodule
