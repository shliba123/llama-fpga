#!/bin/bash
set -eu
out=$PWD
xs=/opt/ssd/Vivado/2024.1/xsct-trim/bin/xsct
label=$1
script=$2
cd /opt/ssd/llama-fpga-z19-qwen35-int4-20261105/hardware_int4_001
"$xs" strong_reset_upload_002.tcl > "$out/reset_$label.log" 2>&1
grep -q PS_RESET_ISSUED "$out/reset_$label.log"
"$xs" clear_dap_if_needed_after_reset.tcl > "$out/clear_$label.log" 2>&1
cd "$out"
timeout -k 5 150 "$xs" "$script" >"cold_$label.log" 2>&1
grep -qi 'MSTR=81040010 STAT=00000001\|NATIVE64_MSTR 81040410' "cold_$label.log"
