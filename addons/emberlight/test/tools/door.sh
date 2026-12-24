#!/bin/bash
# door.sh NAME key=value...: a door slams shut (shut) or flies open (open) between the lit room and the dark corridor, seen from the corridor; 45 frames at 60 Hz, change at frame 5
B="D:/BrowserDownloads/emberlight_1224"; W=$B/out/work/ser; n=$1; shift; mkdir -p $W
for e in shut open; do GEXTRA="--disable-vsync" bash $B/tools/run.sh ${SEC:-100} 1280x720 frames=${FR:-300} series=45 event=$e door=1 cams=corridor foliage=0 out=$W/${n}_$e "$@" 2>&1 | grep -i "script error\|parse error\|exit [1-9]"; done
