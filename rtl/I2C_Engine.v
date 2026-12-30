module i2c_engine(
    input clk,
    input reset,
    
    input [1:0]cmd,
    input cmd_go,
    input [7:0]tx_data,
    input ack_in,
    input [15:0]div,

    output busy,
    output done,
    output [7:0]rx_data,
    output ack_out,

    input sda_in,
    output scl_oe,
    output sda_oe
);

wire tick;
wire bit_busy;
wire [1:0] bit_cmd;
wire bit_go;
wire bit_done;
wire bit_read;
wire bit_write;

i2c_clktick_gen u_tick(
    .clk(clk),
    .reset(reset),
    .en(bit_busy),
    .div(div),
    .tick(tick)
);

i2c_bit_ctrl u_bit(
    .clk(clk),
    .reset(reset),
    .tick(tick),
    .cmd(bit_cmd),
    .cmd_go(bit_go),
    .wr_bit(bit_write),
    .sda_in(sda_in),
    .busy(bit_busy),
    .done(bit_done),
    .rd_bit(bit_read),
    .scl_oe(scl_oe),
    .sda_oe(sda_oe)
);

i2c_byte_control u_byte(
    .clk(clk),
    .reset(reset),
    .cmd(cmd),
    .cmd_go(cmd_go),
    .tx_data(tx_data),
    .ack_in(ack_in),
    .busy(busy),
    .done(done),
    .rx_data(rx_data),
    .ack_out(ack_out),
    .bit_done(bit_done),
    .bit_read(bit_read),
    .bit_cmd(bit_cmd),
    .bit_go(bit_go),
    .bit_write(bit_write)
);

endmodule
