
`timescale 1ns/1ps

module tb_i2c_byte_control;

    // BYTE-LEVEL COMMANDS
    localparam [1:0] C_START = 2'b00;
    localparam [1:0] C_WRITE = 2'b01;
    localparam [1:0] C_READ  = 2'b10;
    localparam [1:0] C_STOP  = 2'b11;

    // STIMULUS
    reg clk;
    reg reset;
    reg mon_en;

    reg [15:0] div;

    reg [1:0] bcmd;
    reg bgo;
    reg [7:0] btx;
    reg back_in;

    // INTERCONNECTION SIGNALS
    wire tick;

    wire bit_busy;
    wire bit_done;
    wire bit_read;
    wire bit_go;
    wire bit_write;

    wire [1:0] bit_cmd;

    wire scl_oe;
    wire sda_oe;

    wire bbusy;
    wire bdone;
    wire back_out;

    wire [7:0] brx;

    // FAKE SLAVE
    reg slave_reading;
    reg slave_ack_en;

    reg [7:0] slave_byte;
    reg [7:0] slave_rx;

    integer bit_idx;

    reg skip_fall;
    reg master_ack_seen;

    // SLAVE SDA CONTROL
    wire slave_pull =
        slave_reading
        ? ((bit_idx < 8) ? ~slave_byte[7-bit_idx] : 1'b0)
        : ((bit_idx == 8) ? slave_ack_en : 1'b0);

    // OPEN-DRAIN BUS
    wire scl = scl_oe ? 1'b0 : 1'b1;

    wire sda = (sda_oe | slave_pull) ? 1'b0 : 1'b1;

    // TICK GENERATOR
    i2c_clktick_gen u_tick (
        .clk(clk),
        .reset(reset),
        .en(bit_busy),
        .div(div),
        .tick(tick)
    );

    // BIT CONTROLLER
    i2c_bit_ctrl u_bit (
        .clk(clk),
        .reset(reset),
        .tick(tick),

        .cmd(bit_cmd),
        .cmd_go(bit_go),
        .wr_bit(bit_write),
        .sda_in(sda),

        .busy(bit_busy),
        .done(bit_done),
        .rd_bit(bit_read),

        .scl_oe(scl_oe),
        .sda_oe(sda_oe)
    );

    // BYTE CONTROLLER
    i2c_byte_control u_byte (
        .clk(clk),
        .reset(reset),

        .cmd(bcmd),
        .cmd_go(bgo),
        .tx_data(btx),
        .ack_in(back_in),

        .busy(bbusy),
        .done(bdone),
        .rx_data(brx),
        .ack_out(back_out),

        .bit_done(bit_done),
        .bit_read(bit_read),

        .bit_cmd(bit_cmd),
        .bit_go(bit_go),
        .bit_write(bit_write)
    );

    // 100 MHz CLOCK
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // MONITOR COUNTERS
    integer start_cnt;
    integer stop_cnt;
    integer errors;

    // START DETECTION
    always @(negedge sda) begin

        if (mon_en && scl) begin

            start_cnt = start_cnt + 1;
            bit_idx = 0;
            skip_fall = 1'b1;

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

    // SLAVE SAMPLES MASTER DATA
    always @(posedge scl) begin

        if (mon_en) begin

            if (!slave_reading && bit_idx < 8)
                slave_rx = {slave_rx[6:0], sda};

            if (slave_reading && bit_idx == 8)
                master_ack_seen = sda;

        end

    end

    // BIT COUNTER
    always @(negedge scl) begin

        if (mon_en) begin

            if (skip_fall)
                skip_fall = 1'b0;

            else if (bit_idx == 8)
                bit_idx = 0;

            else
                bit_idx = bit_idx + 1;

        end

    end

    // BYTE COMMAND TASK
    task run_cmd(
        input [1:0] c,
        input [7:0] d,
        input a
    );

    begin

        @(posedge clk);

        bcmd <= c;
        btx <= d;
        back_in <= a;
        bgo <= 1'b1;

        @(posedge clk);

        bgo <= 1'b0;

        @(posedge bdone);

        repeat (4) @(posedge clk);

    end

    endtask

    initial begin

        // INITIALIZATION
        reset = 1'b1;
        mon_en = 1'b0;

        div = 16'd4;

        bcmd = C_START;
        bgo = 1'b0;
        btx = 8'h00;
        back_in = 1'b0;

        slave_reading = 1'b0;
        slave_ack_en = 1'b1;

        slave_byte = 8'h00;
        slave_rx = 8'h00;

        bit_idx = 0;
        skip_fall = 1'b0;

        master_ack_seen = 1'bx;

        start_cnt = 0;
        stop_cnt = 0;
        errors = 0;

        // RESET SEQUENCE
        repeat (4) @(posedge clk);

        reset <= 1'b0;

        repeat (4) @(posedge clk);

        mon_en = 1'b1;

        // --------------------------------
        // TEST 1: START + WRITE A5 + ACK
        // --------------------------------

        run_cmd(C_START, 8'h00, 1'b0);

        slave_ack_en = 1'b1;

        run_cmd(C_WRITE, 8'hA5, 1'b0);

        $display(
            "WRITE A5 (slave ACKs): ack_out=%b slave_rx=%h",
            back_out, slave_rx
        );

        if (slave_rx !== 8'hA5) begin

            $display("FAIL: slave got %h, expected A5", slave_rx);
            errors = errors + 1;

        end

        if (back_out !== 1'b0) begin

            $display("FAIL: ack_out=%b, expected 0", back_out);
            errors = errors + 1;

        end

        // --------------------------------
        // TEST 2: WRITE 3C + NACK
        // --------------------------------

        slave_ack_en = 1'b0;

        run_cmd(C_WRITE, 8'h3C, 1'b0);

        $display(
            "WRITE 3C (slave NACKs): ack_out=%b slave_rx=%h",
            back_out, slave_rx
        );

        if (slave_rx !== 8'h3C) begin

            $display("FAIL: slave got %h, expected 3C", slave_rx);
            errors = errors + 1;

        end

        if (back_out !== 1'b1) begin

            $display("FAIL: ack_out=%b, expected 1", back_out);
            errors = errors + 1;

        end

        // --------------------------------
        // TEST 3: REPEATED START + READ 5A
        // MASTER ACK
        // --------------------------------

        run_cmd(C_START, 8'h00, 1'b0);

        slave_byte = 8'h5A;
        slave_reading = 1'b1;

        run_cmd(C_READ, 8'h00, 1'b0);

        $display(
            "READ 5A (master ACKs): rx_data=%h ack_on_bus=%b",
            brx, master_ack_seen
        );

        if (brx !== 8'h5A) begin

            $display("FAIL: rx_data=%h, expected 5A", brx);
            errors = errors + 1;

        end

        if (master_ack_seen !== 1'b0) begin

            $display("FAIL: ACK bit=%b, expected 0", master_ack_seen);
            errors = errors + 1;

        end

        // --------------------------------
        // TEST 4: READ C3 + MASTER NACK
        // --------------------------------

        slave_byte = 8'hC3;

        run_cmd(C_READ, 8'h00, 1'b1);

        $display(
            "READ C3 (master NACKs): rx_data=%h ack_on_bus=%b",
            brx, master_ack_seen
        );

        if (brx !== 8'hC3) begin

            $display("FAIL: rx_data=%h, expected C3", brx);
            errors = errors + 1;

        end

        if (master_ack_seen !== 1'b1) begin

            $display("FAIL: ACK bit=%b, expected 1", master_ack_seen);
            errors = errors + 1;

        end

        // --------------------------------
        // TEST 5: STOP
        // --------------------------------

        slave_reading = 1'b0;

        run_cmd(C_STOP, 8'h00, 1'b0);

        repeat (5) @(posedge clk);

        // --------------------------------
        // FINAL CHECKS
        // --------------------------------

        $display("--------------------------------");
        $display("STARTs = %0d", start_cnt);
        $display("STOPs  = %0d", stop_cnt);
        $display("--------------------------------");

        if (start_cnt !== 2) begin

            $display("FAIL: START count=%0d, expected 2", start_cnt);
            errors = errors + 1;

        end

        if (stop_cnt !== 1) begin

            $display("FAIL: STOP count=%0d, expected 1", stop_cnt);
            errors = errors + 1;

        end

        if (errors == 0)
            $display("PASS: all byte-controller checks passed");

        else
            $display("FAIL: %0d error(s)", errors);

        $display("--------------------------------");

        $finish;

    end

    // WATCHDOG
    initial begin

        #300000;

        $display("TIMEOUT: simulation hung");

        $finish;

    end

endmodule
