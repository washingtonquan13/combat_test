"""How much hair lies in the skin or shirt, as they are drawn (bones and correction shapes).  python -I deep.py DIR [names...]  -> table; DIR/<name>.npz keeps depth of every corner"""
import numpy as np,sys,os,glob,json
from scipy.spatial import cKDTree
S=384
def dots(f): return np.fromfile(f,'f4').reshape(S,S,4)[::-1].reshape(-1,4)[:,:3]-.25
def info(D):
    o={}
    for n in('Sheets','Loose'):
        p=f'{D}/{n}.bin'
        if not os.path.exists(p): continue
        b=open(p,'rb').read();c,f=np.frombuffer(b,'u4',2);q=8;v=np.frombuffer(b,'f4',c*3,q).reshape(-1,3);q+=c*12;u=np.frombuffer(b,'f4',c,q);q+=c*4
        m=np.frombuffer(b,'u4',1,q)[0];q+=4;I=np.frombuffer(b,'i4',m,q).reshape(-1,3);q+=m*4;m=np.frombuffer(b,'u4',1,q)[0];q+=4;raw=b[q:q+m]
        far=np.zeros(c,bool)
        if m: ty='u2' if c<=65536 else 'u4';far[np.unique(np.frombuffer(raw,ty))]=True
        o[n]=dict(first=int(f),n=int(c),bind=v,along=u,I=I,far=far)
    return o
def body(f):
    b=open(f,'rb').read();q=0;out=[]
    while q<len(b):
        n,m,c=np.frombuffer(b,'u4',3,q);q+=12;P=np.frombuffer(b,'f4',n*3,q).reshape(-1,3).astype(float);q+=n*12;I=np.frombuffer(b,'i4',m,q).reshape(-1,3);q+=m*4
        J=np.frombuffer(b,'i4',n*4,q).reshape(-1,4);q+=n*16;W=np.frombuffer(b,'f4',n*4,q).reshape(-1,4);q+=n*16;T=np.frombuffer(b,'f4',c*12,q).reshape(-1,4,3).astype(float);q+=c*48
        out.append((((np.einsum('ni,nkij->nkj',P,T[J][:,:,:3])+T[J][:,:,3])*W[...,None]).sum(1),I))
    return out
class Skin:
    "nearest place on a triangle skin, with the side it is on; Godot's triangles wind clockwise seen from outside"
    def __init__(s,P,I):
        _,first,inv=np.unique((P*2e5).round().astype(int),axis=0,return_index=True,return_inverse=True);s.P=P[first];I=inv.ravel()[I];I=I[(I[:,0]!=I[:,1])&(I[:,1]!=I[:,2])&(I[:,0]!=I[:,2])]
        s.A,s.B,s.C=(s.P[I[:,k]] for k in range(3));fn=np.cross(s.C-s.A,s.B-s.A);vn=np.zeros_like(s.P)
        for k in range(3): np.add.at(vn,I[:,k],fn)
        s.vn=vn/np.maximum(np.linalg.norm(vn,axis=1,keepdims=True),1e-12);s.I=I;s.t=cKDTree((s.A+s.B+s.C)/3);e=np.sort(np.concatenate([I[:,[0,1]],I[:,[1,2]],I[:,[0,2]]]),1);u,c=np.unique(e,axis=0,return_counts=True);s.edge=np.zeros(len(s.P),bool);s.edge[u[c==1].ravel()]=True
    def near(s,q,k=10):
        _,j=s.t.query(q,k=k,workers=4);best=np.full(len(q),1e9);bp=np.zeros((len(q),3));bn=np.zeros((len(q),3));op=np.zeros(len(q),bool)
        for c in range(k):
            t=j[:,c];a,b,g=s.A[t],s.B[t],s.C[t];ab,ac,ap=b-a,g-a,q-a;d1=(ab*ap).sum(1);d2=(ac*ap).sum(1);bb=(ab*ab).sum(1);cc=(ac*ac).sum(1);bc=(ab*ac).sum(1);D=np.maximum(bb*cc-bc*bc,1e-20);v=(cc*d1-bc*d2)/D;w=(bb*d2-bc*d1)/D
            o=(v<0)|(w<0)|(v+w>1);V=np.where(o,0,v);Wt=np.where(o,0,w);bd=np.where(o,1e9,((a+ab*V[:,None]+ac*Wt[:,None]-q)**2).sum(1))
            for x,y,sv,sw in((a,ab,1,0),(a,ac,0,1),(b,g-b,-1,1)):
                h=np.clip(((q-x)*y).sum(1)/np.maximum((y*y).sum(1),1e-20),0,1);dd=((x+y*h[:,None]-q)**2).sum(1);m=o&(dd<bd);bd=np.where(m,dd,bd);V=np.where(m,(1-h) if sv<0 else h*sv,V);Wt=np.where(m,h*sw,Wt)
            m=bd<best;best=np.where(m,bd,best);U=1-V-Wt;i=s.I[t];W=np.stack([U,V,Wt],1);p=a+ab*V[:,None]+ac*Wt[:,None];n=(s.vn[i]*W[...,None]).sum(1);bp[m]=p[m];bn[m]=n[m];op[m]=((~s.edge[i])*W).sum(1)[m]<.05
        d=np.sqrt(best);inside=((q-bp)*bn).sum(1)<0;return np.where(inside&~op,-d,d),bp,bn
def depth(q,parts,also=None):
    d=np.full(len(q),9.)
    for P,I in parts:
        lo,hi=q.min(0)-.05,q.max(0)+.05;k=((P>lo)&(P<hi)).all(1)
        J=I[k[I].any(1)]
        if len(J)>20: d=np.minimum(d,Skin(P,J).near(q)[0])
    return d
if __name__=='__main__':
    D=sys.argv[1];o=info(D);names=sys.argv[2:] or sorted(os.path.basename(f)[:-5] for f in glob.glob(D+'/*.dots'));tot={}
    print('%-16s %s'%('','   '.join('%-34s'%s for s in('sheets near','sheets far','single strands'))));print('%-16s %s'%('','   '.join('%-34s'%'% in  >1mm  >3mm  >8mm  99.9% mm' for _ in range(3))))
    for n in names:
        q=dots(f'{D}/{n}.dots');B=body(f'{D}/{n}.body');row=[];keep={}
        for w in o:
            c=o[w];p=q[c['first']:c['first']+c['n']].astype(float);d=depth(p,B)*1000;keep[w]=d.astype('f4');keep[w+'_at']=p.astype('f4');hang=c['along']>.12
            for m in ([hang,hang&(c['far'] if c['far'].any() else True)] if w=='Sheets' else [hang]):
                e=-d[m];r=[100*(e>x).mean() for x in(0,1,3,8)]+[max(np.percentile(e,99.9),0)];row.append('%5.1f %5.1f %5.2f %5.2f %6.1f     '%tuple(r));tot.setdefault(len(row),[]).append(r)
        np.savez(f'{D}/{n}.npz',**keep);print('%-16s %s'%(n,'   '.join(row)),flush=True)
    print('%-16s %s'%('worst','   '.join('%5.1f %5.1f %5.2f %5.2f %6.1f     '%tuple(np.max(v,0)) for v in tot.values())))
