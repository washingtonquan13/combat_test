#!/bin/bash
# em.sh NAME key=value...: Emberlight in all six cases, 120 frames each
B="D:/BrowserDownloads/emberlight_1224"; W=$B/out/work; n=$1; shift
r(){ bash $B/tools/run.sh 60 1280x720 mode=emberlight frames=120 dump=1 "$@" | grep -i "error:\|exit [1-9]"; }
r cams=main,tent,base,corridor out=$W/s_$n "$@"
for k in "off lamp=0" "box mover=1"; do set -- "$k" "$@"; c=${1%% *}; o=${1#* }; shift; r cams=main $o out=$W/s_${n}_$c "$@"; for x in .png _lit.rgba16f; do mv $W/s_${n}_${c}_main$x $W/s_${n}_$c$x; done; done
