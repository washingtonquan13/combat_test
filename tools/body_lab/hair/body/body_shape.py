"""Step 2 of the body the hair must stay out of: body_shape.bin -> two small volumes in the hair's space, the person standing with arms down.
  python -I body_shape.py DIR
body_shape.raw: rgb the way out, a how far out, FAR mm inside to NEAR mm outside. body_goes.raw: how much each place goes with neck, chest,
shoulder, upper arm (what is left: head). body_shape.json: sizes, box and range, copied to the stage for the shader."""
import numpy as np,sys,json,os
from scipy.spatial import cKDTree
from scipy.ndimage import gaussian_filter,zoom
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from deep import Skin
D=sys.argv[1];LO,HI,ST=np.array([-.19,-.25,-.15]),np.array([.19,.165,.14]),.005;DEEP,OUT=.040,.020
b=open(D+'/body_shape.bin','rb').read();q=0;parts=[];AP=[];AW=[]
while q<len(b):
    n,m=np.frombuffer(b,'u4',2,q);q+=8;P=np.frombuffer(b,'f4',n*3,q).reshape(-1,3).astype(float);q+=n*12;W=np.frombuffer(b,'f4',n*4,q).reshape(-1,4);q+=n*16;I=np.frombuffer(b,'i4',m,q).reshape(-1,3);q+=m*4
    k=((P>LO-.06)&(P<HI+.06)).all(1);I=I[k[I].any(1)]
    if len(I)>20: parts.append((P,I));AP.append(P[k]);AW.append(W[k])
AP,AW=np.concatenate(AP),np.concatenate(AW)
def grid(st):
    n=np.round((HI-LO)/st).astype(int);ax=[LO[a]+(np.arange(n[a])+.5)*(HI[a]-LO[a])/n[a] for a in range(3)];z,y,x=np.meshgrid(ax[2],ax[1],ax[0],indexing='ij');return n,np.stack([x,y,z],-1).reshape(-1,3)
n,g=grid(ST);d=np.full(len(g),9.)
for P,I in parts: d=np.minimum(d,Skin(P,I).near(g,16)[0])
V=d.reshape(n[2],n[1],n[0]);soft=gaussian_filter(np.clip(V,-.05,.05),1.);gz,gy,gx=np.gradient(soft);G=np.stack([gx,gy,gz],-1);G/=np.maximum(np.linalg.norm(G,axis=-1,keepdims=True),1e-9)
raw=np.concatenate([G*.5+.5,((V+DEEP)/(DEEP+OUT))[...,None]],-1);(np.clip(raw,0,1)*255).round().astype('u1').tofile(D+'/body_shape.raw')
m,h=grid(.010);r,j=cKDTree(AP).query(h,k=24,workers=4);w=np.exp(-(r/(r[:,:1]+.008))**2);w/=w.sum(1,keepdims=True);A=(AW[j]*w[...,None]).sum(1);A[:,2:]*=np.clip((np.abs(h[:,:1])-.005)/.02,0,1) # the shoulders share one weight: the side tells which
A=np.stack([gaussian_filter(A[:,k].reshape(m[2],m[1],m[0]),.7) for k in range(4)],-1);(np.clip(A,0,1)*255).round().astype('u1').tofile(D+'/body_goes.raw')
json.dump(dict(stands=json.load(open(D+'/body_stands.json')),shape=n.tolist(),goes=m.tolist(),low=LO.tolist(),high=HI.tolist(),deep=DEEP,out=OUT),open(D+'/body_shape.json','w'));print('shape',n,'goes',m,'inside',round(float((d<0).mean()),3))
