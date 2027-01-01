"""Patch a copy of AMD's CACAO shaders for Godot's RenderingDevice, compile them and list what each pass binds.
    python -I build_shaders.py FFX_CACAO_FOLDER DXC        (the ffx-cacao folder of github.com/GPUOpen-Effects/FidelityFX-CACAO)
Changes to AMD's code, all in ffx_cacao_bindings.hlsl and none in the method:
 1. Written images name the format the textures really have; dxc would otherwise declare 32-bit ones.
 2. The four quarter pictures are layers of one texture, picked by PassIndex. AMD binds each layer as an array of its own, which
    Godot cannot make from a script.
 3. One offset handed to Load() is added to the coordinate instead: today's dxc only takes constants there.
Compiler flags are those of AMD's build_shaders_spirv.bat, 16-bit version, and the entry is called main as Godot expects."""
import json, os, re, shutil, struct, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__)); OUT = os.path.dirname(HERE) + "/shaders"
SRC, DXC = sys.argv[1].rstrip("/") + "/src/", sys.argv[2]
FLAGS = "-Wno-conversion -spirv -T cs_6_2 -enable-16bit-types -fspv-target-env=vulkan1.1 -fvk-s-shift 0 0 -fvk-b-shift 10 0 -fvk-t-shift 20 0 -fvk-u-shift 30 0 -fspv-entrypoint-name=main".split()
# Normals made from depth are left out: Godot has a picture of normals.
LEFT_OUT = {"PrepareDownsampledNormals", "PrepareNativeNormals", "UpscaleBilateral7x7"}
FORMATS = {"RWTexture2DArray<float2>": "rg8", "RWTexture2DArray<float4>": "rgba8snorm", "RWTexture2DArray<float>": "r16f", "RWTexture2D<float>": "r8", "RWTexture1D<uint>": "r32ui"}
LAYERS = [("g_EdgeSensitiveBlur_Input.SampleLevel(g_PointMirrorSampler, float3(uv, 0.0f)", 2), ("g_EdgeSensitiveBlur_Output[int3(coord, 0)]", 1),
          ("g_ViewspaceDepthSource.SampleLevel(g_ViewspaceDepthTapSampler, float3(uv, 0.0f)", 1), ("g_ViewspaceDepthSource.GatherRed(g_PointMirrorSampler, float3(uv, 0.0f)", 1),
          ("g_SSAOOutput[int3(coord, 0)]", 1)]


def patch():
    for f in ("ffx_cacao.hlsl", "ffx_cacao_defines.h", "ffx_cacao_bindings.hlsl"):
        shutil.copy(SRC + f, HERE)
    path = HERE + "/ffx_cacao_bindings.hlsl"
    s = open(path, encoding="utf-8", errors="replace", newline="").read()
    for kind, name in FORMATS.items():
        s, n = re.subn(r"^" + re.escape(kind), '[[vk::image_format("%s")]] %s' % (name, kind), s, flags=re.M)
        assert n, kind
    for text, times in LAYERS:
        assert s.count(text) == times, text
        s = s.replace(text, re.sub(r"0(\.0f)?\)", "g_FFX_CACAO_Consts.PassIndex)", text))
    offset = "g_BilateralUpscaleDepth.Load(int3(coord, 0), offset)"; assert s.count(offset) == 1
    s = s.replace(offset, "g_BilateralUpscaleDepth.Load(int3(coord + offset, 0))")
    open(path, "w", encoding="utf-8", newline="").write(s)


def bindings(path):
    """[name, binding, kind] of everything a compiled pass uses."""
    w = open(path, "rb").read(); w = struct.unpack("<%dI" % (len(w) // 4), w)
    i, names, binding, types, variables = 5, {}, {}, {}, []
    while i < len(w):
        op, n = w[i] & 0xffff, w[i] >> 16; a = w[i + 1:i + n]
        if op == 5: names[a[0]] = struct.pack("<%dI" % (n - 2), *a[1:]).split(b"\0")[0].decode()
        elif op == 71 and a[1] == 33: binding[a[0]] = a[2]
        elif op in (25, 26, 30, 32): types[a[0]] = (op,) + a[1:]
        elif op == 59: variables.append((a[0], a[1]))
        i += n
    found = []
    for pointer, v in variables:
        if v in binding:
            t = types[types[pointer][2]]
            found.append([names[v], binding[v], {26: "sampler", 30: "ubo"}.get(t[0]) or ("texture" if t[6] == 1 else "image")])
    return sorted(found, key=lambda b: b[1])


patch(); table = {}
for name in re.findall(r"^void FFX_CACAO_(\w+)\([^)]*SV_|^void FFX_CACAO_(ClearLoadCounter)\(", open(HERE + "/ffx_cacao.hlsl", encoding="utf-8", errors="replace").read(), re.M):
    name = name[0] or name[1]
    if name in LEFT_OUT: continue
    out = "%s/%s.spv" % (OUT, name)
    subprocess.run([DXC, *FLAGS, "-E", "FFX_CACAO_" + name, "-Fo", out, HERE + "/ffx_cacao.hlsl"], check=True)
    table[name] = bindings(out)
json.dump(table, open(OUT + "/bindings.json", "w"), separators=(",", ":"))
print(len(table), "passes")
