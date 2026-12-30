
module i2c_byte_control(
    input clk,
    input reset,

    // UPPER (TO REGISTER)
    input [1:0] cmd,
    input cmd_go,
    input [7:0] tx_data,
    input ack_in,
    output reg busy,
    output reg done,
    output reg [7:0] rx_data,
    output reg ack_out,

    // LOWER (TO BIT CONTROLLER)
    input bit_done,
    input bit_read,
    output reg [1:0] bit_cmd,
    output reg bit_go,
    output reg bit_write
);

    // BYTE-LEVEL FSM STATES
    localparam IDLE          = 4'd0;
    localparam START_REQ     = 4'd1;
    localparam START_WAIT    = 4'd2;
    localparam WRITE_REQ     = 4'd3;
    localparam WRITE_WAIT    = 4'd4;
    localparam WRITE_ACK_REQ = 4'd5;
    localparam WRITE_ACK_WAIT= 4'd6;
    localparam READ_REQ      = 4'd7;
    localparam READ_WAIT     = 4'd8;
    localparam READ_ACK_REQ  = 4'd9;
    localparam READ_ACK_WAIT = 4'd10;
    localparam STOP_REQ      = 4'd11;
    localparam STOP_WAIT     = 4'd12;

    // BYTE-LEVEL COMMANDS
    localparam START      = 2'b00;
    localparam WRITE_BYTE = 2'b01;
    localparam READ_BYTE  = 2'b10;
    localparam STOP       = 2'b11;

    // BIT-LEVEL COMMANDS
    localparam BIT_START = 2'b00;
    localparam BIT_WRITE = 2'b01;
    localparam BIT_READ  = 2'b10;
    localparam BIT_STOP  = 2'b11;

    reg [3:0] state;
    reg [2:0] ctr;
    reg [7:0] shift_reg;
    reg ack_latched;

    always @(posedge clk) begin

        if (reset) begin
            state       <= IDLE;
            ctr         <= 3'd0;
            shift_reg   <= 8'd0;
            ack_latched <= 1'b0;

            busy        <= 1'b0;
            done        <= 1'b0;
            rx_data     <= 8'd0;
            ack_out     <= 1'b0;

            bit_cmd     <= BIT_START;
            bit_go      <= 1'b0;
            bit_write   <= 1'b0;
        end

        else begin
            // Default pulse signals
            bit_go <= 1'b0;
            done   <= 1'b0;

            case (state)

                IDLE: begin
                    busy <= 1'b0;

                    if (cmd_go) begin
                        ack_latched <= ack_in;
                        ctr <= 3'd0;
                        busy <= 1'b1;

                        case (cmd)

                            START: begin
                                state <= START_REQ;
                            end

                            WRITE_BYTE: begin
                                shift_reg <= tx_data;
                                state <= WRITE_REQ;
                            end

                            READ_BYTE: begin
                                shift_reg <= 8'd0;
                                state <= READ_REQ;
                            end

                            STOP: begin
                                state <= STOP_REQ;
                            end

                            default: begin
                                busy <= 1'b0;
                                state <= IDLE;
                            end

                        endcase
                    end
                end

                // START CONDITION
                START_REQ: begin
                    bit_cmd <= BIT_START;
                    bit_go  <= 1'b1;
                    state   <= START_WAIT;
                end

                START_WAIT: begin
                    if (bit_done) begin
                        done  <= 1'b1;
                        busy  <= 1'b0;
                        state <= IDLE;
                    end
                end

                // WRITE 8 DATA BITS
                WRITE_REQ: begin
                    bit_cmd   <= BIT_WRITE;
                    bit_write <= shift_reg[7];
                    bit_go    <= 1'b1;
                    state     <= WRITE_WAIT;
                end

                WRITE_WAIT: begin
                    if (bit_done) begin
                        shift_reg <= {shift_reg[6:0], 1'b0};
                        ctr <= ctr + 1'b1;

                        if (ctr == 3'd7)
                            state <= WRITE_ACK_REQ;
                        else
                            state <= WRITE_REQ;
                    end
                end

                // RECEIVE SLAVE ACK/NACK
                WRITE_ACK_REQ: begin
                    bit_cmd <= BIT_READ;
                    bit_go  <= 1'b1;
                    state   <= WRITE_ACK_WAIT;
                end

                WRITE_ACK_WAIT: begin
                    if (bit_done) begin
                        ack_out <= bit_read;
                        done    <= 1'b1;
                        busy    <= 1'b0;
                        state   <= IDLE;
                    end
                end

                // READ 8 DATA BITS
                READ_REQ: begin
                    bit_cmd <= BIT_READ;
                    bit_go  <= 1'b1;
                    state   <= READ_WAIT;
                end

                READ_WAIT: begin
                    if (bit_done) begin
                        shift_reg <= {shift_reg[6:0], bit_read};
                        ctr <= ctr + 1'b1;

                        if (ctr == 3'd7)
                            state <= READ_ACK_REQ;
                        else
                            state <= READ_REQ;
                    end
                end

                // SEND MASTER ACK/NACK
                READ_ACK_REQ: begin
                    bit_cmd   <= BIT_WRITE;
                    bit_write <= ack_latched;
                    bit_go    <= 1'b1;
                    state     <= READ_ACK_WAIT;
                end

                READ_ACK_WAIT: begin
                    if (bit_done) begin
                        rx_data <= shift_reg;
                        done    <= 1'b1;
                        busy    <= 1'b0;
                        state   <= IDLE;
                    end
                end

                // STOP CONDITION
                STOP_REQ: begin
                    bit_cmd <= BIT_STOP;
                    bit_go  <= 1'b1;
                    state   <= STOP_WAIT;
                end

                STOP_WAIT: begin
                    if (bit_done) begin
                        done  <= 1'b1;
                        busy  <= 1'b0;
                        state <= IDLE;
                    end
                end

                default: begin
                    state <= IDLE;
                    busy  <= 1'b0;
                end

            endcase
        end
    end

endmodule
