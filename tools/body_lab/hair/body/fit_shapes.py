"""Step 3 of the body the hair must stay out of: a few capsules for the springs, fitted to the same volume, each going with a bone.
  python -I fit_shapes.py DIR STAGE    DIR/body_shape.raw, body_goes.raw, body_shape.json; STAGE/bones.json (strips.py) for where the springs hang
-> STAGE/hair_shapes.json {"capsules": [[bone, ax, ay, az, bx, by, bz, radius], ...] in the hair's space as she stands,
   "room": for every chain what lies between each of its joints and the body, metres, "stands": from the hair's space to each bone's as she stands}"""
import numpy as np,sys,json,os
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from scipy.ndimage import map_coordinates
from scipy.cluster.vq import kmeans2
D,STAGE=sys.argv[1:3];s=json.load(open(D+'/body_shape.json'));lo,hi=np.array(s['low']),np.array(s['high'])
def vol(f,n): return np.fromfile(D+f,'u1').reshape(n[2],n[1],n[0],4)/255
S,G=vol('/body_shape.raw',s['shape']),vol('/body_goes.raw',s['goes']);S3=S[...,3]*(s['deep']+s['out'])-s['deep']
def at(A,p):
    n=np.array(A.shape[2::-1]);u=(p-lo)/(hi-lo)*n-.5;return map_coordinates(A,[u[:,2],u[:,1],u[:,0]],order=1,mode='nearest')
def dist(p): return at(S3,p)
def goes(p): return np.stack([at(G[...,k],p) for k in range(4)],1)
J=json.load(open(STAGE+'/bones.json'));ch={}
for name,p in zip(J['names'],J['at']):
    if '_' in name and name.startswith('hair'): c,j=name[4:].split('_');ch.setdefault(int(c),[]).append((int(j),p))
chains=[np.array([x for _,x in sorted(ch[c],key=lambda v:v[0])]) for c in sorted(ch)]
rng=np.random.default_rng(2);P=lo+rng.random((400000,3))*(hi-lo);reach=max(np.hypot(c[:,0],c[:,2]+.02).max() for c in chains)+.045;d=dist(P);k=(np.hypot(P[:,0],P[:,2]+.02)<reach)&(P[:,1]>-.215)&(P[:,1]<.075);band=k&(np.abs(d)<.012);core=k&(d<-.012);Q=np.r_[P[band][:26000],P[core][:9000]];T=dist(Q);deep=T<-.012;print('reach',round(reach,3),'points',len(Q))
w=goes(P);w=np.c_[w[:,:2],w[:,2]*(P[:,0]>0),w[:,2]*(P[:,0]<=0),w[:,3]*(P[:,0]>0),w[:,3]*(P[:,0]<=0),1-w.sum(1)];most=w.argmax(1);NAMES=['Neck','UpperChest','LeftShoulder','RightShoulder','LeftUpperArm','RightUpperArm','Head'];MANY=[3,9,2,2,1,1,7]
A=[];B=[];R=[];BO=[]
for g,m in enumerate(MANY):
    q=P[k&(most==g)&(d<-.01)]
    if len(q)<60: continue
    c,l=kmeans2(q,m,seed=3,minit='++')
    for i in range(m):
        x=q[l==i]
        if len(x)<8: continue
        u=np.linalg.svd(x-c[i],full_matrices=False)[2][0];L=np.abs((x-c[i])@u).max()*.5;A.append(c[i]-u*L);B.append(c[i]+u*L);R.append(max(-dist(c[i][None])[0],.01));BO.append(NAMES[g])
X=np.c_[A,B,R];m=np.zeros_like(X);v=np.zeros_like(X)
def caps(X,q):
    a,b=X[:,:3],X[:,3:6];ab=b-a;h=np.clip(((q[:,None]-a)*ab).sum(2)/np.maximum((ab*ab).sum(1),1e-9),0,1);o=q[:,None]-a-ab*h[...,None];r=np.sqrt((o*o).sum(2))+1e-9;return r-X[:,6],h,o/r[...,None]
for it in range(1500):
    i=rng.integers(0,len(Q),6000);q=Q[i];t=T[i];dd,h,n=caps(X,q);w=np.exp(-(dd-dd.min(1,keepdims=True))/.002);w/=w.sum(1,keepdims=True);e=(w*dd).sum(1)-t;e=np.where(deep[i],np.maximum(e+t+.010,0),e);e=np.clip(e,-.008,.008)*np.where(e>0,1.,1.3) # standing out is worse than falling short: the shader sees to the rest
    f=w*e[:,None];g=np.concatenate([-(f*(1-h))[...,None]*n,-(f*h)[...,None]*n,-f[...,None]],2).mean(0);g[:,:6]+=0;m=.9*m+.1*g;v=.995*v+.005*g*g;X-=3e-4*(1-it/1500)**.7*m/(np.sqrt(v)+1e-9);X[:,6]=np.clip(X[:,6],.006,.09)
dd=caps(X,Q[~deep])[0].min(1);e=(dd-T[~deep])*1000;print('capsules',len(X),'against the body, mm (+ inside it), 5/50/95 %',np.percentile(e,[5,50,95]).round(1))
use=np.bincount(caps(X,Q[~deep])[0].argmin(1),minlength=len(X));keep=use>12;X=X[keep];BO=[b for b,q in zip(BO,keep) if q]
room=[[round(float(max(x,0)),4) for x in caps(X,c)[0].min(1)] for c in chains];real=[[round(float(x)*1000) for x in dist(c)] for c in chains]
for c,r in zip(room,real): print('room mm',[round(x*1000) for x in c],'to the body itself',r)
json.dump(dict(capsules=[[b]+[round(float(y),5) for y in x] for b,x in zip(BO,X)],room=room,stands=s['stands']),open(STAGE+'/hair_shapes.json','w'));print({b:BO.count(b) for b in sorted(set(BO))})
