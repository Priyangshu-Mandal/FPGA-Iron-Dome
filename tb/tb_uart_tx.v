`timescale 1ns / 1ps

module tb_uart_tx;

  reg        clk;
  reg        rst;
  reg        start;
  reg  [7:0] data;
  wire       tx;
  wire       busy;

  localparam CLK_PERIOD = 10; // 100 MHz
  localparam CLKS_PER_BIT = 868; // 115200 baud
  localparam BIT_PERIOD = CLKS_PER_BIT * CLK_PERIOD;

  uart_tx #(
    .CLK_FREQ(100_000_000),
    .BAUD(115_200)
  ) dut (
    .clk(clk),
    .rst(rst),
    .start(start),
    .data(data),
    .tx(tx),
    .busy(busy)
  );

  always #(CLK_PERIOD / 2) clk = ~clk;

  reg [7:0] rx_byte;
  integer i;
  integer err_count;

  // Task: software UART receiver task sampling in middle of bit period
  task receive_byte;
    output [7:0] captured;
    begin
      // Wait for start bit falling edge
      @(negedge tx);
      // Half bit delay to sample in middle of start bit
      #(BIT_PERIOD / 2);
      if (tx !== 1'b0) begin
        $display("[FAIL] Invalid start bit: %b", tx);
        err_count = err_count + 1;
      end

      // Sample 8 data bits
      for (i = 0; i < 8; i = i + 1) begin
        #BIT_PERIOD;
        captured[i] = tx;
      end

      // Sample stop bit
      #BIT_PERIOD;
      if (tx !== 1'b1) begin
        $display("[FAIL] Invalid stop bit: %b", tx);
        err_count = err_count + 1;
      end
    end
  endtask

  // Task: send byte from CPU
  task send_byte;
    input [7:0] b;
    begin
      @(negedge clk);
      data  = b;
      start = 1'b1;
      @(negedge clk);
      start = 1'b0;
    end
  endtask

  initial begin
    clk = 0;
    rst = 1;
    start = 0;
    data = 8'h00;
    err_count = 0;

    #(CLK_PERIOD * 5);
    @(negedge clk);
    rst = 0;
    #(CLK_PERIOD * 10);

    // Test 1: Send 'H' (0x48)
    fork
      begin
        send_byte(8'h48);
        @(negedge clk);
        if (!busy) begin
          $display("[FAIL] Busy flag not asserted after start!");
          err_count = err_count + 1;
        end
      end
      begin
        receive_byte(rx_byte);
      end
    join

    if (rx_byte === 8'h48) begin
      $display("[PASS] Received 'H' (0x48) correctly");
    end else begin
      $display("[FAIL] Expected 0x48, received 0x%02X", rx_byte);
      err_count = err_count + 1;
    end

    // Wait until DUT returns to idle
    wait (!busy);
    #(CLK_PERIOD * 20);

    // Test 2: Send 'i' (0x69)
    fork
      begin
        send_byte(8'h69);
      end
      begin
        receive_byte(rx_byte);
      end
    join

    if (rx_byte === 8'h69) begin
      $display("[PASS] Received 'i' (0x69) correctly");
    end else begin
      $display("[FAIL] Expected 0x69, received 0x%02X", rx_byte);
      err_count = err_count + 1;
    end

    // Wait until DUT returns to idle
    wait (!busy);
    #(CLK_PERIOD * 20);

    // Test 3: Send '\n' (0x0A)
    fork
      begin
        send_byte(8'h0A);
      end
      begin
        receive_byte(rx_byte);
      end
    join

    if (rx_byte === 8'h0A) begin
      $display("[PASS] Received '\\n' (0x0A) correctly");
    end else begin
      $display("[FAIL] Expected 0x0A, received 0x%02X", rx_byte);
      err_count = err_count + 1;
    end

    wait (!busy);
    #(CLK_PERIOD * 50);

    if (err_count == 0) begin
      $display("========================================");
      $display("ALL UART TESTS PASSED (115200 Baud @ 100MHz)");
      $display("========================================");
    end else begin
      $display("========================================");
      $display("UART TEST FAILED: %0d errors", err_count);
      $display("========================================");
    end

    $finish;
  end

endmodule
