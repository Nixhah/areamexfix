# Usage: python3 summarise_replays.py RACE_DIR
import glob,sys,statistics as st
R=[];skip=bad=0;why=[]
for f in glob.glob(sys.argv[1]+'/*/LuaUI/Config/replayrace.txt'):
    for l in open(f):
        a=l.rstrip('\n').split('\t')
        if a[0]=='SKIPPED':skip+=1
        if a[0]!='PATH':continue
        n,p,b,o=map(int,a[3:7])
        if not p==b==o==n: bad+=1;why.append((f.split('/')[-4],a[2],n,p,b,o));continue
        R.append(dict(map=f.split('/')[-4][:-2],game=a[1],b=a[2],n=n,c=[float(v) for v in a[7:10]],t=[float(v) for v in a[10:13]],o=a[13:16]))
print(len(R),'paths compared from',len({r['game'] for r in R}),'games;',skip,'skipped (too near a spawn),',bad,'not finished by all three (path, builder, spots, built by player/BAR/ours):',why)
def show(r,lab):
    if not r:return
    print(f'\n{lab} (n={len(r)})')
    for i,k in((1,'BAR now'),(2,'widget')):
        v=[100*(1-x['c'][i]/x['c'][0]) for x in r];t=[x['t'][0]-x['t'][i] for x in r]
        print(f"  {k:8s} vs player: metal delay saved mean {st.mean(v):5.1f}% median {st.median(v):5.1f}% range {min(v):.0f}..{max(v):.0f}; better 1%+ {sum(q>1 for q in v)}, about equal {sum(abs(q)<=1 for q in v)}, worse 1%+ {sum(q<-1 for q in v)}; last mex sooner by {st.mean(t):.1f} s")
show(R,'all')
show([r for r in R if r['o'][0]==r['o'][2]],'widget picks the same order as the player: placement only')
show([r for r in R if r['o'][0]!=r['o'][2]],'widget picks another order')
show([r for r in R if r['n']==3],'3 mexes');show([r for r in R if r['n']>=4],'4+ mexes')
print('\nsame order as the player: BAR',sum(r['o'][0]==r['o'][1] for r in R),'widget',sum(r['o'][0]==r['o'][2] for r in R),'of',len(R))
print('\nwidget at its worst and best against the player:')
for r in sorted(R,key=lambda r:r['c'][2]/r['c'][0],reverse=True)[:5]+sorted(R,key=lambda r:r['c'][2]/r['c'][0])[:5]: print(' ',r['map'],r['game'],r['b'],'player',r['o'][0],'| widget',r['o'][2],'| delay %+.0f%%'%(100*(r['c'][2]/r['c'][0]-1)),'time',r['t'])
