"""build_gi.py NAME [SWITCH=VALUE...]: AMD's Brixelizer GI shaders (MIT, Copyright (C) 2024 Advanced Micro Devices, Inc.) compiled with
other history settings into project/addons/brixelizer/shaders_NAME. Switches: see the top of ext/gi/gpu/brixelizergi/ffx_brixelizergi_probe_shading.h."""
import os, struct, subprocess, sys, shutil
from concurrent.futures import ThreadPoolExecutor
B = "D:/BrowserDownloads/emberlight_1224"; SRC = B + "/ext/gi"; IN = B + "/project/addons/brixelizer/shaders"; own = SRC
GLSLANG = "D:/VulkanSDK/1.4.363.0/Bin/glslang.exe"; OUT = IN + "_" + sys.argv[1]; SW = ["-D" + a for a in sys.argv[2:]]
os.makedirs(OUT, exist_ok=True); jobs = []
for f in os.listdir(IN):
    if not f.startswith("ffx_brixelizergi"): shutil.copy(IN + "/" + f, OUT)
for f in sorted(os.listdir(SRC + "/shaders/brixelizergi")):
    if f.endswith(".glsl"): jobs.append((SRC + "/shaders/brixelizergi/" + f, f[:-5] + "_nospec", ["-DFFX_BRIXELIZER_GI_OPTION_DEPTH_INVERTED=1", "-DFFX_BRIXELIZER_GI_OPTION_DISABLE_DENOISER=0", "-DFFX_BRIXELIZER_GI_OPTION_DISABLE_SPECULAR=1", "-DFFX_HALF=0"] + SW))
def parse(path):
    w = open(path, "rb").read(); w = struct.unpack("<%dI" % (len(w)//4), w)
    i = 5; names = {}; dec = {}; types = {}; vars_ = []; off = {}; caps = []; consts = {}; blockm = {}
    while i < len(w):
        op = w[i] & 0xffff; n = w[i] >> 16; a = w[i+1:i+n]
        if op == 17: caps.append(a[0])
        elif op == 5: names[a[0]] = struct.pack("<%dI" % (n-2), *a[1:]).split(b"\0")[0].decode()
        elif op == 71: dec.setdefault(a[0], {})[a[1]] = a[2] if len(a) > 2 else 1
        elif op == 72 and a[2] == 24: blockm.setdefault(a[0], set()).add(a[1])
        elif op in (25, 26, 27, 30, 28, 29, 32): types[a[0]] = (op,) + tuple(a[1:])
        elif op == 59: vars_.append((a[0], a[1], a[2]))
        i += n
    res = []; push = 0
    for t, v, sc in vars_:
        if sc == 9: push = 16
        d = dec.get(v, {})
        if 33 not in d: continue
        base = types[t][2]; ty = types[base]
        assert ty[0] not in (28, 29), "array left in " + path
        kind = {26: "sampler", 25: "texture" if ty[0] == 25 and ty[6] == 1 else "image", 30: "ssbo" if sc == 12 or 3 in dec.get(base, {}) else "ubo"}[ty[0]]
        res.append((names.get(v, "?") or names.get(base, "?"), d[33], kind))
    return sorted(res, key=lambda r: r[1]), push, caps

def run(j):
    p, name, defs = j
    out = OUT + "/" + name + ".spv"
    inc = ["-I" + SRC + "/gpu", "-I" + SRC + "/gpu/brixelizer", "-I" + SRC + "/gpu/brixelizergi", "-I" + own]
    r = subprocess.run([GLSLANG, "-e", "main", "--target-env", "vulkan1.2" if False else "vulkan1.1", "-S", "comp", "-Os", "-DFFX_GPU=1", "-DFFX_GLSL=1", *defs, *inc, "-o", out, p], capture_output=True, text=True)
    if r.returncode: return name, r.stdout + r.stderr, None
    return name, None, parse(out)

old = open(IN + "/bindings.txt").read().split("shader "); text = "".join("shader " + b for b in old[1:] if not b.startswith("ffx_brixelizergi")); bad = 0
with ThreadPoolExecutor(4) as ex:
    for name, err, info in ex.map(run, jobs):
        if err: bad += 1; print("FAIL", name, err[:1500]); continue
        res, push, caps = info; text += "shader %s %d\n" % (name, push) + "".join("b %s %d %s\n" % r for r in res)
open(OUT + "/bindings.txt", "w", newline="\n").write(text); print(sys.argv[1], len(jobs), "shaders,", bad, "failed")
