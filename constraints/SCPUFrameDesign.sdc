set clk_period 83.333
create_clock -name CORE_CLK -period $clk_period [get_ports clock]
set_clock_uncertainty -setup 0.5 [get_clocks CORE_CLK]
set_clock_uncertainty -hold 0.1 [get_clocks CORE_CLK]
set_clock_transition 0.1 [get_clocks CORE_CLK]

set io_delay [expr $clk_period * 0.20]
proc frame_bus_ports {name width} {
  set result {}
  for {set bit 0} {$bit < $width} {incr bit} {
    set pattern [format {^(%s_%d|%s\[%d\])$} $name $bit $name $bit]
    set port [get_ports -quiet -regexp $pattern]
    if {[llength $port] != 1} { error "Missing/ambiguous Frame port: $name bit $bit" }
    lappend result {*}$port
  }
  return $result
}
set io_input_ports [frame_bus_ports io_in 66]
set io_output_ports [concat [frame_bus_ports io_out 66] [frame_bus_ports io_oe 66]]
# These match the provisional Digital budgets, not a board timing signoff.
# reset is included; do not blanket-false-path reset recovery/removal arcs.
set all_input_ports [concat reset $io_input_ports]
set_input_delay -max $io_delay -clock CORE_CLK $all_input_ports
set_input_delay -min 0.0 -clock CORE_CLK $all_input_ports
set_output_delay -max $io_delay -clock CORE_CLK $io_output_ports
set_output_delay -min 0.0 -clock CORE_CLK $io_output_ports
set_input_transition 0.1 [concat clock $all_input_ports]
