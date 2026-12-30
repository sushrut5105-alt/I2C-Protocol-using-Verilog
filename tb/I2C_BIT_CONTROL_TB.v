
`timescale 1ns/1ps

module tb_i2c_bit_ctrl;

    localparam [1:0] CMD_START = 2'b00;
    localparam [1:0] CMD_WRITE = 2'b01;
    localparam [1:0] CMD_READ  = 2'b10;
    localparam [1:0] CMD_STOP  = 2'b11;

    reg clk;
    reg reset;
    reg [15:0] div;

    reg [1:0] cmd;
    reg cmd_go;
    reg wr_bit;
    reg slave_pull;

    wire tick;
    wire busy;
    wire done;
    wire rd_bit;
    wire scl_oe;
    wire sda_oe;

    // OPEN-DRAIN BUS
    wire scl = scl_oe ? 1'b0 : 1'b1;
    wire sda = (sda_oe | slave_pull) ? 1'b0 : 1'b1;

    // TICK GENERATOR
    i2c_clktick_gen u_tick (
        .clk(clk),
        .reset(reset),
        .en(busy),
        .div(div),
        .tick(tick)
    );

    // BIT CONTROLLER
    i2c_bit_ctrl dut (
        .clk(clk),
        .reset(reset),
        .tick(tick),
        .cmd(cmd),
        .cmd_go(cmd_go),
        .wr_bit(wr_bit),
        .sda_in(sda),
        .busy(busy),
        .done(done),
        .rd_bit(rd_bit),
        .scl_oe(scl_oe),
        .sda_oe(sda_oe)
    );

    // 100 MHz CLOCK
    initial clk = 1'b0;
    always #5 clk = ~clk;

    reg mon_en;

    integer start_cnt;
    integer stop_cnt;
    integer done_cnt;
    integer errors;

    // START DETECTION
    always @(negedge sda) begin
        if (mon_en && scl) begin
            start_cnt = start_cnt + 1;
            $display("[%0t] START detected", $time);
        end
    end

    // STOP DETECTION
    always @(posedge sda) begin
        if (mon_en && scl) begin
            stop_cnt = stop_cnt + 1;
            $display("[%0t] STOP detected", $time);
        end
    end

    // SCL MONITOR
    always @(posedge scl) begin
        if (mon_en)
            $display("[%0t] SCL rising, SDA=%b", $time, sda);
    end

    // DONE COUNTER
    always @(posedge clk) begin
        if (reset)
            done_cnt = 0;
        else if (done)
            done_cnt = done_cnt + 1;
    end

    // COMMAND TASK
    task send_cmd(input [1:0] c, input b);
    begin

        @(posedge clk);

        cmd <= c;
        wr_bit <= b;
        cmd_go <= 1'b1;

        @(posedge clk);
        cmd_go <= 1'b0;

        @(posedge done);

        repeat (4) @(posedge clk);

    end
    endtask

    initial begin

        reset = 1'b1;
        div = 16'd4;

        cmd = CMD_START;
        cmd_go = 1'b0;
        wr_bit = 1'b0;

        slave_pull = 1'b0;
        mon_en = 1'b0;

        start_cnt = 0;
        stop_cnt = 0;
        done_cnt = 0;
        errors = 0;

        // RESET
        repeat (4) @(posedge clk);
        reset <= 1'b0;

        repeat (3) @(posedge clk);
        mon_en = 1'b1;

        // 1. START
        send_cmd(CMD_START, 1'b0);

        // 2. WRITE 1
        send_cmd(CMD_WRITE, 1'b1);

        // 3. WRITE 0
        send_cmd(CMD_WRITE, 1'b0);

        // 4. READ 0
        slave_pull = 1'b1;
        send_cmd(CMD_READ, 1'b0);

        if (rd_bit !== 1'b0) begin
            $display("FAIL: READ 0, got %b", rd_bit);
            errors = errors + 1;
        end

        // 5. READ 1
        slave_pull = 1'b0;
        send_cmd(CMD_READ, 1'b0);

        if (rd_bit !== 1'b1) begin
            $display("FAIL: READ 1, got %b", rd_bit);
            errors = errors + 1;
        end

        // 6. STOP
        send_cmd(CMD_STOP, 1'b0);

        repeat (5) @(posedge clk);

        // FINAL CHECKS
        if (start_cnt !== 1) begin
            $display("FAIL: START count = %0d", start_cnt);
            errors = errors + 1;
        end

        if (stop_cnt !== 1) begin
            $display("FAIL: STOP count = %0d", stop_cnt);
            errors = errors + 1;
        end

        if (done_cnt !== 6) begin
            $display("FAIL: DONE count = %0d", done_cnt);
            errors = errors + 1;
        end

        if (errors == 0)
            $display("PASS: all bit-controller checks passed");
        else
            $display("FAIL: %0d errors", errors);

        $finish;

    end

    // WATCHDOG
    initial begin
        #100000;
        $display("TIMEOUT: simulation hung");
        $finish;
    end

endmodule
