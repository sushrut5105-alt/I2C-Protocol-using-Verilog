
module i2c_regs(
    input clk,
    input reset,

    // CPU BUS INTERFACE
    input [3:0] addr,
    input [31:0] wdata,
    input we,
    input read_en,
    output reg [31:0] rdata,

    // I2C ENGINE INTERFACE
    output reg [1:0] cmd,
    output reg cmd_go,
    output reg [7:0] tx_data,
    output reg ack_in,
    output reg [15:0] div,

    input busy,
    input done,
    input [7:0] rx_data,
    input ack_out,

    // INTERRUPT
    output irq
);
    // REGISTER ADDRESSES
    localparam CTRL_ADDR   = 4'h0;
    localparam DIV_ADDR    = 4'h1;
    localparam TXDATA_ADDR = 4'h2;
    localparam CMD_ADDR    = 4'h3;
    localparam STATUS_ADDR = 4'h4;
    localparam RXDATA_ADDR = 4'h5;

    // INTERNAL REGISTERS
    reg irq_en;
    reg done_sticky;
    reg nack_sticky;
    reg error_sticky;
    reg rx_valid;

    reg cmd_pending;
    reg [1:0] active_cmd;

    wire status_busy;
    // Busy race protection
    assign status_busy = busy | cmd_pending;
    // Interrupt on received data
    assign irq = irq_en & rx_valid;

    always @(posedge clk) begin
        if (reset) begin
            irq_en       <= 1'b0;
            div          <= 16'd249;
            tx_data      <= 8'd0;

            cmd          <= 2'b00;
            cmd_go       <= 1'b0;
            ack_in       <= 1'b0;

            active_cmd   <= 2'b00;
            cmd_pending  <= 1'b0;

            done_sticky  <= 1'b0;
            nack_sticky  <= 1'b0;
            error_sticky <= 1'b0;
            rx_valid     <= 1'b0;
        end
        else begin
            // Default command pulse
            cmd_go <= 1'b0;
            // Clear pending when engine accepts command
            if (cmd_pending && (busy || done))
                cmd_pending <= 1'b0;
            // CPU WRITE OPERATIONS
            if (we) begin
                case (addr)
                    CTRL_ADDR: begin
                        irq_en <= wdata[0];
                    end
                    DIV_ADDR: begin
                        div <= wdata[15:0];
                    end
                    TXDATA_ADDR: begin
                        tx_data <= wdata[7:0];
                    end
                    CMD_ADDR: begin
                        if (!status_busy) begin

                            cmd <= wdata[1:0];
                            ack_in <= wdata[2];

                            active_cmd <= wdata[1:0];

                            cmd_go <= 1'b1;
                            cmd_pending <= 1'b1;
                        end
                    end

                    default: begin
                    end
                endcase
            end

            // ERROR FLAG:
            // Command attempted while engine is busy.
            if (we && (addr == CMD_ADDR) && status_busy)
                error_sticky <= 1'b1;

            else if (we && (addr == STATUS_ADDR) && wdata[3])
                error_sticky <= 1'b0;

            // DONE FLAG: hardware set has priority.
            if (done)
                done_sticky <= 1'b1;

            else if (we && (addr == STATUS_ADDR) && wdata[1])
                done_sticky <= 1'b0;

            // NACK FLAG: valid after WRITE completion.
            if (done && (active_cmd == 2'b01) && ack_out)
                nack_sticky <= 1'b1;

            else if (we && (addr == STATUS_ADDR) && wdata[2])
                nack_sticky <= 1'b0;
            // RX VALID FLAG:
            // Set when READ command completes.
            // Reading RXDATA clears it.
            if (done && (active_cmd == 2'b10))
                rx_valid <= 1'b1;

            else if (read_en && (addr == RXDATA_ADDR))
                rx_valid <= 1'b0;

        end
    end

    always @(*) begin

        rdata = 32'b0;

        case (addr)

            CTRL_ADDR: begin
                rdata[0] = irq_en;
            end

            DIV_ADDR: begin
                rdata[15:0] = div;
            end

            TXDATA_ADDR: begin
                rdata[7:0] = tx_data;
            end

            STATUS_ADDR: begin
                rdata[0] = status_busy;
                rdata[1] = done_sticky;
                rdata[2] = nack_sticky;
                rdata[3] = error_sticky;
                rdata[4] = rx_valid;
            end

            RXDATA_ADDR: begin
                rdata[7:0] = rx_data;
            end

            default: begin
                rdata = 32'b0;
            end
        endcase
    end

endmodule