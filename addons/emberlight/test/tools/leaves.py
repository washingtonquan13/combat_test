import numpy as np, sys
from PIL import Image
W="D:/BrowserDownloads/emberlight_1224/out/work/"; Y=np.array([.2126,.7152,.0722])
L=lambda m:np.frombuffer(open(W+"s_%s_leaves_lit.rgba16f"%m,"rb").read(),np.float16).reshape(720,1280,4)[...,:3].astype(float)@Y
r=L("ref")-L("none"); b=lambda x:x.reshape(180,4,320,4).mean((1,3)); im=Image.new("RGB",(1920,1080))
for k,m in enumerate(("none","ref","sdf1","brx","em")):
    im.paste(Image.open(W+"s_%s_leaves.png"%m).convert("RGB").resize((960,540)).resize((640,360)),((k%3)*640,k//3*360))
    if k>1: i=L(m)-L("none"); print(m,"x%.2f err %.0f%%"%(i.mean()/r.mean(),100*np.sqrt(((b(i)-b(r))**2).mean())/r.mean()))
im.crop((0,0,1920,720)).save(W+"lv.jpg",quality=93)
