# Usage: python3 whole.py MAP_WITHOUT_SD7 BAR_AREA_MEX.lua OURS.lua [OLDER.lua ...]   (needs lupa and py7zr)
# Runs the whole command outside the engine: real spots and legal placements, paths with a detour, a fake clock.
import sys,math,random,statistics as st
from lupa import lua51
import room
MOCK=r'''
 math.distance2dSquared=function(a,b,c,d) return (a-c)^2+(b-d)^2 end
 math.getClosestPosition=function(x,z,ps) local b,bd for _,p in ipairs(ps) do local d=(p.x-x)^2+(p.z-z)^2 if not bd or d<bd then b,bd=p,d end end return b end
 clock=0 queries=0 out=nil errors={}
 Game={squareSize=8,extractorRadius=80} GameCMD={AREA_MEX=1} CMDTYPE={} widgetHandler={customCommands={}}
 UnitDefs={[1]={id=1,speed=37.5,buildSpeed=300,buildDistance=145,moveDef={id=1,smClass=1,slopeMod=4,depthMod=0}},[7]={xsize=8,zsize=8,buildTime=1870,buildeeBuildRadius=30}}
 Spring=setmetatable({GetTimer=function() return clock end,DiffTimers=function(a,b) clock=clock+0.002 return a-b end,GetModOptions=function() return {} end,
  GetUnitPosition=function() return sx,0,sz end,GetUnitCommands=function() return {} end,GetUnitDefID=function() return 1 end,GetBuildFacing=function() return 0 end,
  GetGroundHeight=function() return 100 end,GetGroundNormal=function() return 0,1,0,0 end,TestBuildOrder=function() return 2 end,Echo=function(m) errors[#errors+1]=m end,
  RequestPath=function(id,ax,_,az,bx,_,bz,r) queries=queries+1 clock=clock+cost local d=math.sqrt((ax-bx)^2+(az-bz)^2) if d<=r then return nil end
    local nx,nz=-(bz-az)/d,(bx-ax)/d local k=0.33*d*bend return {GetPathWayPoints=function() return {{(ax+bx)/2+nx*k,0,(az+bz)/2+nz*k},{bx,0,bz}} end} end},{__index=function() return function() end end})
 spots={}
 WG={resource_spot_finder={metalSpotsList=spots},resource_spot_builder={GetMexBuildings=function() return {[7]=1} end,GetMexConstructors=function() return {[11]={building={-7}}} end,GetBestExtractorFromBuilders=function() return 7 end,
  SpotHasExtractorQueued=function() return false end,GetExtractorBuildOptions=function(s) return s.options,1 end,ApplyPreviewCmds=function(c) out=c end}}
 widget={}
'''
def run(src,P,O,start,cost,bend):
    L=lua51.LuaRuntime(unpack_returned_tuples=True);L.execute(MOCK);g=L.globals();g.sx,g.sz=start;g.cost=cost;g.bend=bend
    for (x,z,w),o in zip(P,O):
        s=L.table_from({'x':x,'y':100,'z':z,'worth':w,'options':L.table_from([L.table_from({'x':a,'y':100,'z':b}) for a,b in o])});g.spots[len(g.spots)+1]=s
    L.execute(src);g.widget.Initialize(g.widget);g.widget.SelectionChanged(g.widget,L.table_from([11]))
    g.widget.CommandNotify(g.widget,1,L.table_from([3000,0,3000,99999]),L.table_from({}))
    return [(g.out[i][2],g.out[i][4]) for i in range(1,len(g.out)+1)] if g.out else [],g.clock,g.queries,[g.errors[i] for i in range(1,len(g.errors)+1)]
def delay(ps,s,W,bend):
    t=z=0
    for p in ps:
        d=math.dist(s,p);w=0
        if d>164:
            k=0.33*d*bend;mid=((s[0]+p[0])/2-(p[1]-s[1])/d*k,(s[1]+p[1])/2+(p[0]-s[0])/d*k);a=s
            for b in(mid,p):
                L=math.dist(a,b);n=max(1,int(L/4));hit=None
                for q in range(1,n+1):
                    c=(a[0]+(b[0]-a[0])*q/n,a[1]+(b[1]-a[1])*q/n)
                    if math.dist(c,p)<=164: hit=(L*q/n,c);break
                if hit: w+=hit[0];s=hit[1];break
                w+=L;a=b
            t+=1.2
        t+=w/37.5+1870/300;z+=t*W(p)
    return z
if __name__=='__main__':
    # BAR's cmd_area_mex.lua first, then any versions of ours
    files={'BAR':open(sys.argv[2]).read(),**{p:open(p).read() for p in sys.argv[3:]}}
    random.seed(2)
    for bend in(0,1):
     print('straight paths' if not bend else 'every path goes around something');random.seed(2)
     for f in(sys.argv[1],):
         R,Wd,H,m=room.load(room.D+f+'.sd7');X=[]
         for c in room.clusters(Wd,H,m):
             o=[(q[1],q[2]) for q in room.options(c,R) if q[0]>.9999]
             if len(c)>5 and o:X.append(((sum(q[0] for q in c)/len(c),sum(q[1] for q in c)/len(c),sum(q[2] for q in c)/1000),o))
         for lo,hi in((3,9),(12,24)):
             r=[];info={}
             for _ in range(12):
                 a=random.choice(X);n=min(random.randint(lo,hi),len(X)-2);q=sorted(X,key=lambda x:math.dist(x[0][:2],a[0][:2]))[:n+1];s=q[-1][0][:2];q=q[:-1];random.shuffle(q)
                 P=[k[0] for k in q];O=[k[1] for k in q];W=lambda p:min(P,key=lambda k:math.dist(k[:2],p))[2];v={}
                 for k,src in files.items():
                     ps,clk,nq,err=run(src,P,O,s,0.4,bend);assert len(ps)==len(P) and len({min(range(len(P)),key=lambda i:math.dist(P[i][:2],p)) for p in ps})==len(P),(k,err)
                     assert all(any(p==tuple(map(float,o)) for o in O[min(range(len(P)),key=lambda i:math.dist(P[i][:2],p))]) for p in ps)
                     assert k=='BAR' or not any(abs(a[0]-b[0])<64 and abs(a[1]-b[1])<64 for i,a in enumerate(ps) for b in ps[i+1:]);v[k]=delay(ps,s,W,bend);info[k]=(clk,nq)
                 r.append(v)
             g=lambda k:100*st.mean(1-x[k]/x['BAR'] for x in r)
             print(f'{f:26s}{lo:3d}-{hi:2d} mexes, metal earlier than BAR: '+'  '.join(f'{k} {g(k):.1f}% ({info[k][1]} path queries)' for k in files if k!='BAR'),flush=True)
