#!/usr/bin/env python3
"""
RV32IM Assembler Wrapper
Assembles RISC-V assembly source into Verilog $readmemh hex memory file.
Usage: python3 tools/rvasm.py <source.s> <output.hex> [word_count]
"""

import sys
import os
import shutil
import struct
import subprocess

def find_tool(name):
    # Check PATH first
    p = shutil.which(name)
    if p:
        return p
    # Check default Xilinx / HARDWARE location
    hw_bin = f"/home/sqv/HARDWARE/2026.1/gnu/riscv/lin/bin/{name}"
    if os.path.isfile(hw_bin) and os.access(hw_bin, os.X_OK):
        return hw_bin
    return None

def main():
    if len(sys.argv) < 3:
        print("Usage: python3 tools/rvasm.py <source.s> <output.hex> [word_count]")
        sys.exit(1)

    src_file = sys.argv[1]
    hex_file = sys.argv[2]
    word_count = int(sys.argv[3]) if len(sys.argv) > 3 else 1024

    as_bin = find_tool("riscv64-unknown-elf-as") or find_tool("riscv32-unknown-elf-as")
    ld_bin = find_tool("riscv64-unknown-elf-ld") or find_tool("riscv32-unknown-elf-ld")
    objcopy_bin = find_tool("riscv64-unknown-elf-objcopy") or find_tool("riscv32-unknown-elf-objcopy")

