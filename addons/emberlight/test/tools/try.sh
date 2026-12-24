#!/bin/bash
# try.sh NAME SEG key=value...: frames of a film piece (off = lamp off, corridor, glide) at 960x540, bounced light in the finished picture
D=D:/BrowserDownloads/emberlight_1224; n=$1; s=$2; shift 2
GEXTRA="--disable-vsync" bash $D/tools/run.sh ${SEC:-100} 960x540 movie=4 mover=1 cams=main rest=${REST:-60} segs=$s out=$D/out/work/film/$n "$@" | grep -v uniform_sets | cut -c1-150 | grep -i "script error\|error:\|exit [1-9]" | grep -v "RID alloc" | head -3
