#!/bin/bash
D=D:/BrowserDownloads/emberlight_1224; cd $D; W=$D/out/work
r(){ bash tools/run.sh 60 "$@" | grep -i "script error\|BENCH\|exit [1-9]"; }
FR=60 bash tools/settle.sh map 200 mode=emberlight fall=map
FR=60 bash tools/settle.sh mapf0 60 mode=emberlight fall=map feed=0
FR=300 bash tools/settle.sh now 300 mode=emberlight
# closed sphere, 80 % reflecting: no runaway, and nothing left after lamp off
for f in 60 600; do r 1280x720 mode=emberlight fall=map sun=0 furnace=3 albedo=0.8 cams=main frames=$f dump=2 out=$W/furnace; python -I -c "
import numpy as np
a=np.fromfile('$W/furnace_main.rgba16f',np.float16).reshape(720,1280,4)[...,:3].astype(float); print('white room map $f frames',a.mean((0,1)).round(4),a.mean(-1).min().round(3),a.mean(-1).max().round(3))"; done
r 1280x720 mode=ref sun=0 furnace=3 albedo=0.8 bounces=40 cams=main frames=200 dump=2 out=$W/furnace; python -I -c "
import numpy as np
a=np.fromfile('$W/furnace_main.rgba16f',np.float16).reshape(720,1280,4)[...,:3].astype(float); print('white room ref',a.mean((0,1)).round(4))"
r 1280x720 mode=emberlight fall=map sun=0 furnace=3 albedo=0.8 cams=main frames=60 series=300 event=off out=$W/ser/white_off; python -I tools/pack.py white_off; python -I -c "
import numpy as np
x=np.load('$W/ser/white_off.npy').astype(float).mean((1,2)); print('white room after lamp off, frame: brightness',[(k,round(x[k+4],5)) for k in (0,1,2,5,10,20,40,80,160,290)])"
for m in "none" "sdfgi cell=0.1" "brix sh=_amd" "brix sh=_s4" "emberlight" "emberlight fall=map"; do set -- $m; k=$1; shift; r 1920x1080 mode=$k "$@" mover=1 bench=1 cams=main frames=120 | cut -c1-900; done
