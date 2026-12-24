import numpy as np
from PIL import Image
W="D:/BrowserDownloads/sssr_godot_1224/out/work/"; L=np.array([.2126,.7152,.0722]); import glob
R={n:{} for n in ["mv_ref","mv_ssr","mv_still","mv_sssr","mv_vel","mv_noclip"]}
tm=lambda a:(np.clip(a*1.6/(1+a*.8),0,1)**(1/2.2)*255).astype(np.uint8)
rows=[]
for c,box in [("main",(560,300,960,600)),("puddle",(560,240,1160,640))]:
    A={}
    for n in R:
        f=glob.glob(W+f"{n}_{c}_*.f16") or glob.glob(W+f"{n}_{c}.f16"); A[n]=np.fromfile(f[0],np.float16).reshape(720,1280,4)[...,:3].astype(np.float32)
    x0,y0,x1,y1=box; s=lambda n:A[n][y0:y1,x0:x1]; m=s("mv_ref")@L<1.0
    for n in R:
        print(c,"%-10s against correct %.1f%%   against its own still picture %.1f%%"%(n,100*np.abs(s(n)-s("mv_ref"))[m].mean()/s("mv_ref")[m].mean(),100*np.abs(s(n)-s("mv_still"))[m].mean()/s("mv_still")[m].mean()))
    rows.append(np.hstack([np.array(Image.fromarray(tm(s(n))).resize((560,int(560*(y1-y0)/(x1-x0))))) for n in R]))
Image.fromarray(np.vstack(rows)).save(W+"mv.jpg",quality=90)
