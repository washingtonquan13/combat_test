import numpy as np,sys
from PIL import Image,ImageDraw
Q="D:/BrowserDownloads/emberlight_1224/out/work/q_"; L=lambda n:(np.asarray(Image.open(Q+n+"_main.png").convert("RGB")).astype(float)/255)**2.2@np.array([.2126,.7152,.0722])
for n in ["ref"]+sys.argv[1:]:
    x=L(n); print("%-5s"%n," ".join("%5.1f"%(1000*x[y:y+6,980:1020].mean()) for y in (4,40,70,90,105,115,122,128,142,150,165,190,230)))
c=Image.new("RGB",(1920,1080)); L4=(sys.argv[1:]+["ref"])[-4:]
for i,m in enumerate(L4):
    c.paste(Image.open(Q+m+"_main.png").convert("RGB").resize((960,540)).point(lambda v:min(255,int(v*1.6))),(960*(i%2),540*(i//2))); ImageDraw.Draw(c).text((960*(i%2)+9,540*(i//2)+9),m,fill="white")
c.save(Q+"all.png")
