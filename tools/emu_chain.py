import sys, struct
from unicorn import *
from unicorn.arm_const import *

KERNEL = sys.argv[1] if len(sys.argv) > 1 else "/tmp/kernel_osu.bin"
BLOB   = sys.argv[2] if len(sys.argv) > 2 else "/tmp/cave.bin"
MEMCPY = int(sys.argv[3], 16) if len(sys.argv) > 3 else 0xC06EB120
UMH    = int(sys.argv[4], 16) if len(sys.argv) > 4 else 0xC003F69C
LDM    = int(sys.argv[5], 16) if len(sys.argv) > 5 else 0xC0733F3C
COH    = int(sys.argv[6], 16) if len(sys.argv) > 6 else 0xC001E288

BASE   = 0xC0008000
CAVE   = 0xC0008400
DEST   = CAVE - 40
FAKE_SP= CAVE + 0xA00
SC     = 0xC1500000

mu = Uc(UC_ARCH_ARM, UC_MODE_ARM)
mu.mem_map(0xC0000000, 0x2000000)
# SC lies inside the kernel mapping (0xC0000000+32MB) - no extra map needed
mu.mem_write(BASE, open(KERNEL, "rb").read())
mu.mem_write(SC, open(BLOB, "rb").read())

trace = []
def code_hook(uc, address, size, user):
    trace.append(address)
    if len(trace) > 20000:
        uc.emu_stop()

def do_memcpy(dst, src, n, uc, address):
    print(f"[memcpy] dst={dst:#x} src={src:#x} len={n:#x}")
    buf = uc.mem_read(src, n)
    uc.mem_write(dst, bytes(buf))
    uc.reg_write(UC_ARM_REG_PC, uc.reg_read(UC_ARM_REG_LR))

def hook_addr(target, name):
    def h(uc, address, size, user):
        if address == target:
            print(f"[{name}] reached at {address:#x}")
            uc.emu_stop()
    return h

mu.hook_add(UC_HOOK_CODE, code_hook)
mu.hook_add(UC_HOOK_CODE, lambda uc, a, s, u: do_memcpy(uc.reg_read(UC_ARM_REG_R0), uc.reg_read(UC_ARM_REG_R1), uc.reg_read(UC_ARM_REG_R2), uc, a) if a == MEMCPY else None)
mu.hook_add(UC_HOOK_CODE, hook_addr(UMH, "umh"))
# no caches in the emulator: treat the cache maintenance call as a no-op
def skip_coherent(uc, address, size, user):
    if address == COH:
        print(f"[coherent] skipped at {address:#x}")
        uc.reg_write(UC_ARM_REG_PC, uc.reg_read(UC_ARM_REG_LR))
mu.hook_add(UC_HOOK_CODE, skip_coherent)

mu.reg_write(UC_ARM_REG_R5, DEST)
mu.reg_write(UC_ARM_REG_R12, SC)
mu.reg_write(UC_ARM_REG_FP, CAVE + 40)
mu.reg_write(UC_ARM_REG_SP, FAKE_SP)
mu.reg_write(UC_ARM_REG_PC, LDM)

try:
    mu.emu_start(LDM, 0, count=20000)
except UcError as e:
    print(f"[FAULT] {e} at pc={mu.reg_read(UC_ARM_REG_PC):#x} lr={mu.reg_read(UC_ARM_REG_LR):#x} sp={mu.reg_read(UC_ARM_REG_SP):#x}")
print("[trace tail]", " ".join(f"{a:#x}" for a in trace[-15:]))
