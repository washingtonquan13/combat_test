#!/bin/bash
# ppl.sh NAME SEG TIME key=value...: one moment with two people, picture and raw bounced light
D=D:/BrowserDownloads/emberlight_1224; n=$1; s=$2; t=$3; shift 3
bash $D/tools/run.sh ${SEC:-60} 1280x720 out=$D/out/work/p_${n}_$s dump=${DUMP:-2} people=2 segs=$s time=$t cams=main foliage=0 "$@" > $D/out/work/p_$n$s.log 2>&1; grep -i -A1 "script error\|error:\|exit [1-9]" $D/out/work/p_$n$s.log | grep -v leaked | cut -c1-200| head -4
