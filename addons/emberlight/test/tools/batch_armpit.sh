#!/bin/bash
cd D:/BrowserDownloads/emberlight_1224; E="mode=emberlight fall=map"
for s in "cross 30 90" "wallrun 0 30"; do set -- $s; export SEG=$1 FROM=$2 TO=$3
SEC=400 bash tools/mv.sh ref mode=ref spp=150 & bash tools/mv.sh mask mode=none mask=1 & bash tools/mv.sh now $E def=NOFIX,NOFIX2 & wait
bash tools/mv.sh only2 $E def=NOFIX & bash tools/mv.sh both $E & wait
echo "== $1"; python -I tools/darks.py now only2 both; SEG=$1 python tools/mvscore.py now only2 both; done
echo ALLDONE
