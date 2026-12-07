module input_mems #(
    parameter WIDTH = 10,
    parameter R = 15,
    parameter C = 13,
    parameter K = 7,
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
    output logic signed [WIDTH-1:0] X_data [R*C-1:0],
    input [W_ADDR_BITS-1:0] W_read_addr,
    output logic signed [WIDTH-1:0] W_data [K*K-1:0]
);

    logic [X_ADDR_BITS-1:0] X_addr;
    logic [W_ADDR_BITS-1:0] W_addr;

    logic X_wr_en;
    logic W_wr_en;

    // Single input memory with parallel access
    memory_optimized #(
        .WIDTH(WIDTH),
        .SIZE(R*C)
    ) X_mem (
        .data_in(AXIS_TDATA),
        .data_out(X_data),
        .addr(X_addr),
        .clk(clk),
        .wr_en(X_wr_en)
    );

    // Single weight memory with parallel access
    memory_optimized #(
        .WIDTH(WIDTH),
        .SIZE(K*K)
    ) W_mem (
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

    state_t state;

    // Single set of S, B, and Q registers
    logic [S_BITS-1:0] S_reg;
    logic signed [WIDTH-1:0] B_reg;
    logic [6:0] Q_reg;

    assign S = S_reg;
    assign B = B_reg;
    assign Q = Q_reg;

    // Sequential address counters
    logic [W_ADDR_BITS-1:0] W_count;
    logic [X_ADDR_BITS-1:0] X_count;

    logic [S_BITS-1:0] TUSER_S;
    assign TUSER_S = AXIS_TUSER[S_BITS:1];

    logic [6:0] TUSER_Q;
    assign TUSER_Q = AXIS_TUSER[S_BITS+7:S_BITS+1];

    logic new_W;
    assign new_W = AXIS_TUSER[0];

    // Stop accepting new inputs during computation
    assign AXIS_TREADY =
        (state != Inputs_loaded_state);

    assign inputs_loaded =
        (state == Inputs_loaded_state);

    always_comb begin

        W_wr_en = 0;
        X_wr_en = 0;
        W_addr  = 0;
        X_addr  = 0;

        case (state)

            IDLE_state: begin
                if (AXIS_TVALID && AXIS_TREADY) begin
                    if (new_W) begin
                        W_wr_en = 1;
                        W_addr  = 0;
                    end else begin
                        X_wr_en = 1;
                        X_addr  = 0;
                    end
                end
            end

            W_state: begin
                W_addr = W_count;

                if (AXIS_TVALID && AXIS_TREADY)
                    W_wr_en = 1;
            end

            B_state: begin
                W_wr_en = 0;
                X_wr_en = 0;
            end

            X_state: begin
                X_addr = X_count;

                if (AXIS_TVALID && AXIS_TREADY)
                    X_wr_en = 1;
            end

            Inputs_loaded_state: begin
                W_wr_en = 0;
                X_wr_en = 0;
            end

            default: begin
                W_wr_en = 0;
                X_wr_en = 0;
            end

        endcase
    end

    always_ff @(posedge clk) begin

        if (reset) begin

            W_count <= 0;
            X_count <= 0;

            S_reg <= '0;
            B_reg <= '0;
            Q_reg <= '0;

            state <= IDLE_state;

        end else begin

            if (AXIS_TVALID && AXIS_TREADY) begin

                if ((state == IDLE_state && new_W) ||
                    (state == W_state)) begin

                    state <= W_state;

                    if (W_count == K*K-1) begin
                        state <= B_state;
                        W_count <= 0;
                    end else begin
                        W_count <= W_count + 1;
                    end

                    if (state == IDLE_state) begin
                        S_reg <= TUSER_S;
                        Q_reg <= TUSER_Q;
                    end

                end else if (
                    (state == IDLE_state && !new_W) ||
                    (state == X_state)) begin

                    state <= X_state;

                    if (X_count == R*C-1) begin
                        state <= Inputs_loaded_state;
                        X_count <= 0;
                    end else begin
                        X_count <= X_count + 1;
                    end

                end else if (state == B_state) begin

                    state <= X_state;
                    B_reg <= AXIS_TDATA;

                end
            end

            if (state == Inputs_loaded_state &&
                compute_finished) begin

                state <= IDLE_state;

            end

        end
    end

endmodule
