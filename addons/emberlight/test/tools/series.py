import numpy as np, glob
W="D:/BrowserDownloads/emberlight_1224/out/work/"; Y=np.array([.2126,.7152,.0722],np.float32); M=("sdf","em","now")
S=lambda m,e,w=160,h=90:np.stack([np.frombuffer(open(f,"rb").read(),np.float16).reshape(h,w,4)[...,:3].astype(np.float32)@Y for f in sorted(glob.glob(W+"ser/%s_%s_*.f16"%(m,e)))])
for e in ("off","on"):
    d=S("none",e).mean((1,2))
    for m in M:
        x=S(m,e).mean((1,2)); n=min(len(x),len(d)); i=x[:n]-d[:n]; a,b=i[4],i[-1]
        print("%-4s %-4s %.4f -> %.4f; share of the change after 1,2,3,5,10,20,40 frames:"%(e,m,a,b)," ".join("%.0f%%"%(100*(i[4+k]-a)/(b-a)) for k in (1,2,3,5,10,20,40)))
d=S("none","fire").mean((1,2)); r=S("ref","fire").mean((1,2)); n=min(len(d),len(r)); r=r[:n]-d[:n]
for m in M:
    x=S(m,"fire").mean((1,2))[:n]-d[:n]; lag=max(range(0,30),key=lambda k:np.corrcoef(x[k+10:],r[10:n-k])[0,1])
    print("fire %-4s mean %.2f of correct, swing %.0f%%, %d frames late"%(m,x.mean()/r.mean(),100*x.std()/r.std(),lag))
for e in ("still","pan"):
    for m in ("none",)+M:
        x=S(m,e,640,360); j=np.abs(x[:-2]-2*x[1:-1]+x[2:]).mean(0)/2; print("%-6s %-4s frame-to-frame jitter: mean %.3f%%, worst 0.1%% of picture %.2f%%"%(e,m,100*j.mean()/x.mean(),100*np.percentile(j,99.9)/x.mean()))
n=S("none","wind",640,360); st=np.abs(np.diff(n,axis=0)).max(0)<1e-4
for m in M:
    x=S(m,"wind",640,360)-n; j=np.abs(np.diff(x,axis=0)).mean(0); print("wind   %-4s change per frame: still surfaces %.3f%% (worst 1%%: %.2f%%), moving leaves %.2f%%"%(m,100*j[st].mean()/x.mean(),100*np.percentile(j[st],99)/x.mean(),100*j[~st].mean()/x.mean()))
