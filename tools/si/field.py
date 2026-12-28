# Capacitance and inductance per metre of the card's tracks, alone and side by side, from a 2-D field solution of PCBWay's
# usual 6-layer 1.6 mm build: 1 oz outside, 0.12 mm prepreg, 0.43 mm cores with 1 oz, 0.19 mm in the middle.
import numpy as np, json, os
from scipy.sparse import coo_matrix
from scipy.sparse.linalg import splu
H=dict(pp=.12,core=.43,mid=.19,t=.035,er=4.3); E0=8.854e-12
Y={}; y=0.0                                                  # height of the underside of each copper layer, from the back
Y['B']=0; Y['P']=H['t']+H['pp']; Y['In3']=Y['P']+H['t']+H['core']; Y['In2']=Y['In3']+H['t']+H['mid']; Y['G']=Y['In2']+H['t']+H['core']; Y['F']=Y['G']+H['t']+H['pp']; TOP=Y['F']+H['t']
def solve(lines,w=.16,dx=.02,air=1.0,side=2.0):
    """lines: [(layer, x of the centre)]; returns Maxwell C and L matrices, per metre"""
    x0=min(l[1] for l in lines)-side; x1=max(l[1] for l in lines)+side; y0=-air; y1=TOP+air; dy=.005; ny=int(round((y1-y0)/dy))+1; nx=int(round((x1-x0)/dx))+1
    ys=y0+dy*np.arange(ny); xs=x0+dx*np.arange(nx); cond=np.zeros((nx,ny),int)
    for p in('P','G'): cond[:,(ys>Y[p]-1e-6)&(ys<Y[p]+H['t']+1e-6)]=-1
    cond[0,:]=cond[-1,:]=cond[:,0]=cond[:,-1]=-1
    for i,(l,x) in enumerate(lines): cond[np.ix_(abs(xs-x)<w/2+1e-6,(ys>Y[l]-1e-6)&(ys<Y[l]+H['t']+1e-6))]=i+1
    def caps(er):
        yc=(ys[:-1]+ys[1:])/2; e=np.where((yc>0)&(yc<TOP-H['t']),er,1.0)      # resin fills between inner tracks; the outer copper stands in air (solder mask neglected)
        idx=-np.ones((nx,ny),int); fr=cond==0; idx[fr]=np.arange(fr.sum()); n=fr.sum(); R,C_,V=[],[],[]; D=np.zeros(n); B=np.zeros((n,len(lines)))
        eh=np.zeros(ny); eh[1:-1]=(e[:-1]+e[1:])/2; wx=eh*dy/dx; wy=e*dx/dy
        def link(a,b,wt):
            ia,ib=idx[a],idx[b]; ca,cb=cond[a],cond[b]
            for i,j,cj in((ia,ib,cb),(ib,ia,ca)):
                m=i>=0; np.add.at(D,i[m],wt[m]); f=m&(j>=0); R.append(i[f]); C_.append(j[f]); V.append(-wt[f])
                for k in range(len(lines)): q=m&(cj==k+1); np.add.at(B[:,k],i[q],wt[q])
        I,J=np.meshgrid(np.arange(nx-1),np.arange(ny),indexing='ij'); link((I.ravel(),J.ravel()),(I.ravel()+1,J.ravel()),wx[J.ravel()])
        I,J=np.meshgrid(np.arange(nx),np.arange(ny-1),indexing='ij'); link((I.ravel(),J.ravel()),(I.ravel(),J.ravel()+1),wy[J.ravel()])
        A=coo_matrix((np.concatenate(V+[D]),(np.concatenate(R+[np.arange(n)]),np.concatenate(C_+[np.arange(n)])))).tocsc(); lu=splu(A); out=np.zeros((len(lines),)*2)
        for k in range(len(lines)):
            v=np.zeros((nx,ny)); v[cond==k+1]=1; v[fr]=lu.solve(B[:,k])
            gx=(v[1:]-v[:-1])*wx[None,:]; gy=(v[:,1:]-v[:,:-1])*wy[None,:]
            for m in range(len(lines)):
                c=cond==m+1; q=(gx*((c[1:]&~c[:-1]).astype(int)-(c[:-1]&~c[1:]))).sum()+(gy*((c[:,1:]&~c[:,:-1]).astype(int)-(c[:,:-1]&~c[:,1:]))).sum(); out[m,k]=q*E0
        return out
    C=caps(H['er']); L=np.linalg.inv(caps(1.0))*(4e-7*np.pi*E0); return C,L
if __name__=='__main__':
    T={}
    for l in('F','In2','In3','B'):
        C,L=solve([(l,0)]); c,i=C[0,0],L[0,0]; T[l]=[c,i]; print(f'{l}: {np.sqrt(i/c):.0f} ohm, {np.sqrt(i*c)*1e9:.2f} ps/mm')
        for s in (.31,.36,.5,.7,1.0,1.5): C,L=solve([(l,0),(l,s)]); T[f'{l}/{l}/{s}']=[-C[0,1],L[0,1]]; 
        print('  beside it, 0.31 mm away: coupling %.0f%%'%(100*T[f'{l}/{l}/0.31'][1]/i),' 0.5:%.0f%%  1.0:%.0f%%'%(100*T[f'{l}/{l}/0.5'][1]/i,100*T[f'{l}/{l}/1.0'][1]/i))
    for s in (0,.16,.32,.5,.8,1.2): C,L=solve([('In2',0),('In3',s)]); T[f'In2/In3/{s}']=[-C[0,1],L[0,1]]; print(f'In2 over In3, {s} mm apart sideways: coupling {100*L[0,1]/T["In2"][1]:.0f}%')
    json.dump(T,open(os.path.dirname(os.path.abspath(__file__))+'/field.json','w'),indent=0)
