"""doorscore.py NAMES: error per frame to the reference, in % of the open door's mean light."""
import numpy as np, sys
W="D:/BrowserDownloads/emberlight_1224/out/work/ser/"; Y=np.array([.2126,.7152,.0722],np.float32)
def L(n,e,f): r=np.fromfile(W+"%s_%s_%04d.f16"%(n,e,f),np.float16); w=int(round((r.size/4*16/9)**.5)); return r.reshape(-1,w,4)[...,:3].astype(np.float32)@Y
F=[4,5,6,7,8,9,10,12,14,16,18,20,22,25,30,44]
for e in ("shut","open"):
    full=L("ref",e,4 if e=="shut" else 44).mean(); print(e,"frame after change:"," ".join("%5d"%(f-5) for f in F))
    print("  %-10s mean light "%"ref"," ".join("%5.1f"%(100*L("ref",e,f).mean()/full) for f in F))
    for n in sys.argv[1:]:
        print("  %-10s mean light "%n," ".join("%5.1f"%(100*L(n,e,f).mean()/full) for f in F)); print("  %-10s error      "%""," ".join("%5.1f"%(100*np.abs(L(n,e,f)-L("ref",e,f)).mean()/full) for f in F))
