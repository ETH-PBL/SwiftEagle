#!/usr/bin/env bash
# Compile the SwiftEagle RTL testbenches with Verilator.
# Usage: build_sims.sh <hdl_dir> <tb_dir> <build_dir>
set -euo pipefail
HDL=${1:?hdl dir}
TB=${2:?tb dir}
OUT=${3:?build dir}
mkdir -p "$OUT"
VFLAGS=(--binary --timing -Wno-fatal -Wno-lint -Wno-style -Wno-WIDTH -j "$(nproc)" -I"$HDL")

verilator "${VFLAGS[@]}" --top-module tb_dshot --Mdir "$OUT/dshot" -o tb_dshot \
    "$TB/tb_dshot.sv" "$HDL/dshot_generator.v"
verilator "${VFLAGS[@]}" --top-module tb_sbus --Mdir "$OUT/sbus" -o tb_sbus \
    "$TB/tb_sbus.sv" "$HDL/sbus_uart.v" "$HDL/sbus_decoder.v"
verilator "${VFLAGS[@]}" --top-module tb_evt --Mdir "$OUT/evt" -o tb_evt \
    "$TB/tb_evt.sv" "$HDL/evt_top.sv" "$HDL/evt_decoder.sv" \
    "$HDL/column_memory.sv" "$HDL/video_stream_generator.sv"
