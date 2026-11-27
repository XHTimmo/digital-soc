#!/usr/bin/env python3
"""Validate the portable, pad-free Digital production filelist and RTL copies."""
import argparse
import hashlib
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]


def sources():
    names = [line.strip() for line in (ROOT / 'asic.f').read_text().splitlines()
             if line.strip() and not line.lstrip().startswith('#')]
    if not names or len(names) != len(set(names)):
        raise ValueError('production filelist is empty or contains duplicates')
    modules = set()
    for name in names:
        path = Path(name)
        if path.is_absolute() or '..' in path.parts or path.parts[0] != 'rtl':
            raise ValueError(f'nonportable production source: {name}')
        text = (ROOT / path).read_text()
        for module in re.findall(r'^\s*module\s+(\w+)', text, re.M):
            if module in modules:
                raise ValueError(f'duplicate module {module}')
            modules.add(module)
        if re.search(r'\b(?:MPSoCDigitalAsicTop|tc_io_\w+|P65_\w+)\b', text):
            raise ValueError(f'pad wrapper/model in production source: {name}')
    if not {'MPSoCDigital', 'SCPUFrameDesign'} <= modules:
        raise ValueError('production sources must contain MPSoCDigital and SCPUFrameDesign')
    return names


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--frame', type=Path)
    parser.add_argument('--backend-origin', type=Path)
    parser.add_argument('--top', default='SCPUFrameDesign')
    args = parser.parse_args()
    try:
        names = sources()
        for name in names:
            source = ROOT / name
            if args.frame:
                mirror = args.frame / 'designs/scpu/rtl' / source.name
                if mirror.read_bytes() != source.read_bytes():
                    raise ValueError(f'Frame RTL differs: {mirror}')
            if args.backend_origin:
                candidates = list(args.backend_origin.rglob(source.name))
                if len(candidates) != 1 or candidates[0].read_bytes() != source.read_bytes():
                    raise ValueError(f'backend netlist source is stale or ambiguous: {name}; rebuild from frozen RTL')
        if args.backend_origin:
            constraint_name = args.top + '.sdc'
            constraints = list(args.backend_origin.rglob(constraint_name))
            expected = ROOT/'constraints'/constraint_name
            if len(constraints) != 1 or constraints[0].read_bytes() != expected.read_bytes():
                raise ValueError(f'backend constraints are stale or ambiguous; rebuild from current {args.top} SDC')
        if args.frame:
            if (ROOT/'tb/eeprom_24c02.sv').read_bytes() != (args.frame/'designs/scpu/tests/eeprom_24c02.sv').read_bytes():
                raise ValueError('Frame EEPROM verification model differs from Digital model')
    except (OSError, ValueError) as exc:
        parser.exit(1, f'SOURCE CHECK FAIL: {exc}\n')
    digest = hashlib.sha256(b''.join((ROOT / n).read_bytes() for n in names)).hexdigest()
    print(f'DIGITAL SOURCE CHECK PASS: production_top=SCPUFrameDesign files={len(names)} sha256={digest}')


if __name__ == '__main__':
    main()
