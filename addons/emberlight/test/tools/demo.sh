#!/bin/bash
# demo.sh NAME key=value...: every piece of the comparison film for one method
D=D:/BrowserDownloads/emberlight_1224; F=$D/out/work/film; n=$1; shift
r(){ GEXTRA="--disable-vsync" bash $D/tools/run.sh ${SEC:-175} 960x540 movie=4 mover=1 out=$F/d_$n "$@" | grep -v uniform_sets | grep -i "script error\|error:\|exit [1-9]" | grep -v "RID alloc" | head -3; }
for s in glide,off on,offback onback,box corridor; do r cams=main segs=$s "$@"; done
r cams=yard scene=yard segs=yard "$@"; echo "done $n $(ls $F | grep -c d_${n}_)"
