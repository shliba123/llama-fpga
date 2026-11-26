#!/usr/bin/env bash
set -euo pipefail
work=$(cd "${1:?inference work directory}" && pwd)
sources=$(cd "$(dirname "$0")" && pwd)
compiler="$work/arm-gnu-toolchain-13.2.Rel1-x86_64-aarch64-none-elf/bin/aarch64-none-elf-gcc"
bsp="$work/network_bsp/psu_cortexa53_0"
extra_flags=()
if [[ ${QWEN_PROFILE_RUNNER:-0} == 1 ]]; then
    extra_flags+=(-DQWEN_PROFILE_RUNNER=1)
fi
if [[ ${Z19_NETWORK_POLLING:-0} == 1 ]]; then
    extra_flags+=(-DZ19_NETWORK_POLLING=1)
fi
python3 - "$work" <<'PY'
from pathlib import Path
import sys
w = Path(sys.argv[1])
s = (w / 'network_app/lscript.ld').read_text()
old = 'psu_ddr_0_MEM_0 : ORIGIN = 0x0, LENGTH = 0x7FF00000'
assert s.count(old) == 1
s = s.replace(old, 'psu_ddr_0_MEM_0 : ORIGIN = 0x100000, LENGTH = 0x7F00000')
(w / 'network_loader.ld').write_text(s)
PY
"$compiler" "${extra_flags[@]}" -mcpu=cortex-a53 -march=armv8-a+crc -O2 -g -Wall -Wextra \
    -ffunction-sections -fdata-sections -I"$bsp/include" -I"$bsp/include/lwip" -I"$work" \
    -nostartfiles "$sources/qwen35_network_loader.c" "$sources/network_phy.c" \
    -L"$bsp/lib" -Wl,--start-group -llwip4 -lxil -lm -lc -lgcc -Wl,--end-group \
    -Wl,--gc-sections,-Map,"$work/network_loader.map" \
    -Wl,--defsym,_HEAP_SIZE=0x400000,--defsym,_STACK_SIZE=0x10000 \
    -T"$work/network_loader.ld" -o "$work/network_loader.elf"
"${compiler%gcc}size" "$work/network_loader.elf"
sha256sum "$work/network_loader.elf"
