"""pscore.py SEG [names]: bounced light against the reference, whole picture, on the bodies and in a band round them; writes a picture."""
import numpy as np, sys
from PIL import Image, ImageDraw
W="D:/BrowserDownloads/emberlight_1224/out/work/p_"; seg=sys.argv[1]; N=sys.argv[2:] or ["none","caps","mesh"]
R=lambda n:np.fromfile(W+"%s_%s_main.rgba16f"%(n,seg),np.float16).reshape(720,1280,4)[...,:3].astype(float)
def box(a,r):
    for ax in (0,1):
        c=np.cumsum(np.concatenate([np.repeat(np.take(a,[0],ax),r+1,ax),a,np.repeat(np.take(a,[-1],ax),r,ax)],ax),ax); n=a.shape[ax]
        a=(np.take(c,range(2*r+1,2*r+1+n),ax)-np.take(c,range(n),ax))/(2*r+1)
    return a
r=box(R("ref"),2); no=box(R("none"),2); L=np.array([.2126,.7152,.0722])
import os
m=np.zeros((720,1280),bool)
if os.path.exists(W+"mask_%s_main.png"%seg): m=np.asarray(Image.open(W+"mask_%s_main.png"%seg).convert("L"))>128
band=(box(m[...,None].astype(float),40)[...,0]>0)&~m
c=Image.new("RGB",(1920,1100)); d=ImageDraw.Draw(c)
for i,n in enumerate(N+["ref"]):
    x=box(R(n),2); e=np.abs(x-r).mean(-1)
    if n!="ref": print("%-5s"%n," ".join("%s %.2f %3.0f%%"%(k,(x[q]@L).mean()/(r[q]@L).mean(),100*e[q].mean()/r[q].mean()) for k,q in (("all",np.ones_like(m)),("bodies",m),("band",band)) if q.any()))
    c.paste(Image.fromarray((np.clip(x*1.6,0,1)**(1/2.2)*255).astype(np.uint8)).resize((960,540)),(960*(i%2),550*(i//2))); d.text((960*(i%2)+8,550*(i//2)+8),n,fill="white")
c.save(W+"cmp_%s.png"%seg)
