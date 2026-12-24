"""glow.py NAME.. : how much of the bulbs' glow is left on the roughness strip (tiles 3 and 5)."""
from PIL import Image
import numpy as np, sys
W="D:/BrowserDownloads/sssr_godot_1224/out/work/"; L=np.array([.2126,.7152,.0722]); rd=lambda n: np.fromfile(W+n+"_strip.f16",np.float16).reshape(720,1280,4)[...,:3].astype(float)
for n in sys.argv[1:]:
    a=rd(n); print("%-10s roughness 0.2: peak %.2f mean %s | roughness 0.4: mean %s"%(n,(a[500:570,430:475]@L).max(),np.round(a[500:570,430:475].mean((0,1)),3),np.round(a[470:550,615:665].mean((0,1)),3)))
k=sys.argv[1:]; s=Image.new("RGB",(1700,335*((len(k)+1)//2)))
for i,n in enumerate(k): s.paste(Image.open(W+n+"_strip.png").convert("RGB").crop((60,340,910,700)).resize((850,330)),((i%2)*850,(i//2)*333))
s.save(W+"s3.jpg",quality=92)
