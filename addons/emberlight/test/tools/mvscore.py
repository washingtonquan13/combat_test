"""mvscore.py NAMES: people in motion, bounced light alone. Error to the reference, difference to standing still, and flicker, on the bodies, in a band round them, elsewhere."""
import numpy as np, sys, os
SEG=os.environ.get("SEG","cross")
from PIL import Image
W="D:/BrowserDownloads/emberlight_1224/out/work/mv/"
def R(n,f): return np.fromfile(W+"%s_%s_%04d.rgba16f"%(n,SEG,f),np.float16).reshape(360,640,4)[...,:3].astype(np.float32)
def box(a,r):
    for ax in (0,1):
        c=np.cumsum(np.concatenate([np.repeat(np.take(a,[0],ax),r+1,ax),a,np.repeat(np.take(a,[-1],ax),r,ax)],ax),ax,dtype=np.float64); n=a.shape[ax]
        a=(np.take(c,range(2*r+1,2*r+1+n),ax)-np.take(c,range(n),ax))/(2*r+1)
    return a
FR=[f for f in range(0,120) if os.path.exists(W+"ref_%s_%04d.rgba16f"%(SEG,f))]; print("frames",len(FR))
M={f:np.asarray(Image.open(W+"mask_%s_%04d.jpg"%(SEG,f)).convert("L"))>128 for f in range(0,120) if os.path.exists(W+"mask_%s_%04d.jpg"%(SEG,f))}
def zones(f):
    m=M[f]; near=box(m[...,None].astype(np.float32),24)[...,0]>0
    was=np.zeros_like(m)
    for k in range(1,6):
        if f-k in M: was|=M[f-k]
    return {"bodies":m,"just left":was&~m,"band":near&~m,"rest":~near}
ref={f:box(R("ref",f),2) for f in FR}; st={f:box(R("still",f),2) for f in FR} if os.path.exists(W+"still_%s_0060.rgba16f"%SEG) else None
for n in sys.argv[1:]:
    x={f:box(R(n,f),2) for f in FR}; out=[]
    for z in ("bodies","just left","band","rest"):
        e=[];b=[];g=[];fl=[];fr=[]
        for f in FR[2:]:
            q=zones(f)[z]
            if q.sum()<50: continue
            r=ref[f][q]; m=r.mean(); e.append(np.abs(x[f][q]-r).mean()/m); b.append(x[f][q].mean()/m)
            if st: g.append(np.abs(x[f][q]-st[f][q]).mean()/m)
            if z!="bodies" and f-2 in x:
                k=q&zones(f-1)[z]&zones(f-2)[z]
                if k.sum()<50: continue
                fl.append(np.abs(x[f][k]-2*x[f-1][k]+x[f-2][k]).mean()/m); fr.append(np.abs(ref[f][k]-2*ref[f-1][k]+ref[f-2][k]).mean()/m)
        if not e: continue
        out.append("%s: x%.2f err %.1f%% (worst frame %.1f%%) vs standing %.1f%% flicker %.2f%% (ref %.2f%%)"%(z,np.mean(b),100*np.mean(e),100*max(e),100*np.mean(g) if g else -1,100*np.mean(fl) if fl else -1,100*np.mean(fr) if fr else -1))
    print("%-6s"%n,"\n       ".join(out))
# picture of the worst place: bounced light and difference, frame 60
