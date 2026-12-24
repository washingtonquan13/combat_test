"""settle.py MODE...: frames until 50 % and 90 % of the change in bounced light is done (summed per pixel), direct light taken off."""
import numpy as np, sys
W="D:/BrowserDownloads/emberlight_1224/out/work/ser/"; Y=np.array([.2126,.7152,.0722],np.float32)
S=lambda m,e:np.load(W+"%s_%s.npy"%(m,e)).astype(np.float32)
E=[e+v for v in ("","T") for e in ("off","on","box")]
print("%-8s"%""+"".join("%-15s"%e for e in E)+"(T: camera turned away from the lamp)")
for m in sys.argv[1:]:
    t="%-8s"%m
    for e in E:
        try: x,n=S(m,e),S("none",e)
        except FileNotFoundError: t+="%-15s"%"-"; continue
        k=len(x); d=np.concatenate([n,np.repeat(n[-1:],max(0,k-len(n)),0)])[:k]; g=x-d; z=g[-20:].mean(0); D=np.abs(g-z).sum((1,2)); D0=np.abs(g[:5].mean(0)-z).sum()
        # noise floor: change that never settles
        r=D/max(D0,1e-9); f=lambda q:next((str(i-4) for i in range(5,k) if (r[i:i+5]<q).all()),">%d"%(k-5)); t+="%-15s"%("%s / %s (%.0f%%)"%(f(.5),f(.1),100*r[-20:].mean()))
    print(t)
print("frame-to-frame jitter in % of the mean light (mean / worst 0.1 % of the picture)")
for m in ["none"]+sys.argv[1:]:
    t="%-8s"%m
    for e in ("still","pan"):
        try: x=S(m,e)
        except FileNotFoundError: continue
        t+=" %s %.3f / %.2f  "%(e,100*x[0]/x[2],100*x[1]/x[2])
    print(t)
