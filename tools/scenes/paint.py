# 空灵模式的几张景：一层层山，染在绢上。用法 python3 paint.py 绢.jpg 出到哪个文件夹
import sys,numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter as G, gaussian_filter1d as G1, map_coordinates as M
W,H=1000,1500; Y,X=np.mgrid[0:H,0:W].astype(np.float32)
silk=np.asarray(Image.open(sys.argv[1]).convert('L').crop((0,0,W,H)),np.float32); silk=silk/G(silk,60); OUT=sys.argv[2]
def hexc(h): return np.array([int(h[i:i+2],16) for i in (0,2,4)],np.float32)/255
def ss(a,b,x): t=np.clip((x-a)/(b-a),0,1); return t*t*(3-2*t)
def n1(r,n,s): v=G1(r.standard_normal(n+800),s)[400:400+n]; return v/v.std()
def field(r,sy,sx): v=G(r.standard_normal((H,W)),(sy,sx),mode='wrap'); return v/v.std()
def grad(stops):
    ys=[s[0] for s in stops]; c=np.array([hexc(s[1]) for s in stops]); y=np.arange(H)/H
    return np.repeat(np.stack([np.interp(y,ys,c[:,k]) for k in range(3)],1)[:,None],W,1).astype(np.float32)
def ridge(r,base,big,sharp=1.):
    v=n1(r,W,85)*big+n1(r,W,30)*big*.38*sharp+n1(r,W,9)*big*.09+n1(r,W,3)*big*.03; return base-v
def hill(img,r,top,c0,c1,deep,streak=.16,rim=None):
    d=Y-top[None]; a=ss(-1,1,d); f=np.clip(d/deep,0,1)[...,None]**.75; col=hexc(c0)*(1-f)+hexc(c1)*f
    st=G(r.standard_normal((H,W)),(38,1.1)); st/=st.std(); col=col*(1+streak*st*(1-f[...,0]*.7))[...,None]
    if rim: e=np.exp(-np.clip(d,0,None)/9)[...,None]*.55; col=col*(1-e)+hexc(rim)*e
    return img*(1-a[...,None])+col*a[...,None]
def disc(img,x,y,rr,c,halo,hc):
    d=np.hypot(X-x*W,Y-y*H); h=np.exp(-(d/halo)**1.4)[...,None]; img=img*(1-h*.55)+hexc(hc)*h*.55; a=(1-ss(rr*W-1,rr*W+1,d))[...,None]; return img*(1-a)+hexc(c)*a
def clouds(img,r,c,y0,y1,am,sy=9,sx=130):
    v=np.clip(field(r,sy,sx)-.6,0,None); m=(v/2)*ss(y0*H-120,y0*H+60,Y)*(1-ss(y1*H-60,y1*H+120,Y)); m=np.clip(m*am,0,.85)[...,None]; return img*(1-m)+hexc(c)*m
def lake(img,r,y,c,mix,gx=None,gc=None,wide=.2):
    y=int(y*H); n=H-y; rows=np.arange(n)[:,None].astype(np.float32); rip=G(r.standard_normal((n,W)),(1.6,34)); rip/=rip.std(); amp=1+rows/n*7
    sy=np.clip(y-rows*1.05-rip*amp*.8,0,H-1); sx=np.clip(X[:n]+rip*amp*1.6,0,W-1)
    ref=np.stack([M(img[...,k],[sy,sx],order=1) for k in range(3)],2); out=ref*(1-mix)+hexc(c)*mix
    if gx is not None:
        g=np.exp(-((X[:n]-gx*W)/(W*wide*(.35+.65*rows/n)))**2); t=ss(1.25,1.9,rip+.35*g)*g*(.5+.5*ss(0,60,rows)); out=out*(1-t[...,None]*.85)+hexc(gc)*t[...,None]*.85
    img=img.copy(); img[y:]=out; return img
def save(img,name,cloth=.55):
    g=(silk**cloth)[...,None]; im=np.clip(img*g,0,1); Image.fromarray((im*255+.5).astype(np.uint8)).save(f'{OUT}/scene-{name}.jpg',quality=82)

def snow():
    r=np.random.default_rng(11); img=grad([(0,'33445c'),(.25,'5f7690'),(.5,'9fb0be'),(1,'9fb0be')]); img=clouds(img,r,'a9b8c5',0,.4,1.1,26,170)
    for b,g,c0,c1,dp in [(430,46,'7f95aa','a3b4c2',330),(610,60,'5b748d','8fa4b5',380),(800,70,'3b546e','7c94a8',400),(1040,46,'2c435b','5d7890',420)]:
        t=ridge(r,b,g); img=hill(img,r,t,c0,c1,dp,.07); l=(b-430)/610
        d=Y-t[None]; st=G(r.standard_normal((H,W)),(16,3.4)); st/=st.std(); w=ss(-1,1,d)*(1-ss(6,g*1.7,d-st*g*.42)); c=hexc('e9eff3')*(1-l*.25)
        img=img*(1-w[...,None]*.9)+c*w[...,None]*.9
    img=lake(img,r,.83,'1f3247',.42)
    fl=np.zeros((H,W),np.float32)
    for sg,n,am in [(1.1,1000,.55),(2.,300,.75),(4.6,60,.4)]:
        z=np.zeros((H,W),np.float32); z[r.integers(0,H,n),r.integers(0,W,n)]=r.uniform(.5,1,n); z=G(z,sg); fl=np.maximum(fl,z/z.max()*am)
    img=img*(1-fl[...,None])+fl[...,None]*np.array([.95,.97,1.]); save(img,'xue',.45)
def autumn():
    r=np.random.default_rng(23); img=grad([(0,'d9a45f'),(.22,'ecc98a'),(.42,'f6e3b6'),(1,'f3dcab')]); img=clouds(img,r,'fbeccb',0,.34,1.5)
    img=disc(img,.30,.150,.070,'fff3d2',190,'ffeebf')
    for b,g,c0,c1,dp,rm in [(440,44,'c9803f','eec684',300,'e7a35a'),(620,62,'b1502a','e2a262',360,'e07a3c'),(815,66,'8c2f22','cf7d45',360,'d2552d'),(1010,44,'5c1f1f','a34a2c',300,'b8402a')]: img=hill(img,r,ridge(r,b,g),c0,c1,dp,.18,rm)
    img=lake(img,r,.775,'7a2f22',.18,.30,'ffe9b8',.17); save(img,'qiu')
def stars():
    r=np.random.default_rng(5); img=grad([(0,'070b1c'),(.3,'0d1a38'),(.55,'1d3a5c'),(.62,'35607c'),(1,'35607c')])
    # 银河：斜着一条，里面有暗的尘带
    u=(X-W*.52)*.80+(Y-H*.27)*-.60; v=(X-W*.52)*.60+(Y-H*.27)*.80; q=field(r,34,34); q2=field(r,11,11); band=np.exp(-((u+q*26)/(120+20*q))**2); dust=np.exp(-((u-14+q*30+q2*12)/34)**2)*ss(-.6,.9,q+.3*q2)
    glow=np.clip(band*(.55+.17*q2+.12*q),0,1)*(1-dust*.72); c=hexc('c7cfe6')*(1-ss(-200,300,v))[...,None]+hexc('e8cdb8')*ss(-200,300,v)[...,None]; img=img+c*glow[...,None]*.46
    s=np.zeros((H,W),np.float32)
    for sg,n,am in [(.55,5200,.55),(.8,900,.9),(1.5,90,1.)]:
        z=np.zeros((H,W),np.float32); ys=r.integers(0,H,n); xs=r.integers(0,W,n); keep=r.random(n)<.45+.55*band[ys,xs]; z[ys[keep],xs[keep]]=r.uniform(.25,1,keep.sum()); z=G(z,sg); s=np.maximum(s,z/z.max()*am)
    img=img+(s*(1-ss(.52,.64,Y/H)))[...,None]*np.array([.95,.97,1.])
    for b,g,c0,c1,dp in [(860,40,'1c3a55','2b5470',260),(960,50,'0f2338','1c3c54',260),(1060,34,'060f1c','0c1c2c',200)]: img=hill(img,r,ridge(r,b,g),c0,c1,dp,.10)
    img=np.clip(img,0,1); img=lake(img,r,.745,'081425',.22); save(img,'xing',.4)
def sea():
    r=np.random.default_rng(41); img=grad([(0,'8fc6d6'),(.14,'c4e2e2'),(.24,'f2efdc'),(1,'f2efdc')]); img=clouds(img,r,'ffffff',0,.2,1.7,14,120)
    ys=np.linspace(0,1,15)**1.45*1000+365
    for i,b in enumerate(ys):
        f=i/14; A=5+f*30; L=60+f*150; ph=r.uniform(0,6.28); x=np.arange(W); w=n1(r,W,L*.5)*.7+np.sin(x/L*1.1+ph)*.8; t=b-w*A
        a=hexc('1f7f97')*(1-f)+hexc('0b4a6b')*f; c2=hexc('6cc3c2')*(1-f)+hexc('2f95a3')*f; h='%02x%02x%02x'%tuple((a*255).astype(int)); h2='%02x%02x%02x'%tuple((c2*255).astype(int))
        img=hill(img,r,t,h2,h,70+f*170,.05)
        d=Y-t[None]; e=field(r,2+f*2,6+f*8); crest=ss(-.3,1.2,n1(r,W,L*.6))[None]; fo=ss(-1,1,d)*(1-ss(2+f*5,5+f*26,d+e*(3+f*7)))*(.35+.65*crest); img=img*(1-fo[...,None]*.92)+hexc('f7fbf7')*fo[...,None]*.92
    save(img,'hai')
for k in (sys.argv[3:] or ['snow','autumn','stars','sea']): globals()[k]()
