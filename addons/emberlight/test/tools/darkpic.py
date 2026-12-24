"""darkpic.py NAME SEG:FRAME,...: people cut out large; reference, picture, too dark spots in blue"""
import sys,os; n=sys.argv[1]; L=sys.argv[2].split(","); sys.argv=["x"]; os.environ["SEG"]=L[0].split(":")[0]
src=open("D:/BrowserDownloads/emberlight_1224/tools/mvscore.py").read().split("for n in sys.argv[1:]:")[0]; exec(src)
rows=[]
for l in L:
    f=int(l.split(":")[1]); m=M[f]; r=ref[f]; a=R(n,f); d=m&(a.mean(-1)<.4*r.mean(-1)); ys,xs=np.nonzero(d if d.any() else m); cy,cx=int(np.median(ys)),int(np.median(xs)); y0=min(max(cy-70,0),220); x0=min(max(cx-60,0),520)
    T=lambda q:np.repeat(np.repeat((np.clip(q[y0:y0+140,x0:x0+120]*2.2,0,1)**(1/2.2)*255).astype(np.uint8),3,0),3,1); b=a.copy(); b[d]=(0,0,1); rows.append(np.hstack([T(R("ref",f)),T(a),T(b)]))
Image.fromarray(np.vstack(rows)).save(W+"../dark.png")
