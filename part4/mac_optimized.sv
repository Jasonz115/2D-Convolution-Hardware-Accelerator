module mac_optimized #(
    parameter WIDTH = 16,
    parameter ACCW = 48,
    parameter K,
    localparam ADDER_LEVELS = $clog2(K*K),
    localparam ADDER_REGISTER_COUNT = 2**ADDER_LEVELS
)(
    input signed [WIDTH-1:0] init_value,
    input signed [WIDTH-1:0] input0 [K*K], input1 [K*K],
    input [6:0] Q,
    output logic signed [WIDTH-1:0] out,
    output logic output_valid,
    input clk, reset, init_acc, input_valid
);

    logic signed [ACCW-1:0] ADDER_REG
        [0:ADDER_REGISTER_COUNT-1] [0:ADDER_LEVELS];

    logic [6:0] Q_reg [0:ADDER_LEVELS];

    logic signed [WIDTH-1:0] BIAS [0:ADDER_LEVELS];

    logic input_valid_reg [0:ADDER_LEVELS];

    // Multiplier followed by plain registers for retiming
    // No reset or enable
    logic signed [2*WIDTH-1:0] p0 [0:K*K-1],
                               p1 [0:K*K-1],
                               p2 [0:K*K-1];

    always_ff @(posedge clk) begin
        for (int j = 0; j < K*K; j++) begin
            p0[j] <= input0[j] * input1[j];
            p1[j] <= p0[j];
            p2[j] <= p1[j];
        end
    end

    // Delay bias, Q and valid by the same 3 cycles
    logic signed [WIDTH-1:0] bias_d [0:2];
    logic [6:0] Q_d [0:2];
    logic [2:0] valid_d;

    always_ff @(posedge clk) begin
        bias_d[0] <= init_value;
        bias_d[1] <= bias_d[0];
        bias_d[2] <= bias_d[1];

        Q_d[0] <= Q;
        Q_d[1] <= Q_d[0];
        Q_d[2] <= Q_d[1];
    end

    always_ff @(posedge clk) begin
        if (reset)
            valid_d <= '0;
        else
            valid_d <= {valid_d[1:0], init_acc && input_valid};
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

            if (valid_d[2]) begin

                for (int j = 0; j < K*K; j++) begin
                    ADDER_REG[j][0] <= p2[j];
                end

                BIAS[0] <= bias_d[2];
                Q_reg[0] <= Q_d[2];
                input_valid_reg[0] <= 1'b1;

            end else begin

                for (int j = 0; j < ADDER_REGISTER_COUNT; j++) begin
                    ADDER_REG[j][0] <= 0;
                end

                BIAS[0] <= 0;
                Q_reg[0] <= 0;
                input_valid_reg[0] <= 1'b0;

            end

            // Pipelined reduction tree calculation
            for (int i = 1; i <= ADDER_LEVELS; i++) begin

                for (int j = 0; j < ADDER_REGISTER_COUNT >> i; j++) begin
                    ADDER_REG[j][i] <= ADDER_REG[2*j][i-1]
                                     + ADDER_REG[2*j+1][i-1];
                end

                BIAS[i] <= BIAS[i-1];
                Q_reg[i] <= Q_reg[i-1];
                input_valid_reg[i] <= input_valid_reg[i-1];

            end
        end
    end

    logic signed [ACCW-1:0] shifted_value;

    always_comb begin
        shifted_value =
            (BIAS[ADDER_LEVELS] + ADDER_REG[0][ADDER_LEVELS])
            >>> Q_reg[ADDER_LEVELS];
    end

    localparam signed [ACCW-1:0] MAXOUT =
        (1 <<< (WIDTH-1)) - 1;

    localparam signed [ACCW-1:0] MINOUT =
        -(1 <<< (WIDTH-1));

    // Shift and saturation
    always_comb begin
        if (shifted_value > MAXOUT)
            out = MAXOUT;
        else if (shifted_value < MINOUT)
            out = MINOUT;
        else
            out = shifted_value;
    end

    always_comb begin
        output_valid = input_valid_reg[ADDER_LEVELS];
    end

endmodule
