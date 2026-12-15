#!/usr/bin/env python3
"""Read-only AAB ELF alignment gate; not a device/ZIP-alignment certificate."""
import struct
import sys
import zipfile


def check(data, name):
    if data[:6] != b'\x7fELF\x02\x01':
        raise ValueError(f'{name}: expected little-endian ELF64')
    offset = struct.unpack_from('<Q', data, 32)[0]
    size, count = struct.unpack_from('<HH', data, 54)
    if size < 56 or offset + size * count > len(data):
        raise ValueError(f'{name}: invalid program headers')
    loads = []
    for i in range(count):
        pos = offset + i * size
        if struct.unpack_from('<I', data, pos)[0] == 1:
            alignment = struct.unpack_from('<Q', data, pos + 48)[0]
            loads.append(alignment)
    if not loads or any(a < 16384 or a & (a - 1) for a in loads):
        raise ValueError(f'{name}: incompatible LOAD alignment {loads}')
    return loads


def main(path):
    with zipfile.ZipFile(path) as bundle:
        names = [n for n in bundle.namelist() if '/lib/arm64-v8a/' in n and n.endswith('.so')]
        if not names:
            raise ValueError('No ARM64 native libraries in AAB')
        required = {'libapp.so', 'libflutter.so', 'libthermion_dart.so'}
        if not required.issubset({n.rsplit('/', 1)[-1] for n in names}):
            raise ValueError('Missing required ARM64 runtime libraries')
        for name in names:
            print(name, check(bundle.read(name), name))
        print(f'{len(names)} ARM64 libraries passed ELF alignment checks; device verification remains separate.')


if __name__ == '__main__':
    main(sys.argv[1])
