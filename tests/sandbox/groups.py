# Usage: python3 groups.py WIDGET.lua MAP_WITHOUT_SD7    Mixed selections, without the engine.
# Bots go anywhere, vehicles cannot get past x = wall, planes fly. The advanced bot (def 4) cannot make this mex.
import sys,math
from lupa import lua51
import room,whole
src=open(sys.argv[1]).read();R,W,H,m=room.load(room.D+sys.argv[2]+'.sd7')
X=[(tuple(sum(q[i] for q in c)/len(c) for i in(0,1))+(1.0,),[(q[1],q[2]) for q in room.options(c,R) if q[0]>.9999]) for c in room.clusters(W,H,m) if len(c)>5];X=[x for x in X if x[1]]
EXTRA='''
 local function def(id,speed,move) return {id=id,name="def"..id,speed=speed,buildSpeed=80,buildDistance=130,moveDef=move and {id=move,smClass=1,slopeMod=4,depthMod=0} or nil} end
 UnitDefs[1],UnitDefs[2],UnitDefs[3],UnitDefs[4]=def(1,36,1),def(2,54,2),def(3,136,nil),def(4,33,1)
 units={} CMD={INSERT=1,GUARD=25} orders={} viaApi=0 mods={false,false,false,false}
 Spring.GetUnitDefID=function(id) return units[id].def end Spring.GetUnitPosition=function(id) return units[id].x,0,units[id].z end Spring.GetModKeyState=function() return unpack(mods) end
 local path=Spring.RequestPath
 Spring.RequestPath=function(id,ax,a,az,bx,b,bz,r) if id==2 and bx>wall then return {GetPathWayPoints=function() return {{wall-300,0,bz}} end} end return path(id,ax,a,az,bx,b,bz,r) end
 local function put(id,cmd,p,o) orders[id]=orders[id] or {} table.insert(orders[id],{cmd,p[1],p[3],o[1]=="shift",#p}) end
 Spring.GiveOrderToUnitArray=function(ids,cmd,p,o) for _,id in ipairs(ids) do put(id,cmd,p,o) end end Spring.GiveOrderToUnit=put
 WG.resource_spot_builder.GetMexConstructors=function() local t={} for id,u in pairs(units) do t[id]={building={u.def==4 and -8 or -7}} end return t end
 WG.resource_spot_builder.ApplyPreviewCmds=function(cs) viaApi=viaApi+1 for id,u in pairs(units) do if u.def~=4 then for _,c in ipairs(cs) do put(id,-7,{c[2],0,c[4]},{}) end end end end
'''
C=(W*8,H*8);near=sorted(X,key=lambda x:math.dist(x[0][:2],C))[:12];wall=sorted(x[0][0] for x in near)[7]+40;low=[x for x in near if x[0][0]<=wall]
def go(units,mods=None,only=None):
    q=only or near;L=lua51.LuaRuntime(unpack_returned_tuples=True);L.execute(whole.MOCK);g=L.globals();g.wall=wall;L.execute(EXTRA);g.cost=.1;g.bend=0
    if mods: L.execute('mods='+mods)
    for i,(d,x,z) in units.items(): g.units[i]=L.table_from({'def':d,'x':x,'z':z})
    for (x,z,w),o in q: g.spots[len(g.spots)+1]=L.table_from({'x':x,'y':100,'z':z,'worth':w,'options':L.table_from([L.table_from({'x':a,'y':100,'z':b}) for a,b in o])})
    L.execute(src);g.widget.Initialize(g.widget);g.widget.SelectionChanged(g.widget,L.table_from(list(units)));shift=bool(mods and mods.endswith('true}'))
    g.widget.CommandNotify(g.widget,1,L.table_from([C[0],0,C[1],99999]),L.table_from({'shift':shift}))
    return {i:[tuple(g.orders[i][k][j] for j in(1,2,3,4,5)) for k in range(1,len(g.orders[i])+1)] if g.orders[i] else [] for i in units},[g.errors[k] for k in range(1,len(g.errors)+1)],g.viaApi
def at(o): return {min(range(len(X)),key=lambda k:math.dist(X[k][0][:2],c[1:3])) for c in o if c[0]==-7}
def spots(q): return {X.index(x) for x in q}
def check(n,ok,info=''): print('ok      ' if ok else 'PROBLEM ',n,info)
A,B=(low[0][0][0]-300,low[0][0][1]),(low[1][0][0]-200,low[1][0][1]+300)
o,e,api=go({1:(1,*A),2:(2,*B)});check('bot gets every mex, vehicle those it can reach',at(o[1])==spots(near) and at(o[2])==spots(low),f'{len(at(o[1]))} and {len(at(o[2]))}; {e}')
check('same position for a mex both can make',{c[1:3] for c in o[2]}<={c[1:3] for c in o[1]});check('first order replaces the queue, the rest are added',all(not v[0][3] and all(c[3] for c in v[1:]) for v in o.values()))
o,e,api=go({1:(2,*A)});check('vehicle alone: skips the others',at(o[1])==spots(low) and api==1,str(e))
high=[x for x in near if x not in low];o,e,api=go({1:(2,*A)},only=high);check('vehicle alone, nothing in reach: ordered anyway',at(o[1])==spots(high),str(e))
o,e,api=go({1:(1,*A),2:(2,*B)},only=high);check('bot and vehicle, only the bot can: vehicle stays',at(o[1])==spots(high) and o[2]==[],str(e))
o,e,api=go({1:(1,*A),2:(2,*B),3:(3,*B),4:(4,*A)});check('plane gets all, advanced bot guards one of them',at(o[3])==spots(near) and len(o[4])==1 and o[4][0][0]==25 and o[4][0][1] in(1,2,3))
o,e,api=go({1:(1,*A),2:(1,*B),3:(4,*A)});check('two bots share one queue the usual way',api==1 and at(o[1])==at(o[2])==spots(near))
o,e,api=go({1:(1,*A),2:(2,*B)},'{false,false,false,true}');check('shift adds to both queues',all(c[3] for v in o.values() for c in v))
o,e,api=go({1:(1,*A),2:(2,*B)},'{false,false,true,false}');check('space inserts at the front',all(c[0]==1 and c[4]==7 for v in o.values() for c in v))
