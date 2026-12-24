"""shimmer.py NAME: how unsteady the bounced light alone is during a slow turn (picture minus direct light), in % of the mean bounced light, and where."""
import numpy as np, sys, glob, os
from PIL import Image
W="D:/BrowserDownloads/emberlight_1224/out/work/ser/"; n=sys.argv[1]; Y=np.array([.2126,.7152,.0722],np.float32)
F=sorted(glob.glob(W+"P%s_????.f16"%n)); x=np.stack([np.fromfile(f,np.float16).reshape(360,640,4)[...,:3].astype(np.float32)@Y for f in F])
for f in F: os.remove(f)
if n=="none": np.save(W+"Pnone.npy",x.astype(np.float16)); sys.exit()
g=x-np.load(W+"Pnone.npy")[:len(x)]; q=np.abs(g[:-2]-2*g[1:-1]+g[2:])/2; m=q.mean(0); a=g.mean()
if n=="sdf": np.save(W+"Pmask.npy",(m/a<0.002))
M=np.load(W+"Pmask.npy"); M=M&(np.load(W+"Pnone.npy")[0]>=0)
print("%-10s smooth surfaces: mean %.3f p99 %.2f |"%(n,100*m[M].mean()/a,100*np.percentile(m[M],99)/a),end=" ")
print("all: mean %.3f  p99 %.2f  p99.9 %.2f   frame mean unsteadiness %.3f"%(100*m.mean()/a,100*np.percentile(m,99)/a,100*np.percentile(m,99.9)/a,100*np.abs(np.diff(g.mean((1,2)),2)).mean()/a))
Image.fromarray(np.uint8(np.clip(m/a*5000,0,255))).resize((960,540)).save(W+"P%s.png"%n)
