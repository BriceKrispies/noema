#!/usr/bin/env python3
"""The graphics-submission agreement run (WG-6398): nyn's executor (C:/dev/rho/executors/effect) and the
Noema build (Noema definitions of the handlers, the driver noema_fx_submit.c, the Vulkan shim), both over the
same deterministic stand-in for the Vulkan loader (plugins/nyn/harness/gx_stub.h), run the same scripted
batches sandboxed.  What is compared: the log of every Vulkan command each side entered (arguments and the
bytes of the structures passed), every result record, the handle table and the mapped bytes.  No Vulkan
instance or device is created, there is no GPU.  A coordinator check, not a suite test.

    python scripts/gxagree.py [--codes 3,4,...] [--per N] [--seed S] [--keep]
"""
import os, re, subprocess, sys, random

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
NYN = os.environ.get('NYN_DIR', 'C:/dev/rho')
TC = os.environ.get('NOEMA_LEAN_TOOLCHAIN', os.path.join(os.path.expanduser('~'), '.elan', 'toolchains', 'leanprover--lean4---v4.36.0').replace(os.sep, '/'))
OUT = os.path.join(ROOT, 'out', 'gxa')
DEMO = os.path.join(ROOT, '.lake', 'build', 'bin', 'noema-sandbox-demo.exe')
GPUAGREE = os.path.join(ROOT, '.lake', 'build', 'bin', 'noema-gpuagree.exe')
EFFECT = NYN + '/executors/effect'
MEM = '8589934592'
CODES = [1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,19,20,21,22,23,24,25,26,27,28,49,50,51,52,73]

def read(p): return open(p, encoding='utf8', errors='replace').read()

def inline(path, seen, dirs):
    out = []
    for line in read(path).split('\n'):
        m = re.match(r'\s*#\s*include\s+"([^"]+)"', line)
        if not m: out.append(line); continue
        name = m.group(1); base = os.path.basename(name)
        found = None
        for d in [os.path.dirname(path)] + dirs:
            c = os.path.join(d, base)
            if os.path.exists(c): found = c; break
        if found is None: out.append(line); continue
        key = os.path.realpath(found)
        if key in seen: continue
        seen.add(key)
        out.append('/* begin %s */' % base); out.append(inline(found, seen, dirs)); out.append('/* end %s */' % base)
    return '\n'.join(out)

def bundle_text(main, dirs):
    seen = {os.path.realpath(main)}
    return inline(main, seen, dirs)

def build(src, exe, flags):
    env = dict(os.environ); env['PATH'] = TC + '/bin;' + env['PATH']
    r = subprocess.run([GPUAGREE, 'gcc', src, exe] + flags, env=env, capture_output=True, text=True, timeout=900)
    if r.returncode != 0:
        print(r.stdout[-3000:], r.stderr[-3000:]); sys.exit('build failed: ' + src)

def run(exe, stdin_file, out_file, ms=300000):
    r = subprocess.run([DEMO, exe, '--stdin', stdin_file, '--mem', MEM, '--cpu', str(ms), '--wall', str(ms), '--'],
                       capture_output=True, text=True, timeout=ms // 1000 + 60)
    lines = [l for l in r.stdout.split('\n') if not l.startswith('EXIT ')]
    open(out_file, 'w', encoding='utf8', newline=chr(10)).write('\n'.join(lines))
    ex = [l for l in r.stdout.split('\n') if l.startswith('EXIT ')]
    return (ex[0] if ex else 'EXIT ?'), r.stderr

def opRows():
    t = read(os.path.join(ROOT, 'plugins', 'nyn', 'NynPlugin', 'FxBatch.lean'))
    body = t[t.index('def opRows'):]
    body = body[:body.index(':= \n')] if False else body
    rows = re.findall(r'\[(\d+), (\d+), (\d+), (\d+), (\d+), (\d+), (\d+), (\d+)\]', body)
    return [list(map(int, r)) for r in rows]

TEMPLATES = {
    20: {1: [0, 0, 1], 2: [0, 0, 1, 2], 3: [1, 2, 3], 4: [0x1000, 0, 0x1000 | 2 << 16]},
    21: {1: [0, 0, 1], 2: [1, 2, 3], 3: [0, 0x1000]},
    22: {1: [0, 0, 1], 2: [1, 2, 3], 3: [0, 0x1000]},
    25: {1: [1, 2, 3], 2: [1, 2, 3], 3: [0, 4, 5], 4: [44, 44 | 1 << 32, 50], 5: [16, 16 | 2 << 32, 0x1f | 0 << 32],
         6: [640 | 480 << 16 | 3 << 32 | 1 << 48, 1280 | 720 << 16 | 2 << 32 | 1 << 48, 640 | 480 << 16 | 3 << 32 | 2 << 48],
         7: [0, 1 << 32, 1 << 32 | 1 << 16, 2 << 32]},
    50: {1: [1, 2, 3], 2: [4, 5, 6], 3: [1 | 3 << 32, 7 | 7 << 32], 4: [0, 0x100 | 0x400 << 32], 5: [1 | 4 << 32, 0x400 | 0x200 << 32],
         6: [2, 4, 3, 2 | 1 << 32 | 1 << 40]},
    73: {1: [1, 2, 3], 2: [4, 5, 6], 3: [5, 6, 7], 4: [6 | 7 << 32, 1 | 2 << 32], 5: [640 | 480 << 32, 64 | 64 << 32, 0],
         6: [320 | 240 << 32, 640 | 480 << 32, 64 | 64 << 32], 7: [0, 1 << 32, 1 << 32 | 1 << 16]},
    52: {1: [1, 2, 3], 2: [4, 5, 6], 3: [5, 6, 7], 4: [0, 64], 5: [64 | 64 << 32, 640 | 480 << 32, 1 | 1 << 32], 6: [7, 7 | 1 << 32, 7 | 1 << 32 | 1 << 40]},
}


def make_cases(codes, per, seed):
    rows = opRows()
    rnd = random.Random(seed)
    small = [0, 1, 2, 3, 4, 5, 6, 8, 16, 64, 255, 256, 1024, 4096, 65536]
    wide = [0, 1, 0x100, 0x10001, 0x1000, 0x7000, 0x7001000, 0x70001000, 0x100000001, 0x1e00000280, 0x0001000100000001,
            0x7fffffff, 0xffffffff, 0x100000000, 0xffffffffffffffff, 0x3e8, 0x2d0000005000]
    statuses = [-1, -2, -3, -4, -6, -7, -9, 1, 2, 5, -1000001004, -1000000000, -1000255000, -5, 3]
    lines = ['HANDLES 0 ' + ' '.join('0x%x' % (0x2000 + k) for k in range(1, 9)) + ' &src']
    reqid = 0
    batch = []
    allpairs = []
    for code in codes:
        row = rows[code]; words, hmask = row[0], row[2]
        for v in range(per):
            ws = []
            for i in range(words):
                if hmask >> i & 1: ws.append(rnd.choice([1, 1, 2, 3, 4, 5, 0, 9, 9]))
                else:
                    r = rnd.random()
                    lane = [0, 1, 1, 2, 3, 4, 7, 15, 44, 50, 256, 480, 640]
                    if r < 0.3: ws.append(rnd.choice(small))
                    elif r < 0.45: ws.append(rnd.choice(wide))
                    elif r < 0.75: ws.append(sum(rnd.choice(lane) << (16 * j) for j in range(4)))
                    elif r < 0.95: ws.append(sum(rnd.choice(lane + [3840, 1920, 1080]) << (32 * j) for j in range(2)))
                    else: ws.append(rnd.getrandbits(32))
            tm = TEMPLATES.get(code)
            if tm is not None and rnd.random() < 0.6:  # plausible requests reach the bodies' deep paths
                for i, vals in tm.items():
                    if i < words: ws[i] = rnd.choice(vals)
            if code == 1:
                ws[0] = rnd.choice([0, 0, 1, 1, 2]); ws[1] = rnd.choice([0, 1, 2, 3, 5, 7, 31, 32]); ws[3] = rnd.choice([0, 0, 4096, 4352, 3]); ws[4] = rnd.choice([0, 1, 2, 7])
            if code == 2:
                ws[1] = rnd.choice([0, 0, 1, 2, 16]); ws[2] = rnd.choice([0, 0, 1, 2, 3]); ws[3] = rnd.choice([0, 1, 2, 3, 5, 7, 4, 6, 8])
                ws[6] = rnd.choice([0, 0, 4096, 4352, 3]); ws[7] = rnd.choice([0, 1, 2, 7])
            if code == 49:  # the source is an address the executor copies from: keep it inside a real block
                ws[3] = rnd.choice([0, 1, 8, 16]); ws[4] = rnd.choice([0, 1, 4, 8, 16, 32])
                ws[5] = 9; ws[6] = rnd.choice([0, 16, 64, 1024])
            reqid += 1
            batch.append('REQ %d %d 1 %d 0 %s' % (reqid, code, words, ' '.join(str(x) for x in ws)))
            if len(batch) == 24:
                allpairs.append(batch); batch = []
    if batch: allpairs.append(batch)
    cmds = ['AllocateMemory','CreateImage','CreateBuffer','BindImageMemory','BindBufferMemory','CreateCommandPool',
            'AllocateCommandBuffers','BeginCommandBuffer','CmdPipelineBarrier','CmdClearColorImage','EndCommandBuffer',
            'CreateFence','QueueSubmit','WaitForFences','CreateWin32SurfaceKHR','CreateSwapchainKHR','QueuePresentKHR',
            'AcquireNextImageKHR','GetSwapchainImagesKHR','GetPhysicalDeviceSurfaceFormatsKHR','MapMemory',
            'GetPhysicalDeviceMemoryProperties','EnumeratePhysicalDevices','CreateDebugUtilsMessengerEXT','CreateInstance','CreateDevice','GetDeviceQueue','GetPhysicalDeviceQueueFamilyProperties','GetPhysicalDeviceFeatures','GetPhysicalDeviceFeatures2','DestroyDevice']
    out = ['BUF src ' + ''.join('%02x' % (k * 7 % 256) for k in range(96))]
    for b in allpairs:
        out.append('STUBCLEAR')
        for _ in range(rnd.choice([0, 0, 1, 2])):
            out.append('STUB %s %d %d' % (rnd.choice(cmds), rnd.choice(statuses), rnd.choice([0, 0, 1])))
        if rnd.random() < 0.5:
            out.append('MSG %s %d %d %d' % (rnd.choice(cmds), rnd.choice([0x1000, 0x100, 0x1100, 0x10]), rnd.choice([1, 2, 7]), rnd.choice([1, 2, 3])))
        out.append('FEAT %d' % rnd.choice([0, 1, 2, 3, 3]))
        out.append(lines[0])
        out.extend(b)
        out.append('EXEC 2')
    return '\n'.join(out) + '\n'

def main():
    args = sys.argv[1:]
    codes = CODES; per = 40; seed = 1
    if '--codes' in args: codes = [int(x) for x in args[args.index('--codes') + 1].split(',')]
    if '--per' in args: per = int(args[args.index('--per') + 1])
    if '--seed' in args: seed = int(args[args.index('--seed') + 1])
    os.makedirs(OUT, exist_ok=True)
    gen = subprocess.run([sys.executable, os.path.join(ROOT, 'plugins', 'nyn', 'scripts', 'gxgen.py')], capture_output=True, text=True, check=True).stdout
    rt = os.path.join(ROOT, 'codegen', 'runtime'); hn = os.path.join(ROOT, 'plugins', 'nyn', 'harness'); rn = os.path.join(ROOT, 'plugins', 'nyn', 'runtime')
    stub = read(os.path.join(hn, 'gx_stub.h')); drv = read(os.path.join(hn, 'gx_agree_driver.c'))
    ref = '#define NYN_EFFECTS_TEST_OPERATION 1\n#define NYN_VK_PROBE_LOOKUPS 1\n#define GX_REFERENCE 1\n' + bundle_text(EFFECT + '/nyn_effects.c', [EFFECT, NYN + '/runtime', rt]) + '\n' + stub + '\n' + gen + '\n' + drv
    fxc = os.path.join(ROOT, 'out', 'fxg', 'fx.c')
    if '--no-emit' not in args:
        os.makedirs(os.path.dirname(fxc), exist_ok=True)
        WW = ROOT.replace(chr(92), '/')
        r = subprocess.run([DEMO, os.path.join(ROOT, '.lake', 'build', 'bin', 'noema-fxgpuemit.exe'), '--grant-r', WW, '--grant-r', TC,
                            '--grant-w', WW + '/out', '--env', 'PATH=' + TC + '/bin;C:/Windows/System32;C:/Windows', '--env', 'LEAN_SYSROOT=' + TC,
                            '--env', 'LEAN_PATH=' + WW + '/.lake/build/lib/lean', '--mem', MEM, '--cpu', '800000', '--wall', '850000', '--',
                            'emit', WW + '/out/fxg/fx.c'], capture_output=True, text=True, timeout=900)
        print(r.stdout.strip().split(chr(10))[0][:2000])
        if not r.stdout.startswith('wrote'): sys.exit('emit failed')
    submit = read(os.path.join(rn, 'noema_fx_submit.c')).replace('#include "noema_fx_vk_call.inc"', read(os.path.join(rn, 'noema_fx_vk_call.inc')))
    glue = bundle_text(os.path.join(rn, 'noema_fx_nyn.c'), [EFFECT, NYN + '/runtime', rt, rn])
    noe = ('#define NRT_LIBRARY 1\n' + read(os.path.join(rt, 'noema_rt.c')) + '\n' + read(os.path.join(rt, 'noema_win.c')) + '\n'
           + read(os.path.join(rt, 'noema_fx_file.c')) + '\n' + read(fxc) + '\n#include <windows.h>\n' + stub + '\n' + gen +
           '\n#define GetModuleHandleA(n) gx_mh_noema(n)\n#define LoadLibraryExA(n, h, f) gx_mh_noema(n)\n'
           '#define GetProcAddress(m, n) ((FARPROC)gs_lookup(n))\nstatic void *gx_mh_noema(const char *n) { (void)n; return gx_stub_module_handle_v(); }\n'
           + read(os.path.join(rt, 'noema_fx_vk.c')) + '\n' + glue + '\n' + submit + '\n' + drv)
    open(os.path.join(OUT, 'ref.c'), 'w', encoding='utf8', newline=chr(10)).write(ref)
    open(os.path.join(OUT, 'noema.c'), 'w', encoding='utf8', newline=chr(10)).write(noe)
    flags = ['-O1', '-std=gnu11', '-w', '-fwrapv', '-fno-strict-aliasing', '-Wl,--stack,268435456', '-luser32', '-lgdi32']
    build(os.path.join(OUT, 'ref.c'), os.path.join(OUT, 'ref.exe'), flags)
    build(os.path.join(OUT, 'noema.c'), os.path.join(OUT, 'noema.exe'), flags)
    script = make_cases(codes, per, seed)
    open(os.path.join(OUT, 'script.txt'), 'w', newline=chr(10)).write(script)
    a = run(os.path.join(OUT, 'ref.exe'), os.path.join(OUT, 'script.txt'), os.path.join(OUT, 'ref.out'))
    b = run(os.path.join(OUT, 'noema.exe'), os.path.join(OUT, 'script.txt'), os.path.join(OUT, 'noema.out'))
    print('reference', a[0], '| noema', b[0])
    def norm(t):  # a block's address is the only thing allowed to differ between two processes
        for m in re.finditer(r'^ADDR (BS_w+) ([0-9a-f]+)$'.replace('BS_', chr(92)), t, re.M): t = t.replace(m.group(2), '@' + m.group(1))
        return t.split(chr(10))
    ra = norm(read(os.path.join(OUT, 'ref.out'))); rb = norm(read(os.path.join(OUT, 'noema.out')))
    calls = sum(1 for l in ra if l.startswith('VK '))
    names = {}
    for l in ra:
        if l.startswith('VK '): names[l.split()[1]] = names.get(l.split()[1], 0) + 1
    print('reference lines %d, noema lines %d, Vulkan calls %d over %d commands' % (len(ra), len(rb), calls, len(names)))
    bad = 0
    for i, (x, y) in enumerate(zip(ra, rb)):
        if x != y:
            bad += 1
            if bad <= 5: print('DIFF line %d\n  reference: %s\n  noema:     %s' % (i + 1, x[:400], y[:400]))
    if len(ra) != len(rb): print('lengths differ'); bad += 1
    print('AGREE' if bad == 0 else 'DIFFER (%d lines)' % bad)
    return 0 if bad == 0 else 1

sys.exit(main())
