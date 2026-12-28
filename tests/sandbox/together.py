# Usage: python3 together.py WIDGET.lua BAR_AREA_MEX.lua MAP_WITHOUT_SD7
# Loads the widget next to BAR's own Area Mex, in the order the game does, and checks that they get along.
import sys,math
from lupa import lua51
import room,whole
ours,bars=open(sys.argv[1]).read(),open(sys.argv[2]).read();R,W,H,m=room.load(room.D+sys.argv[3]+'.sd7')
X=[(tuple(sum(q[i] for q in c)/len(c) for i in(0,1))+(1.0,),[(q[1],q[2]) for q in room.options(c,R) if q[0]>.9999]) for c in room.clusters(W,H,m) if len(c)>5];X=[x for x in X if x[1]][:25]
L=lua51.LuaRuntime(unpack_returned_tuples=True);L.execute(whole.MOCK);g=L.globals();g.sx,g.sz=X[0][0][0]+300,X[0][0][1];g.cost=.1;g.bend=0;g.ours,g.bars=ours,bars
for (x,z,w),o in X: g.spots[len(g.spots)+1]=L.table_from({'x':x,'y':100,'z':z,'worth':w,'options':L.table_from([L.table_from({'x':a,'y':100,'z':b}) for a,b in o])})
L.execute('''
 GL={LINE_STRIP=1} given={} active=nil mode="normal" sent={} mods={false,false,false,false} mouse={0,0,false,false,false} removed={}
 UnitDefs[8]={xsize=8,zsize=8,buildTime=15000,buildeeBuildRadius=30}
 Spring.GetActiveCommand=function() return active and 1,active end Spring.SetActiveCommand=function(c) active=(c=="areamex") and 1 or nil end
 Spring.GetSelectedUnits=function() return {11} end Spring.GetMapDrawMode=function() return mode end Spring.GetMouseState=function() return unpack(mouse,1,5) end
 Spring.SendCommands=function(c) sent[#sent+1]=c if c=="ShowMetalMap" then mode="metal" elseif c=="ShowStandard" then mode="normal" elseif c=="togglelos" then mode="los" end end
 Spring.TraceScreenRay=function(x,y) return "ground",{x,100,y} end Spring.GetMouseCursor=function() return "areamex" end Spring.IsAboveMiniMap=function() return false end
 Spring.GetModKeyState=function() return unpack(mods) end
 local b=WG.resource_spot_builder b.ApplyPreviewCmds=function(c,_,shift) given[#given+1]={by=current,n=#c,mex=c[1] and c[1][1],shift=shift} end
 b.GetMexConstructors=function() return {[11]={building={-7,-8}}} end b.GetMexBuildings=function() return {[7]=1,[8]=4} end
 options={} WG.options={addOptions=function(l) for _,o in ipairs(l) do options[o.id]=o end end,removeOptions=function(l) for _,i in ipairs(l) do options[i]=nil end end,
  getOptionValue=function(i) return options[i] and options[i].value end,applyOptionValue=function(i,v) options[i].value=v options[i].onchange(nil,v) end}
 local function load(src,name) local env=setmetatable({widgetHandler={customCommands={},RemoveWidget=function() removed[name]=true end}},{__index=_G}) env.widget=env setfenv(assert(loadstring(src,name)),env)() return env end
 A,B=load(ours,"ours"),load(bars,"bar") list={{"ours",A},{"bar",B}}
 function all(f,...) for _,w in ipairs(list) do current=w[1] local fn=rawget(w[2],f) if fn then local r=fn(w[2],...) if r and (f=="CommandNotify" or f=="MousePress") then return w[1] end end end end
''')
def check(n,ok,info=''): print('ok      ' if ok else 'PROBLEM ',n,info)
ev,ex=L.eval,L.execute
info=ev('A:GetInfo()');binfo=ev('B:GetInfo()');check('loads before BAR\'s, replaces nothing',info.layer<binfo.layer and info.replaces is None and info.control is True)
ex('all("Initialize") all("SelectionChanged",{11}) all("Update",.01)');check('button still comes from BAR\'s',ev('(function() all("CommandsChanged") return #B.widgetHandler.customCommands,#A.widgetHandler.customCommands end)()')==(1,0))
mid=X[5][0];circle=f'{{{mid[0]},0,{mid[1]},3000}}'
who=ev(f'all("CommandNotify",1,{circle},{{shift=false}})');check('one order, given by this widget',who=='ours' and ev('#given')==1 and ev('given[1].by')=='ours',f'{ev("given[1].n"):.0f} mexes')
ex('given={} active=1 all("Update",.01) WG.areamex.setAreaMexType(-8) all("Update",.01)');ex(f'all("CommandNotify",1,{circle},{{shift=false}})');check('the extractor picked in the menu is used',ev('given[1].mex')==8)
ex('active=nil all("Update",.01) given={} active=1 all("Update",.01)');check('BAR shows the metal, once',ev('mode')=='metal')
ex('sent={} mode="los" active=nil all("Update",.01) active=1 all("Update",.01)')
ex(f'mouse={{{mid[0]-900},{mid[1]},true,false,false}} all("MousePress",{mid[0]-900},{mid[1]},1) for i=1,8 do all("Update",.01) end');check('metal stays visible while drawing',ev('mode')=='metal' and ev('active') is None)
ex(f'for i=1,40 do A:MouseMove({mid[0]-900}+i*40,{mid[1]},0,0,1) end A:MouseWheel(true,1) mouse={{0,0,false,false,false}} A:MouseRelease({mid[0]+700},{mid[1]},1) for i=1,8 do all("Update",.01) end')
check('line gives one order',ev('#given')==1 and ev('given[1].n')>0,f'{ev("given[1].n"):.0f} mexes');check('normal view comes back',ev('mode')!='metal',ev('mode'))
check('setting follows scrolling',ev('options.area_mex_pathing_range.value')==650)
ex('options.area_mex_pathing_line.onchange(nil,false) active=1');check('set to circle by default: a drag is left alone',ev('all("MousePress",500,500,1)') is None)
ex('mods={true,false,false,false}');check('and alt draws a line',ev('all("MousePress",500,500,1)')=='ours');ex('mods={false,false,false,false} all("Update",.01)')
ex('A:Shutdown() list={{"bar",B}} given={} active=1 WG.areamex.setAreaMexType(-8)');ex(f'who=all("CommandNotify",1,{circle},{{shift=false}})');check('switched off: BAR\'s does it all again, settings gone',ev('who')=='bar' and ev('given[1].mex')==8 and ev('next(options)') is None)
ex('WG.resource_spot_builder.GetExtractorBuildOptions=nil A:Initialize()');check('stops if BAR changes what it builds on',ev('removed.ours') is True)
