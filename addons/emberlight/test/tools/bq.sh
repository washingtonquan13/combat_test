#!/bin/bash
# bq.sh LABEL key=value...: ms per pass at 1080p, alone on the card (PPL = people)
D=D:/BrowserDownloads/emberlight_1224; l=$1; shift
GPU_SOLO=1 bash $D/tools/run.sh 60 1920x1080 bench=1 cams=main frames=60 segs=crowd foliage=0 people=${PPL:-10} mode=emberlight fall=map pmap=${PM:-mesh} out=$D/out/work/bench "$@" | grep "^BENCH\|SCRIPT ERR\|error:" | sed -E "s/^BENCH main.*gpu median ([0-9.]+) ms p95 ([0-9.]+)/\1 (p95 \2)/; s/median //g; s/ max [0-9.]+//g; s/el_|bx_//g; s/video memory ([0-9]+).*/vram \1/; s/cpu telling the map/cpu/" | sed "s/^/$l: /" | cut -c1-330
