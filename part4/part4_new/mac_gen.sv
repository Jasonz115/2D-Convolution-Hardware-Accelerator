module mac_gen #(
    parameter WIDTH = 16,
	parameter ACCW = 48,
	parameter K = 5,
    parameter NUM_MACS = 5
)(
    input signed [WIDTH-1:0] init_value,
    input signed [WIDTH-1:0] input1 [0:K*K-1],
    input signed [WIDTH-1:0] input0 [0:NUM_MACS-1][0:K*K-1],
    output logic signed [WIDTH-1:0] out [0:NUM_MACS-1],
    input [6:0] Q,
    output logic output_valid [0:NUM_MACS-1],
    input clk, reset, init_acc, input_valid
);

    genvar i, k;

    generate
        for (i = 0; i < NUM_MACS; i++) begin: mac_loop
            logic signed [WIDTH-1:0] input0_local [0:K*K-1];

            for (k = 0; k < K*K; k++) begin: input_copy
                assign input0_local[k] = input0[i][k];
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
                .out(out[i]),
                .output_valid(output_valid[i]),
                .clk(clk),
                .reset(reset),
                .init_acc(init_acc),
                .input_valid(input_valid)
            );
        end
    endgenerate
endmodule