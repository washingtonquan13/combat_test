"""pack.py NAME_EVENT: a series of small raw pictures becomes one brightness file; the raw ones are deleted at once (disk space)."""
import numpy as np, glob, os, sys
W="D:/BrowserDownloads/emberlight_1224/out/work/ser/"; k=sys.argv[1]; F=sorted(glob.glob(W+k+"_[0-9][0-9][0-9][0-9].f16")); Y=np.array([.2126,.7152,.0722],np.float32)
R=[np.frombuffer(open(f,"rb").read(),np.float16) for f in F]; w=int(round((R[0].size/4*16/9)**.5)); h=w*9//16
x=np.stack([(r.reshape(h,w,4)[...,:3].astype(np.float32)@Y) for r in R])
if k.split("_")[-1] in ("still","pan"): q=np.abs(x[:-2]-2*x[1:-1]+x[2:]).mean(0)/2; x=np.array([q.mean(),np.percentile(q,99.9),x.mean()]) # only the summary is needed
np.save(W+k+".npy",x.astype(np.float16) if x.ndim>1 else x)
for f in F: os.remove(f)
