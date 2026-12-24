#!/bin/bash
# shimmer.sh NAME key=value...: 60 frames of a slow turn (0.05 degrees a frame), raw, then shimmer.py measures and deletes them
B="D:/BrowserDownloads/emberlight_1224"; W=$B/out/work/ser; n=$1; shift
bash $B/tools/run.sh ${SEC:-60} 1280x720 frames=${FR:-60} series=60 event=pan cams=${CAM:-main} out=$W/P${n} "$@" | grep -v uniform_sets | grep -i "script error\|error:\|exit [1-9]" | grep -v "RID alloc" | cut -c1-120 | head -3; python -I $B/tools/shimmer.py $n
