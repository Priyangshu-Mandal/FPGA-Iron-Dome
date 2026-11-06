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
import tempfile

def find_tool(name):
    # Check PATH first
    p = shutil.which(name)
    if p:
        return p
    p_exe = shutil.which(f"{name}.exe")
    if p_exe:
        return p_exe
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

    as_bin = find_tool("riscv64-unknown-elf-as") or find_tool("riscv32-unknown-elf-as") or find_tool("riscv-none-elf-as")
    ld_bin = find_tool("riscv64-unknown-elf-ld") or find_tool("riscv32-unknown-elf-ld") or find_tool("riscv-none-elf-ld")
    objcopy_bin = find_tool("riscv64-unknown-elf-objcopy") or find_tool("riscv32-unknown-elf-objcopy") or find_tool("riscv-none-elf-objcopy")

    if not as_bin or not ld_bin or not objcopy_bin:
        sys.exit("Error: RISC-V GNU toolchain (as, ld, objcopy) not found in PATH or /home/sqv/HARDWARE/2026.1/gnu/riscv/lin/bin.")

    temp_dir = tempfile.gettempdir()
    obj_file = os.path.join(temp_dir, "rvasm_temp.o")
    elf_file = os.path.join(temp_dir, "rvasm_temp.elf")
    bin_file = os.path.join(temp_dir, "rvasm_temp.bin")

    try:
        # 1. Assemble
        subprocess.run([as_bin, "-march=rv32im", "-mabi=ilp32", src_file, "-o", obj_file], check=True)

        # 2. Link
        subprocess.run([ld_bin, "-melf32lriscv", "-Ttext", "0x00000000", obj_file, "-o", elf_file], check=True)

        # 3. Extract raw binary
        subprocess.run([objcopy_bin, "-O", "binary", elf_file, bin_file], check=True)

        with open(bin_file, "rb") as f:
            raw_bytes = f.read()

        # 4. Generate 32-bit hex words
        words = []
        for i in range(0, len(raw_bytes), 4):
            chunk = raw_bytes[i:i+4]
            if len(chunk) < 4:
                chunk = chunk.ljust(4, b'\x00')
            val = struct.unpack("<I", chunk)[0]
            words.append(val)

        # Pad with NOPs (0x00000013)
        while len(words) < word_count:
            words.append(0x00000013)

        os.makedirs(os.path.dirname(os.path.abspath(hex_file)), exist_ok=True)
        with open(hex_file, "w") as f:
            for w in words[:word_count]:
                f.write(f"{w:08x}\n")

        print(f"Successfully generated {hex_file} ({len(raw_bytes)//4} code words, {word_count} total words).")

    finally:
        for tmp in (obj_file, elf_file, bin_file):
            if os.path.exists(tmp):
                try:
                    os.remove(tmp)
                except OSError:
                    pass

if __name__ == "__main__":
    main()
