# Usage: python3 cover.py WIDGET.lua OUT.png    Draws a route that the widget really makes, on a real map's metal spots.
import sys,math
sys.argv=[sys.argv[0],sys.argv[1],'all_that_glitters_v2.2.3',sys.argv[2]]
import io,contextlib
with contextlib.redirect_stdout(io.StringIO()): import line as T
from PIL import Image,ImageDraw,ImageFont
S=3;N=400*S;im=Image.new('RGB',(N,N),(24,29,36));d=ImageDraw.Draw(im,'RGBA')
drawn=[(900,3300),(1500,2500),(2500,1950),(3500,1800),(4500,1250)];x0,z0,size=500,300,4400
P=lambda p:((p[0]-x0)/size*N,(p[1]-z0)/size*N*.92+N*.1)
L,g=T.world((760,3420));o=T.drag(g,drawn);route=[(g.out[i][2],g.out[i][4]) for i in range(1,len(g.out)+1)]
band=600/size*N
layer=Image.new('RGBA',(N,N),(0,0,0,0));b=ImageDraw.Draw(layer);q=[P(p) for p in drawn]
b.line(q,fill=(255,214,60,38),width=int(2*band),joint='curve')
for p in q: b.ellipse([p[0]-band,p[1]-band,p[0]+band,p[1]+band],fill=(255,214,60,38))
im.paste(layer,(0,0),layer)
for (p,_) in T.X:
    c=P(p);d.ellipse([c[0]-7*S,c[1]-7*S,c[0]+7*S,c[1]+7*S],fill=(92,104,118))
d.line(q,fill=(255,214,60),width=3*S,joint='curve')
d.line([P((760,3420))]+[P(r) for r in route],fill=(110,205,255),width=3*S,joint='curve')
F=lambda n:ImageFont.load_default(n*S)
for i,r in enumerate(route,1):
    c=P(r);d.rounded_rectangle([c[0]-9*S,c[1]-9*S,c[0]+9*S,c[1]+9*S],3*S,fill=(38,120,176),outline=(220,240,255),width=S);d.text(c,str(i),font=F(11),fill='white',anchor='mm')
c=P((760,3420));d.ellipse([c[0]-8*S,c[1]-8*S,c[0]+8*S,c[1]+8*S],fill=(120,220,120),outline='white',width=S)
d.rectangle([0,0,N,44*S],fill=(14,17,22));d.text((N/2,22*S),'Area Mex Pathing',font=F(26),fill='white',anchor='mm')
y=N-14*S
for x,col,t in((16,(255,214,60),'the line you draw'),(200,(110,205,255),'the route it queues')):
    d.line([(x*S,y),((x+22)*S,y)],fill=col,width=4*S);d.text(((x+28)*S,y),t,font=F(14),fill='white',anchor='lm')
im.resize((400,400),Image.LANCZOS).save(sys.argv[3],optimize=True);print(len(route),'mexes')
