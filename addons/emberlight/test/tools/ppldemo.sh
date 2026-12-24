#!/bin/bash
# ppldemo.sh NAME SEGS key=value...
D=D:/BrowserDownloads/emberlight_1224; n=$1; s=$2; shift 2; X="cams=main"; [ $s = camp ] && X="cams=yard scene=yard"
GEXTRA="--disable-vsync" bash $D/tools/run.sh ${SEC:-170} 1280x720 movie=4 people=2 foliage=0 rest=${REST:-120} segs=$s $X out=$D/out/work/film/$n "$@" > $D/out/work/pd_$n$s.log 2>&1; grep -i -A1 "script error\|Failed parse\|exit [1-9]" $D/out/work/pd_$n$s.log | head -4; echo "$n $s $(ls $D/out/work/film | grep -c "^${n}_${s}_")"
