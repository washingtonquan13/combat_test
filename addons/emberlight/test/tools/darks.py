"""darks.py NAMES: share of the people's pixels with less than 40 / 60 % of the light they should have (SEG; needs ref and mask)."""
import sys; A=sys.argv[1:]; sys.argv=["x"]
src=open("D:/BrowserDownloads/emberlight_1224/tools/mvscore.py").read().split("for n in sys.argv[1:]:")[0]; exec(src)
for n in A:
    a=[];b=[];c=[]
    for f in FR:
        q=M[f]&(ref[f].mean(-1)>0.01); v=R(n,f).mean(-1)[q]/ref[f].mean(-1)[q]; a.append((v<.4).mean()); b.append((v<.6).mean()); c.append((v>1.6).mean())
    print("%-6s under 40%%: %.2f%% (worst picture %.2f%%)  under 60%%: %.2f%% (%.2f%%)  over 160%%: %.2f%%"%(n,100*np.mean(a),100*max(a),100*np.mean(b),100*max(b),100*np.mean(c)))
