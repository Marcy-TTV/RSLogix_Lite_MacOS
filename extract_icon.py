#!/usr/bin/env python3
"""Read RSLogix's Win32 application icon and write a Windows ICO file."""
import argparse
from pathlib import Path
import struct


def icon_from_pe(data: bytes) -> bytes:
    pe = struct.unpack_from("<I", data, 60)[0]
    if data[pe:pe + 4] != b"PE\0\0":
        raise ValueError("Expected a Windows PE executable")
    count = struct.unpack_from("<H", data, pe + 6)[0]
    optional_size = struct.unpack_from("<H", data, pe + 20)[0]
    sections = pe + 24 + optional_size
    resource_rva, _ = struct.unpack_from("<II", data, pe + 24 + 112)
    ranges = [
        struct.unpack_from("<IIII", data, sections + index * 40 + 8)
        for index in range(count)
    ]

    def offset(rva):
        for _, address, size, start in ranges:
            if address <= rva < address + size:
                return start + rva - address
        raise ValueError(f"Unmapped PE address: {rva:x}")

    resources = offset(resource_rva)

    def entries(relative):
        where = resources + (relative & 0x7fffffff)
        named, numbers = struct.unpack_from("<HH", data, where + 12)
        return [struct.unpack_from("<II", data, where + 16 + index * 8)
                for index in range(named + numbers)]

    def read_resource(relative):
        child = entries(relative)[0][1]
        address, length = struct.unpack_from("<II", data, resources + child)
        where = offset(address)
        return data[where:where + length]

    kinds = dict(entries(0))
    groups = entries(kinds[14])
    icons = dict(entries(kinds[3]))
    for group_id, group in groups:
        payload = read_resource(group)
        _, _, count = struct.unpack_from("<HHH", payload)
        if not count:
            continue
        directory = bytearray(struct.pack("<HHH", 0, 1, count))
        frames = []
        where = 6 + count * 16
        for index in range(count):
            row = 6 + index * 14
            icon_id = struct.unpack_from("<H", payload, row + 12)[0]
            frame = read_resource(icons[icon_id])
            directory.extend(payload[row:row + 8])
            directory.extend(struct.pack("<II", len(frame), where))
            frames.append(frame)
            where += len(frame)
        print(f"Windows icon group {group_id}")
        return bytes(directory) + b"".join(frames)
    raise ValueError("No Windows icon group found")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rs500_exe", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    args.destination.write_bytes(icon_from_pe(args.rs500_exe.read_bytes()))



if __name__ == "__main__":
    main()
