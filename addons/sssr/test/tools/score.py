"""score.py REF NAME... : pictures <name>_<view>.f16 (linear, before tone mapping) against <REF>_<view>.f16.
bright = mean / correct mean; error = mean |difference| / correct mean, only over surfaces that reflect (mask from ref vs none)."""
import numpy as np, sys, glob, os
W="D:/BrowserDownloads/sssr_godot_1224/out/work/"; w,h=1280,720; L=np.array([.2126,.7152,.0722])
rd=lambda p: np.fromfile(p,np.float16).reshape(h,w,4)[...,:3].astype(np.float32)
views=sys.argv[1].split(","); ref=sys.argv[2]; names=sys.argv[3:]
print("%-12s"%"", *["%-16s"%v for v in views+["mean"]]); tab={n:[] for n in names}
for v in views:
    R=rd(W+f"{ref}_{v}.f16"); N=rd(W+f"none_{v}.f16"); base=R@L; m=(np.abs(R-N)@L>0.004)&(N@L<2.0) # where a reflection matters, lamps themselves left out
    top=np.percentile(base[m],99.9)
    for n in names:
        p=W+f"{n}_{v}.f16"
        if not os.path.exists(p): tab[n].append((np.nan,)*2); continue
        A=rd(p); c=lambda x: np.minimum(x,top) # a handful of fireflies do not decide
        tab[n].append(((c(A)[m]@L).mean()/(c(R)[m]@L).mean(), np.abs(c(A)[m]-c(R)[m]).mean()/c(R)[m].mean()))
for n in names:
    t=np.array(tab[n]); t=np.vstack([t,np.nanmean(t,0)]); print("%-12s"%n,*["%5.2f  err %5.1f%% "%(a,b*100) for a,b in t])
