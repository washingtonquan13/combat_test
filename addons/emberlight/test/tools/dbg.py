import numpy as np
W="D:/BrowserDownloads/emberlight_1224/out/work/"; F=lambda k:np.load(W+"s_%s_leaves_lit_full.npy"%k).astype(float); r=F("ref"); g=r[...,1]>1.15*r[...,0]; b=np.zeros((720,1280),bool); b[215:430,640:880]=1; a=np.zeros_like(b); a[400:680,190:740]=1
q1,q0=[np.fromfile(W+"q%d_leaves.rgba16f"%k,np.float16).reshape(720,1280,4).astype(float) for k in (1,0)]
for n,m in (("bush",g&b),("grass",g&a),("rest",~g)): print(n,"open-unseen %.3f blocked %.3f seen light %.4f"%(q0[m][:,3].mean(),(q1-q0)[m][:,3].mean(),q0[m][:,1].mean()), "share of pixels fully blocked %.2f"%((q1-q0)[m][:,3]>.95).mean())
