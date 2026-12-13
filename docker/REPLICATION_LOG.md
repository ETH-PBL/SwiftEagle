---
venue: IROS
year: 2024
repo: ETH-PBL__SwiftEagle
url: https://github.com/ETH-PBL/SwiftEagle
commit: f46a8bb
paper: "SwiftEagle: An Advanced Open-Source, Miniaturized FPGA UAS Platform with Dual DVS/Frame Camera for Cutting-Edge Low-Latency Autonomous Algorithms"
languages: Verilog, SystemVerilog, Tcl (C firmware in submodule)
ros: none
upstream_docker: none
replication_files: Dockerfile, docker/build_sims.sh, docker/run_demo.sh, docker/tb/tb_dshot.sv, docker/tb/tb_sbus.sv, docker/tb/tb_evt.sv
base_image: ubuntu:24.04 (two-stage, Verilator v5.036 built from source)
gpu_required: "no"
data: synthetic
demo: Verilator lint of all custom RTL modules plus cycle-accurate testbenches of the DShot motor generator, the S-Bus RC decoder and the EVT 2.1 event-camera image pipeline (evt_top), writing the 160x160 event frame as PPM
run_command: docker build -t osrr/eth-pbl__swifteagle:demo . && docker run --rm -e NVIDIA_VISIBLE_DEVICES=void osrr/eth-pbl__swifteagle:demo
result: partial
result_detail: "RTL only: 10 modules lint clean (warnings only); DShot 16/16 frames correct (throttle/tlm/CRC); S-Bus 5/5 frames, 16 ch + flags exact, parity error detected; EVT 2.1 pipeline 12676 synthetic events -> 160x160 frame matches expected pixel for pixel (0/25600 mismatches). Vivado bitstream, R5 firmware and hardware not reproducible"
fixes: Verilator built from source (Ubuntu 5.020 rejects column_memory.sv sim-only reset loop, BLKLOOPINIT); lint .v files as Verilog-2005 (led_controller.v uses 'bit' as identifier); testbenches written from scratch (repo has none)
image_size: 834 MB
build_minutes: 3
work_minutes: 55
date: "2026-12-12"
---

## Summary

SwiftEagle is an open-hardware FPGA quadrotor (Kria K26 SOM, custom baseboard, frame + Prophesee GenX320 event
camera). The repository contains PCB designs, the programmable logic (custom Verilog/SystemVerilog modules + a
Vivado 2023.2 project/block-design Tcl) and a firmware submodule that needs a Vitis BSP. There is no host software,
dataset, test or benchmark. The full flow needs AMD Vivado/Vitis (account-gated, tens of GB) and the drone
hardware, so it cannot be replicated as such. What can be checked openly is the custom RTL: I containerised a
Verilator flow that lints every custom module and simulates the three paper-relevant datapaths (DShot motor
output, S-Bus RC input, EVT 2.1 event-image pipeline) with testbenches I wrote. All checks pass; the result is
`partial` because synthesis, the firmware and anything running on the drone stay out of reach.

## Repository

- HEAD `f46a8bb` ("initial SwiftEagle commit"), single commit. Submodule `LowlevelController` ->
  `ETH-PBL/SwiftEagle-crazyflie-firmware` @ `a212358a` (reachable; not checked out in the local copy).
- `ProgrammableLogic/sources/hdl/`: 18 RTL files (~6.2k lines). `ProgrammableLogic/top/drone_hw_rev5.tcl`
  recreates the Vivado project and block design (PS8, MIPI CSI-2 RX, datamovers, ILAs, xpm_cdc, the custom
  modules). The PL clock (`pl_clk0`) is 100 MHz and drives DShot, S-Bus and evt_top.
- Firmware README: Vitis 2024.1, `make bsp` (from the exported .xsa) then manual edit of `ffconf.h`, then
  `make all`. Not attempted: it needs the Xilinx BSP generated from the Vivado hardware export.

## Steps

1. Read the README files, the RTL and the block-design Tcl. Chose an open-source RTL simulation demo
   (Verilator), since Vivado and the hardware are unavailable.
2. Wrote three SystemVerilog testbenches (`docker/tb/`), compiled with `verilator --binary --timing`:
   - `tb_dshot.sv`: 8 throttle/telemetry settings, 2 frames each, decoded from pulse widths and checked against
     the DShot CRC `(v ^ v>>4 ^ v>>8) & 0xF`; no frames while disarmed or after disarm.
   - `tb_sbus.sv`: standard Futaba frames (0x0F header, 16 x 11-bit channels LSB-first, flags, 0x00; 100 kbaud,
     8E2, inverted) through `sbus_uart` + `sbus_decoder` with the `sbus_top` default parameters.
   - `tb_evt.sv`: `evt_top` with default image parameters (160x160, scale-down 2) and `FILTER_UPDATE_TICKS=300000`;
     synthetic 320x320 EVT 2.1 stream, video frame captured from the AXI-Stream output and compared with the
     image computed in the testbench.
3. First build with Ubuntu 24.04's Verilator 5.020 failed on upstream `column_memory.sv`:
   `%Error-BLKLOOPINIT: column_memory.sv:216:22: Unsupported: Delayed assignment to array inside for loops`
   (the `synthesis translate_off` reset loop). Fix: build Verilator v5.036 from source in a builder stage.
   A second failure (`make: ccache: No such file or directory`, ccache detected at configure time in the
   builder) was fixed by not installing ccache there.
4. Lint pass: compiling all files as SystemVerilog failed on `led_controller.v:125` (`reg [6:0] bit` uses an SV
   keyword as identifier). Linted `.v` files as Verilog-2005 (`+1364-2005ext+v`): all 10 tops lint with
   warnings only (widths, unused signals).
5. S-Bus: the decoder stores the flags byte as received (bit-reversed: 0x0C sent -> 0x30 in the register,
   consistent with the bit-reversed 0xF0 start byte it matches). The testbench checks for that.
6. Image runs as non-root user `ubuntu`; outputs go to `$OUT_DIR` or a `mktemp -d` directory.

## Result

```
[demo] Verilator 5.036
[lint] dshot_generator: OK (3 warnings)
[lint] sbus_top: OK (26 warnings)
[lint] evt_top_wrapper: OK (51 warnings)
[lint] event_recorder: OK (23 warnings)
[lint] frame_recorder: OK (22 warnings)
[lint] imu_recorder: OK (13 warnings)
[lint] led_controller: OK (8 warnings)
[lint] motors_interconnect: OK (6 warnings)
[lint] motor_emergency_stop: OK (1 warnings)
[lint] axi_to_16_registers_v1_0: OK (6 warnings)
[dshot] frame 5: 0x82c6 -> throttle=1046 tlm=0 crc=0x6 OK
[dshot] frame 7: 0xffee -> throttle=2047 tlm=0 crc=0xe OK
[dshot] frame 11: 0xa73e -> throttle=1337 tlm=1 crc=0xe OK
[dshot] frames decoded: 16, errors: 0
[dshot] T0H 150-150 ns, T1H 300-300 ns, bit period 400-400 ns (2500 kbit/s), frame period 106.4 us (9.40 kHz)
[dshot] RESULT: PASS
[sbus] frame 0: ch1..4 = 172 272 372 472  ch16 = 1672  flags reg 0x00 (sent 0x00)  errors so far 0
[sbus] frame 4: ch1..4 = 1533 944 1852 1445  ch16 = 735  flags reg 0x30 (sent 0x0c)  errors so far 0
[sbus] parity-error frame: uart_err=1 frame_err=1 (detected) OK
[sbus] frames decoded: 5, errors: 0
[sbus] RESULT: PASS
[evt] sent 589 EVT2.1 words (12676 events) in 1178 clock cycles (1076.1 Mev/s at 100 MHz)
[evt] frame 1 (t=512 us): white 1669 (expected 1669), blue 1600 (expected 1600), mismatching pixels 0 / 25600
[evt] filter pass over 160 rows finished at t=3003 us
[evt] frame 2 after filter pass: 0 non-black pixels
[evt] RESULT: PASS
[demo] RESULT: PASS
```

`evt_frame.ppm` shows the white (positive) annulus and the blue (negative) square at half resolution, as expected.
The whole run takes about 3 s. The decoder accepts one AXI-Stream beat per clock (`tready` is tied high), so one
EVT 2.1 word (up to 32 events) costs 2 cycles. The event rate printed above depends on how dense the synthetic
pattern is; it is not a sensor-limited figure.

## How to reproduce

```bash
git clone -b osrr-replication https://github.com/OpenSourceRoboticsRepos/ETH-PBL__SwiftEagle.git
cd ETH-PBL__SwiftEagle
docker build -t osrr/eth-pbl__swifteagle:demo .
mkdir -p out && chmod 777 out
docker run --rm -e NVIDIA_VISIBLE_DEVICES=void -e OUT_DIR=/out -v "$PWD/out":/out osrr/eth-pbl__swifteagle:demo
# out/evt_frame.ppm, out/evt_frame_after_filter.ppm, out/sim_*.log, out/lint_*.log
```

## Limitations / notes

- Not replicated: Vivado synthesis/implementation (the block design uses Xilinx IP: MIPI CSI-2 RX, datamovers,
  VDMA, ILA, xpm_cdc), resource/timing numbers, the R5 firmware (needs a Vitis BSP from the .xsa), and anything
  on the drone (flight, camera latency). No paper numbers were compared.
- The testbenches are mine (the repo has none). They check the RTL against the public protocol specs (DShot,
  Futaba S-Bus, Prophesee EVT 2.1) and against my reading of the event-image design.
- DShot timing: at the 100 MHz PL clock the generator gives a 400 ns bit (2.5 Mbit/s, T0H 150 ns / T1H 300 ns,
  so the 37.5 %/75 % duty ratios are right) and a ~106 us frame period (9.4 kHz). The source comments say
  "dshot 1200 ... 1'250 kBit/s" and "10 kHz". 1250 kbit/s would match a 50 MHz clock. I only report this
  observation; I did not check which DShot rates the ESC accepts.
- Event-image filter: in `column_memory.sv` the FILTER step writes `y` from the separate filter `state`, and
  events only accumulate into `y`, never into `state`. So in simulation each filter pass (every
  `FILTER_UPDATE_TICKS`, default 1e6 cycles = 10 ms) clears the accumulated image (frame 2: 0 non-black pixels).
  The image therefore behaves like a 10 ms accumulation window, not a decaying time surface. This may be
  intended; the paper text was not checked.
- Verilator 5.020 (Ubuntu 24.04) cannot compile `column_memory.sv`; 5.036 can. `led_controller.v` must be
  parsed as Verilog-2005, not SystemVerilog.
- CPU only; no GPU used.
