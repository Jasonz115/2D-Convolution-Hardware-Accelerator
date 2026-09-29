module mac_pipe #(
    parameter WIDTH = 16,
    parameter ACCW = 48
    )(
    input signed [WIDTH-1:0] input0, input1, init_value,
    input [6:0] Q,
    output logic signed [WIDTH-1:0] out,
    input clk, reset, init_acc, input_valid
);





endmodule