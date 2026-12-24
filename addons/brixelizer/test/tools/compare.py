import numpy as np, sys
W="D:/BrowserDownloads/brixelizer_godot_1224/out/work/"
H,Wd=int(sys.argv[3]) if len(sys.argv)>3 else 360,0
def L(n):
    a=np.frombuffer(open(W+n,"rb").read(),np.float16); h=360 if a.size==640*360*4 else 720 if a.size==1280*720*4 else 1080
    a=a.reshape(h,-1,4)[...,:3].astype(float); k=h//360
    return a.reshape(360,k,640,k,3).mean((1,3))
a,b=L(sys.argv[1]),L(sys.argv[2])
for n,y,x in [("floor",300,250),("red wall",150,150),("back wall",150,480),("ceiling",30,350),("front-left wall",200,25),("sphere",220,450),("tent",185,280),("floor far",215,230),("sphere low",245,460)]:
    p=lambda v:v[y-4:y+5,x-4:x+5].mean((0,1)).round(3)
    print("%-16s"%n,p(a),p(b),"ratio",(p(a)/np.maximum(p(b),1e-4)).round(2))
print("mean",a.mean((0,1)).round(3),b.mean((0,1)).round(3),(a.mean((0,1))/b.mean((0,1))).round(2))
