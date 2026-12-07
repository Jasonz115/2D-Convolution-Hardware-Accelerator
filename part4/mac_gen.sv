module mac_gen #(
    parameter WIDTH = 16,
	parameter ACCW = 48,
	parameter K = 5,
    parameter R = 15,
    parameter C = 13,
    parameter S = 1,
    localparam Rout = (R-K)/((S > 0) === 1'b1 ? S : 1) + 1,
    localparam Cout = (C-K)/((S > 0) === 1'b1 ? S : 1) + 1
)(
    input signed [WIDTH-1:0] init_value,
    input signed [WIDTH-1:0] input0 [R*C], input1 [K*K],
    input [6:0] Q,
    output logic signed [WIDTH-1:0] out[0:Rout*Cout-1],
    output logic output_valid[0:Rout*Cout-1],
    input clk, reset, init_acc, input_valid
);

    genvar i, j, m, n;
    generate
        for (i = 0; i < Rout; i++) begin: row_loop
            for (j = 0; j < Cout; j++) begin: col_loop

                logic signed [WIDTH-1:0] input0_local [K*K];

                // wire the K x K window at output position (i, j)
                for (m = 0; m < K; m++) begin: win_row
                    for (n = 0; n < K; n++) begin: win_col
                        assign input0_local[m*K + n] = input0[(i*S + m)*C + (j*S + n)];
                    end
                end

                mac_optimized #(
                    .WIDTH(WIDTH),
                    .ACCW(ACCW),
                    .K(K)
                ) bigmac (
                    .init_value(init_value),
                    .input0(input0_local),
                    .input1(input1),
                    .Q(Q),
                    .out(out[i*Cout + j]),
                    .output_valid(output_valid[i*Cout + j]),
                    .clk(clk),
                    .reset(reset),
                    .init_acc(init_acc),
                    .input_valid(input_valid)
                );
            end    
        end          
    endgenerate
endmodule
