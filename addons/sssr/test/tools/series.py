"""series.py noise NAME.. | step NAME.. : frame series <name>_main_0000.f16 (block means).
noise: flicker of still frames, frame-to-frame change / mean in reflective blocks. step: frames until 50/90% of a sudden change has arrived."""
import numpy as np, sys, glob
W="D:/BrowserDownloads/sssr_godot_1224/out/work/"; L=np.array([.2126,.7152,.0722])
def load(n,b):
    f=sorted(glob.glob(W+n+"_*_[0-9][0-9][0-9][0-9].f16")); return np.stack([np.fromfile(x,np.float16).reshape(720//b,1280//b,4)[...,:3].astype(np.float32)@L for x in f])
mode,b,at=sys.argv[1],int(sys.argv[2]),int(sys.argv[3])
for n in sys.argv[4:]:
    s=load(n,b)
    if mode=="noise":
        s=s[-24:]; k=s.mean(0)>1e-3; d=np.abs(np.diff(s,axis=0)).mean(0)[k]/s.mean(0)[k]; print("%-14s mean change per frame %.3f%%  worst 1%% of blocks %.2f%%"%(n,d.mean()*100,np.percentile(d,99)*100))
    else: # the reflection alone: direct light changes at once, so measure from the first frame after the change
        a=s[at+2]; e=s[-5:].mean(0); d0=s[:at-1].mean(0); D=a-e; m=np.abs(D)>max(float(__import__('os').environ.get('MIN','0.004')),np.percentile(np.abs(D),97)*.3)
        tr=[(np.abs(x-e)[m]).sum()/np.abs(d0-e)[m].sum() for x in s[at-1:]]; f=lambda q: next((i for i,x in enumerate(tr) if x<q),-1)
        print("%-14s blocks %d  left after 2/5/10/20/40 frames: %s   90%% there after %d frames"%(n,m.sum()," ".join("%.0f%%"%(100*tr[min(i,len(tr)-1)]) for i in (2,5,10,20,40)),f(.1)))
