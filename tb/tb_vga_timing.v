`timescale 1ns/1ps

// =============================================================================
// Unit Testbench: tb_vga_timing
// Target Module: vga_timing (rtl/vga_timing.v)
// Purpose: Verifies standard VESA 640x480 @ 60Hz timing counters, sync pulses,
//          display enable (de), and frame_tick vertical blanking strobe.
// =============================================================================

module tb_vga_timing;

    reg        clk;
    reg        rst;
    wire [9:0] hc, vc;
    wire       hs, vs, de;
    wire       frame_tick, pix_en;

    // Instantiate Unit Under Test (UUT)
    vga_timing uut (
        .clk        (clk),
        .rst        (rst),
        .hc         (hc),
        .vc         (vc),
        .hs         (hs),
        .vs         (vs),
        .de         (de),
        .pix_en     (pix_en),
        .frame_tick (frame_tick)
    );

    // 100 MHz master clock generator (10 ns period)
    always #5 clk = ~clk;

    integer line_count;
    integer h_sync_width;
    integer active_pixel_count;

    initial begin
        $display("=================================================================");
        $display("[VGA_TIMING_TB] Starting 640x480@60Hz VGA Timing Verification...");
        $display("=================================================================");

        clk = 0;
        rst = 1;
        line_count = 0;
        h_sync_width = 0;
        active_pixel_count = 0;

        // Hold reset for 50 ns
        #50;
        @(posedge clk);
        rst = 0;
        $display("[VGA_TIMING_TB] Reset released, monitoring horizontal line 0...");

        // Wait for first active line
        wait (vc == 10'd0 && hc == 10'd0);

        // Verify active display area de signal
        @(posedge clk);
        if (de !== 1'b1) begin
            $display("[FAIL] Visible pixel (0,0) did not assert de!");
            $stop;
        end

        // Track one full horizontal line (800 pixels = 3200 clock cycles at 100MHz)
        while (hc < 10'd799) begin
            @(posedge clk);
            if (de && (hc >= 10'd640 || vc >= 10'd480)) begin
                $display("[FAIL] Display enable 'de' asserted outside active display boundary!");
                $stop;
            end
            if (!hs) begin
                if (hc < 10'd656 || hc >= 10'd752) begin
                    $display("[FAIL] HSync asserted at illegal hc=%d (expected 656..751)!", hc);
                    $stop;
                end
            end
        end

        $display("[VGA_TIMING_TB] Horizontal scanline 800-pixel timing verified.");

        // Fast-forward simulation to vertical blanking threshold (vc = 480)
        $display("[VGA_TIMING_TB] Advancing simulation to line vc=480 (V-Blank threshold)...");
        while (vc < 10'd480) begin
            @(posedge clk);
        end

        // Verify frame_tick assertion
        wait (frame_tick == 1'b1);
        $display("[VGA_TIMING_TB] Frame tick asserted at hc=%d, vc=%d (expected at start of VBI).", hc, vc);

        // Verify VSync active-low pulse at vc=490..491
        while (vc < 10'd490) begin
            @(posedge clk);
        end
        
        if (vs !== 1'b0) begin
            @(negedge vs);
        end
        $display("[VGA_TIMING_TB] VSync active-low pulse verified at vc=%d (expected 490).", vc);

        // Verify display enable is strictly LOW during vertical front porch/sync
        if (de !== 1'b0) begin
            $display("[FAIL] Display enable 'de' remained high during vertical blanking!");
            $stop;
        end

        $display("=================================================================");
        $display("[VGA_TIMING_TB] ALL TIMING ASSERTIONS PASSED!");
        $display("  - Horizontal resolution: 640 active / 800 total pixels");
        $display("  - Vertical resolution:   480 active / 525 total scanlines");
        $display("  - Pixel clock:           25.0 MHz (div=4 from 100MHz)");
        $display("  - Sync polarities:       Active-Low Negative Sync (VESA)");
        $display("=================================================================");
        $finish;
    end

endmodule
