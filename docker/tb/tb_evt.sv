// Testbench for the event-camera pipeline evt_top.sv
// (evt_decoder.sv + 160 x column_memory.sv + video_stream_generator.sv).
//
// A synthetic 320x320 event stream (the resolution of the Prophesee GenX320
// sensor used on SwiftEagle) is encoded in EVT 2.1 (64-bit words sent as two
// 32-bit AXI-Stream beats, LSB = 32-pixel validity mask first, then
// type/timestamp/x/y) and pushed into the decoder:
//   - positive events on an annulus centred at (100,160), radius 40..60
//   - negative events on a square x in [200,280), y in [120,200)
// The 2x down-scaled 160x160 event image is read back through the AXI-Stream
// video output and compared, pixel by pixel, with the image computed in the
// testbench (white = accumulated value >= +1, blue = <= -1, black otherwise).
// The frame is written as a PPM image. Finally the periodic filter pass
// (FILTER_UPDATE_TICKS) is awaited and the image is captured again.
`timescale 1ns / 1ps
module tb_evt;
    localparam integer W = 160, H = 160, SENSOR = 320;
    localparam integer FILTER_TICKS = 300000;

    reg clk = 0;
    reg rst_n = 0;
    reg [31:0] s_tdata = 0;
    reg s_tvalid = 0;
    wire s_tready;
    wire m_tvalid, m_tlast, m_tuser;
    wire [31:0] m_tdata;
    wire exttrig, trig_event, trig_pol;
    wire [4:0] trig_id;
    wire awready, wready, bvalid, arready, rvalid;
    wire [1:0] bresp, rresp;
    wire [31:0] rdata;

    always #5 clk = ~clk;   // 100 MHz PL clock

    evt_top #(.FILTER_UPDATE_TICKS(FILTER_TICKS)) dut (
        .clk_i(clk), .rst_ni(rst_n), .imu_int_i(1'b0),
        .exttrig_o(exttrig), .trig_event_o(trig_event), .trig_id_o(trig_id), .trig_pol_o(trig_pol),
        .s00_axis_aclk(clk), .s00_axis_aresetn(rst_n), .s00_axis_tready(s_tready),
        .s00_axis_tdata(s_tdata), .s00_axis_tlast(1'b0), .s00_axis_tvalid(s_tvalid),
        .m00_axis_aclk(clk), .m00_axis_aresetn(rst_n), .m00_axis_tvalid(m_tvalid),
        .m00_axis_tdata(m_tdata), .m00_axis_tlast(m_tlast), .m00_axis_tuser(m_tuser),
        .m00_axis_tready(1'b1),
        .S_AXI_ACLK(clk), .S_AXI_ARESETN(rst_n),
        .S_AXI_AWADDR(7'd0), .S_AXI_AWPROT(3'd0), .S_AXI_AWVALID(1'b0), .S_AXI_AWREADY(awready),
        .S_AXI_WDATA(32'd0), .S_AXI_WSTRB(4'd0), .S_AXI_WVALID(1'b0), .S_AXI_WREADY(wready),
        .S_AXI_BRESP(bresp), .S_AXI_BVALID(bvalid), .S_AXI_BREADY(1'b1),
        .S_AXI_ARADDR(7'd0), .S_AXI_ARPROT(3'd0), .S_AXI_ARVALID(1'b0), .S_AXI_ARREADY(arready),
        .S_AXI_RDATA(rdata), .S_AXI_RRESP(rresp), .S_AXI_RVALID(rvalid), .S_AXI_RREADY(1'b1));

    // expected accumulated value per output pixel (sum of event polarities)
    integer expected [0:W*H-1];
    // captured classification: 0 black, 1 white, 2 blue
    integer got [0:W*H-1];

    function automatic integer event_pol(input integer x, input integer y);
        integer dx, dy, r2;
        begin
            dx = x - 100; dy = y - 160; r2 = dx*dx + dy*dy;
            if (r2 >= 40*40 && r2 <= 60*60) event_pol = 1;
            else if (x >= 200 && x < 280 && y >= 120 && y < 200) event_pol = -1;
            else event_pol = 0;
        end
    endfunction

    task automatic beat(input [31:0] d);
        begin
            s_tdata = d; s_tvalid = 1'b1;
            @(posedge clk); #1;
        end
    endtask

    integer n_words = 0, n_events = 0;
    task automatic send_events;
        integer y, xb, k, p, pol;
        reg [31:0] mask;
        begin
            for (y = 0; y < SENSOR; y = y + 1) begin
                for (xb = 0; xb < SENSOR; xb = xb + 32) begin
                    for (p = 0; p < 2; p = p + 1) begin
                        pol = (p == 0) ? 1 : -1;
                        mask = 0;
                        for (k = 0; k < 32; k = k + 1)
                            if (event_pol(xb + k, y) == pol) begin
                                mask[k] = 1'b1;
                                expected[(y >> 1) * W + ((xb + k) >> 1)] += pol;
                                n_events = n_events + 1;
                            end
                        if (mask != 0) begin
                            // EVT 2.1: [63:60] type, [59:54] ts LSBs, [53:43] x, [42:32] y, [31:0] valid
                            beat(mask);
                            beat({(pol > 0) ? 4'b0001 : 4'b0000, 6'd0, xb[10:0], y[10:0]});
                            n_words = n_words + 1;
                        end
                    end
                end
            end
            s_tvalid = 1'b0;
        end
    endtask

    task automatic capture_frame;
        integer i;
        begin
            // wait for start of frame
            @(posedge clk);
            while (!(m_tvalid && m_tuser)) @(posedge clk);
            for (i = 0; i < W*H; i = i + 1) begin
                if (i > 0) begin
                    @(posedge clk);
                    while (!m_tvalid) @(posedge clk);
                end
                if (m_tdata[19:12] == 8'hFF) got[i] = 1;       // white
                else if (m_tdata[29:22] == 8'hFF) got[i] = 2;  // blue
                else got[i] = 0;
            end
        end
    endtask

    task automatic write_ppm(input string fname);
        integer fd, i;
        begin
            fd = $fopen(fname, "w");
            $fwrite(fd, "P3\n%0d %0d\n255\n", W, H);
            for (i = 0; i < W*H; i = i + 1)
                case (got[i])
                    1: $fwrite(fd, "255 255 255\n");
                    2: $fwrite(fd, "0 0 255\n");
                    default: $fwrite(fd, "0 0 0\n");
                endcase
            $fclose(fd);
        end
    endtask

    integer i, mism, n_white, n_blue, n_exp_white, n_exp_blue, n_after;
    longint t0, t1;
    string outdir;
    initial begin
        if (!$value$plusargs("outdir=%s", outdir)) outdir = ".";
        for (i = 0; i < W*H; i = i + 1) begin expected[i] = 0; got[i] = 0; end
        #100 rst_n = 1;
        repeat (10) @(posedge clk); #1;
        t0 = $time;
        send_events();
        t1 = $time;
        $display("[evt] sent %0d EVT2.1 words (%0d events) in %0d clock cycles (%.1f Mev/s at 100 MHz)",
                 n_words, n_events, (t1 - t0) / 10, n_events * 1000.0 / (t1 - t0));
        repeat (5) @(posedge clk);
        capture_frame();
        mism = 0; n_white = 0; n_blue = 0; n_exp_white = 0; n_exp_blue = 0;
        for (i = 0; i < W*H; i = i + 1) begin
            if (expected[i] >= 1) n_exp_white++;
            if (expected[i] <= -1) n_exp_blue++;
            if (got[i] == 1) n_white++;
            if (got[i] == 2) n_blue++;
            if (got[i] != ((expected[i] >= 1) ? 1 : (expected[i] <= -1) ? 2 : 0)) mism++;
        end
        write_ppm({outdir, "/evt_frame.ppm"});
        $display("[evt] frame 1 (t=%0d us): white %0d (expected %0d), blue %0d (expected %0d), mismatching pixels %0d / %0d",
                 $time / 1000, n_white, n_exp_white, n_blue, n_exp_blue, mism, W*H);
        // wait for the periodic filter pass, then capture again
        wait (dut.evt_decoder_i.filter_state != 0);
        wait (dut.evt_decoder_i.filter_state == 0);
        $display("[evt] filter pass over %0d rows finished at t=%0d us", H, $time / 1000);
        capture_frame();
        n_after = 0;
        for (i = 0; i < W*H; i = i + 1) if (got[i] != 0) n_after++;
        write_ppm({outdir, "/evt_frame_after_filter.ppm"});
        $display("[evt] frame 2 after filter pass: %0d non-black pixels", n_after);
        if (mism == 0 && n_exp_white > 0 && n_exp_blue > 0) $display("[evt] RESULT: PASS");
        else $display("[evt] RESULT: FAIL");
        $finish;
    end
endmodule
