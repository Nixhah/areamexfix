# Usage: python3 extract_paths.py RECORD_DIR CASES_DIR
# Finds mex paths that players queued by hand in the output of record_widget.lua, one Lua case file per map.
import glob,sys,os,collections,re,math
MEX={'armmex','cormex','legmex'}
src,dst=sys.argv[1:3];os.makedirs(dst,exist_ok=True);cases=collections.defaultdict(list);stat=collections.Counter()
for f in sorted(glob.glob(src+'/*/LuaUI/Config/orders.txt')):
    game=f.split('/')[-4];mp='';chains=[];open_={}
    for l in open(f):
        a=l.rstrip('\n').split('\t')
        if a[0]=='MAP':mp=a[1]
        if a[0]!='O':continue
        fr,u,b,team,cmd,sh,x,z,q,ex,ez=int(a[1]),a[2],a[3],a[4],a[5],a[6]=='shift',float(a[7]),float(a[8]),int(a[9]),float(a[10]),float(a[11]);p=[float(v) for v in a[12].split()]
        if cmd=='2': continue                      # engine removing a finished order
        if cmd in MEX and len(p)>=3:
            c=open_.get(u)
            if not sh or c is None:
                c=dict(game=game,b=b,mex=cmd,start=(ex,ez) if sh and q>0 else (x,z),o=[],fr=[]);open_[u]=c;chains.append(c)
            same=[i for i,o in enumerate(c['o']) if math.dist(o[:2],(p[0],p[2]))<48]
            if same:                               # ordering it again cancels it
                for i in reversed(same): del c['o'][i];del c['fr'][i]
            else: c['o'].append((p[0],p[2],int(p[3]) if len(p)>3 else 0));c['fr'].append(fr)
        elif not re.fullmatch(r'\d+',cmd) or int(cmd) in(0,1,5,10,15,16,20,21,25,40,90,110,125,130): open_.pop(u,None)
    seen=set()
    for c in chains:
        if len(c['o'])<3: continue
        manual=len(set(c['fr']))==len(c['fr']);key=(tuple(c['fr']),tuple(c['o']))
        if key in seen: stat['same orders to another builder']+=1;continue
        seen.add(key)
        if 'com' in c['b']: stat['commander '+('manual' if manual else 'area mex')]+=1;continue
        if not manual: stat['area mex (several in one frame)']+=1;continue
        stat['manual']+=1
        if len(c['o'])>9: stat['manual, over 9 mexes, skipped']+=1;continue
        cases[mp].append(c)
for m,cs in cases.items():
    with open(dst+'/'+re.sub(r'\W','_',m)+'.lua','w') as o:
        o.write('return {\n')
        for c in cs: o.write('{game="%s",builder="%s",mex="%s",x=%.0f,z=%.0f,orders={%s}},\n'%(c['game'],c['b'],c['mex'],*c['start'],','.join('{%.0f,%.0f,%d}'%t for t in c['o'])))
        o.write('}\n')
    print(m,len(cs),'cases, sizes',sorted(len(c['o']) for c in cs))
print(dict(stat))
