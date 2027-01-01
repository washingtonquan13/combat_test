"""Vitruvian's own eye (CC0) for Godot: build_eye.py PARTS.npz PICTURES_DIR OUT_DIR
Writes eye.json (white and cornea in one, iris and pupil of each eye, in units of the eyeball's radius, its middle at 0, +z ahead, +y up) and the pictures."""
import sys,json,numpy as np
from PIL import Image
V=np.load(sys.argv[1]);S,OUT=sys.argv[2:4];co=V['co']
def ball(X):
    c=np.linalg.lstsq(np.c_[2*X,np.ones(len(X))],(X**2).sum(1),rcond=None)[0];return c[:3],np.sqrt(c[3]+(c[:3]**2).sum())
sc=np.load(S+'/F_Sclera_Color.1005.npy');a=sc[...,3].clip(0,1);N=len(a)
rgb=np.where((a>1e-4)[...,None]&(a<1)[...,None],sc[...,:3]/np.maximum(a,1e-4)[...,None],sc[...,:3]).clip(0,1)
srgb=lambda q:np.where(q<.0031308,q*12.92,1.055*np.maximum(q,1e-9)**(1/2.4)-.055)
Image.fromarray((np.dstack([srgb(rgb),a])*255).round().astype('u1')).save(OUT+'/white_colour.png')
Image.fromarray((srgb(np.load(S+'/F_Iris_Color.1007.npy')[...,:3].clip(0,1))*255).round().astype('u1')).save(OUT+'/iris_colour.png')
out={}
for side,sg in(('Left',1),('Right',-1)):
    f3=V['f3'];ids=np.unique(f3[f3>=0]);ids=ids[co[ids][:,0]*sg>0];X=co[ids];c,R=ball(X[X[:,1]>np.quantile(X[:,1],.5)])
    r=np.linalg.norm(X-c,axis=1)/R;dome=X[(r>1.02)];cc,Rc=ball(dome);M=np.array([[1,0,0],[0,0,1],[0,-1,0]]);to=lambda p:((p-c)/R)@M.T
    e={'cornea_middle':to(cc).tolist(),'cornea_radius':Rc/R,'source_radius_mm':R*1000};print(side,'R mm',R*1000,'apex',r.max(),'cornea',to(cc).round(3),Rc/R,'rest off ball mm',abs(r[r<1.02]-1).max()*R*1000)
    for k,name in((3,'white'),(0,'iris'),(2,'pupil')):
        F=V[f'f{k}'];U=V[f'u{k}'];use=co[F[:,0]][:,0]*sg>0;F,U=F[use],U[use]
        T=np.concatenate([F[:,:3],F[F[:,3]>=0][:,[0,2,3]]]);Q=np.concatenate([U[:,:3],U[F[:,3]>=0][:,[0,2,3]]])
        p=to(co);n=np.zeros_like(p);fn=np.cross(p[T[:,1]]-p[T[:,0]],p[T[:,2]]-p[T[:,0]])
        for i in range(3):np.add.at(n,T[:,i],fn)
        mid=p[T].mean(1);flip=(fn*(mid if k==3 else [0,0,1])).sum(1).mean()<0
        if flip:n=-n
        n=V['nr']@np.array([[1,0,0],[0,0,1],[0,-1,0]]).T # Blender's own, smooth across iris and pupil
        T=T if flip else T[:,::-1];Q=Q if flip else Q[:,::-1] # Godot's fronts wind clockwise
        parts=[(name,np.ones(len(T),bool))]
        for nm,m in parts:
            key=np.c_[T[m].reshape(-1,1),np.round(Q[m].reshape(-1,2)*2**20)].astype(np.int64);u,ix=np.unique(key,axis=0,return_inverse=True);uv=u[:,1:]/2**20;uv=uv-np.floor(Q.reshape(-1,2).mean(0))
            P=p[u[:,0]];tri=ix.reshape(-1,3);guv=np.c_[uv[:,0],1-uv[:,1]]
            # which way u grows, for the relief
            tg=np.zeros_like(P);d1,d2=P[tri[:,1]]-P[tri[:,0]],P[tri[:,2]]-P[tri[:,0]];w1,w2=guv[tri[:,1]]-guv[tri[:,0]],guv[tri[:,2]]-guv[tri[:,0]];det=w1[:,0]*w2[:,1]-w2[:,0]*w1[:,1]
            tt=(d1*w2[:,1:]-d2*w1[:,1:])/np.where(abs(det)<1e-12,1,det)[:,None];bt=(d2*w1[:,:1]-d1*w2[:,:1])/np.where(abs(det)<1e-12,1,det)[:,None]
            for i in range(3):np.add.at(tg,tri[:,i],tt)
            nn=n[u[:,0]];tg-=nn*(tg*nn).sum(1,keepdims=True);tg/=np.linalg.norm(tg,axis=1,keepdims=True)+1e-12;up=np.zeros_like(P);[np.add.at(up,tri[:,i],-bt) for i in range(3)];hand=np.where((np.cross(nn,tg)*up).sum(1)<0,-1.,1.)
            if nm in('white','iris'):e[nm+'_uv_size']=float(np.median(np.linalg.norm(tt,axis=1)))
            e[nm]=dict(p=P.round(6).ravel().tolist(),n=nn.round(5).ravel().tolist(),t=np.c_[tg,hand].round(5).ravel().tolist(),uv=guv.round(6).ravel().tolist(),i=tri.ravel().tolist());rr=np.hypot(P[:,0]-0,P[:,1]);print('  ',nm,len(P),'tris',len(tri),'z',P[:,2].min().round(3),P[:,2].max().round(3),'mid',P.mean(0).round(3),'reach',rr.max().round(3),'mirrored',(hand<0).mean().round(2))
    out[side]=e
for nm,fn,scale in(('iris','Iris_Height.1007',.0005),('white','Sclera_Height.1005',.0001)):
    h=np.load(f'{S}/F_{fn}.npy');size=out['Left'][nm+'_uv_size']*out['Left']['source_radius_mm']/1000;gy,gx=np.gradient(h*scale,size/len(h))
    nr=np.dstack([-gx,gy,np.ones_like(h)]);nr/=np.linalg.norm(nr,axis=2,keepdims=True);Image.fromarray(((nr*.5+.5)*255).round().astype('u1')).save(f'{OUT}/{nm}_relief.png');print(nm,'height',np.percentile(h,[1,25,50,75,99]).round(3),'steepest deg',np.degrees(np.arccos(np.percentile(nr[...,2],1))).round(1))
    if nm=='white':Image.fromarray((h.clip(0,1)*255).round().astype('u1')).save(OUT+'/white_rough.png')
json.dump(out,open(OUT+'/eye.json','w'))
