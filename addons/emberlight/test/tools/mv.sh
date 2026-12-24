#!/bin/bash
# mv.sh NAME key=value...: people in motion, raw bounced light at 640x360, 30 Hz (SEG, FROM, TO)
D=D:/BrowserDownloads/emberlight_1224; n=$1; shift; S=${SEG:-cross}; mkdir -p $D/out/work/mv
GEXTRA="--disable-vsync" bash $D/tools/run.sh ${SEC:-100} 640x360 movie=4 cams=main foliage=0 people=2 rest=60 segs=$S from=${FROM:-30} to=${TO:-90} raw=1 out=$D/out/work/mv/$n "$@" > $D/out/work/mv_$n.log 2>&1; grep -i -A1 "script error\|parse error\|exit [1-9]" $D/out/work/mv_$n.log | head -4
