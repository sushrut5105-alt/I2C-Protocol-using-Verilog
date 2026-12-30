
`timescale 1ns/1ps

module tb_i2c_engine;

    reg clk;
    reg reset;

    // UPPER INTERFACE
    reg [1:0] cmd;
    reg cmd_go;
    reg [7:0] tx_data;
    reg ack_in;
    reg [15:0] div;

    wire busy;
    wire done;
    wire [7:0] rx_data;
    wire ack_out;

    // I2C BUS
    tri1 sda;
    wire scl_oe;
    wire sda_oe;

    // MASTER OPEN-DRAIN SDA MODEL
    // sda_oe = 1: pull SDA LOW
    // sda_oe = 0: release SDA
    assign sda = sda_oe ? 1'b0 : 1'bz;


    // DUT
    i2c_engine dut (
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

        .sda_in(sda),
        .scl_oe(scl_oe),
        .sda_oe(sda_oe)
    );


    // CLOCK: 100 MHz
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end


    // TASK: ISSUE ONE BYTE-LEVEL COMMAND
    task issue_cmd;
        input [1:0] command;
        input [7:0] data;
        input master_ack;

        integer timeout;

        begin
            @(negedge clk);

            cmd = command;
            tx_data = data;
            ack_in = master_ack;
            cmd_go = 1'b1;

            @(negedge clk);
            cmd_go = 1'b0;

            // Wait for command completion
            timeout = 0;

            while ((done !== 1'b1) && (timeout < 20000)) begin
                @(posedge clk);
                timeout = timeout + 1;
            end

            if (done !== 1'b1) begin
                $display("FAIL: Timeout for command %b", command);
                $finish;
            end

            // Allow outputs to settle
            @(negedge clk);

            $display(
                "Command=%b | busy=%b | done=%b | rx_data=%h | ack_out=%b | time=%0t",
                command, busy, done, rx_data, ack_out, $time
            );
        end
    endtask


    // MAIN TEST
    initial begin

        reset = 1'b1;
        cmd = 2'b00;
        cmd_go = 1'b0;
        tx_data = 8'h00;
        ack_in = 1'b1;
        div = 16'd4;

        $display("----------------------------------");
        $display("       I2C ENGINE TEST START");
        $display("----------------------------------");

        // RESET
        repeat (5) @(negedge clk);
        reset = 1'b0;

        repeat (5) @(negedge clk);

        // TEST 1: START
        $display("\nTEST 1: START");
        issue_cmd(2'b00, 8'h00, 1'b1);

        // TEST 2: WRITE BYTE
        $display("\nTEST 2: WRITE 0xA5");
        issue_cmd(2'b01, 8'hA5, 1'b1);

        if (ack_out !== 1'b1) begin
            $display("FAIL: Expected NACK because no slave is connected.");
            $finish;
        end
        else begin
            $display("PASS: WRITE completed; slave NACK detected.");
        end

        // TEST 3: READ BYTE
        $display("\nTEST 3: READ BYTE");
        issue_cmd(2'b10, 8'h00, 1'b1);

        if (rx_data !== 8'hFF) begin
            $display("FAIL: Expected 0xFF, received %h", rx_data);
            $finish;
        end
        else begin
            $display("PASS: READ returned 0xFF.");
        end

        // TEST 4: STOP
        $display("\nTEST 4: STOP");
        issue_cmd(2'b11, 8'h00, 1'b1);

        $display("\n----------------------------------");
        $display("PASS: ALL ENGINE COMMANDS COMPLETED");
        $display("----------------------------------");

        $finish;
    end

endmodule
