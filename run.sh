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

    echo "=== [TEST] Icarus Verilog: tb_tx_partial_wstrb ==="
    iverilog -g2012 -Wall -o sim/tb_tx_partial_wstrb.vvp "${RTL_FILES[@]}" tb/tb_tx_partial_wstrb.sv
    vvp sim/tb_tx_partial_wstrb.vvp

    echo "=== [TEST] Icarus Verilog: tb_soft_reset_gap ==="
    iverilog -g2012 -Wall -o sim/tb_soft_reset_gap.vvp "${RTL_FILES[@]}" tb/tb_soft_reset_gap.sv
    vvp sim/tb_soft_reset_gap.vvp

    echo "=== [TEST] Icarus Verilog: tb_domain_reset ==="
    iverilog -g2012 -Wall -o sim/tb_domain_reset.vvp "${RTL_FILES[@]}" tb/tb_domain_reset.sv
    vvp sim/tb_domain_reset.vvp

    echo "=== [TEST] Icarus Verilog: tb_enable_tx_valid ==="
    iverilog -g2012 -Wall -o sim/tb_enable_tx_valid.vvp "${RTL_FILES[@]}" tb/tb_enable_tx_valid.sv
    vvp sim/tb_enable_tx_valid.vvp

    if command -v verilator >/dev/null 2>&1; then
        echo "=== [TEST] Verilator: tb_async_fifo ==="
        verilator --binary --timing -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC             --top-module tb_async_fifo -Mdir sim/obj_fifo             rtl/cdc_sync.v rtl/async_fifo.v tb/tb_async_fifo.sv
        ./sim/obj_fifo/Vtb_async_fifo

        echo "=== [TEST] Verilator: tb_axi4lite_subsystem ==="
        verilator --binary --timing -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-CASEINCOMPLETE             --top-module tb_axi4lite_subsystem -Mdir sim/obj_subsys             "${RTL_FILES[@]}" tb/tb_axi4lite_subsystem.sv
        ./sim/obj_subsys/Vtb_axi4lite_subsystem

        echo "=== [TEST] Verilator: tb_tx_partial_wstrb ==="
        verilator --binary --timing -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC --top-module tb_tx_partial_wstrb -Mdir sim/obj_partial             "${RTL_FILES[@]}" tb/tb_tx_partial_wstrb.sv
        ./sim/obj_partial/Vtb_tx_partial_wstrb

        echo "=== [TEST] Verilator: tb_soft_reset_gap ==="
        verilator --binary --timing -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC --top-module tb_soft_reset_gap -Mdir sim/obj_gap             "${RTL_FILES[@]}" tb/tb_soft_reset_gap.sv
        ./sim/obj_gap/Vtb_soft_reset_gap

        echo "=== [TEST] Verilator: tb_domain_reset ==="
        verilator --binary --timing -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC --top-module tb_domain_reset -Mdir sim/obj_dr             "${RTL_FILES[@]}" tb/tb_domain_reset.sv
        ./sim/obj_dr/Vtb_domain_reset

        echo "=== [TEST] Verilator: tb_enable_tx_valid ==="
        verilator --binary --timing -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC --top-module tb_enable_tx_valid -Mdir sim/obj_en             "${RTL_FILES[@]}" tb/tb_enable_tx_valid.sv
        ./sim/obj_en/Vtb_enable_tx_valid
    fi
}

run_sv() {
    echo "=== [TEST] Verilator: tb_axi4lite_sv_random (SVA + constrained-random, multi-seed) ==="
    if ! verilator --binary --assert --timing --top-module tb_axi4lite_sv_random \
        -Mdir sim/obj_sv_random \
        "${RTL_FILES[@]}" sv_verif/axi4lite_sva_checker.sv sv_verif/tb_axi4lite_sv_random.sv \
        > sim/sv_build.log 2>&1; then
        cat sim/sv_build.log
        exit 1
    fi

    local seeds="${SV_SEEDS:-1 2 3 4 5 6 7 8 9 10}"
    local seed
    mkdir -p sim/seeds

    # Seeds are independent, so run them together and report them in order.
    for seed in $seeds; do
        ./sim/obj_sv_random/Vtb_axi4lite_sv_random +seed="$seed" > "sim/seeds/seed_${seed}.log" 2>&1 &
    done

    ( set +e; ./sim/obj_sv_random/Vtb_axi4lite_sv_random +fault_aw_addr > sim/fault_aw.log 2>&1; echo $? > sim/fault_aw.status ) &
    ( set +e; ./sim/obj_sv_random/Vtb_axi4lite_sv_random +fault_w_drop > sim/fault_w.log 2>&1; echo $? > sim/fault_w.status ) &
    wait

    local failed=0
    local seeds_run=0
    local seeds_passed=0
    local total_passed=0
    local total_failed=0
    local min_bins=39
    local min_groups=13

    echo
    echo "Per-seed results:"
    for seed in $seeds; do
        local log="sim/seeds/seed_${seed}.log"
        seeds_run=$((seeds_run + 1))
        local summary
        summary=$(grep "tb_axi4lite_sv_random SUMMARY" "$log" || true)
        local passed failed_n bins groups
        passed=$(sed -n 's/.*SUMMARY: \([0-9][0-9]*\) passed, \([0-9][0-9]*\) failed.*/\1/p' "$log" | tail -1)
        failed_n=$(sed -n 's/.*SUMMARY: \([0-9][0-9]*\) passed, \([0-9][0-9]*\) failed.*/\2/p' "$log" | tail -1)
        bins=$(sed -n 's/.*FUNCTIONAL COVERAGE REPORT (\([0-9][0-9]*\)\/\([0-9][0-9]*\) bins hit).*/\1\/\2/p' "$log" | tail -1)
        groups=$(sed -n 's/.*assertion groups exercised: \([0-9][0-9]*\)\/\([0-9][0-9]*\).*/\1\/\2/p' "$log" | tail -1)
        passed=${passed:-0}
        failed_n=${failed_n:-1}
        total_passed=$((total_passed + passed))
        total_failed=$((total_failed + failed_n))
        if [ "$failed_n" -eq 0 ] && [ "$bins" = "39/39" ] && [ "$groups" = "13/13" ] && grep -q "SUMMARY" "$log"; then
            seeds_passed=$((seeds_passed + 1))
            printf "  seed %-3s PASS  %5s passed, %s failed, coverage %s, assertions %s\n" "$seed" "$passed" "$failed_n" "$bins" "$groups"
        else
            failed=1
            printf "  seed %-3s FAIL  %5s passed, %s failed, coverage %s, assertions %s\n" "$seed" "$passed" "$failed_n" "${bins:-?}" "${groups:-?}"
            tail -20 "$log"
        fi
    done

    echo
    echo "Coverage and assertion detail from seed 1:"
    sed -n '/SVA CHECKER HIT COUNTS/,/TRAFFIC/p' sim/seeds/seed_1.log | sed '$d'

    echo
    echo "=== [TEST] Negative check: AWADDR change while stalled ==="
    if [ "$(cat sim/fault_aw.status)" -eq 0 ]; then
        echo "ERROR: AWADDR fault was not caught"
        cat sim/fault_aw.log
        failed=1
    elif grep -q "a_awaddr_stable" sim/fault_aw.log; then
        echo "Caught as expected:"
        grep "Assertion failed" sim/fault_aw.log
    else
        echo "ERROR: AWADDR fault did not hit a_awaddr_stable"
        cat sim/fault_aw.log
        failed=1
    fi

    echo "=== [TEST] Negative check: WVALID drop while stalled ==="
    if [ "$(cat sim/fault_w.status)" -eq 0 ]; then
        echo "ERROR: WVALID fault was not caught"
        cat sim/fault_w.log
        failed=1
    elif grep -q "a_wvalid_stable" sim/fault_w.log; then
        echo "Caught as expected:"
        grep "Assertion failed" sim/fault_w.log
    else
        echo "ERROR: WVALID fault did not hit a_wvalid_stable"
        cat sim/fault_w.log
        failed=1
    fi

    echo
    echo "-----------------------------------------"
    echo "MULTI-SEED REGRESSION: ${seeds_passed}/${seeds_run} seeds passed"
    echo "Aggregate checks: ${total_passed} passed, ${total_failed} failed"
    echo "-----------------------------------------"
    if [ "$failed" -ne 0 ] || [ "$seeds_passed" -ne "$seeds_run" ]; then
        echo "SV regression FAILED"
        exit 1
    fi
    echo "SV regression PASSED"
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
