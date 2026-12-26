#!/bin/bash
set -euo pipefail
base=$(cd "$(dirname "$0")" && pwd)
cd "$1"/creator_core
files=$(make -s --no-print-directory -f Makefile -f - list <<'MK'
list:
	@echo $(SRC)
MK
)
opts=()
vopts=()
if [[ -n ${IVL_DIR:-} ]]; then opts+=(-B "$IVL_DIR"); vopts+=(-M "$IVL_DIR"); fi
top=tb
extra=()
if [[ -n ${REFERENCE_REPO:-} ]]; then
    for src in system.v rtl/wb_mic_array/{wb_mic_array,mic_array,fir,cic}.v rtl/wb_mcu_bram/wb_mcu_bram.v; do
        git -C "$REFERENCE_REPO" show "5f8c757abbca260e2f389df79df9c52facc11541:creator_core/$src" || exit 1
        echo
    done | sed -E 's/^module system #/module stock_top #/; s/\b(wb_mcu_bram|mic_array|wb_mic_array|mic_fir|cic)([[:space:]]*#)/ref_\1\2/g' > ../stock_top.v
    top=compare
    extra+=("$base/compare.v" ../stock_top.v)
fi
iverilog "${opts[@]}" -g2012 -gno-io-range-error -o ../combined.vvp -s glbl -s "$top" "$base/tb.v" "${extra[@]}" ${files/creator_dcm.v/} ../thrid_party/unisims/RAMB16_S9_S18.v
vvp "${vopts[@]}" ../combined.vvp
