"""make_weaves.py : three small repeating pictures of cloth seen from very near, drawn from nothing (no source pictures).
Red and green: which way the thread's surface leans, along the sheet's u and v. Blue: how high it stands. Alpha: how light that thread is, middle grey on average.
Real size of one tile: jersey 22.4 mm (16 stitches), denim 32 mm (64 threads), leather 48 mm. See FABRICS in bake_person.gd."""
import os,numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter
from scipy.spatial import cKDTree
N=512; here=os.path.dirname(os.path.abspath(__file__)); r=np.random.default_rng(7); y,x=(np.mgrid[:N,:N]+.5)/N
soft=lambda s:(lambda a:a/np.abs(a).max())(gaussian_filter(r.standard_normal((N,N)),s,mode='wrap'))
def save(name,h,tile,light,depth):
    """h: height in mm; tile: mm"""
    p=tile/N; gx=(np.roll(h,-1,1)-np.roll(h,1,1))/(2*p); gy=(np.roll(h,-1,0)-np.roll(h,1,0))/(2*p); n=np.stack([-gx*depth,-gy*depth,np.ones_like(h)],-1); n/=np.linalg.norm(n,axis=-1,keepdims=True)
    b=(h-h.min())/np.ptp(h); a=np.clip(.5+light-light.mean(),0,1); Image.fromarray(np.uint8(np.round(np.dstack([n[...,0]*.5+.5,n[...,1]*.5+.5,b,a])*255)),'RGBA').save(f'{here}/{name}.png'); print(name,'mean lean',np.degrees(np.arccos(n[...,2])).mean().round(1),'degrees')
# jersey: rows of V stitches, each leg a yarn leaning toward the middle of its column
c,w=16,20; u=(x*c)%1; leg=np.where(u<.5,u*2,2-u*2); v=(y*w+leg*.95)%1; tube=np.sqrt(np.clip(1-((leg-.5)/.52)**2,0,1)); lay=np.sqrt(np.clip(1-((v-.5)/.56)**2,0,1)); h=.32*tube*(.45+.55*lay)+.03*soft(1.2)+.05*soft(18)
save('jersey',h,22.4,.22*(h/h.max())+.05*soft(3),.55)
# denim: over three, under one, each row a step further; the threads that show most are the blue ones
c=64; i=np.floor(x*c).astype(int); j=np.floor(y*c).astype(int); u,v=(x*c)%1,(y*c)%1; warp=(i+j)%4!=0
seg=((j+i)%4-1+v)/3; up=np.sqrt(np.clip(1-((u-.5)/.54)**2,0,1))*(.62+.38*np.sin(np.pi*np.clip(seg,0,1))); across=np.sqrt(np.clip(1-((v-.5)/.54)**2,0,1))*.55
slub=np.repeat(gaussian_filter(r.standard_normal((N,c)),(40,0),mode='wrap'),N//c,1); slub/=np.abs(slub).max(); h=gaussian_filter(np.where(warp,up*(1+.18*slub),across)*.2,.7,mode='wrap')
save('denim',h,32,np.where(warp,.0+.10*slub,.24)+.03*soft(1),.6)
# leather: small pebbles with creases between them
p=r.random((900,2)); 
for _ in range(6):   # spread them out a little
    q=np.concatenate([p+[a,b] for a in(-1,0,1) for b in(-1,0,1)]); g=cKDTree(q).query(np.stack([x.ravel(),y.ravel()],1))[1]%900; dx=(x.ravel()-p[g,0]+.5)%1-.5; dy=(y.ravel()-p[g,1]+.5)%1-.5; k=np.bincount(g,minlength=900); p=(p+.6*np.stack([np.bincount(g,dx,900),np.bincount(g,dy,900)],1)/np.maximum(k,1)[:,None])%1
q=np.concatenate([p+[a,b] for a in(-1,0,1) for b in(-1,0,1)]); d=cKDTree(q).query(np.stack([(x+.004*soft(9)).ravel(),(y+.004*soft(9)).ravel()],1),2)[0]; e=((d[:,1]-d[:,0])*30).reshape(N,N)
h=.16*(1-np.exp(-3.2*e))+.03*soft(14)+.006*soft(1.2); h=gaussian_filter(h,.8,mode='wrap'); save('leather',h,48,.12*(h/h.max()),.55)
