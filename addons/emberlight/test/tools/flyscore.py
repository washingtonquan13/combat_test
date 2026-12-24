"""flyscore.py NAMES: flight across the yard, bounced light alone (blurred over 5 pixels against the reference's grain): error, brightness and jump from picture to picture, per picture."""
import numpy as np, sys
W="D:/BrowserDownloads/emberlight_1224/out/work/mv/"
def R(n,f):
    a=np.fromfile(W+"%s_fly_%04d.rgba16f"%(n,f),np.float16).reshape(360,640,4)[...,:3].astype(np.float32)
    return a[:360,:640].reshape(72,5,128,5,3).mean((1,3))
r=[R("ref",f) for f in range(90)]; m=np.mean([x.mean() for x in r])
for n in sys.argv[1:]:
    x=[R(n,f) for f in range(90)]; e=np.array([100*np.abs(a-b).mean()/b.mean() for a,b in zip(x,r)]); q=np.array([100*a.mean()/b.mean() for a,b in zip(x,r)]); j=np.abs(np.diff(q,2))
    print("%-8s error mean %.1f worst %.1f | brightness %.0f..%.0f | flash (second difference of brightness) mean %.2f worst %.2f at %d"%(n,e.mean(),e.max(),q.min(),q.max(),j.mean(),j.max(),j.argmax()+1))
    print("   error:",*["%.0f"%v for v in e]); print("   brightness:",*["%.0f"%v for v in q])
# small patches (20 x 20 points): one-picture blinks, |now - mean of before and after| of the difference from the reference, over the picture's mean light
P=lambda a:a.reshape(18,4,32,4,3).mean((1,3,4))
rp=np.array([P(x) for x in r]); base=rp.mean()
def blink(p): return 100*np.abs(p[1:-1]-.5*(p[:-2]+p[2:]))/base
for n in sys.argv[1:]:
    p=np.array([P(R(n,f)) for f in range(90)]); b=blink(p-rp); print("%-8s blink: 99.9%% under %.1f, worst %.1f in picture %d"%(n,np.percentile(b,99.9),b.max(),b.max((1,2)).argmax()+1))
