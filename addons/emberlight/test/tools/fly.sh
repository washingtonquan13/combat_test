#!/bin/bash
# fly.sh NAME key=value...: raw bounced light on a flight across the yard at 12 m/s, 640x360, 30 pictures a second
D=D:/BrowserDownloads/emberlight_1224; n=$1; shift; mkdir -p $D/out/work/mv
GEXTRA="--disable-vsync" PROJ=${PROJ:-project} bash $D/tools/run.sh ${SEC:-100} 640x360 movie=4 scene=yard cams=yard foliage=0 rest=60 segs=fly from=0 to=90 raw=1 out=$D/out/work/mv/$n "$@" > $D/out/work/fly_$n.log 2>&1; grep -i -A1 "script error\|parse error\|exit [1-9]" $D/out/work/fly_$n.log | head -4
