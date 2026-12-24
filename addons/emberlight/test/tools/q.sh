#!/bin/bash
D=D:/BrowserDownloads/emberlight_1224; n=$1; shift
bash $D/tools/run.sh 60 1280x720 lamp=0 mover=1 cams=main only=1 out=$D/out/work/q_$n mode=emberlight fall=map frames=60 "$@" | cut -c1-150| grep -i "script err\|error\|exit [1-9]"|head -3
