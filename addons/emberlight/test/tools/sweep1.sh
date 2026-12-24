#!/bin/bash
D=D:/BrowserDownloads/emberlight_1224; cd $D
bash tools/settle.sh none 40 mode=none
bash tools/settle.sh sdf 700 mode=sdfgi cell=0.1
for v in adapt s1 fix; do bash tools/settle.sh b_$v 900 mode=brix sh=_$v look=3; echo "done $v"; done
bash tools/settle.sh b_amd 1500 mode=brix sh=_amd look=3; echo "done amd"
