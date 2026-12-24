#!/bin/bash
# films.sh: frames of the final film, every method; f = room 0-479, y = yard 0-359, w = leaves in the wind 0-119
D=D:/BrowserDownloads/emberlight_1224; F=$D/out/work/film
r(){ p=$1; n=$2; shift 2; GEXTRA="--disable-vsync" bash $D/tools/run.sh 175 960x540 frames=${FR:-60} movie=1 mover=1 out=$F/${p}_$n "$@" | grep -v uniform_sets | grep -i "script error\|exit [1-9]"; }
while read n o; do
  r f $n cams=main to=480 $o; r y $n scene=yard cams=yard to=360 $o; r w $n cams=leaves foliage=1 mover=0 movie=2 $o; echo "done $n $(ls $F | grep -c _${n}_)"
done <<L
sdf mode=sdfgi cell=0.1
now mode=emberlight cell=0.1
map mode=emberlight fall=map
bs4 mode=brix sh=_s4 look=3
amd mode=brix sh=_amd look=3
L
for i in 0 40 80 120 160 200 240 280 320; do r y ref scene=yard cams=yard mode=ref from=$i to=$((i+40)); done; echo "done ref $(ls $F | grep -c y_ref_)"
