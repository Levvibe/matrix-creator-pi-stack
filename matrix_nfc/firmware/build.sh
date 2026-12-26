#!/bin/bash
# Run inside the licensed Linux ISE 14.7 environment, on a fresh prepared tree.
set -eo pipefail
cd "${1:?pass the prepared directory}"/creator_core
if ! command -v xst >/dev/null; then
    settings=${ISE_SETTINGS:-/opt/Xilinx/14.7/ISE_DS/settings64.sh}
    test -r "$settings" || { echo "Set ISE_SETTINGS to the ISE 14.7 settings64.sh path"; exit 1; }
    # ISE interprets an inherited positional argument as its install root.
    source "$settings" "$(dirname "$settings")"
fi
for tool in make xst ngdbuild map par trce bitgen; do command -v "$tool"; done
test ! -e system.bit && test ! -e build || { echo "Use a fresh prepared tree"; exit 1; }
test -s wb_pn512.v
grep -q 'wb_pn512 reader' system.v
make build/project.ngd 2>&1 | tee ../ise-build.log
# Keep the same netlist and timing constraints. Try distinct placement
# starting points, and never generate a bitstream for a failing route.
for seed in 2 3 4 5; do
    echo "Placement table $seed" | tee -a ../ise-build.log
    (cd build
     map -w -ol high -t "$seed" -p xc6slx4-2tqg144 project
     par -w project project_r.ncd
     trce -v 25 project_r.ncd project.pcf
    ) 2>&1 | tee -a ../ise-build.log
    cp build/project_r.twr "../placement-$seed.twr"
    if grep -Eq '^Timing errors:[[:space:]]+0[[:space:]]+Score:[[:space:]]+0([[:space:]]|$)' build/project_r.twr; then
        echo "$seed" > ../placement.txt
        break
    fi
done
test -s ../placement.txt || { echo "Placement failed timing"; exit 1; }
make bits 2>&1 | tee -a ../ise-build.log
sha256sum system.bit system.v creator.ucf wb_pn512.v > ../candidate.sha256
test -s build/project_r.twr
grep -iE 'timing errors|constraints were met|slack|TS_PER_CLK50|CLKFX' build/project_r.twr | head -40 || true
grep -Eq '^Timing errors:[[:space:]]+0[[:space:]]+Score:[[:space:]]+0([[:space:]]|$)' build/project_r.twr || {
    echo "No timing pass found. Do not use this candidate."; exit 1;
}
echo "Review the full timing, clock, pin and map reports before any hardware test."
cat ../candidate.sha256
