import numpy as np,glob,sys
from PIL import Image,ImageDraw
W="D:/BrowserDownloads/emberlight_1224/out/work/mv/"
g=lambda n:np.fromfile(sorted(glob.glob(W+n+"_wallrun_*.rgba16f"))[0],np.float16).reshape(360,640,4)[...,:3].astype(float)
r=g("e_ref"); c=[]
B=[int(x) for x in sys.argv[1].split(",")]
for n in sys.argv[2:]:
    a=g(n); q=a[B[1]:B[3],B[0]:B[2]]; rr=r[B[1]:B[3],B[0]:B[2]]; print(n,"mean %.4f ref %.4f; pixels under 40%% of the reference (3x3): %d"%(q.mean(),rr.mean(),0))
    i=Image.fromarray((np.clip(q*2.2,0,1)**(1/2.2)*255).astype(np.uint8)).resize((q.shape[1]*3,q.shape[0]*3),0); ImageDraw.Draw(i).text((4,4),n); c.append(np.array(i))
Image.fromarray(np.hstack(c)).save(W+"../elbow.png")
