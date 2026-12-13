// Testbench for sbus_uart.v + sbus_decoder.v (RC receiver input path).
// Generates standard Futaba S-Bus frames (100 kbaud, 8E2, inverted line,
// 0x0F header, 16 x 11-bit channels LSB-first, flags, 0x00 footer) and checks
// that the FPGA decoder recovers all 16 channels and the flags byte.
// A final frame with a wrong parity bit must raise the error flag.
`timescale 1ns / 1ps
module tb_sbus;
    reg clk = 0;
    reg rst_n = 0;
    reg line = 0;           // inverted UART line, idle = low
    wire [7:0] uart_data;
    wire uart_rdy, uart_err;
    wire [10:0] ch [0:15];
    wire [7:0] flags;
    wire frame_err, frame_rdy, frame_timeout;

    always #5 clk = ~clk;   // 100 MHz PL clock

    sbus_uart #(.SAMPLE_TICKS(1000), .IDLE_TIME_TICKS(300000)) uart_i (
        .clk_i(clk), .rst_ni(rst_n), .sbus_i(line),
        .data_o(uart_data), .rdy_o(uart_rdy), .err_o(uart_err));

    sbus_decoder #(.FRAME_TIMEOUT_TICKS(10000000)) dec_i (
        .clk_i(clk), .rst_ni(rst_n), .uart_i(uart_data), .rdy_i(uart_rdy), .err_i(uart_err),
        .channel_1_o(ch[0]),  .channel_2_o(ch[1]),  .channel_3_o(ch[2]),  .channel_4_o(ch[3]),
        .channel_5_o(ch[4]),  .channel_6_o(ch[5]),  .channel_7_o(ch[6]),  .channel_8_o(ch[7]),
        .channel_9_o(ch[8]),  .channel_10_o(ch[9]), .channel_11_o(ch[10]), .channel_12_o(ch[11]),
        .channel_13_o(ch[12]), .channel_14_o(ch[13]), .channel_15_o(ch[14]), .channel_16_o(ch[15]),
        .flags_o(flags), .frame_err_o(frame_err), .frame_rdy_o(frame_rdy),
        .frame_timeout_o(frame_timeout));

    localparam BIT_NS = 10000;   // 100 kbaud

    // send one byte: start, 8 data LSB first, even parity, 2 stop; line inverted
    task automatic send_byte(input [7:0] b, input bad_parity);
        integer k;
        reg p;
        begin
            p = ^b ^ bad_parity;
            line = 1'b1;                    // start bit (logical 0, inverted)
            #BIT_NS;
            for (k = 0; k < 8; k = k + 1) begin
                line = ~b[k];
                #BIT_NS;
            end
            line = ~p;
            #BIT_NS;
            line = 1'b0; #BIT_NS;           // stop 1
            line = 1'b0; #BIT_NS;           // stop 2
        end
    endtask

    reg [10:0] tx_ch [0:15];
    reg [7:0]  tx_flags;
    reg [7:0]  frame [0:24];

    task automatic pack_frame;
        integer c, b, bitpos;
        begin
            for (b = 0; b < 25; b = b + 1) frame[b] = 8'h00;
            frame[0] = 8'h0F;
            bitpos = 0;
            for (c = 0; c < 16; c = c + 1) begin
                for (b = 0; b < 11; b = b + 1) begin
                    frame[1 + (bitpos >> 3)][bitpos & 7] = tx_ch[c][b];
                    bitpos = bitpos + 1;
                end
            end
            frame[23] = tx_flags;
            frame[24] = 8'h00;
        end
    endtask

    task automatic send_frame(input integer bad_byte);
        integer b;
        begin
            pack_frame();
            for (b = 0; b < 25; b = b + 1) send_byte(frame[b], b == bad_byte);
        end
    endtask

    integer n, c, errors = 0, frames_ok = 0, rdy_count = 0;
    reg [31:0] lcg = 32'd42;
    function automatic [7:0] bitrev8(input [7:0] b);
        integer k;
        for (k = 0; k < 8; k = k + 1) bitrev8[k] = b[7-k];
    endfunction
    always @(posedge clk) if (frame_rdy) rdy_count = rdy_count + 1;

    initial begin
        #100 rst_n = 1;
        #4000000;       // > 3 ms idle so the UART synchronises
        for (n = 0; n < 5; n = n + 1) begin
            for (c = 0; c < 16; c = c + 1) begin
                if (n == 0) tx_ch[c] = 11'd172 + c * 100;     // ramp
                else begin
                    lcg = lcg * 32'd1664525 + 32'd1013904223;   // deterministic pseudo-random
                    tx_ch[c] = lcg[26:16];
                end
            end
            tx_flags = (n == 4) ? 8'h0C : 8'h00;             // frame lost + failsafe on last
            send_frame(-1);
            #2000;
            if (rdy_count != n + 1) begin
                $display("[sbus] frame %0d: no frame_rdy pulse", n);
                errors = errors + 1;
            end
            for (c = 0; c < 16; c = c + 1) begin
                if (ch[c] !== tx_ch[c]) begin
                    $display("[sbus] frame %0d ch%0d: got %0d expected %0d", n, c + 1, ch[c], tx_ch[c]);
                    errors = errors + 1;
                end
            end
            // the decoder stores the flags byte as received, i.e. bit-reversed
            if (flags !== bitrev8(tx_flags)) begin
                $display("[sbus] frame %0d flags register 0x%02h, expected bit-reversed 0x%02h", n, flags, bitrev8(tx_flags));
                errors = errors + 1;
            end
            if (frame_err || uart_err) begin
                $display("[sbus] frame %0d: unexpected error flag", n);
                errors = errors + 1;
            end
            $display("[sbus] frame %0d: ch1..4 = %0d %0d %0d %0d  ch16 = %0d  flags reg 0x%02h (sent 0x%02h)  errors so far %0d", n,
                     ch[0], ch[1], ch[2], ch[3], ch[15], flags, tx_flags, errors);
            #4000000;   // ~ 7 ms frame period (S-Bus 'high speed' is 7 ms, normal 14 ms)
        end
        // corrupted parity in byte 5 must raise the UART/frame error
        send_frame(5);
        #2000;
        if (uart_err && frame_err)
            $display("[sbus] parity-error frame: uart_err=%0d frame_err=%0d (detected) OK", uart_err, frame_err);
        else begin
            $display("[sbus] parity-error frame NOT detected (uart_err=%0d frame_err=%0d)", uart_err, frame_err);
            errors = errors + 1;
        end
        $display("[sbus] frames decoded: %0d, errors: %0d", rdy_count, errors);
        if (errors == 0 && rdy_count == 5) $display("[sbus] RESULT: PASS");
        else $display("[sbus] RESULT: FAIL");
        $finish;
    end
endmodule
