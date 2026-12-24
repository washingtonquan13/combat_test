"""shiftscore.py NAMES: how far the picture strays from the one with a map that stands still, per frame, in % of its mean light. Everything here is a fault of the shift."""
import numpy as np, sys
W="D:/BrowserDownloads/emberlight_1224/out/work/ser/"
def L(n,t,f): return np.fromfile(W+"%s_t%s_%04d.f16"%(n,t,f),np.float16).reshape(-1,4)[:,:3].astype(np.float32).mean(1)
for t in ("0","-75"):
    b=L(sys.argv[1],t,1); m=b.mean()
    for n in sys.argv[1:]:
        X=[L(n,t,f) for f in range(1,95)]; e=np.array([100*np.abs(x-b).mean()/m for x in X]); q=np.array([100*x.mean()/m for x in X]); w=np.array([100*np.percentile(np.abs(x-b),99.9)/m for x in X])
        print("%-8s turn %s: strays mean %.2f worst %.2f | worst spots %.1f | brightness %.1f..%.1f | jump frame to frame worst %.2f"%(n,t,e.mean(),e.max(),w.max(),q.min(),q.max(),np.abs(np.diff(q)).max()))
