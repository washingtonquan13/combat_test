#!/bin/bash
# shift.sh NAME key=value...: nothing moves but the map's centre (12 m/s in a circle); the lamp in view and behind the camera, 60 frames
B="D:/BrowserDownloads/emberlight_1224"; W=$B/out/work/ser; n=$1; shift; mkdir -p $W
for t in 0 -75; do GEXTRA="--disable-vsync" bash $B/tools/run.sh 100 1280x720 frames=200 series=95 event=still turn=$t cams=main foliage=0 out=$W/${n}_t$t "$@" 2>&1 | grep -i "script error\|parse error\|exit [1-9]"; done
