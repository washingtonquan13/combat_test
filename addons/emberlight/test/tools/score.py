"""score.py MODE...: bounced light against the reference (lit minus direct), 4x4 pixel blocks.
Per view: share of the correct brightness, error of the brightness, error of red, green and blue together."""
import numpy as np, sys, os
W="D:/BrowserDownloads/emberlight_1224/out/work/"; Y=np.array([.2126,.7152,.0722])
def L(m,c): # raw dumps are reduced to 4x4 blocks and deleted
    f=W+"s_%s_%s_lit"%(m,c)
    if os.path.exists(f+".rgba16f"):
        if c in ('leaves',): np.save(f+'_full.npy',np.fromfile(f+'.rgba16f',np.float16).reshape(720,1280,4)[...,:3])
        a=np.fromfile(f+".rgba16f",np.float16).reshape(720,1280,4)[...,:3].astype(np.float32).reshape(180,4,320,4,3).mean((1,3)); np.save(f+".npy",a); os.remove(f+".rgba16f")
    return np.load(f+".npy").astype(float)
def leaves(m,c="leaves"): # light on the green surfaces alone, at full size
    F=lambda k:np.load(W+"s_%s_%s_lit_full.npy"%(k,c)).astype(float)
    r,n,x=F("ref"),F("none"),F(m); g=r[...,1]>1.15*r[...,0]; b=np.zeros((720,1280),bool); b[215:430,640:880]=1; a=np.zeros_like(b); a[400:680,190:740]=1
    i,d=(x-n)@Y,(r-n)@Y; return " ".join("%s %.2f err %.0f%%"%(t,i[k].sum()/d[k].sum(),100*np.sqrt(((i-d)[k]**2).mean())/d[k].mean()) for t,k in (("bush",g&b),("grass",g&a)))
V=("main","off","box","tent","base","turn","leaves","corridor")
Y1=("yard","yardtop","yardtent","yardaway")
if __name__=="__main__":
    a=sys.argv[1:]
    if a[0]=="yard": V=Y1; a=a[1:]
    print("%-10s"%"","".join("%-17s"%c for c in V))
    for m in a:
        t="%-10s "%m; extra=""
        for c in V:
            if not any(os.path.exists(W+"s_%s_%s_lit"%(m,c)+x) for x in (".rgba16f",".npy")): t+="%-17s"%"-"; continue
            n,r=L("none",c),L("ref",c); d=r-n; e=L(m,c)-n; ir=d@Y; i=e@Y
            if c=="corridor": t+="leak %.5f"%i.mean(); continue
            if c=="leaves" and os.path.exists(W+"s_%s_leaves_lit_full.npy"%m): extra=leaves(m)
            t+="%-17s"%("%.2f %3.0f%% c%3.0f%%"%(i.mean()/ir.mean(),100*np.sqrt(((i-ir)**2).mean())/ir.mean(),100*np.sqrt(((e-d)**2).mean())/d.mean()))
        print(t,extra)
