#!/bin/bash
# furnace.sh SHADERS FRAMES: Brixelizer GI inside the grey sphere, whose bounced light should be 0.2855 everywhere
D=D:/BrowserDownloads/emberlight_1224
bash $D/tools/run.sh 40 1280x720 mode=brix sun=0 sh=$1 furnace=3 cams=main frames=$2 look=${3:-0} dump=2 out=$D/out/work/furnace | grep -i "script error\|exit [1-9]"
python -I -c "
import numpy as np
a=np.fromfile('$D/out/work/furnace_main.rgba16f',np.float16).reshape(720,1280,4)[...,:3].astype(float)
print('$1 $2','mean',a.mean((0,1)).round(4),'min/max',a.mean(-1).min().round(3),a.mean(-1).max().round(3))"
