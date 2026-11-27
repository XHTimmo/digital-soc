#!/usr/bin/env python3
"""Execute SDC against actual RTL ports in both supported naming conventions.

This tests port coverage and Tcl validity, not a timing engine or STA result.
"""
import re
import subprocess
from check_sources import ROOT


def main():
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--top', default='SCPUFrameDesign')
    args = parser.parse_args()
    text = (ROOT/'rtl/soc'/f'{args.top}.sv').read_text()
    marker = f'module {args.top}'
    header = text.split(marker, 1)[1].split(') (', 1)[1].split(');', 1)[0]
    for flat in (False, True):
        directions = dict(input=[], output=[])
        chunks = re.split(r'\b(input|output)\b', header)[1:]
        for direction, declaration in zip(chunks[::2], chunks[1::2]):
            width = re.search(r'\[(\d+):(\d+)\]', declaration)
            if not width and 'IO_WIDTH-1:0' in declaration:
                width = (None, '65', '0')
            declaration = re.sub(r'\[[^]]+\]', '', declaration)
            for name in declaration.replace(',', ' ').split():
                if name in ('wire', 'reg', 'logic'):
                    continue
                if width:
                    for bit in range(int(width[2]), int(width[1])+1):
                        directions[direction].append(f'{name}_{bit}' if flat else f'{name}[{bit}]')
                else:
                    directions[direction].append(name)
        ports = directions['input'] + directions['output']
        script = 'set known {'+' '.join(ports)+'}\n'
        script += r'''
proc get_ports {args} {
  global known
  set query [lindex $args end]
  if {[lsearch $args -regexp] >= 0} {
    return [lsearch -all -inline -regexp $known $query]
  }
  foreach name $query { if {$name ni $known} { error "Unknown port $name" } }
  return $query
}
proc get_clocks {args} { return CORE_CLK }
proc create_clock {args} {}
proc set_clock_uncertainty {args} {}
proc set_clock_transition {args} {}
proc set_input_transition {args} {}
proc set_input_delay {args} { global seen_in; set seen_in [lindex $args end] }
proc set_output_delay {args} { global seen_out; set seen_out [lindex $args end] }
'''
        script += (ROOT/'constraints'/f'{args.top}.sdc').read_text()
        script += '\nputs "INPUT:$seen_in"\nputs "OUTPUT:$seen_out"\n'
        result = subprocess.run(['tclsh'], input=script, text=True, capture_output=True, check=True)
        if result.stderr:
            raise SystemExit(result.stderr)
        observed = dict(line.split(':', 1) for line in result.stdout.splitlines())
        assert {p.strip('{}') for p in observed['INPUT'].split()} == set(directions['input']) - {'clock'}
        assert {p.strip('{}') for p in observed['OUTPUT'].split()} == set(directions['output'])
        print(f'SDC PORT CHECK PASS: top={args.top} {"scalar" if flat else "vector"} names, '
              f'{len(directions["input"])-1} inputs / {len(directions["output"])} outputs')


if __name__ == '__main__':
    main()
