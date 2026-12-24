# The runs behind README.md. final.sh > log
cd D:/BrowserDownloads/sssr_godot_1224; W=D:/BrowserDownloads/sssr_godot_1224/out/work
r(){ local n=$1; shift; bash tools/run.sh 58 1280x720 out=$W/$n "$@" 2>&1 | grep -i "error\|exit [1-9]\|BENCH\|rays" | sed "s/^/$n: /"; }
V=main,puddle,metal,stone,leaves,edge; A="edges=0 exact=0 thick=0.015 maxr=0.4472 fresh=0 r2=0 even=0"
for v in main,puddle metal,stone leaves,edge; do r ref mode=ref frames=400 cams=$v dump=1; done; r ref mode=ref frames=600 scene=strip cams=strip dump=1
for m in none sky ssr; do r $m mode=$m frames=40 dump=1 cams=$V; r $m mode=$m frames=40 dump=1 scene=strip cams=strip; done
r f_amd mode=sssr $A frames=90 dump=1 cams=$V; r f_amd mode=sssr $A frames=90 dump=1 scene=strip cams=strip
r f_sky mode=sssr frames=90 dump=1 cams=$V; r f_sky mode=sssr frames=90 dump=1 scene=strip cams=strip
r f_room mode=sssr pano=1 frames=90 dump=1 cams=$V
r ssrprobe mode=ssr probe=1 frames=60 dump=1 cams=$V
r em mode=sssr pano=1 via=emission frames=90 dump=1 cams=main,puddle,metal
r gi_em mode=sssr pano=1 via=emission sdfgi=1 frames=120 cams=metal; r gi_rad mode=sssr pano=1 sdfgi=1 frames=120 cams=metal
r ms mode=sssr pano=1 msaa=2 frames=60 cams=metal,main; r nms mode=none msaa=2 frames=60 cams=metal
for m in ssr sssr; do r n_$m mode=$m pano=1 frames=100 series=24 block=2 png=0; python -I tools/series.py noise 2 0 n_$m; rm -f $W/n_${m}_main_*.f16
 for e in fireoff lampoff; do r s_${e}_$m mode=$m pano=1 frames=90 png=0 series=75 at=10 event=$e; python -I tools/series.py step 8 10 s_${e}_$m; rm -f $W/s_${e}_${m}_main_*.f16; done; done
# bounced light trial
D="dif=1 cams=main,metal dump=1"
r d_ref mode=ref $D frames=400; r d_long mode=sssr $D pano=1 dn=0 acc=400 frames=400; r d_base mode=none amb=0 frames=40 cams=main,metal dump=1; r d_one mode=sssr $D pano=1 frames=90; r d_amdblur mode=sssr $D pano=1 even=0 frames=90; r d_raw mode=sssr $D pano=1 dn=0 frames=20
export MIN=0.0006
for k in "one" "raw dn=0"; do set -- $k; n=$1; shift; r n_$n mode=sssr dif=1 pano=1 frames=100 png=0 series=24 block=2 "$@"; python -I tools/series.py noise 2 0 n_$n; rm -f $W/n_${n}_main_*.f16; done
r s_dif mode=sssr dif=1 pano=1 frames=90 png=0 series=75 at=10 event=fireoff; python -I tools/series.py step 8 10 s_dif; rm -f $W/s_dif_main_*.f16
# time: 1920x1080
b(){ local n=$1; shift; bash tools/run.sh 58 1920x1080 bench=1 frames=40 png=0 cams=main,puddle "$@" 2>&1 | grep "BENCH\|rays" | sed "s/^/$n: /"; }
b none mode=none; b ssr64 mode=ssr ssrsteps=64 ssrfade=2.0 ssrq=; b ssr512 mode=ssr; b amd mode=sssr $A; b ours mode=sssr; b allshiny mode=sssr scene=plane cams=plane; b bounced mode=sssr dif=1
# film
M="movie=1 frames=60 cams=puddle"
r m_ssr mode=ssr $M; r m_sky mode=sssr $M; r m_room mode=sssr pano=1 $M
for a in $(seq 0 30 270); do r m_ref mode=ref $M frames=5 from=$a to=$((a+30)) spp=20; done
echo ALLDONE
