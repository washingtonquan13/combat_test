#!/bin/bash
# diag.sh BOX NAME:opts...: one still from the people scene for each, side by side with the reference
export SEG=${SEG:-wallrun} FROM=${FROM:-20} TO=${TO:-21}; B=$1; shift; D=D:/BrowserDownloads/emberlight_1224; L=""
[ -n "$REF" ] && SEC=170 bash $D/tools/mv.sh e_ref mode=ref spp=800 
i=0; for x in "$@"; do n=${x%%:*}; o=${x#*:}; L="$L $n"; bash $D/tools/mv.sh $n mode=emberlight fall=map ${o//;/ } & i=$((i+1)); [ $((i%3)) = 0 ] && wait; done; wait
python -I $D/tools/elbow.py $B e_ref $L
