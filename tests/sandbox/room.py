# How far mexes can move on each installed map and still get all of the metal. Reads the map files (py7zr).
import py7zr,os,re,tempfile,glob,struct,math,shutil,statistics as st,sys
D=os.path.expanduser('~/.var/app/info.beyondallreason.bar/data/maps/')
def load(f):
    t=tempfile.mkdtemp(dir='.')
    with py7zr.SevenZipFile(f) as z:
        n=[x for x in z.getnames() if x.lower().endswith(('mapinfo.lua','.smf'))];z.extract(path=t,targets=n)
    R=None;b=None
    for x in n:
        if x.lower().endswith('.smf'): b=open(t+'/'+x,'rb').read()
        else:
            m=re.search(r'(?im)^\s*extractorradius\s*=\s*([\d.]+)',open(t+'/'+x,errors='replace').read());R=R or (m and float(m[1]))
    shutil.rmtree(t);mx,my=struct.unpack_from('<ii',b,24);mp=struct.unpack_from('<iiiiiii',b,52)
    W,H=mx//2,my//2;met=b[mp[4]:mp[4]+W*H];return R,W,H,met
def clusters(W,H,met):
    seen=set();out=[]
    for i,q in enumerate(met):
        if q and i not in seen:
            s=[i];seen.add(i);c=[]
            while s:
                k=s.pop();c.append(k);x,y=k%W,k//W
                for a in(x-1,x,x+1):
                    for d in(y-1,y,y+1):
                        if 0<=a<W and 0<=d<H and met[d*W+a] and d*W+a not in seen: seen.add(d*W+a);s.append(d*W+a)
            out.append([(k%W*16+8,k//W*16+8,met[k]) for k in c])
    return out
def options(c,R):
    cx=sum(p[0] for p in c)/len(c);cz=sum(p[1] for p in c)/len(c);T=sum(p[2] for p in c);o=[]
    for x in range(int(cx//16)*16-128,int(cx//16)*16+144,16):
        for z in range(int(cz//16)*16-128,int(cz//16)*16+144,16):
            y=sum(p[2] for p in c if (x-p[0])**2+(z-p[1])**2<R*R)/T
            if y>.7:o.append((y,x,z,math.dist((x,z),(cx,cz))))
    return o
if __name__=='__main__':
    print('\nroom per map: median full-yield positions per spot, median furthest from center')
    for f in sorted(glob.glob(D+'*.sd7')):
        R,W,H,m=load(f);r=[]
        for c in clusters(W,H,m):
            full=[q for q in options(c,R) if q[0]>.9999]
            if full:r.append((len(full),max(q[3] for q in full)))
        if r:print('  %-34s reach %3.0f  positions %3d  off center %2.0f'%(os.path.basename(f)[:-4],R,st.median(q[0] for q in r),st.median(q[1] for q in r)))
