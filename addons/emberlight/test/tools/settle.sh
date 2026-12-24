#!/bin/bash
# settle.sh NAME FRAMES key=value...: lamp off, lamp on, box moved; lamp on the screen and (T) behind the camera
B="D:/BrowserDownloads/emberlight_1224"; W=$B/out/work/ser; n=$1; N=$2; shift 2; mkdir -p $W
for v in "" T; do for e in off on box; do t=0; [ "$v" = T ] && t=-75; m=0; [ $e = box ] && m=1
 GEXTRA="--disable-vsync" bash $B/tools/run.sh 100 1280x720 frames=${FR:-400} series=$N event=$e turn=$t mover=$m cams=main out=$W/${n}_$e$v "$@" | grep -i "script error\|error:\|exit [1-9]" | grep -v "RID alloc"; python -I $B/tools/pack.py ${n}_$e$v; done; done
for e in still pan; do bash $B/tools/run.sh 60 1280x720 frames=${FR:-400} series=60 event=$e cams=main out=$W/${n}_$e "$@" | grep -i "script error\|error:\|exit [1-9]" | grep -v "RID alloc"; python -I $B/tools/pack.py ${n}_$e; done
