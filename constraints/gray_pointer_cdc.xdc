# Gray-pointer CDC constraints for axi4lite_async_fifo_top.
# Requires the design clocks to be named "aclk" and "pclk" in the parent XDC.
# Constrain only source Gray-pointer flops to the first synchronizer stage.
# Do NOT apply broad asynchronous clock-group false paths to these nets, or
# these max-delay/bus-skew checks may be masked.

set aclk_period [get_property PERIOD [get_clocks aclk]]
set pclk_period [get_property PERIOD [get_clocks pclk]]
set tx_gray_src [get_pins -hier -filter {NAME =~ *u_tx_fifo/wgray_reg*/Q}]
set tx_gray_dst [get_pins -hier -filter {NAME =~ *u_tx_fifo/u_sync_w2r/sync_pipe_reg[0]*/D}]
set tx_rgray_src [get_pins -hier -filter {NAME =~ *u_tx_fifo/rgray_reg*/Q}]
set tx_rgray_dst [get_pins -hier -filter {NAME =~ *u_tx_fifo/u_sync_r2w/sync_pipe_reg[0]*/D}]

set rx_gray_src [get_pins -hier -filter {NAME =~ *u_rx_fifo/wgray_reg*/Q}]
set rx_gray_dst [get_pins -hier -filter {NAME =~ *u_rx_fifo/u_sync_w2r/sync_pipe_reg[0]*/D}]
set rx_rgray_src [get_pins -hier -filter {NAME =~ *u_rx_fifo/rgray_reg*/Q}]
set rx_rgray_dst [get_pins -hier -filter {NAME =~ *u_rx_fifo/u_sync_r2w/sync_pipe_reg[0]*/D}]

# Gray bus propagation should complete within 80% of the receiving clock period.
# The bus-skew bound helps preserve near-simultaneous arrival of Gray bits.
set_max_delay -datapath_only [expr 0.8 * $pclk_period] -from $tx_gray_src -to $tx_gray_dst
set_bus_skew [expr 0.8 * $pclk_period] -from $tx_gray_src -to $tx_gray_dst
set_max_delay -datapath_only [expr 0.8 * $aclk_period] -from $tx_rgray_src -to $tx_rgray_dst
set_bus_skew [expr 0.8 * $aclk_period] -from $tx_rgray_src -to $tx_rgray_dst

set_max_delay -datapath_only [expr 0.8 * $aclk_period] -from $rx_gray_src -to $rx_gray_dst
set_bus_skew [expr 0.8 * $aclk_period] -from $rx_gray_src -to $rx_gray_dst
set_max_delay -datapath_only [expr 0.8 * $pclk_period] -from $rx_rgray_src -to $rx_rgray_dst
set_bus_skew [expr 0.8 * $pclk_period] -from $rx_rgray_src -to $rx_rgray_dst

# Validate that synthesis names matched; update patterns if tool/netlist naming differs.
foreach group [list $tx_gray_src $tx_gray_dst $tx_rgray_src $tx_rgray_dst \
                    $rx_gray_src $rx_gray_dst $rx_rgray_src $rx_rgray_dst] {
  if {[llength $group] == 0} {
    error "Gray-pointer CDC XDC query matched no pins. Check synthesized hierarchy and register names."
  }
}
