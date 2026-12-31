# run.ps1
# Windows PowerShell runner for Icarus Verilog 12.0 (iverilog / vvp)
# Usage: .
un.ps1 test

param(
    [string]$Command = "test"
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

# Add default C:iverilogin to PATH if iverilog is not already found
if (-not (Get-Command iverilog -ErrorAction SilentlyContinue)) {
    if (Test-Path "C:iveriloginiverilog.exe") {
        $env:PATH = "C:iverilogin;" + $env:PATH
    } else {
        Write-Error "iverilog not found in PATH or C:iverilogin"
        exit 1
    }
}

New-Item -ItemType Directory -Force -Path "sim" | Out-Null
New-Item -ItemType Directory -Force -Path "results" | Out-Null

$RtlFiles = @(
    "rtl/cdc_sync.v",
    "rtl/async_fifo.v",
    "rtl/axi4lite_slave.v",
    "rtl/axi4lite_async_fifo_top.v"
)

function Invoke-Tests {
    Write-Host "=== [TEST] Icarus Verilog: tb_async_fifo ==="
    & iverilog -g2012 -Wall -o sim/tb_async_fifo.vvp rtl/cdc_sync.v rtl/async_fifo.v tb/tb_async_fifo.sv
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & vvp sim/tb_async_fifo.vvp
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Write-Host "=== [TEST] Icarus Verilog: tb_axi4lite_subsystem ==="
    & iverilog -g2012 -Wall -o sim/tb_axi4lite_subsystem.vvp @RtlFiles tb/tb_axi4lite_subsystem.sv
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & vvp sim/tb_axi4lite_subsystem.vvp
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Write-Host "=== [TEST] Icarus Verilog: tb_tx_partial_wstrb ==="
    & iverilog -g2012 -Wall -o sim/tb_tx_partial_wstrb.vvp @RtlFiles tb/tb_tx_partial_wstrb.sv
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & vvp sim/tb_tx_partial_wstrb.vvp
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Write-Host "=== [TEST] Icarus Verilog: tb_soft_reset_gap ==="
    & iverilog -g2012 -Wall -o sim/tb_soft_reset_gap.vvp @RtlFiles tb/tb_soft_reset_gap.sv
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & vvp sim/tb_soft_reset_gap.vvp
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Write-Host "=== [TEST] Icarus Verilog: tb_domain_reset ==="
    & iverilog -g2012 -Wall -o sim/tb_domain_reset.vvp @RtlFiles tb/tb_domain_reset.sv
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & vvp sim/tb_domain_reset.vvp
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Write-Host "=== [TEST] Icarus Verilog: tb_enable_tx_valid ==="
    & iverilog -g2012 -Wall -o sim/tb_enable_tx_valid.vvp @RtlFiles tb/tb_enable_tx_valid.sv
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & vvp sim/tb_enable_tx_valid.vvp
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Write-Host "All Icarus Verilog tests passed. VCD written to results/axi4lite_cdc.vcd"
}

switch ($Command.ToLower()) {
    "test" { Invoke-Tests }
    default {
        Write-Host "Usage: .
un.ps1 test"
        exit 1
    }
}
