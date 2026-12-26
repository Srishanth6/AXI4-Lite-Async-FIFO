#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

RTL_FILES=(
    rtl/cdc_sync.v
    rtl/async_fifo.v
    rtl/axi4lite_slave.v
    rtl/axi4lite_async_fifo_top.v
)

mkdir -p sim results

run_lint() {
    echo "=== [LINT] Verilator -Wall ==="
    verilator --lint-only -Wall --top-module axi4lite_async_fifo_top "${RTL_FILES[@]}"
    echo "Lint passed with 0 warnings."
}

run_test() {
    echo "=== [TEST] Icarus Verilog: tb_async_fifo ==="
    iverilog -g2012 -Wall -o sim/tb_async_fifo.vvp rtl/cdc_sync.v rtl/async_fifo.v tb/tb_async_fifo.sv
    vvp sim/tb_async_fifo.vvp

    echo "=== [TEST] Icarus Verilog: tb_axi4lite_subsystem ==="
    iverilog -g2012 -Wall -o sim/tb_axi4lite_subsystem.vvp "${RTL_FILES[@]}" tb/tb_axi4lite_subsystem.sv
    vvp sim/tb_axi4lite_subsystem.vvp

    if command -v verilator >/dev/null 2>&1; then
        echo "=== [TEST] Verilator: tb_async_fifo ==="
        verilator --binary --timing -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC             --top-module tb_async_fifo -Mdir sim/obj_fifo             rtl/cdc_sync.v rtl/async_fifo.v tb/tb_async_fifo.sv
        ./sim/obj_fifo/Vtb_async_fifo

        echo "=== [TEST] Verilator: tb_axi4lite_subsystem ==="
        verilator --binary --timing -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-CASEINCOMPLETE             --top-module tb_axi4lite_subsystem -Mdir sim/obj_subsys             "${RTL_FILES[@]}" tb/tb_axi4lite_subsystem.sv
        ./sim/obj_subsys/Vtb_axi4lite_subsystem
    fi
}

run_sv() {
    echo "=== [TEST] Verilator: tb_axi4lite_sv_random (SVA + constrained-random) ==="
    verilator --binary --assert --timing --trace --top-module tb_axi4lite_sv_random \
        -Mdir sim/obj_sv_random \
        "${RTL_FILES[@]}" sv_verif/axi4lite_sva_checker.sv sv_verif/tb_axi4lite_sv_random.sv
    ./sim/obj_sv_random/Vtb_axi4lite_sv_random +seed=1

    echo "=== [TEST] Negative check: AWADDR change while stalled ==="
    if ./sim/obj_sv_random/Vtb_axi4lite_sv_random +fault_aw_addr > sim/fault_aw.log 2>&1; then
        echo "ERROR: AWADDR fault was not caught"
        cat sim/fault_aw.log
        exit 1
    fi
    grep -q "a_awaddr_stable" sim/fault_aw.log
    echo "Caught as expected:"
    grep "Assertion failed" sim/fault_aw.log

    echo "=== [TEST] Negative check: WVALID drop while stalled ==="
    if ./sim/obj_sv_random/Vtb_axi4lite_sv_random +fault_w_drop > sim/fault_w.log 2>&1; then
        echo "ERROR: WVALID fault was not caught"
        cat sim/fault_w.log
        exit 1
    fi
    grep -q "a_wvalid_stable" sim/fault_w.log
    echo "Caught as expected:"
    grep "Assertion failed" sim/fault_w.log
}

run_synth() {
    echo "=== [SYNTH] Yosys generic standard-cell synthesis ==="
    yosys -q -l sim/yosys.log -s synth/synth.ys
    sed -n '/^8\. Printing statistics\./,$p' sim/yosys.log > results/yosys_stat.txt
    if grep -qE '\$_?DLATCH' results/yosys_stat.txt; then
        echo "ERROR: Inferred latch detected in synthesis!"
        exit 1
    fi
    echo "Synthesis complete (0 latches). Stats saved to results/yosys_stat.txt"
}

CMD="${1:-all}"
case "$CMD" in
    lint)  run_lint ;;
    test)  run_test ;;
    sv)    run_sv ;;
    synth) run_synth ;;
    all)
        run_lint
        run_test
        run_synth
        ;;
    *)
        echo "Usage: ./run.sh [lint|test|sv|synth|all]"
        exit 1
        ;;
esac
