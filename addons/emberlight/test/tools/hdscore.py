"""hdscore.py NAMES: bounced light at 1920x1080 against the reference (both blurred over 5 pixels against its grain): brightness, error, on the bodies."""
import numpy as np, sys, os
W="D:/BrowserDownloads/emberlight_1224/out/work/hd/"
def R(n,c): return np.fromfile(W+"%s_%s.rgba16f"%(n,c),np.float16).reshape(1080,1920,4)[...,:3].astype(np.float32)
def box(a,r=2):
    for ax in (0,1):
        q=np.concatenate([np.repeat(np.take(a,[0],ax),r+1,ax),a,np.repeat(np.take(a,[-1],ax),r,ax)],ax); c=np.cumsum(q,ax,dtype=np.float64); n=a.shape[ax]
        a=(np.take(c,range(2*r+1,2*r+1+n),ax)-np.take(c,range(n),ax))/(2*r+1)
    return a
for c in ("main","tent"):
    r=box(R("ref",c)); 
    for n in sys.argv[1:]: x=box(R(n,c)); print("%-6s %-6s x%.3f error %.2f%%  worst 1%% of the picture %.0f%%"%(c,n,x.mean()/r.mean(),100*np.abs(x-r).mean()/r.mean(),100*np.percentile(np.abs(x-r).mean(-1)/r.mean(-1).clip(r.mean()*.1),99)))
