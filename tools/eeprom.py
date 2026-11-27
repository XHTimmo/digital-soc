"""Program a Digital SoC V2 AT24C04 through its UART command port."""
import argparse
from binascii import crc_hqx
from pathlib import Path
import sys
import time

import serial


def number(text):
    return int(text, 0)


def exchange(port, command, address, value=None):
    frame = command + address.to_bytes(2, "big")
    if value is not None:
        frame += bytes([value])
    if port.write(frame) != len(frame):
        raise OSError("short serial write")
    status = port.read(1)
    if status != b"\x00":
        reason = {b"": "response timeout", b"\x01": "invalid address",
                  b"\x02": "EEPROM did not acknowledge"}.get(status, f"status {status.hex()}")
        raise OSError(f"{command.decode()} at 0x{address:03x}: {reason}")
    if command == b"e":
        data = port.read(1)
        if not data:
            raise OSError(f"missing read data at 0x{address:03x}")
        return data[0]


def verify(port, address, value):
    if exchange(port, b"e", address) != value:
        raise OSError(f"readback mismatch at 0x{address:03x}")


def write_checked(port, address, value):
    exchange(port, b"E", address, value)
    verify(port, address, value)


def program(port, payload, tile, enable):
    write_checked(port, 2, 0)
    header = b"SR\x01" + crc_hqx(payload, 0xffff).to_bytes(2, "big")
    sections = [(3, header), (0x100, payload)]
    if tile is not None:
        sections.insert(0, (0, bytes([0xa5, tile])))
    for start, data in sections:
        for address, value in enumerate(data, start):
            exchange(port, b"E", address, value)
    for start, data in sections:
        for address, value in enumerate(data, start):
            verify(port, address, value)
    if enable:
        write_checked(port, 2, 1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", help="e.g. /dev/ttyUSB0 or COM3")
    parser.add_argument("--baud", type=int, default=115200)
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("read", "write"):
        sub = commands.add_parser(name)
        sub.add_argument("address", type=number)
        if name == "write":
            sub.add_argument("value", type=number)
    flash = commands.add_parser("flash", help="program a 256-byte SRAM payload")
    flash.add_argument("image", type=Path)
    flash.add_argument("--tile", type=number, help="set the stored boot Tile (0..127)")
    flash.add_argument("--no-autoload", action="store_true")
    args = parser.parse_args()
    if args.command == "flash":
        payload = args.image.read_bytes()
        if len(payload) != 256 or (args.tile is not None and not 0 <= args.tile <= 127):
            parser.error("flash requires a 256-byte image and a Tile in 0..127")
    elif not 0 <= args.address <= 511 or (args.command == "write" and not 0 <= args.value <= 255):
        parser.error("address must be 0..511, value must be 0..255")
    with serial.Serial(args.port, args.baud, timeout=1, write_timeout=1) as port:
        # Let a stale partial UART command expire before sending a new frame.
        time.sleep(0.15)
        port.reset_input_buffer()
        exchange(port, b"e", 2)
        if args.command == "flash":
            program(port, payload, args.tile, not args.no_autoload)
            print("256 SRAM bytes and boot settings written and verified")
        elif args.command == "write":
            write_checked(port, args.address, args.value)
            print("Written and verified")
        else:
            print(f"0x{exchange(port, b'e', args.address):02X}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, serial.SerialException) as error:
        sys.exit(str(error))
