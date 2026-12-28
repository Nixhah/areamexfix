# Usage: python3 analyse.py PROBE_DIR   (the OUT_DIR given to run_probe.sh)
import glob,math,sys,statistics as st
from multiprocessing import Pool
S=sys.argv[1]
UN=['armck','armcv']
def load(f):
    """-> map name, spots {id:(x,z,worth)}, areas [(unit,start,ids,{(i,j):length},ms,queries)]"""
    sp={};U={};A=[];name=''
    for l in open(f):
        a=l.rstrip('\n').split('\t')
        if a[0]=='MAP':name=a[1]
        elif a[0]=='SPOT':sp[int(a[1])]=tuple(map(float,a[2:5]))
        elif a[0]=='UNIT':U[a[1]]=tuple(map(float,a[2:6]))   # goal radius, speed, build power, mex build time
        elif a[0]=='AREA':
            goal=U[a[1]][0];A.append((a[1],int(a[2]),set(),{},float(a[5]),int(a[4])))
        elif a[0]=='P':
            i,j,L,miss=int(a[1]),int(a[2]),float(a[3]),float(a[4])
            A[-1][2].add(j)
            # reachable if the path ends in build range (plus slack); length is made center to center
            A[-1][3][i,j]=L+miss if L>=0 and miss<=goal+24 else math.inf
    return name,sp,U,A
def solve(start,ns,leg,w):
    """g[mask][i]: min cost to serve mask starting at node i (0=start). Returns tables."""
    n=len(ns);nodes=[start]+ns
    L=[[0 if a==b else leg(a,b) for b in ns] for a in nodes]
    W=[0]*(1<<n)
    for m in range(1,1<<n):
        lb=(m&-m).bit_length()-1;W[m]=(W[m&(m-1)]+w(ns[lb]))
    g=[[0]*(n+1) for _ in range(1<<n)];c=[[-1]*(n+1) for _ in range(1<<n)]
    for m in range(1,1<<n):
        js=[j for j in range(n) if m>>j&1]
        for i in range(n+1):
            if i and m>>(i-1)&1: continue
            b=math.inf;bj=-1
            for j in js:
                v=L[i][j]*W[m]+g[m^(1<<j)][j+1]
                if v<b:b,bj=v,j
            g[m][i]=b;c[m][i]=bj
    return g,c
def order(c,ns):
    m=(1<<len(ns))-1;i=0;o=[]
    while m: j=c[m][i];o.append(ns[j]);m^=1<<j;i=j+1
    return o
def work(f):
    name,sp,U,A=load(f);out=[]
    E=lambda a,b:math.dist(sp[a][:2],sp[b][:2])
    for u,s0,ins,p,ms,nq in A:
            _,v,bp,BT=U[u];ins=sorted(ins)
            ns=[s for s in ins if p[s0,s]<math.inf];un=len(ins)-len(ns)
            d=lambda a,b:p[a,b]
            if len(ns)<3 or any(d(a,b)==math.inf for a in ns for b in ns if a!=b):
                out.append((name,u,len(ins),un,None,ms,nq));continue
            wt=lambda s:sp[s][2]
            # current: greedy on squared straight distance / worth
            q=list(ns);cur=[];x=s0
            while q:
                b=min(q,key=lambda s:E(x,s)**2/wt(s));q.remove(b);cur.append(b);x=b
            B=BT/bp
            def trav(o,s=s0):
                T=0;x=s
                for j in o:T+=d(x,j);x=j
                return T
            def lat(o,b=B):
                T=0;x=s0;z=0
                for j in o:T+=d(x,j)/v+b;z+=T*wt(j);x=j
                return z
            # shortest tour = DP with unit "remaining weight" -> do a tour DP
            def tour(D):
                n=len(ns);dp={(1<<j,j):(D(s0,ns[j]),(ns[j],)) for j in range(n)}
                for m in range(1,1<<n):
                    for j in range(n):
                        e=dp.get((m,j))
                        if not e: continue
                        for h in range(n):
                            if m>>h&1: continue
                            nv=e[0]+D(ns[j],ns[h]);K=(m|1<<h,h)
                            if K not in dp or nv<dp[K][0]:dp[K]=(nv,e[1]+(ns[h],))
                full=(1<<n)-1
                return list(min(dp[full,j] for j in range(n))[1])
            tE=tour(E);tP=tour(d)
            gE,cE=solve(s0,ns,lambda a,b:E(a,b)/v+B,wt);lE=order(cE,ns)
            gP,cP=solve(s0,ns,lambda a,b:d(a,b)/v+B,wt);lP=order(cP,ns)
            full=(1<<len(ns))-1
            # two builders
            joint=lat(cur,B/2)
            h=(len(cur)+1)//2;split=lat(cur[:h])+lat(cur[h:])
            best=min(gP[m][0]+gP[full^m][0] for m in range(full+1))
            jb=solve(s0,ns,lambda a,b:d(a,b)/v+B/2,wt)[0][full][0]
            out.append((name,u,len(ins),un,dict(
              t=[trav(o) for o in (cur,tE,tP,lE,lP)],l=[lat(o) for o in (cur,tE,tP,lE,lP)],two=[joint,split,jb,best]),ms,nq))
    return out
if __name__=='__main__':
    fs=sorted(glob.glob(S+'/*/LuaUI/Config/probe.txt'));fs=[f for f in fs if open(f).read().endswith('END\n')]
    with Pool(6) as pl: res=[x for r in pl.map(work,fs,chunksize=1) for x in r]
    ok=[x for x in res if x[4]];print(len(fs),'maps',len(res),'areas;',sum(1 for x in res if x[3]),'contain spots the builder cannot reach;',len(ok),'comparable')
    N=['current','tour/straight','tour/path','income/straight','income/path']
    def show(rs,lab):
        if not rs: return
        print('\n##',lab,len(rs))
        for i,n in enumerate(N[1:],1):
            T=[1-x[4]['t'][i]/x[4]['t'][0] for x in rs];L=[1-x[4]['l'][i]/x[4]['l'][0] for x in rs]
            q=lambda a,p:100*sorted(a)[min(len(a)-1,int(p*len(a)))]
            print(f"{n:16s} travel saved mean {100*st.mean(T):5.1f}% med {q(T,.5):5.1f} p90 {q(T,.9):5.1f} worse {100*sum(t<-1e-6 for t in T)/len(T):4.0f}% | metal-delay saved mean {100*st.mean(L):5.1f}% med {q(L,.5):5.1f} p90 {q(L,.9):5.1f} worse {100*sum(t<-1e-6 for t in L)/len(L):4.0f}%")
    show(ok,'all')
    for u in UN: show([x for x in ok if x[1]==u],u)
    for a,b in((3,4),(5,6),(7,9)): show([x for x in ok if a<=x[2]-x[3]<=b],f'{a}-{b} spots')
    print('\nper map (mean % saved travel by tour/path, delay by income/path; unreachable areas)')
    for m in sorted({x[0] for x in res}):
        r=[x for x in ok if x[0]==m];al=[x for x in res if x[0]==m]
        if r:print(f"{m:26s} n={len(r):3d} travel {100*st.mean(1-x[4]['t'][2]/x[4]['t'][0] for x in r):5.1f} delay {100*st.mean(1-x[4]['l'][4]/x[4]['l'][0] for x in r):5.1f} unreachable-areas {sum(1 for x in al if x[3])}/{len(al)}")
    print('\ntwo builders, metal delay relative to current joint queue:')
    for i,n in enumerate(['joint current','split current chunks','joint best','best split']):print(f"{n:22s}{100*st.mean(x[4]['two'][i]/x[4]['two'][0] for x in ok):6.1f}%")
    ms=sorted(x[5] for x in res);print(f"\npath query cost per area (ms): median {ms[len(ms)//2]:.0f} p90 {ms[int(.9*len(ms))]:.0f} max {ms[-1]:.0f}; {sum(x[5] for x in res)/sum(x[6] for x in res):.2f} ms per query")
    # areas where no spot is reachable mostly mean the sampled start was itself cut off, so count them apart
    none=sum(1 for x in res if x[3]==x[2]);part=[x for x in res if 0<x[3]<x[2]]
    print(f"reachability: {none} areas with nothing reachable, {len(part)} partly reachable ({len(part)/(len(res)-none):.0%} of the rest)")
    sec=sorted((x[4]['t'][0]-x[4]['t'][2])/(36 if x[1]=='armck' else 54) for x in ok if x[2]-x[3]>=5)
    print(f"seconds of walking saved by tour/path, 5+ spots: mean {st.mean(sec):.0f} median {sec[len(sec)//2]:.0f} p90 {sec[int(.9*len(sec))]:.0f}")
    print(f"areas where income/path differs from current: {sum(x[4]['l'][4]<x[4]['l'][0]-1e-6 for x in ok)/len(ok):.0%}; saves 5%+ metal delay in {sum(x[4]['l'][4]<.95*x[4]['l'][0] for x in ok)/len(ok):.0%}")
    b=lambda i:[1-x[4]['two'][i]/x[4]['two'][0] for x in ok]
    for i,n in ((1,'split current chunks'),(3,'best split')):print(f"two builders, {n}: beats joint queue in {sum(v>1e-6 for v in b(i))/len(ok):.0%}, p10 {100*sorted(b(i))[len(ok)//10]:.1f}% p90 {100*sorted(b(i))[int(.9*len(ok))]:.1f}%")
