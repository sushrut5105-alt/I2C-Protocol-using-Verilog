`timescale 1ns/1ps

module tb_i2c_regs;

    // Register addresses (must match i2c_regs)
    localparam [7:0] A_CTRL   = 8'h00;
    localparam [7:0] A_DIV    = 8'h04;
    localparam [7:0] A_TXDATA = 8'h08;
    localparam [7:0] A_CMD    = 8'h0C;
    localparam [7:0] A_STATUS = 8'h10;
    localparam [7:0] A_RXDATA = 8'h14;

    // Byte-level command codes
    localparam [1:0] C_START = 2'b00;
    localparam [1:0] C_WRITE = 2'b01;
    localparam [1:0] C_READ  = 2'b10;
    localparam [1:0] C_STOP  = 2'b11;

    // CPU-side bus
    reg         clk, reset, mon_en;
    reg  [7:0]  address;
    reg  [31:0] wdata;
    reg         wen;
    wire [31:0] rdata;
    wire        irq;

    // Wires between i2c_regs and i2c_engine
    wire [1:0]  cmd;
    wire        cmd_go, ack_in, busy, done, ack_out;
    wire [7:0]  tx_data, rx_data;
    wire [15:0] div;

    // Pins
    wire        scl_oe, sda_oe;

    // Fake slave settings and state
    reg         slave_reading;    // 1 = master reads, slave drives data bits
    reg         slave_ack_en;     // 1 = slave ACKs a byte written to it
    reg  [7:0]  slave_byte;       // byte the slave sends on a read
    reg  [7:0]  slave_rx;         // byte the slave received on a write
    integer     bit_idx;          // SCL clocks finished in this byte (0..8)
    reg         skip_fall;        // ignore the SCL fall that ends a START
    reg         master_ack_seen;  // SDA level on the 9th clock of a read byte

    // Slave pulls SDA low to send a 0 (read) or an ACK (write)
    wire slave_pull = slave_reading
                      ? ((bit_idx < 8) ? ~slave_byte[7 - bit_idx] : 1'b0)
                      : ((bit_idx == 8) ? slave_ack_en : 1'b0);

    // Open-drain bus: low if anyone pulls, otherwise pulled high
    wire scl = scl_oe ? 1'b0 : 1'b1;
    wire sda = (sda_oe | slave_pull) ? 1'b0 : 1'b1;

    i2c_regs u_regs (
        .clk(clk), .reset(reset),
        .address(address), .wdata(wdata), .wen(wen), .rdata(rdata),
        .cmd(cmd), .cmd_go(cmd_go), .tx_data(tx_data), .ack_in(ack_in), .div(div),
        .busy(busy), .done(done), .rx_data(rx_data), .ack_out(ack_out),
        .irq(irq)
    );

    i2c_engine u_eng (
        .clk(clk), .reset(reset),
        .cmd(cmd), .cmd_go(cmd_go), .tx_data(tx_data), .ack_in(ack_in), .div(div),
        .busy(busy), .done(done), .rx_data(rx_data), .ack_out(ack_out),
        .sda_in(sda), .scl_oe(scl_oe), .sda_oe(sda_oe)
    );

    // 100 MHz clock
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Bus watching: START/STOP counting and slave bit tracking
    integer start_cnt, stop_cnt, errors;

    always @(negedge sda) if (mon_en && scl) begin   // START
        start_cnt = start_cnt + 1;
        bit_idx   = 0;
        skip_fall = 1'b1;
    end

    always @(posedge sda) if (mon_en && scl) stop_cnt = stop_cnt + 1;   // STOP

    always @(posedge scl) if (mon_en) begin
        if (!slave_reading && bit_idx < 8) slave_rx = {slave_rx[6:0], sda};
        if (slave_reading && bit_idx == 8) master_ack_seen = sda;
    end

    always @(negedge scl) if (mon_en) begin
        if (skip_fall)           skip_fall = 1'b0;
        else if (bit_idx == 8)   bit_idx = 0;
        else                     bit_idx = bit_idx + 1;
    end

    // CPU-style bus access
    reg [31:0] rd, st;

    task bus_write(input [7:0] a, input [31:0] d);
    begin
        @(posedge clk);
        address <= a; wdata <= d; wen <= 1'b1;
        @(posedge clk);
        wen <= 1'b0;
    end
    endtask

    task bus_read(input [7:0] a, output [31:0] d);
    begin
        @(posedge clk);
        address <= a;
        @(posedge clk);
        d = rdata;                 // rdata is a combinational mux of address
    end
    endtask

    // Issue a command, check busy and irq, wait for done, then clear done
    task run_cmd(input [1:0] c, input a);
    begin
        bus_write(A_CMD, {29'd0, a, c});
        bus_read(A_STATUS, st);
        if (st[0] !== 1'b1) begin
            $display("FAIL: busy not set right after the CMD write (STATUS=%h)", st);
            errors = errors + 1;
        end
        st = 32'd0;
        while (!st[1]) bus_read(A_STATUS, st);       // poll for done
        if (irq !== 1'b1) begin
            $display("FAIL: irq not set when done");
            errors = errors + 1;
        end
        bus_write(A_STATUS, 32'h2);                  // write 1 to clear done
        repeat (2) @(posedge clk);
        if (irq !== 1'b0) begin
            $display("FAIL: irq still set after clearing done");
            errors = errors + 1;
        end
    end
    endtask

    initial begin
        reset = 1'b1; mon_en = 1'b0; wen = 1'b0; address = 8'h00; wdata = 32'd0;
        slave_reading = 1'b0; slave_ack_en = 1'b1;
        slave_byte = 8'h00; slave_rx = 8'h00;
        bit_idx = 0; skip_fall = 1'b0; master_ack_seen = 1'bx;
        start_cnt = 0; stop_cnt = 0; errors = 0;

        repeat (4) @(posedge clk);
        reset <= 1'b0;
        repeat (4) @(posedge clk);
        mon_en = 1'b1;

        // 1. Reset value of DIV, then a fast divider for simulation
        bus_read(A_DIV, rd);
        $display("DIV reset value = %0d", rd);
        if (rd !== 32'd249) begin $display("FAIL: DIV reset = %0d, expected 249", rd); errors = errors + 1; end
        bus_write(A_DIV, 32'd4);
        bus_read(A_DIV, rd);
        if (rd !== 32'd4) begin $display("FAIL: DIV readback = %0d, expected 4", rd); errors = errors + 1; end

        // 2. Enable the interrupt and read it back
        bus_write(A_CTRL, 32'd1);
        bus_read(A_CTRL, rd);
        if (rd !== 32'd1) begin $display("FAIL: CTRL readback = %0d, expected 1", rd); errors = errors + 1; end

        // 3. START, then write 0xA5 and the slave ACKs
        run_cmd(C_START, 1'b0);
        slave_ack_en = 1'b1;
        bus_write(A_TXDATA, 32'hA5);
        run_cmd(C_WRITE, 1'b0);
        $display("WRITE A5 (slave ACKs)  : nack=%b slave_rx=%h", st[2], slave_rx);
        if (slave_rx !== 8'hA5) begin $display("FAIL: slave got %h, expected A5", slave_rx); errors = errors + 1; end
        if (st[2] !== 1'b0)     begin $display("FAIL: nack=%b, expected 0", st[2]);          errors = errors + 1; end

        // 4. Write 0x3C and the slave NACKs
        slave_ack_en = 1'b0;
        bus_write(A_TXDATA, 32'h3C);
        run_cmd(C_WRITE, 1'b0);
        $display("WRITE 3C (slave NACKs) : nack=%b slave_rx=%h", st[2], slave_rx);
        if (slave_rx !== 8'h3C) begin $display("FAIL: slave got %h, expected 3C", slave_rx); errors = errors + 1; end
        if (st[2] !== 1'b1)     begin $display("FAIL: nack=%b, expected 1", st[2]);          errors = errors + 1; end

        // 5. Repeated START, then read 0x5A and the master ACKs
        run_cmd(C_START, 1'b0);
        slave_byte = 8'h5A; slave_reading = 1'b1;
        run_cmd(C_READ, 1'b0);
        bus_read(A_RXDATA, rd);
        $display("READ  5A (master ACKs) : rxdata=%h ack_on_bus=%b", rd[7:0], master_ack_seen);
        if (rd[7:0] !== 8'h5A)        begin $display("FAIL: RXDATA=%h, expected 5A", rd[7:0]);            errors = errors + 1; end
        if (master_ack_seen !== 1'b0) begin $display("FAIL: ACK bit=%b, expected 0", master_ack_seen);    errors = errors + 1; end

        // 6. Read 0xC3 and the master NACKs (last byte)
        slave_byte = 8'hC3;
        run_cmd(C_READ, 1'b1);
        bus_read(A_RXDATA, rd);
        $display("READ  C3 (master NACKs): rxdata=%h ack_on_bus=%b", rd[7:0], master_ack_seen);
        if (rd[7:0] !== 8'hC3)        begin $display("FAIL: RXDATA=%h, expected C3", rd[7:0]);            errors = errors + 1; end
        if (master_ack_seen !== 1'b1) begin $display("FAIL: ACK bit=%b, expected 1", master_ack_seen);    errors = errors + 1; end

        // 7. Slave lets go of SDA, then STOP
        slave_reading = 1'b0;
        run_cmd(C_STOP, 1'b0);

        // 8. A CMD write while busy must be ignored: two START writes, one START on the bus
        bus_write(A_CMD, {29'd0, 1'b0, C_START});
        bus_write(A_CMD, {29'd0, 1'b0, C_START});
        st = 32'd0;
        while (!st[1]) bus_read(A_STATUS, st);
        bus_write(A_STATUS, 32'h2);
        repeat (10) @(posedge clk);

        $display("STARTs=%0d STOPs=%0d", start_cnt, stop_cnt);
        if (start_cnt !== 3) begin $display("FAIL: STARTs=%0d, expected 3", start_cnt); errors = errors + 1; end
        if (stop_cnt  !== 1) begin $display("FAIL: STOPs=%0d, expected 1",  stop_cnt);  errors = errors + 1; end

        if (errors == 0) $display("PASS: all checks passed");
        else             $display("FAIL: %0d error(s)", errors);
        $finish;
    end

    // Watchdog in case something hangs
    initial begin
        #500000;
        $display("TIMEOUT: simulation hung");
        $finish;
    end

endmodule