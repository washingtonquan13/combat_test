"""Patch a copy of AMD's GLSL for Godot's RenderingDevice, compile it to SPIR-V and
write the binding tables the backend needs. AMD's files in ext/ffx stay unmodified.
Changes: small binding numbers; arrays of storage buffers become one buffer with offsets;
single-cascade buffers get their base offset from a push constant."""
import os, re, struct, subprocess, sys, shutil
from concurrent.futures import ThreadPoolExecutor
B = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FFX = B + "/ext/ffx"
GLSLANG = "D:/VulkanSDK/1.4.363.0/Bin/glslang.exe"
SRC = FFX + "/patched"
OUT = B + "/project/addons/brixelizer/shaders"
if len(sys.argv) > 1 and sys.argv[1] == "mine": pass
os.makedirs(OUT, exist_ok=True)
shutil.copytree(FFX + "/include/FidelityFX/gpu", SRC + "/gpu", dirs_exist_ok=True)
# wrappers were not copied into ext/ffx/src: take them from the SDK
SDK = "D:/BrowserDownloads/brixelizer_sdk_1224/sdk/src/backends/vk/shaders"
shutil.copytree(SDK, SRC + "/shaders", dirs_exist_ok=True)

TREE = 16*16*16 + (4*4*4+1)*3*2   # uints per cascade tree
MAP = 64*64*64
def edit(path, fn):
    s = open(path, encoding="utf-8", errors="replace").read()
    t = fn(s)
    open(path, "w", encoding="utf-8", newline="\n").write(t)

def cb(s):
    n0 = s.count("nonuniformEXT")
    s = re.sub(r"nonuniformEXT\((\w+)\)", r"\1", s)
    assert "nonuniformEXT" not in s
    s = s.replace("(set = 1, binding = BRIXELIZER_BIND_SRV_VERTEX_BUFFERS", "(set = 0, binding = 110")
    s = re.sub(r"\br_vertex_buffers\[bufferIdx\]\.data", "r_vertex_buffers.data", s)
    s = re.sub(r"(rw?_cascade_brick_maps)\[(\w+)\]\.data\[", r"\1.data[%du * (\2) + " % MAP, s)
    s = re.sub(r"(rw?_cascade_aabbtrees)\[(\w+)\]\.data\[", r"\1.data[%du * (\2) + " % TREE, s)
    s = re.sub(r"\}\s*(rw?_cascade_brick_maps|rw?_cascade_aabbtrees|r_vertex_buffers)\[[^\]]*\];", r"} \1;", s)
    s = re.sub(r"\brw_cascade_brick_map\.data\[", "rw_cascade_brick_map.data[rd_pc.map_base + ", s)
    s = re.sub(r"\brw_cascade_aabbtree\.data\[", "rw_cascade_aabbtree.data[rd_pc.tree_base + ", s)
    for i in range(4):
        s = s.replace("binding = %d)" % (1000+i), "binding = %d)" % (90+i))
    if "rd_pc." in s:
        i = s.index("#if defined BRIXELIZER_BIND_CB_CASCADE_INFO") if "#if defined BRIXELIZER_BIND_CB_CASCADE_INFO" in s else None
        pc = "#if defined(BRIXELIZER_BIND_UAV_CASCADE_AABB_TREE) || defined(BRIXELIZER_BIND_UAV_CASCADE_BRICK_MAP)\nlayout(push_constant, std430) uniform RdPc { uint tree_base; uint map_base; uint pad0; uint pad1; } rd_pc;\n#endif\n"
        if i is None:
            m = re.search(r'#include "ffx_core\.h"\n|#include "\.\./ffx_core\.h"\n', s)
            i = m.end() if m else s.index("#if defined", s.index("#include"))
        s = s[:i] + pc + s[i:]
    return s
edit(SRC + "/gpu/brixelizer/ffx_brixelizer_callbacks_glsl.h", cb)
edit(SRC + "/gpu/brixelizergi/ffx_brixelizergi_callbacks_glsl.h", cb)

def wrap(s):
    def r(m):
        n = int(m.group(2)); 
        if n >= 3000: n = n - 3000 + 100
        elif n >= 2000: n = n - 2000 + 40
        return m.group(1) + str(n)
    return re.sub(r"(#define\s+BRIXELIZER_(?:GI_)?BIND_\w+\s+)(\d+)", r, s)
jobs = []
for d in ("brixelizer", "brixelizergi"):
    for f in sorted(os.listdir(SRC + "/shaders/" + d)):
        if f.endswith(".glsl"):
            p = SRC + "/shaders/" + d + "/" + f
            edit(p, wrap)
            defs = [] if d == "brixelizer" else ["-DFFX_BRIXELIZER_GI_OPTION_DEPTH_INVERTED=1", "-DFFX_BRIXELIZER_GI_OPTION_DISABLE_DENOISER=0"]
            if d == "brixelizer":
                jobs.append((p, f[:-5], defs + ["-DFFX_HALF=0"]))
            else:
                for ns in (0, 1):
                    jobs.append((p, f[:-5] + ("_nospec" if ns else ""), defs + ["-DFFX_BRIXELIZER_GI_OPTION_DISABLE_SPECULAR=%d" % ns, "-DFFX_HALF=0"]))
own = B + "/shaders"
for f in sorted(os.listdir(own)):
    if f.endswith(".comp"): jobs.append((own + "/" + f, f[:-5], []))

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
bad = 0; allcaps = set()
with ThreadPoolExecutor(4) as ex, open(OUT + "/bindings.txt", "w", newline="\n") as f:
    for name, err, info in ex.map(run, jobs):
        if err: bad += 1; print("FAIL", name, err[:1500]); continue
        res, push, caps = info; allcaps |= set(caps)
        f.write("shader %s %d\n" % (name, push))
        for r in res: f.write("b %s %d %s\n" % r)
print(len(jobs), "shaders,", bad, "failed; capabilities", sorted(allcaps))
