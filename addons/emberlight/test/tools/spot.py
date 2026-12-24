import numpy as np,sys
from PIL import Image
F="D:/BrowserDownloads/emberlight_1224/out/work/q_"; L=lambda n:(np.asarray(Image.open(F+n+"_main.png").convert("RGB")).astype(float)/255)**2.2@np.array([.2126,.7152,.0722])
r=L("ref"); Y,X=np.mgrid[0:720,0:1280]
# strips 10 px wide on both sides of the joint ceiling/right wall: from (606,200) to (1280,90)
j=200+(X-606)*(90-200)/(1280-606)
M={"specks left":(X<70)&(Y<140),"specks right":(X>1235)&(Y>75)&(Y<115),"ceiling at joint":(X>700)&(X<1220)&(Y<j-2)&(Y>j-14),"wall at joint":(X>700)&(X<1220)&(Y>j+2)&(Y<j+14),"red wall":(Y>170)&(Y<380)&(X>150)&(X<500),"all":X>=0}
for n in sys.argv[1:]:
    x=L(n); print("%-9s"%n," ".join("%s %.2f/%.0f%%"%(k,x[m].mean()/r[m].mean(),100*np.abs(x-r)[m].mean()/r[m].mean()) for k,m in M.items()))
