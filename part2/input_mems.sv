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

  	memory #(
        .WIDTH(WIDTH),
        .SIZE(R*C)
    ) X (
        .data_in(AXIS_TDATA),
        .data_out(X_data),
        .addr(X_addr),
        .clk(clk),
        .wr_en(X_wr_en)
    );

    memory #(
        .WIDTH(WIDTH),
        .SIZE(K*K)
    ) W (
        .data_in(AXIS_TDATA),
        .data_out(W_data),
        .addr(W_addr),
        .clk(clk),
        .wr_en(W_wr_en)
    );

  	typedef enum logic [2:0] {
		IDLE_state,
      	W_state,
      	B_state,
      	X_state,
      	Inputs_loaded_state
    } state_t;

// REGISTERS BELOW

  	state_t state;

    logic [S_BITS-1:0] S_reg;
	logic signed [WIDTH-1:0] B_reg;
	logic [6:0] Q_reg;

    assign S = S_reg;
    assign B = B_reg;
    assign Q = Q_reg;

    //fix the 32:0 to something that scales with some parameter or something
    logic [31:0] row_count;
    logic [31:0] col_count;

// SIGNALS BELOW

    logic [S_BITS-1:0] 	TUSER_S;
    assign 				TUSER_S = AXIS_TUSER[S_BITS:1];
    logic [6:0] 		TUSER_Q;
    assign 				TUSER_Q = AXIS_TUSER[S_BITS+7:S_BITS+1];
    logic 				new_W;
    assign 				new_W = AXIS_TUSER[0];
  
    logic [X_ADDR_BITS-1:0] X_addr;
    logic [W_ADDR_BITS-1:0] W_addr;

    logic X_wr_en;
    logic W_wr_en;


    always_comb begin			 //FSM

        W_wr_en = 0;	//default assignment
        X_wr_en = 0;
		W_addr = 0;
		X_addr = 0;
	  		case (state) 
                IDLE_state: begin	//// idle state wait for first incoming value
					if (AXIS_TVALID && AXIS_TREADY)	begin //handshake occur
                   		if(new_W) begin	  // check for new_W 
                        	W_wr_en = 1;   //enable write for w
                        	W_addr = 0;
                    end else begin		  // if no new_w enable write for x
                        	X_wr_en = 1;
                        	X_addr = 0;
                    end
                end
			end
                W_state: begin	  //W state = loads the weight matrix
                    
                    W_addr = row_count * K + col_count;	   //calculates w memory address dont care if handshake occur
					if (AXIS_TVALID && AXIS_TREADY) 	   //handshake occur write enable for W
						W_wr_en = 1;
                end
                B_state:begin
					W_wr_en = 0;
					X_wr_en = 0;//no memory write when bias load
				
				end 
				
                X_state: begin 	
                    X_addr = row_count * C + col_count;	   //calculates the x memory address dont care about if whether a handshake occurs.
					if (AXIS_TVALID && AXIS_TREADY)		  //handshake occur then write enable for X
						X_wr_en = 1;					
                end
                Inputs_loaded_state: begin 		  //
                    X_addr = X_read_addr;
                    W_addr = W_read_addr;
                end
            endcase
        end

    always_ff @(posedge clk) begin
		
		if (reset) begin
			row_count <= 0;
			col_count <= 0;

            state <= IDLE_state;

            inputs_loaded <= 0;

			S_reg <= 0;
			B_reg <= 0;
			Q_reg <= 0;

            AXIS_TREADY <= 1;

		end else if (AXIS_TVALID && AXIS_TREADY) begin

			if ((state == IDLE_state && new_W) || (state == W_state)) begin

				state <= W_state;

				if (row_count == K-1 && col_count == K-1) begin	   //check if it the final weight W[K-1][K-1] Both has to be the same
					state <= B_state;
					row_count <= 0;
					col_count <= 0;
				end else if (col_count == K-1) begin	//check if it the last column of that row if it is then reset col and increment row count
					row_count <= row_count + 1;
					col_count <= 0;
				end else
					col_count <= col_count + 1;

				if (state == IDLE_state && new_W) begin
					S_reg <= TUSER_S;
					Q_reg <= TUSER_Q;
				end
			end
			
			//Technically !new_W is redundant
			else if ((state == IDLE_state && !new_W) || (state == X_state)) begin	  //perserve the old w while loading new x

				state <= X_state;
				
				if (row_count == R-1 && col_count == C-1) begin	  
					state <= Inputs_loaded_state;
                    inputs_loaded <= 1;
                    AXIS_TREADY <= 0;
					row_count <= 0;
					col_count <= 0;
				end else if (col_count == C-1) begin
					row_count <= row_count + 1;
					col_count <= 0;
				end else
					col_count <= col_count +1;    
			end

			else if (state == B_state) begin
				state <= X_state;
				B_reg <= AXIS_TDATA;
			end
		
		//!AXIS is redundant but for clarity ig
        end else if (!AXIS_TREADY && state == Inputs_loaded_state) begin
            
            if (compute_finished) begin
                state <= IDLE_state;
                inputs_loaded <= 0;

                AXIS_TREADY <= 1;
            end
        end
	end 
	
endmodule
