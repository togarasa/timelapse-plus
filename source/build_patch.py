"""Build the Timelapse Plus patch for a COPY of Timelapse TL.EXE (Steam build, sha256 8ec5a96c...).

Usage: python build_patch.py TL.EXE patch.json [TL_Plus.exe]

Patches:
  1. GetSystemMetrics(SM_CXSCREEN/SM_CYSCREEN) -> 640/480 for the main and cover window
     (window becomes a plain 640x480 window instead of full-screen).
  2. After the main window is created, hook BitBlt (to note when the game last drew) and install
     a 15 ms timer that copies the finished frame to the window once the game has not drawn for
     IDLE_MS. Fixes the black Functions/Open screens under Windows' 8-bit emulation without
     painting over videos.
  3. Don't paint Windows' system colours black/white, and don't "restore" them from an empty table.
Outputs a JSON list of {offset, old, new} for the PowerShell launcher, and optionally a patched exe.
"""
import json, struct, sys
import keystone

src = sys.argv[1]
out_json = sys.argv[2]
out_exe = sys.argv[3] if len(sys.argv) > 3 else None

d = bytearray(open(src, 'rb').read())
pe = struct.unpack_from('<I', d, 0x3c)[0]
nsec = struct.unpack_from('<H', d, pe + 6)[0]
opt = struct.unpack_from('<H', d, pe + 20)[0]
base = struct.unpack_from('<I', d, pe + 24 + 28)[0]
secs = []
for i in range(nsec):
    o = pe + 24 + opt + i * 40
    vs, va, rs, ro = struct.unpack_from('<IIII', d, o + 8)
    secs.append((o, vs, va, rs, ro))

def off(v):
    for o, vs, va, rs, ro in secs:
        if base + va <= v < base + va + rs:
            return ro + v - base - va
    raise ValueError(hex(v))

ks = keystone.Ks(keystone.KS_ARCH_X86, keystone.KS_MODE_32)
def asm(code, addr):
    enc, _ = ks.asm(code, addr)
    return bytes(enc)

CAVE = 0x459630
GSM_IAT, SETTIMER_IAT = 0x48E630, 0x48E73C
BITBLT_IAT, TGT_IAT = 0x48E494, 0x48E7A8
LAST_BLIT, ORIG_BITBLT = 0x48F7F0, 0x48F7F4   # spare bytes at the end of the writable .idata section
IDLE_MS = 100
PRESENT, SETPORT, ALLOC = 0x44D320, 0x40A050, 0x442960
CURPORT = 0x462468

# --- cave layout -------------------------------------------------------------
gsm_stub = CAVE                       # GetSystemMetrics replacement (stdcall, 1 arg)
gsm_code = f"""
    mov eax, dword ptr [esp+4]
    test eax, eax
    je r640
    cmp eax, 1
    je r480
    jmp dword ptr [{GSM_IAT:#x}]
r640: mov eax, 640
    ret 4
r480: mov eax, 480
    ret 4
"""
b_gsm = asm(gsm_code, gsm_stub)
rect_addr = gsm_stub + len(b_gsm) + (-(gsm_stub + len(b_gsm)) % 4)
b_rect = bytes.fromhex('00000000E0018002')          # Mac Rect {top 0, left 0, bottom 480, right 640}
timer_proc = rect_addr + 8
timer_code = f"""
    call dword ptr [{TGT_IAT:#x}]
    sub eax, dword ptr [{LAST_BLIT:#x}]
    cmp eax, {IDLE_MS}
    jb skip
    push dword ptr [{LAST_BLIT:#x}]
    push esi
    push edi
    sub esp, 0x80
    cld
    mov esi, {CURPORT:#x}
    mov edi, esp
    mov ecx, 0x1f
    rep movsd dword ptr es:[edi], dword ptr [esi]
    push {rect_addr:#x}
    call {PRESENT:#x}
    add esp, 4
    push esp
    call {SETPORT:#x}
    add esp, 4
    add esp, 0x80
    pop edi
    pop esi
    pop dword ptr [{LAST_BLIT:#x}]
skip:
    ret 0x10
"""
b_timer = asm(timer_code, timer_proc)
init = timer_proc + len(b_timer)
init_code = f"""
    mov eax, dword ptr [{BITBLT_IAT:#x}]
    mov dword ptr [{ORIG_BITBLT:#x}], eax
    mov dword ptr [{BITBLT_IAT:#x}], HOOK
    push {timer_proc:#x}
    push 15
    push 0x5441
    push edi
    call dword ptr [{SETTIMER_IAT:#x}]
    push 0x74
    call {ALLOC:#x}
    jmp 0x4402f8
"""
b_init_probe = asm(init_code.replace('HOOK', '0x11111111'), init)
hook = init + len(b_init_probe)
init_code = init_code.replace('HOOK', f'{hook:#x}')
b_init = asm(init_code, init)
assert len(b_init) == len(b_init_probe)
hook_code = f"""
    call dword ptr [{TGT_IAT:#x}]
    mov dword ptr [{LAST_BLIT:#x}], eax
    jmp dword ptr [{ORIG_BITBLT:#x}]
"""
b_hook = asm(hook_code, hook)
cave_end = hook + len(b_hook)

cave = bytearray(cave_end - CAVE)
def put(addr, b): cave[addr - CAVE: addr - CAVE + len(b)] = b
put(gsm_stub, b_gsm); put(rect_addr, b_rect); put(timer_proc, b_timer); put(init, b_init); put(hook, b_hook)

patches = []
def add(va, new, expect=None):
    o = off(va)
    old = bytes(d[o:o + len(new)])
    if expect is not None:
        assert old.startswith(bytes.fromhex(expect)), (hex(va), old.hex())
    patches.append({'va': hex(va), 'offset': o, 'old': old.hex(), 'new': new.hex()})
    d[o:o + len(new)] = new

add(0x4066A6, b'\xBF' + gsm_stub.to_bytes(4, 'little') + b'\x90', '8B3D30E64800')   # cover window size
add(0x4401AD, b'\xBE' + gsm_stub.to_bytes(4, 'little') + b'\x90', '8B3530E64800')   # main window bounds
add(0x4402F1, asm(f'jmp {init:#x}', 0x4402F1) + b'\x90\x90', '6A74E8')               # hook after CreateWindow (check first 3 bytes)
add(0x405E90, b'\xC3', '68')                                                       # don't paint Windows' system colours black/white
add(0x405E40, asm('jmp 0x405e52', 0x405E40), '68C8')                        # don't "restore" system colours from an empty table
add(CAVE, bytes(cave), '00' * len(cave))

# grow .text VirtualSize so the cave is mapped as code
so, vs, va, rs, ro = secs[0]
need = cave_end - base - va
vs_patch = None
if vs < need:
    o = so + 8
    vs_patch = {'offset': o, 'old': d[o:o+4].hex(), 'new': need.to_bytes(4, 'little').hex()}
    d[o:o+4] = need.to_bytes(4, 'little')
    patches.append({'va': 'text.VirtualSize', **vs_patch})

print(f'cave {CAVE:#x}-{cave_end:#x} ({cave_end - CAVE} bytes), timer {timer_proc:#x}, init {init:#x}, hook {hook:#x}')
json.dump(patches, open(out_json, 'w'), indent=1)
if out_exe:
    open(out_exe, 'wb').write(d)
    print('written', out_exe)

