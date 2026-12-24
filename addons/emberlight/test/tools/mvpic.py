import sys; A=sys.argv[1:]; sys.argv=["x"]
src=open("D:/BrowserDownloads/emberlight_1224/tools/mvscore.py").read().split("for n in sys.argv[1:]:")[0]; exec(src)
from PIL import ImageDraw
T=lambda a,k=1.6:Image.fromarray((np.clip(a*k,0,1)**(1/2.2)*255).astype(np.uint8))
fs=[int(x) for x in A[0].split(",")]; N=A[1:]; c=Image.new("RGB",(640*len(N),363*len(fs)))
for r,f in enumerate(fs):
    for i,n in enumerate(N): c.paste(T(R(n,f)),(640*i,363*r)); ImageDraw.Draw(c).text((640*i+6,363*r+4),"%s f%d"%(n,f),fill="white")
c.save(W+"../mvw.png")
