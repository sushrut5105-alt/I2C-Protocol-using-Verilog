
module i2c_bit_ctrl (
    input clk,
    input reset,
    input tick,
    input[1:0]cmd,
    input cmd_go,
    input wr_bit,
    input sda_in,

    output reg busy,
    output reg done,
    output reg rd_bit,
    output reg scl_oe,
    output reg sda_oe
);
    i2c_tick_gen u_tick_gen (
    .clk   (clk),
    .reset (reset),
    .en    (en),
    .div   (div),
    .tick  (tick)
);
    // State encoding
    localparam IDLE = 1'b0;
    localparam RUN  = 1'b1;

    // Command encoding
    localparam START = 2'b00;
    localparam WRITE = 2'b01;
    localparam READ  = 2'b10;
    localparam STOP  = 2'b11;

    // Four phases: P0, P1, P2, P3
    reg state;
    reg [1:0]ctr;

    reg [1:0]cmd_latched;
    reg wr_latched;

    // Two-flop synchronizer for SDA input
    reg sda_sync1;
    reg sda_sync2;

    // Synchronous reset and control logic
    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            ctr <= 2'd0;
            cmd_latched <= START;
            wr_latched  <= 1'b0;

            busy <= 1'b0;
            done <= 1'b0;
            rd_bit <= 1'b0;

            // Release both open-drain lines
            scl_oe <= 1'b0;
            sda_oe <= 1'b0;

            sda_sync1 <= 1'b1;
            sda_sync2 <= 1'b1;
        end
        else begin
            // Synchronize SDA
            sda_sync1 <= sda_in;
            sda_sync2 <= sda_sync1;

            // Default: one-clock done pulse
            done <= 1'b0;

            case (state)

                IDLE: begin
                    busy <= 1'b0;

                    if (cmd_go) begin
                        cmd_latched <= cmd;
                        wr_latched <= wr_bit;
                        ctr <= 2'd0;

                        busy <= 1'b1;
                        state <= RUN;
                    end
                end

                RUN: begin
                    busy <= 1'b1;

                    // Phase-dependent line control
                    case (cmd_latched)

                        START: begin
                            case (ctr)
                                2'd0: begin
                                    sda_oe <= 1'b0;
                                end

                                2'd1: begin
                                    scl_oe <= 1'b0;
                                    sda_oe <= 1'b0;
                                end

                                2'd2: begin
                                    sda_oe <= 1'b1;
                                end

                                2'd3: begin
                                    scl_oe <= 1'b1;
                                    sda_oe <= 1'b1;
                                end
                            endcase
                        end

                        WRITE: begin
                            case (ctr)
                                2'd0: begin
                                    scl_oe <= 1'b1;
                                    sda_oe <= ~wr_latched;
                                end

                                2'd1: begin
                                    scl_oe <= 1'b0;
                                end

                                2'd2: begin
                                    scl_oe <= 1'b0;
                                end

                                2'd3: begin
                                    scl_oe <= 1'b1;
                                end 
                            endcase
                        end

                        READ: begin
                            sda_oe <= 1'b0;

                            case (ctr)
                                2'd0,
                                2'd3: scl_oe <= 1'b1;

                                2'd1,
                                2'd2: scl_oe <= 1'b0;
                            endcase

                            if (tick && ctr == 2'd2)
                                rd_bit <= sda_sync2;
                        end

                        STOP: begin
                            case (ctr)
                                2'd0: begin
                                    scl_oe <= 1'b1;
                                    sda_oe <= 1'b1;
                                end

                                2'd1: begin
                                    scl_oe <= 1'b0;
                                    sda_oe <= 1'b1;
                                end

                                2'd2: begin
                                    scl_oe <= 1'b0;
                                    sda_oe <= 1'b1;
                                end

                                2'd3: begin
                                    scl_oe <= 1'b0;
                                    sda_oe <= 1'b0;
                                end
                            endcase
                        end
                    endcase
                    // Advance phase only on tick
                    if (tick) begin
                        if (ctr == 2'd3) begin
                            done  <= 1'b1;
                            busy  <= 1'b0;
                            state <= IDLE;
                            ctr   <= 2'd0;

                            if (cmd_latched == STOP) begin
                                scl_oe <= 1'b0;
                                sda_oe <= 1'b0;
                            end
                        end
                        else begin
                            ctr <= ctr + 1'b1;
                        end
                    end
                end

            endcase
        end
    end

endmodule
