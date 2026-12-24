#!/bin/bash
# yard.sh NAME key=value...: every still view of the second place (FR = frames before the picture)
B="D:/BrowserDownloads/emberlight_1224"; n=$1; shift
bash $B/tools/run.sh 170 1280x720 scene=yard frames=${FR:-400} dump=1 cams=yard,yardtop,yardtent,yardaway out=$B/out/work/s_$n "$@" | grep -v "RID alloc\|uniform_sets" | grep -i "error:\|exit [1-9]\|fail"
python -I $B/tools/score.py yard $n >/dev/null
