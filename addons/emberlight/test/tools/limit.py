"""limit.py MODE...: against what the picture can show at most (reference counting only surfaces the camera sees)."""
import numpy as np, sys
W="D:/BrowserDownloads/emberlight_1224/out/work/"; Y=np.array([.2126,.7152,.0722])
def L(m,c):
    a=np.frombuffer(open(W+"s_%s_%s_lit.rgba16f"%(m,c),"rb").read(),np.float16).reshape(720,1280,4)[...,:3].astype(float); return a.reshape(180,4,320,4,3).mean((1,3))
for m in sys.argv[1:]:
    t="%-10s limit: "%m
    for c in ("main","off","box","tent","base"):
        r=(L("seen",c)-L("none",c))@Y; i=(L(m,c)-L("none",c))@Y; t+="%s x%.2f err %.0f%%  "%(c,i.mean()/r.mean(),100*np.sqrt(((i-r)**2).mean())/r.mean())
    print(t)
