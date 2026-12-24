"""Patch a copy of AMD's GLSL for Godot's RenderingDevice, compile it to SPIR-V and list what each pass binds.
Changes to AMD's code (all below): small binding numbers; image formats named as the textures are made; the depth
pyramid stops at the 7 levels that are read; the sky comes as a panorama instead of a cube; the longest history is a
setting; an unset value on an early return is set. Switchable: edge fix, full-size depth for hits, R2 noise, even blur, diffuse rays (trial)."""
import os, re, struct, subprocess, shutil, json, sys
# Needs AMD's SDK 1 (github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK) and glslang: python build_shaders.py SDK_FOLDER [GLSLANG]
B=os.path.dirname(os.path.abspath(__file__)).replace("\\","/"); SDK=sys.argv[1].rstrip("/")+"/sdk"; CORE=SDK+"/include/FidelityFX/gpu"
P=B+"/shaders/patched"; OUT=os.path.dirname(B)+"/shaders"; GL=sys.argv[2] if len(sys.argv)>2 else "glslang"
os.makedirs(P,exist_ok=True)
for d in ("sssr","denoiser","spd"): shutil.copytree(SDK+"/include/FidelityFX/gpu/"+d,P+"/"+d,dirs_exist_ok=True)
for f in os.listdir(CORE):
    if f.startswith("ffx_") : shutil.copy(CORE+"/"+f,P)
for d in ("sssr","denoiser"): shutil.copytree(SDK+"/src/backends/vk/shaders/"+d,P+"/pass_"+d,dirs_exist_ok=True)
def edit(f,*subs):
    s=open(P+"/"+f,encoding="utf-8",errors="replace").read()
    for a,b,n in subs:
        c=s.count(a); assert c==n,(f,a,c); s=s.replace(a,b)
    open(P+"/"+f,"w",encoding="utf-8",newline="\n").write(s)
C="sssr/ffx_sssr_callbacks_glsl.h"
edit(C,("binding = 1000)","binding = 60)",1),("binding = 1001)","binding = 61)",1),("RADIANCE, rgba32f","RADIANCE, rgba16f",1),("VARIANCE, r32f","VARIANCE, r16f",1),
 ("ROUGHNESS, r32f","ROUGHNESS, r16f",1),("TEXTURE, rg32f","TEXTURE, rg16f",1),("rw_depth_hierarchy[13]","rw_depth_hierarchy[7]",1),
 ("uniform textureCube r_input_environment_map","uniform texture2D r_input_environment_map",1),
 ("textureSize(r_input_environment_map, 0)","textureSize(r_input_environment_map, 0) / 2",1),
 ("textureLod(samplerCube(r_input_environment_map, s_EnvironmentMapSampler), direction, lod)",
  "textureLod(sampler2D(r_input_environment_map, s_EnvironmentMapSampler), vec2(atan(-direction.x, -direction.z) / 6.2831853, acos(clamp(direction.y, -1.0, 1.0)) / 3.14159265), lod)",1))
edit("sssr/ffx_sssr_depth_downsample.h",("return 1.0 + floor(log2(max_dim));","return 6.0;",1))
edit("sssr/ffx_sssr_prepare_blue_noise_texture.h",("    return u;\n","""    #ifdef R2_NOISE
        u = FfxFloat32x2(FFX_MODULO(SampleRandomNumber(pixel.x, pixel.y, 0, 0u) + (FrameIndex() & 0xFFFu) * 0.7548776662f, 1.0f), FFX_MODULO(SampleRandomNumber(pixel.x, pixel.y, 0, 1u) + (FrameIndex() & 0xFFFu) * 0.5698402910f, 1.0f));
    #endif
    return u;\n""",1))
edit("sssr/ffx_sssr_intersect.h",("    FfxFloat32x3 reflected_direction_tbn = reflect(-view_direction_tbn, sampled_normal_tbn);","""    FfxFloat32x3 reflected_direction_tbn = reflect(-view_direction_tbn, sampled_normal_tbn);
    #ifdef DIFFUSE_RAYS
        reflected_direction_tbn = FfxFloat32x3(sqrt(u.x) * cos(2.0 * M_PI * u.y), sqrt(u.x) * sin(2.0 * M_PI * u.y), sqrt(1.0 - u.x));
    #endif""",1))
edit("sssr/ffx_sssr_classify_tiles.h",("needs_ray = needs_ray && (!needs_denoiser || is_base_ray); // Make","""#ifdef FIX_EDGES
        FfxUInt32x2 base_pixel = dispatch_thread_id & ~FfxUInt32x2(1, 1); FfxFloat32 base_roughness = LoadRoughnessFromMaterialParametersInput(FfxUInt32x3(base_pixel, 0));
        // a pixel whose group leader does not trace has to trace for itself
        is_base_ray = is_base_ray || !(IsReflectiveSurface(base_pixel, base_roughness) && IsGlossyReflection(base_roughness));
    #endif
    needs_ray = needs_ray && (!needs_denoiser || is_base_ray); // Make""",1),
 ("FFX_GROUPSHARED FfxUInt32 g_TileCount;","""#ifdef MAP_LIST
layout(set = 0, binding = 41) uniform texture2D r_bounced;
#endif
FFX_GROUPSHARED FfxUInt32 g_TileCount;""",1),
 ("        intersection_output.xyz = FFX_SSSR_SampleEnvironmentMap(world_space_reflected_direction, sqrt(roughness));","""        #ifdef MAP_LIST
            intersection_output.xyz = texelFetch(r_bounced, FfxInt32x2(dispatch_thread_id), 0).rgb; // the denoiser carries this over the edge between wet and dry: the sky would leave a pale line there
        #else
            intersection_output.xyz = FFX_SSSR_SampleEnvironmentMap(world_space_reflected_direction, sqrt(roughness));
        #endif""",1))
edit("sssr/ffx_sssr_intersect.h",("LoadDepth(texel_coords / 2, 1);","""LoadDepth(texel_coords / 2, 1);
    #ifdef EXACT_HITS
        surface_z = FFX_SSSR_LoadDepth(texel_coords, 0);
    #endif""",1))
# Ours: what the picture cannot answer goes on a list for the map (reflect.glsl.txt), with the stretch the picture has already shown to be free.
edit("sssr/ffx_sssr_intersect.h",("void Intersect(FfxUInt32 group_index","""#ifdef MAP_LIST
layout(set = 0, binding = 40, std430) buffer rw_map_rays { FfxUInt32 map_args[3]; FfxUInt32 map_count; FfxUInt32 map_ray[]; };
FfxUInt32 PackDirection(FfxFloat32x3 d) { d /= abs(d.x) + abs(d.y) + abs(d.z); if (d.z < 0.0) d.xy = (1.0 - abs(d.yx)) * FfxFloat32x2(d.x >= 0.0 ? 1.0 : -1.0, d.y >= 0.0 ? 1.0 : -1.0); return packUnorm2x16(d.xy * 0.5 + 0.5); }
#endif
void Intersect(FfxUInt32 group_index""",1),
("        ++i;\n","""        ++i;
        #ifdef MAP_LIST
            if (any(lessThan(position, FfxFloat32x3(0.0))) || any(greaterThan(position, FfxFloat32x3(1.0)))) break; // out of the picture: nothing more to find
        #endif
""",1),
("    // Sample environment map.\n","""    #ifdef MAP_LIST
    if (confidence < 0.996) {
        FfxFloat32x3 to_edge = ffxLerp(screen_uv_space_ray_origin, 1.0 - screen_uv_space_ray_origin, FfxFloat32x3(greaterThan(screen_space_ray_direction, FfxFloat32x3(0.0)))) / max(abs(screen_space_ray_direction), FfxFloat32x3(1e-12));
        FfxFloat32 t_hit = length(hit - screen_uv_space_ray_origin) / max(length(screen_space_ray_direction), 1e-12), t_out = min(min(to_edge.x, to_edge.y), to_edge.z);
        FfxFloat32 free_length = t_hit <= t_out ? world_ray_length : length(ScreenSpaceToWorldSpace(screen_uv_space_ray_origin + screen_space_ray_direction * (t_out * 0.999)) - world_space_origin);
        FfxBoolean from_behind = t_hit <= t_out && FFX_SSSR_LoadDepth(FfxInt32x2(screen_size * hit.xy), 0) > 0.0 && dot(FFX_SSSR_LoadWorldSpaceNormal(FfxInt32x2(screen_size * hit.xy)), world_space_ray) > 0.0;
        FfxUInt32 at = atomicAdd(map_count, 1u); if ((at & 63u) == 0u) atomicAdd(map_args[0], 1u);
        map_ray[at * 3u] = packed_coords; map_ray[at * 3u + 1u] = PackDirection(FFX_MATRIX_MULTIPLY(InvView(), FfxFloat32x4(view_space_reflected_direction, 0)).xyz);
        map_ray[at * 3u + 2u] = packHalf2x16(FfxFloat32x2(min(free_length, 6e4), from_behind ? -1.0 - confidence : confidence));
        FFX_SSSR_StoreRadiance(coords, FfxFloat32x4(reflection_radiance * confidence, world_ray_length));
        return;
    }
    #endif
    // Sample environment map.
""",1))
D="denoiser/ffx_denoiser_reflections_callbacks_glsl.h"
edit(D,("binding = 1000)","binding = 60)",1),("r11f_g11f_b10f","rgba16f",1),("        FfxFloat32      roughnessThreshold;\n","        FfxFloat32      roughnessThreshold;\n        FfxFloat32      maxHistory;\n",1))
edit("denoiser/ffx_denoiser_reflections_reproject.h",("struct FFX_DNSR_Reflections_Moments {","bool moves = false; // ours: this surface goes its own way\nstruct FFX_DNSR_Reflections_Moments {",2),
 ("            num_samples              = min(s_max_samples,","            if (moves) s_max_samples = min(s_max_samples, FfxFloat32(MOVING_HISTORY)); // ours: it turns, so what it mirrored grows old quickly\n            num_samples              = min(s_max_samples,",2),
 ("        const FfxFloat32x2  hit_reprojection_uv       = FFX_DNSR_Reflections_GetHitPositionReprojection(dispatch_thread_id, uv, ray_length);","""        FfxFloat32x2        hit_reprojection_uv       = FFX_DNSR_Reflections_GetHitPositionReprojection(dispatch_thread_id, uv, ray_length);
        // Ours: the guess for mirrors holds for things that stand still. What moves by itself is followed on its own surface.
        FfxFloat32x2 own = surface_reprojection_uv - FFX_DNSR_Reflections_GetHitPositionReprojection(dispatch_thread_id, uv, FfxFloat32(0.0));
        moves = dot(own * FfxFloat32x2(screen_size), own * FfxFloat32x2(screen_size)) > 0.09;
        if (moves) hit_reprojection_uv = surface_reprojection_uv;""",2),
 ("            if (dot2(surface_history - local_neighborhood.mean) <","            if (moves || dot2(surface_history - local_neighborhood.mean) <",2),
 ("TemporalStabilityFactor(), 32)","TemporalStabilityFactor(), FfxInt32(cbDenoiserReflections.maxHistory))",1),
 ("max(8.0f, max_samples *","max(min(8.0f, max_samples), max_samples *",1),
 ("                disocclusion_factor = FfxFloat32(0.0f);\n                return;","                disocclusion_factor = FfxFloat32(0.0f); reprojection_uv = surface_reprojection_uv; reprojection = FfxFloat32x3(0.0f);\n                return;",1))
import os
edit("denoiser/ffx_denoiser_reflections_config.h",("_BIAS 0.6\n","_BIAS 0.6\n#define MOVING_HISTORY "+os.environ.get("MOVING_HISTORY","3.0")+"\n",1),("_BIAS 0.6\n","_BIAS RADIANCE_BIAS\n",1),("WEIGHT_VARIANCE_K 0.1\n","WEIGHT_VARIANCE_K RADIANCE_K\n#ifdef EVEN_BLUR\n#define RADIANCE_BIAS 0.0\n#define RADIANCE_K 0.0\n#else\n#define RADIANCE_BIAS 0.6\n#define RADIANCE_K 0.1\n#endif\n",1))
def num(m):
    n=int(m.group(2)); return m.group(1)+str(n if n<100 else n-2000+20 if n<3000 else 50)
jobs=[]
for d in ("sssr","denoiser"):
    for f in sorted(os.listdir(P+"/pass_"+d)):
        if d=="denoiser" and "reflections" not in f: continue
        q=P+"/pass_"+d+"/"+f; s=open(q,encoding="utf-8",errors="replace").read()
        s=re.sub(r"(#define\s+\w+_BIND_\w+\s+)(\d+)",num,s)
        if "reproject" in f: s=s.replace("#include \"denoiser/ffx_denoiser_reflections_callbacks","#extension GL_KHR_shader_subgroup_basic : enable\n#include \"denoiser/ffx_denoiser_reflections_callbacks")
        open(q,"w",encoding="utf-8",newline="\n").write(s)
        n=f.replace("ffx_sssr_","").replace("ffx_denoiser_","dn_").replace("_reflections","").replace("_pass.glsl","")
        jobs.append((q,n,[]))
        if n=="intersect": pass
        if n=="dn_prefilter": jobs.append((q,"dn_prefilter_even",["-DEVEN_BLUR"]))
        if n=="intersect": jobs.append((q,"intersect_exact",["-DEXACT_HITS"])); jobs.append((q,"intersect_map",["-DEXACT_HITS","-DMAP_LIST"]))
        if n=="classify_tiles": jobs.append((q,"classify_fixed",["-DFIX_EDGES"])); jobs.append((q,"classify_map",["-DFIX_EDGES","-DMAP_LIST"]))
        if n=="prepare_blue_noise_texture": jobs.append((q,"noise_r2",["-DR2_NOISE"]))
for f in sorted(os.listdir(B+"/shaders")):
    if f.endswith(".comp"): jobs.append((B+"/shaders/"+f,f[:-5],[]))
def parse(path):
    w=open(path,"rb").read(); w=struct.unpack("<%dI"%(len(w)//4),w); i=5; names={}; dec={}; types={}; vs=[]
    while i<len(w):
        op=w[i]&0xffff; n=w[i]>>16; a=w[i+1:i+n]
        if op==5: names[a[0]]=struct.pack("<%dI"%(n-2),*a[1:]).split(b"\0")[0].decode()
        elif op==71: dec.setdefault(a[0],{})[a[1]]=a[2] if len(a)>2 else 1
        elif op in (25,26,27,28,30,32): types[a[0]]=(op,)+tuple(a[1:])
        elif op==59: vs.append((a[0],a[1],a[2]))
        i+=n
    r=[]
    for t,v,sc in vs:
        d=dec.get(v,{})
        if 33 not in d: continue
        b=types[t][2]; ty=types[b]
        if ty[0]==28: ty=types[ty[1]]
        k={26:"sampler",25:"texture" if ty[0]==25 and ty[6]==1 else "image",30:"ssbo" if sc==12 or 3 in dec.get(b,{}) else "ubo"}[ty[0]]
        r.append([names.get(v) or names.get(b,"?"),d[33],k])
    return sorted(r,key=lambda x:x[1])
tab={}; bad=0
for q,n,defs in jobs:
    o=OUT+"/"+n+".spv"
    r=subprocess.run([GL,"-e","main","--target-env","vulkan1.1","-S","comp","-Os","-DFFX_GPU=1","-DFFX_GLSL=1","-DFFX_HALF=0","-DFFX_SSSR_OPTION_INVERTED_DEPTH=1",*defs,"-I"+P,"-I"+P+"/sssr","-I"+P+"/denoiser","-o",o,q],capture_output=True,text=True)
    if r.returncode: bad+=1; print("FAIL",n,(r.stdout+r.stderr)[:1800]); continue
    tab[n]=parse(o); print(n,os.path.getsize(o),tab[n])
json.dump(tab,open(OUT+"/bindings.json","w"),indent=0)
s=open(SDK+"/src/components/sssr/samplerBlueNoiseErrorDistribution_128x128_OptimizedFor_2d2d2d2d_1spp.cpp").read()
g=lambda k: bytes(int(x) for x in re.search(k+r"\[[^=]*=\s*\{([^}]*)\}",s).group(1).split(",") if x.strip())
a,b=g("sobol_256spp_256d"),g("scramblingTile"); assert len(a)==65536 and len(b)==131072
open(OUT+"/noise.bin","wb").write(a+b); print("failed",bad)
