// Testbench for ProgrammableLogic/sources/hdl/dshot_generator.v
// Drives the generator at 100 MHz (the PL clock of the SwiftEagle block design),
// decodes the produced DShot frames from the pulse widths and checks throttle,
// telemetry bit and 4-bit CRC against the DShot specification.
`timescale 1ns / 1ps
module tb_dshot;
    reg clk = 0;
    reg rst_n = 0;
    reg arm = 0;
    reg [10:0] throttle = 0;
    reg tlm = 0;
    wire dshot;

    dshot_generator dut (
        .clk_i(clk), .rst_ni(rst_n), .arm_i(arm),
        .throttle_i(throttle), .tlm_i(tlm), .dshot_o(dshot));

    always #5 clk = ~clk;   // 100 MHz

    // pulse decoder
    realtime t_rise = 0, t_prev_rise = 0, t_frame_start = 0, t_last_frame_start = 0;
    real high_ns, bit_ns, frame_ns;
    real min_t0h = 1e9, max_t0h = 0, min_t1h = 1e9, max_t1h = 0;
    real min_bit = 1e9, max_bit = 0;
    integer nbits = 0;
    reg [15:0] word = 0;
    integer frames = 0, errors = 0;
    reg [10:0] expected_thr [0:7];
    reg        expected_tlm [0:7];
    integer cur = 0;
    integer checked = 0;

    function automatic [3:0] dshot_crc(input [10:0] thr, input t);
        reg [11:0] v;
        begin
            v = {thr, t};
            dshot_crc = (v ^ (v >> 4) ^ (v >> 8)) & 12'h00F;
        end
    endfunction

    always @(posedge dshot) begin
        t_prev_rise = t_rise;
        t_rise = $realtime;
        if (nbits > 0) begin
            bit_ns = t_rise - t_prev_rise;
            if (bit_ns < min_bit) min_bit = bit_ns;
            if (bit_ns > max_bit) max_bit = bit_ns;
        end else begin
            t_last_frame_start = t_frame_start;
            t_frame_start = t_rise;
        end
    end

    always @(negedge dshot) begin
        high_ns = $realtime - t_rise;
        word = {word[14:0], (high_ns > 200.0)};
        if (high_ns > 200.0) begin
            if (high_ns < min_t1h) min_t1h = high_ns;
            if (high_ns > max_t1h) max_t1h = high_ns;
        end else begin
            if (high_ns < min_t0h) min_t0h = high_ns;
            if (high_ns > max_t0h) max_t0h = high_ns;
        end
        nbits = nbits + 1;
        if (nbits == 16) begin
            nbits = 0;
            frames = frames + 1;
            if (frames > 1) frame_ns = t_frame_start - t_last_frame_start;
            // frames are sampled when the generator leaves IDLE; check the value
            // that was on the inputs (the testbench changes it only between frames)
            if (word[15:5] !== expected_thr[cur] || word[4] !== expected_tlm[cur] ||
                word[3:0] !== dshot_crc(word[15:5], word[4])) begin
                $display("[dshot] frame %0d MISMATCH: got thr=%0d tlm=%0d crc=%h, expected thr=%0d tlm=%0d crc=%h",
                         frames, word[15:5], word[4], word[3:0], expected_thr[cur], expected_tlm[cur],
                         dshot_crc(expected_thr[cur], expected_tlm[cur]));
                errors = errors + 1;
            end else begin
                $display("[dshot] frame %0d: 0x%04h -> throttle=%0d tlm=%0d crc=0x%h OK",
                         frames, word, word[15:5], word[4], word[3:0]);
            end
            checked = checked + 1;
        end
    end

    integer i;
    initial begin
        expected_thr[0] = 11'd0;    expected_tlm[0] = 1'b0;   // disarmed / motor stop
        expected_thr[1] = 11'd48;   expected_tlm[1] = 1'b0;   // lowest throttle
        expected_thr[2] = 11'd1046; expected_tlm[2] = 1'b0;   // mid throttle
        expected_thr[3] = 11'd2047; expected_tlm[3] = 1'b0;   // full throttle
        expected_thr[4] = 11'd1046; expected_tlm[4] = 1'b1;   // telemetry request
        expected_thr[5] = 11'd1337; expected_tlm[5] = 1'b1;
        expected_thr[6] = 11'd500;  expected_tlm[6] = 1'b0;
        expected_thr[7] = 11'd1;    expected_tlm[7] = 1'b1;
        #100 rst_n = 1;
        // disarmed: line must stay low for a few frame periods
        #300000;
        if (frames != 0) begin
            $display("[dshot] ERROR: frames sent while disarmed");
            errors = errors + 1;
        end
        for (i = 0; i < 8; i = i + 1) begin
            cur = i;
            throttle = expected_thr[i];
            tlm = expected_tlm[i];
            if (i == 0) arm = 1;
            // wait until this value was sent twice (two frames), then change
            wait (checked == 2*i + 2);
            #1000;
        end
        arm = 0;
        #300000;
        if (checked != 16) begin
            $display("[dshot] ERROR: frames sent after disarm (%0d)", checked);
            errors = errors + 1;
        end
        $display("[dshot] frames decoded: %0d, errors: %0d", checked, errors);
        $display("[dshot] T0H %.0f-%.0f ns, T1H %.0f-%.0f ns, bit period %.0f-%.0f ns (%.0f kbit/s), frame period %.1f us (%.2f kHz)",
                 min_t0h, max_t0h, min_t1h, max_t1h, min_bit, max_bit, 1e6/max_bit, frame_ns/1000.0, 1e6/frame_ns);
        if (errors == 0 && checked == 16) $display("[dshot] RESULT: PASS");
        else $display("[dshot] RESULT: FAIL");
        $finish;
    end
endmodule
