# Usage: python3 line.py WIDGET.lua MAP_WITHOUT_SD7    Tests drawing a line, without the engine.
import sys,math,random
from lupa import lua51
import room,whole
src=open(sys.argv[1]).read();R,W,H,m=room.load(room.D+sys.argv[2]+'.sd7')
X=[(tuple(sum(q[i] for q in c)/len(c) for i in(0,1))+(1.0,),[(q[1],q[2]) for q in room.options(c,R) if q[0]>.9999]) for c in room.clusters(W,H,m) if len(c)>5];X=[x for x in X if x[1]]
EXTRA='''
 mods={false,false,false,false} active=1 cursor="areamex" minimap=false activeSet=nil shiftGiven=nil
 Spring.TraceScreenRay=function(x,y) return "ground",{x,100,y} end Spring.GetActiveCommand=function() return 1,active end
 Spring.GetMouseCursor=function() return cursor end Spring.IsAboveMiniMap=function() return minimap end Spring.GetModKeyState=function() return unpack(mods) end
 Spring.GetInvertQueueKey=function() return false end Spring.SetActiveCommand=function(c) activeSet=c end
 WG.resource_spot_builder.ApplyPreviewCmds=function(c,_,shift) out=c shiftGiven=shift end
 GL={LINE_STRIP=1} gl=setmetatable({},{__index=function() return function(a,f) if type(f)=="function" then f() end end end})
'''
def world(start):
    L=lua51.LuaRuntime(unpack_returned_tuples=True);L.execute(whole.MOCK+EXTRA);g=L.globals();g.sx,g.sz=start;g.cost=0.1;g.bend=0
    for (x,z,w),o in X: g.spots[len(g.spots)+1]=L.table_from({'x':x,'y':100,'z':z,'worth':w,'options':L.table_from([L.table_from({'x':a,'y':100,'z':b}) for a,b in o])})
    L.execute(src);g.widget.Initialize(g.widget);g.widget.SelectionChanged(g.widget,L.table_from([11]));return L,g
def drag(g,pts,after=None):
    w=g.widget
    if not w.MousePress(w,*pts[0],1): return None
    for a,b in zip(pts,pts[1:]):
        n=max(1,int(math.dist(a,b)/20))
        for i in range(1,n+1): w.MouseMove(w,a[0]+(b[0]-a[0])*i/n,a[1]+(b[1]-a[1])*i/n,0,0,1)
    w.DrawWorld(w);w.DrawScreen(w)
    if after: after(w)
    w.MouseRelease(w,*pts[-1],1)
    return [min(range(len(X)),key=lambda k:math.dist(X[k][0][:2],(g.out[i][2],g.out[i][4]))) for i in range(1,len(g.out)+1)] if g.out else []
def near(p,pts):
    p=p[:2]
    best=(9e9,0);s=0
    for a,b in zip(pts,pts[1:]):
        L=math.dist(a,b);t=max(0,min(1,((p[0]-a[0])*(b[0]-a[0])+(p[1]-a[1])*(b[1]-a[1]))/L/L));d=math.dist(p,(a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t));best=min(best,(d,s+t*L));s+=L
    return best
w8,h8=W*16,H*16
line=[(w8*.15,h8*.3),(w8*.45,h8*.55),(w8*.8,h8*.45)]
def check(name,ok,info=''): print(('ok      ' if ok else 'PROBLEM ')+name,info)
def back(o,pts):
    s=[near(X[k][0],pts)[1] for k in o];return max([a-b for a,b in zip(s,s[1:])]+[0])
hook=[(w8*.2,h8*.2),(w8*.8,h8*.25),(w8*.8,h8*.75),(w8*.2,h8*.8)]
for name,pts in(('line',line),('hook around the map',hook),('line drawn the other way',line[::-1])):
    L,g=world(pts[0]);o=drag(g,pts);want={k for k in range(len(X)) if near(X[k][0],pts)[0]<=600}
    got=set(o);edge={k for k in got^want if abs(near(X[k][0],pts)[0]-600)<12}
    check(name,got-edge==want-edge and len(o)==len(got) and back(o,pts)<=600,f'{len(o)} mexes, goes back at most {back(o,pts):.0f}');check('  command ends',g.activeSet==0 and g.shiftGiven is False or g.shiftGiven is None)
L,g=world(line[0]);n1=len(drag(g,line,lambda w:[w.MouseWheel(w,False,1) for _ in range(6)]));want=sum(near(x[0],line)[0]<=300 for x in X);check('scrolling to 300',abs(n1-want)<=1,f'{n1} mexes')
c=g.widget.GetConfigData(g.widget);L2,g2=world(line[0]);g2.widget.SetConfigData(g2.widget,L2.table_from({'lineRange':c.lineRange}));check('range is remembered',len(drag(g2,line))==n1,f'range {c.lineRange:.0f}')
L,g=world(line[0]);r=drag(g,line,lambda w:w.MousePress(w,5,5,3));check('another button cancels',r==[])
for what,code in(('alt leaves the circle to the engine','mods={true,false,false,false}'),('over a menu','cursor="cursornormal"'),('on the minimap','minimap=true'),('another command','active=5')):
    L,g=world(line[0]);L.execute(code);check(what,drag(g,line) is None)
L,g=world(line[0]);L.execute('mods={false,false,false,true}');drag(g,line);check('shift queues and keeps the command',g.shiftGiven is True and g.activeSet is None)
L,g=world(line[0]);o=drag(g,[X[3][0][:2],X[3][0][:2]]);check('click takes everything around it',len(o)==sum(math.dist(x[0][:2],X[3][0][:2])<=600 for x in X),f'{len(o)} mexes')
L,g=world((w8*.5,h8*.95));o=drag(g,line);check('builder far from the line',near(X[o[0]][0],line)[1]-min(near(X[k][0],line)[1] for k in o)<=600 and back(o,line)<=600,f'first mex {near(X[o[0]][0],line)[1]:.0f} along, goes back at most {back(o,line):.0f}')
L,g=world(line[0]);g.widget.CommandNotify(g.widget,1,L.table_from([w8/2,0,h8/2,1500]),L.table_from({}));check('circle still works',len(g.out)==sum(math.dist(x[0][:2],(w8/2,h8/2))<1500 for x in X),f'{len(g.out)} mexes')
