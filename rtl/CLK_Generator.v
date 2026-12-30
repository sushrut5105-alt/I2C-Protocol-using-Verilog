module i2c_clocktick_gen(
    input clk,
    input reset,
    input en,
    input [15:0] div,
    output reg tick
);

reg [15:0] counter;
reg [15:0] div_latch;
parameter [15:0] min_div = 16'd1;
wire [15:0] safe_div;

always @(posedge clk) begin
    if(reset)begin
    counter <= 16'd0;
    div_latch <= min_div;
    tick <= 1'b0;
end else if(!en) begin
    counter <= 16'd0;
    div_latch <= safe_div;
    tick <= 1'b0;
end else if(counter == div_latch) begin
    counter <= 16'd0;
    div_latch <= safe_div;
    tick <= 1'b1;
end else begin
    counter <= counter + 16'd1;
    tick <= 1'b0;
end
end

assign safe_div= (div < min_div) ? min_div : div;

endmodule
