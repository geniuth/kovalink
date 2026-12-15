"""Run with python3 -m unittest discover -s tool -p 'test_aab_alignment.py'."""
import struct
import unittest
from check_aab_alignment import check


def elf(alignment):
    data = bytearray(120)
    data[:6] = b'\x7fELF\x02\x01'
    struct.pack_into('<Q', data, 32, 64)
    struct.pack_into('<HH', data, 54, 56, 1)
    struct.pack_into('<I', data, 64, 1)
    struct.pack_into('<Q', data, 112, alignment)
    return data


class AlignmentTest(unittest.TestCase):
    def test_valid(self):
        for value in (16384, 65536):
            self.assertEqual(check(elf(value), 'valid'), [value])

    def test_invalid_alignment(self):
        for value in (0, 4096, 16385):
            with self.subTest(value=value), self.assertRaises(ValueError):
                check(elf(value), 'invalid')

    def test_truncated_program_header(self):
        with self.assertRaises(ValueError):
            check(elf(16384)[:-1], 'truncated')

    def test_not_elf(self):
        with self.assertRaises(ValueError):
            check(b'not ELF', 'invalid')
