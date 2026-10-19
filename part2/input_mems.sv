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



