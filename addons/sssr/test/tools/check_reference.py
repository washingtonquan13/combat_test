# Known-answer check: endless metal floor under a smooth sky, summed directly over the hemisphere, against the path tracer and SSSR.
import numpy as np, os
W="D:/BrowserDownloads/sssr_godot_1224/out/work/"; w,h=320,180; pos=np.array([0,1.,2.]); f=-pos/np.linalg.norm(pos); r=np.array([1.,0,0]); up=np.cross(r,f); t=np.tan(np.radians(25))
sky=lambda d: np.stack([np.ones_like(d[...,1]),1+.8*d[...,1],1+.8*d[...,0]],-1)
def exact(v,ro):
    a=ro*ro; N=1200 # integrate over half vectors, spacing concentrated where the highlight is
    u=(np.arange(N)+.5)/N; ct=np.sqrt((1-u)/(1+(a*a-1)*u)); ph=2*np.pi*(np.arange(N)+.5)/N
    ct,ph=np.meshgrid(ct,ph,indexing="ij"); st=np.sqrt(1-ct*ct); H=np.stack([st*np.cos(ph),ct,st*np.sin(ph)],-1)
    vh=(H*v).sum(-1); L=2*vh[...,None]*H-v; nl=L[...,1]; nv=v[1]; ok=(nl>0)&(vh>0); nl=np.where(ok,nl,1.)
    lam=lambda c:(-1+np.sqrt(1+a*a*(1/c**2-1)))/2
    g=1/(1+lam(nv)+lam(nl)); wt=np.where(ok,g*vh/(nv*ct),0.) # brdf*nl/pdf for D-weighted sampling, fresnel 1
    return (sky(L)*wt[...,None]).sum((0,1))/N/N, wt.sum()/N/N
for ro in ["0.05","0.3","0.6","0.8"]:
    A=np.fromfile(W+f"p_ref_{ro}_plane.f32",np.float32).reshape(h,w,4)
    p=W+f"p_sr_{ro}_plane.f16"; S=np.fromfile(p,np.float16).reshape(h,w,4).astype(float) if os.path.exists(p) else None
    for px,py in [(160,90),(30,160),(280,60)]:
        d=f+r*t*w/h*((px+.5)/w*2-1)-up*t*((py+.5)/h*2-1); d/=np.linalg.norm(d); L,al=exact(-d,ro:=float(ro)) if not isinstance(ro,float) else exact(-d,ro)
        b=A[py-4:py+5,px-4:px+5].reshape(-1,4).sum(0); n=A[py,px,3]
        print(ro,(px,py),"exact",np.round(L/al,4),"strength",round(al,4),"| tracer",np.round(b[:3]/b[3],4),round(float(b[3])/81/1500,4),"| SSSR",np.round(S[py-4:py+5,px-4:px+5,:3].mean((0,1)),4) if S is not None else "-")
