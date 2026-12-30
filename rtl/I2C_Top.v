
module i2c_top(
    // SYSTEM
    input clk,
    input reset,
    // CPU BUS
    input [3:0] address,
    input [31:0] wdata,
    input wen,
    input read_en,
    output [31:0] rdata,
    output irq,
    // I2C PINS
    inout sda,
    inout scl
);
    // REGISTER-ENGINE CONNECTIONS
    wire [1:0] cmd;
    wire cmd_go;
    wire [7:0] tx_data;
    wire ack_in;
    wire [15:0] div;

    wire busy;
    wire done;
    wire [7:0] rx_data;
    wire ack_out;
    // PIN CONTROL
    wire sda_oe;
    wire scl_oe;
    wire sda_in;
    // REGISTER BLOCK
    i2c_regs u_regs (
        .clk(clk),
        .reset(reset),

        .addr(address),
        .wdata(wdata),
        .we(wen),
        .read_en(read_en),
        .rdata(rdata),

        .cmd(cmd),
        .cmd_go(cmd_go),
        .tx_data(tx_data),
        .ack_in(ack_in),
        .div(div),

        .busy(busy),
        .done(done),
        .rx_data(rx_data),
        .ack_out(ack_out),

        .irq(irq)
    );
    // I2C ENGINE
    i2c_engine u_engine (
        .clk(clk),
        .reset(reset),

        .cmd(cmd),
        .cmd_go(cmd_go),
        .tx_data(tx_data),
        .ack_in(ack_in),
        .div(div),

        .busy(busy),
        .done(done),
        .rx_data(rx_data),
        .ack_out(ack_out),

        .sda_in(sda_in),
        .scl_oe(scl_oe),
        .sda_oe(sda_oe)
    );

    assign sda = sda_oe ? 1'b0 : 1'bz;

    assign scl = scl_oe ? 1'b0 : 1'bz;

    assign sda_in = sda;

endmodule
