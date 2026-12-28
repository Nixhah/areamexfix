# Usage: python3 summarise.py OUT_DIR   (the OUT_DIR given to run_probe.sh with race_widget.lua)
import glob,sys,statistics as st
R=[];bad=0;ms=[]
for f in sorted(glob.glob(sys.argv[1]+'/*/LuaUI/Config/race.txt')):
    m=f.split('/')[-4];n=0
    for l in open(f):
        a=l.rstrip('\n').split('\t')
        if a[0]=='RACE':
            inside,A,B=int(a[2]),int(a[4]),int(a[5]);ms.append((int(a[10]),int(a[11])))
            if A!=B or A==0: bad+=1;print(f'  not comparable {m}: built {A} vs {B} of {inside}; {a[12]} | {a[13]}; ended at {a[14:]}');continue
            R.append((m,a[1],inside,a[3],float(a[6]),float(a[7]),float(a[8]),float(a[9])))
        elif a[0] in('ERROR','WARNING') or 'DIFFERENT' in l or 'valid=false' in l:print(' ',m,l.strip())
def show(r,lab):
    if not r:return
    c=sorted(100*(1-x[5]/x[4]) for x in r);t=[100*(1-x[7]/x[6]) for x in r]
    print(f"{lab:34s} n={len(r):3d} metal delay saved mean {st.mean(c):5.1f}% median {st.median(c):5.1f}% range {c[0]:.1f}..{c[-1]:.1f} | better by 1%+ {sum(v>1 for v in c)}, worse by 1%+ {sum(v<-1 for v in c)} | finished sooner {st.mean(t):5.1f}% ({st.mean(x[6]-x[7] for x in r):.1f} s)")
show(R,'all')
for k in('same','differs'): show([x for x in R if x[3]==k],'order '+k)
for u in('armck','armcv'): show([x for x in R if x[1]==u],u)
for m in sorted({x[0] for x in R}): show([x for x in R if x[0]==m],m)
print('not comparable:',bad,'| order time ms, BAR vs ours: median',st.median(x[0] for x in ms),st.median(x[1] for x in ms),'max',max(x[0] for x in ms),max(x[1] for x in ms))
C=[(float(a[16+1]),float(a[6]),float(a[7])) for f in glob.glob(sys.argv[1]+'/*/LuaUI/Config/race.txt') for a in (l.rstrip('\n').split('\t') for l in open(f)) if a[0]=='RACE' and len(a)>17 and int(a[4])==int(a[5])==int(a[16])>0]
if C:
    f=lambda i:[100*(1-x[i]/x[0]) for x in C]
    print(f"against centered placement (n={len(C)}): BAR now {st.mean(f(1)):.1f}% (median {st.median(f(1)):.1f}%), ours {st.mean(f(2)):.1f}% (median {st.median(f(2)):.1f}%)")
