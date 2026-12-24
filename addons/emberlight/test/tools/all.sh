#!/bin/bash
# all.sh NAME key=value...: every still view of the first room for one method (FR = frames before the picture)
B="D:/BrowserDownloads/emberlight_1224"; W=$B/out/work; n=$1; shift; FR=${FR:-400}
r(){ bash $B/tools/run.sh ${SEC:-100} 1280x720 frames=$FR dump=1 "$@" | grep -v "RID alloc\|uniform_sets" | grep -i "error:\|exit [1-9]\|fail"; }
mvv(){ for x in .png _lit.rgba16f; do mv $W/$1$x $W/$2$x; done; }
r cams=main,tent,base,corridor out=$W/s_$n "$@"
r cams=main lamp=0 out=$W/s_${n}_off "$@"; mvv s_${n}_off_main s_${n}_off
r cams=main mover=1 out=$W/s_${n}_box "$@"; mvv s_${n}_box_main s_${n}_box
r cams=main turn=-75 out=$W/s_${n}_turn "$@"; mvv s_${n}_turn_main s_${n}_turn
r cams=leaves foliage=1 out=$W/s_$n "$@"
python -I $B/tools/score.py $n >/dev/null
