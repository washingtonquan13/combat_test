import numpy as np, sys
W="D:/BrowserDownloads/brixelizer_godot_1224/out/work/"
def L(m,c):
    a=np.frombuffer(open(W+"s_%s_%s_lit.rgba16f"%(m,c),"rb").read(),np.float16).reshape(720,1280,4)[...,:3].astype(float)
    return a.reshape(180,4,320,4,3).mean((1,3))
Y=np.array([.2126,.7152,.0722])
for c in ("main","tent","base","corridor"):
    n,r=L("none",c),L("ref",c); ir=(r-n)@Y
    print(c,"reference bounced light mean %.4f"%ir.mean())
    for m in sys.argv[1:]:
        i=(L(m,c)-n)@Y
        if c=="corridor": print("   %-10s mean leak %.5f max %.4f"%(m,i.mean(),i.max())); continue
        k=ir.mean()/i.mean(); e=lambda x:np.sqrt(((x-ir)**2).mean())/ir.mean()
        kb=(i*ir).sum()/(i*i).sum()
        print("   %-10s brightness x%.2f  error %.0f%%  error after matching brightness %.0f%%"%(m,i.mean()/ir.mean(),100*e(i),100*e(i*k)))
