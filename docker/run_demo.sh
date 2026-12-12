#!/usr/bin/env bash
# SwiftEagle RTL demo: Verilator lint of the programmable-logic sources and
# cycle-accurate simulation of the DShot motor output, S-Bus RC input and
# event-camera (EVT 2.1) image pipeline. Prints "[demo] RESULT: PASS|FAIL".
# Output images go to $OUT_DIR (default: a fresh temporary directory).
set -uo pipefail
HDL=${HDL_DIR:-/opt/swifteagle/ProgrammableLogic/sources/hdl}
SIM=${SIM_DIR:-/opt/swifteagle/sim}
OUT_DIR=${OUT_DIR:-$(mktemp -d)}
mkdir -p "$OUT_DIR"
status=0

echo "[demo] Verilator $(verilator --version | awk '{print $2}')"
echo "[demo] lint of the RTL modules (.v as Verilog-2005, .sv as SystemVerilog; warnings counted)"
lint_fail=0
for top in dshot_generator sbus_top evt_top_wrapper event_recorder frame_recorder \
           imu_recorder led_controller motors_interconnect motor_emergency_stop \
           axi_to_16_registers_v1_0; do
    log="$OUT_DIR/lint_${top}.log"
    if verilator --lint-only -Wno-fatal -Wall +1364-2005ext+v -I"$HDL" --top-module "$top" "$HDL"/*.v "$HDL"/*.sv >"$log" 2>&1; then
        nwarn=$(grep -c '^%Warning' "$log" || true)
        echo "[lint] $top: OK ($nwarn warnings)"
    else
        echo "[lint] $top: ERROR"; grep '^%Error' "$log" | head -5
        lint_fail=1
    fi
done
[ "$lint_fail" -eq 0 ] || status=1

for t in dshot sbus evt; do
    echo "[demo] simulation: $t"
    log="$OUT_DIR/sim_$t.log"
    "$SIM/$t/tb_$t" +outdir="$OUT_DIR" 2>&1 | tee "$log" | grep -v '^- ' || true
    grep -q "^\[$t\] RESULT: PASS" "$log" || status=1
done

echo "[demo] outputs in $OUT_DIR"
if [ "$status" -eq 0 ]; then echo "[demo] RESULT: PASS"; else echo "[demo] RESULT: FAIL"; fi
exit "$status"
