# Usage: python3 smoke.py WIDGET.lua 0 1 2 7 20   (numbers of spots)
import random,math,room
from lupa import lua51
import whole
src=open(__import__('sys').argv[1]).read();R,W,H,m=room.load(room.D+'ditched_v1.sd7')
X=[(tuple(sum(q[i] for q in c)/len(c) for i in(0,1))+(1.0,),[(q[1],q[2]) for q in room.options(c,R) if q[0]>.9999]) for c in room.clusters(W,H,m) if len(c)>5];X=[x for x in X if x[1]]
base=whole.MOCK
cases={'normal':'','aircraft':'UnitDefs[1].moveDef=nil','aircraft, empty moveDef':'UnitDefs[1].moveDef={}','no paths at all':'Spring.RequestPath=function() return nil end',
 'half unreachable':'local o=Spring.RequestPath Spring.RequestPath=function(id,ax,a,az,bx,b,bz,r) if bx>4000 then return {GetPathWayPoints=function() return {{3900,0,az}} end} end return o(id,ax,a,az,bx,b,bz,r) end',
 'debris everywhere':'Spring.TestBuildOrder=function() return 2,5 end Spring.GetFeatureResources=function() return 1,1,1,1,1,500 end',
 'no build options':'WG.resource_spot_builder.GetExtractorBuildOptions=function() end','upgrades (one position)':'local g=WG.resource_spot_builder.GetExtractorBuildOptions WG.resource_spot_builder.GetExtractorBuildOptions=function(s) return {s.options[1]},1 end',
 'empty path':'Spring.RequestPath=function() return {GetPathWayPoints=function() return {} end} end','hilly and wet':'Spring.GetGroundHeight=function(x) return 60*math.sin(x/90)-20 end Spring.GetGroundNormal=function(x) local n=0.4*math.sin(x/70) return n,0.9,0.1,math.abs(n)/3 end'}
import sys,time
for n in map(int,sys.argv[2:]):
    q=sorted(X,key=lambda x:math.dist(x[0][:2],(4000,2000)))[:n];res=[]
    for k,extra in cases.items():
        if n==130 and k not in('normal','aircraft'):continue
        whole.MOCK=base+'\n'+extra+'\n'
        ps,clk,nq,err=whole.run(src,[x[0] for x in q],[x[1] for x in q],(3000,1000),0.1,1) if n else (whole.run(src,[],[],(3000,1000),0.1,1))
        spots={min(range(len(q)),key=lambda i:math.dist(q[i][0][:2],p)) for p in ps} if q else set()
        want=0 if k=='no build options' else n
        if k=='half unreachable':
            can=sum(x[0][0]<=4000 for x in q);want=can or n   # none reachable: ordered anyway
        ov=sum(abs(a[0]-b[0])<64 and abs(a[1]-b[1])<64 for i,a in enumerate(ps) for b in ps[i+1:])
        if len(ps)!=want or len(spots)!=want or ov: res.append(f'PROBLEM {k}: {len(ps)} orders, {len(spots)} spots, {ov} overlaps')
        if k=='half unreachable' and err: res.append(err[0])
    print(round(time.time()%1000,1),n,"spots:",res or 'all fine')
