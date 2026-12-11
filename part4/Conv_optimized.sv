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

//maximum output dimensions when S = 1
localparam MAX_ROUT = R-K+1;
localparam MAX_COUT = C-K+1;
localparam MAX_OUTPUTS = MAX_ROUT*MAX_COUT;
localparam COUNT_BITS = $clog2(MAX_OUTPUTS+1); //bits needed to count all output elements

//input_mem internal signals
logic inputs_loaded, compute_finished;

logic [S_BITS-1:0] S;
logic signed [WIDTH-1:0] B;
logic [6:0] Q;

//changed to arrays to allow access to the entire X and W matrix
logic signed [WIDTH-1:0] X_data [R*C-1:0];
logic signed [WIDTH-1:0] W_data [K*K-1:0];

//holds the corresponding X and W operands for the current window
logic signed [WIDTH-1:0] X_mac [0:K*K-1];
logic signed [WIDTH-1:0] W_mac [0:K*K-1];

//mac_optimized internal signals
logic signed [WIDTH-1:0] mac_out;
logic mac_output_valid; //indicates when a completed result is available
logic mac_input_valid;  //indicates when a new window is being issued

//stores all completed convolution results before sending them to FIFO
logic signed [WIDTH-1:0] out_reg [0:MAX_OUTPUTS-1];

//fifo_out internal signals
logic IN_AXIS_TVALID, IN_AXIS_TREADY;
logic signed [WIDTH-1:0] selected_out;

//convolution output dimension equations
logic [31:0] Rout, Cout;

//check if S is 0/X, temporarily set divisor to 1 to prevent division by zero
assign Rout = (R-K)/((S > 0) === 1'b1 ? S : 1) + 1;
assign Cout = (C-K)/((S > 0) === 1'b1 ? S : 1) + 1;

//counters used to traverse through the output matrix
logic [$clog2(MAX_ROUT+1)-1:0] out_row;
logic [$clog2(MAX_COUT+1)-1:0] out_col;

//sequential window address generation
logic [X_ADDR_BITS-1:0] row_base;    //starting address of current window row
logic [X_ADDR_BITS-1:0] col_offset;  //offset from the starting row address
logic [X_ADDR_BITS-1:0] window_base; //starting address of current window
logic [X_ADDR_BITS-1:0] row_step;    //number of addresses needed to move down S rows

assign window_base = row_base + col_offset;
assign row_step = S*C;

//counters used to keep track of the convolution process
logic [COUNT_BITS-1:0] issued_count;   //number of windows sent to MAC
logic [COUNT_BITS-1:0] received_count; //number of completed results received from MAC
logic [COUNT_BITS-1:0] write_count;    //index of current result being sent to FIFO

logic issue_done; //indicates all windows have been issued to MAC

typedef enum logic [2:0] { //reduced number of FSM states
    IDLE_STATE,
    COMPUTE,
    WRITE_FIFO,
    DONE
} state_t;

state_t state, next_state;

//input_mem instantiation
input_mems #(
    .WIDTH(WIDTH),
    .R(R),
    .K(K),
    .C(C)
) u_input_mems (
    .clk(clk),
    .reset(reset),
    .B(B),
    .Q(Q),
    .S(S),
    .inputs_loaded(inputs_loaded),
    .compute_finished(compute_finished),

    //read addresses are no longer needed since we have access to the entire matrix
    .X_read_addr({X_ADDR_BITS{1'b0}}),
    .W_read_addr({W_ADDR_BITS{1'b0}}),

    .X_data(X_data),
    .W_data(W_data),
    .AXIS_TDATA(INPUT_TDATA),   //carry input data
    .AXIS_TUSER(INPUT_TUSER),   //carry additional info
    .AXIS_TREADY(INPUT_TREADY), //ready to accept data
    .AXIS_TVALID(INPUT_TVALID)  //ensure input data is valid
);

//instead of using counters to traverse through the kernel,
//generate all K*K operand connections
genvar i, j;

generate
    for (i = 0; i < K; i++) begin: window_row
        for (j = 0; j < K; j++) begin: window_col

            //select the corresponding X elements based on current window address
            assign X_mac[i*K+j] =
                X_data[window_base + i*C + j];

            //select the corresponding kernel elements
            assign W_mac[i*K+j] =
                W_data[i*K+j];

        end
    end
endgenerate

//mac_optimized instantiation
//single MAC that processes all K*K operands in parallel
mac_optimized #(
    .WIDTH(WIDTH),
    .ACCW(ACCW),
    .K(K)
) u_mac (
    .clk(clk),
    .reset(reset),
    .init_value(B),
    .input0(X_mac), //receive all X operands for current window
    .input1(W_mac), //receive all W operands
    .Q(Q),
    .init_acc(mac_input_valid),
    .input_valid(mac_input_valid),
    .out(mac_out),
    .output_valid(mac_output_valid)
);

//issue one window every clock cycle until all windows have been issued
assign mac_input_valid =
    (state == COMPUTE) && !issue_done;

//notify input_mem that all results have been written into FIFO
assign compute_finished = (state == DONE);

always_ff @(posedge clk) begin //this block helps traverse through the output windows

    if (reset || state == IDLE_STATE) begin //reset before processing another input set

        out_row      <= '0;
        out_col      <= '0;
        row_base     <= '0;
        col_offset   <= '0;
        issued_count <= '0;
        issue_done   <= 1'b0;

    end else if (mac_input_valid) begin //determines when the counters increment

        issued_count <= issued_count + 1'b1; //increment when a window is issued

        if (out_col == Cout-1) begin //check if last output column

            if (out_row == Rout-1) begin //check if last output row

                issue_done <= 1'b1; //all convolution windows have been issued

            end else begin

                out_row    <= out_row + 1'b1;
                out_col    <= '0;

                row_base   <= row_base + row_step; //move down S rows
                col_offset <= '0; //return to first column of next row
            end

        end else begin

            out_col    <= out_col + 1'b1;
            col_offset <= col_offset + S; //move S columns to the right
        end
    end
end

always_ff @(posedge clk) begin //this block stores completed results from MAC

    if (reset || state == IDLE_STATE) begin

        received_count <= '0;

    end else if (state == COMPUTE &&
                 mac_output_valid) begin //check if completed result is valid

        out_reg[received_count] <= mac_out; //store completed result
        received_count <= received_count + 1'b1;

    end
end

//select the corresponding result to be written into FIFO
assign selected_out = out_reg[write_count];

always_ff @(posedge clk) begin //this block helps traverse through the stored results

    if (reset || state == IDLE_STATE) begin

        write_count <= '0;

    end else if (IN_AXIS_TVALID &&
                 IN_AXIS_TREADY) begin //only increment after successful handshake

        if (write_count != received_count-1) //prevent going past the last result
            write_count <= write_count + 1'b1;

    end
end

//fifo_out instantiation
fifo_out #(
    .WIDTH(WIDTH),
    .DEPTH(DEPTH)
) u_fifo_out (
    .clk(clk),
    .reset(reset),
    .IN_AXIS_TDATA(selected_out), //receive result from out_reg instead of directly from MAC
    .IN_AXIS_TVALID(IN_AXIS_TVALID),
    .IN_AXIS_TREADY(IN_AXIS_TREADY),
    .OUT_AXIS_TDATA(OUTPUT_TDATA),
    .OUT_AXIS_TVALID(OUTPUT_TVALID),
    .OUT_AXIS_TREADY(OUTPUT_TREADY)
);

always_comb begin

    next_state = state;      //default assignment
    IN_AXIS_TVALID = 1'b0;

    case (state)

        IDLE_STATE: begin //waiting for inputs_loaded to be asserted
            if (inputs_loaded)
                next_state = COMPUTE;
        end

        COMPUTE: begin //issue convolution windows and receive completed results

            //wait until all windows have been issued and final result is available
            //since there is still pipeline latency after issuing the last window
            if (issue_done && mac_output_valid &&
                received_count == issued_count-1)
                next_state = WRITE_FIFO;

        end

        WRITE_FIFO: begin //write all stored convolution results into FIFO

            IN_AXIS_TVALID = 1'b1;

            //wait for successful handshake of the last completed result
            if (IN_AXIS_TREADY &&
                write_count == received_count-1)
                next_state = DONE;

        end

        DONE: begin //notify input_mem that convolution is finished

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
