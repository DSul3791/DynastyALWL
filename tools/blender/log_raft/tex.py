# Paints the two 1k texture sets: atlas.png (wood + rope) and sail.png.
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
rng=np.random.default_rng(7)
N=1024; H=512
def noise(w,h,scale,oct=4):
    out=np.zeros((h,w))
    for o in range(oct):
        s=max(1,int(scale/(2**o)))
        g=rng.random((h//s+2,w//s+2))
        im=Image.fromarray((g*255).astype(np.uint8)).resize((w+s*2,h+s*2),Image.BICUBIC)
        out+=np.asarray(im,dtype=float)[:h,:w]/255/(2**o)
    return out/out.max()
def grain(w,h,along_x=True,fine=60):
    # long streaks along one axis
    n=noise(w,h,8)
    if along_x:
        base=noise(1,h,4)[:,0][:,None]*np.ones((1,w))
        streak=np.sin((np.arange(h)[:,None]*fine/h*6.28)+n*6)
    else:
        base=noise(w,1,4)[0][None,:]*np.ones((h,1))
        streak=np.sin((np.arange(w)[None,:]*fine/w*6.28)+n*6)
    return base*0.5+streak*0.15+n*0.35
def colorize(v,c0,c1):
    v=np.clip(v,0,1)[...,None]
    return np.array(c0)*(1-v)+np.array(c1)*v
atlas=np.zeros((N,N,3))
# Q1 (top-left, u0-.5, v .5-1 in GL -> image rows 0-512): hull log wood. U along length, V around (row 0 = top of log in image).
g=grain(H,H,True,40)
log=colorize(g,(0.20,0.13,0.08),(0.48,0.34,0.22))
grey=noise(H,H,40)[...,None]
log=log*(1-0.35*grey)+np.array([0.42,0.40,0.36])*0.35*grey
rows=np.arange(H)/H   # 0 top ... 1 bottom (around the log: middle = bottom of log)
band=np.exp(-((rows-0.5)/0.18)**2)[:,None,None]   # lower side of the log
moss=np.array([0.16,0.20,0.08])
log=log*(1-0.55*band)+moss*0.55*band
wet=np.exp(-((np.abs(rows-0.5)-0.25)/0.04)**2)[:,None,None]
log=log*(1-0.35*wet)
# cracks
for i in range(40):
    y=rng.integers(0,H); x=rng.integers(0,H-120); L=rng.integers(40,160)
    log[y:y+2,x:x+L]*=0.45
atlas[0:H,0:H]=log
# Q2 (top-right): deck plank wood, lighter grey-brown, grain along u
g=grain(H,H,True,70)
deck=colorize(g,(0.30,0.25,0.19),(0.62,0.55,0.45))
deck=deck*(1-0.25*noise(H,H,30)[...,None])
for i in range(60):
    y=rng.integers(0,H); x=rng.integers(0,H-80); L=rng.integers(20,100)
    deck[y:y+1,x:x+L]*=0.5
atlas[0:H,H:N]=deck
# Q3 (bottom-left): end grain: rings centred, radial cracks
yy,xx=np.mgrid[0:H,0:H]; cx=cy=H/2
r=np.hypot(xx-cx,yy-cy)/(H/2); a=np.arctan2(yy-cy,xx-cx)
rings=0.5+0.5*np.sin(r*55+noise(H,H,30)*3)
end=colorize(rings*0.4+0.4,(0.45,0.32,0.20),(0.78,0.62,0.42))
end=np.where((r>0.92)[...,None],np.array([0.30,0.20,0.12]),end)
for k in range(9):
    ang=rng.uniform(-np.pi,np.pi); m=(np.abs(np.angle(np.exp(1j*(a-ang))))<0.012)&(r<0.9)&(r>rng.uniform(0.1,0.5))
    end[m]*=0.35
end=end*(1-0.2*noise(H,H,20)[...,None])
atlas[H:N,0:H]=end
# Q4 (bottom-right): rope, diagonal strands, tan
s=(np.sin((xx+yy*1.0)/H*6.28*10)+1)/2
s2=(np.sin((xx+yy)/H*6.28*10*3+noise(H,H,10)*2)+1)/2
rope=colorize(s*0.7+s2*0.3,(0.32,0.22,0.11),(0.80,0.64,0.38))
rope=rope*(1-0.2*noise(H,H,16)[...,None])
atlas[H:N,H:N]=rope
# Post wood uses Q2 darkened by vertex? no: posts use Q1 top band (rows 0-120, no moss).
Image.fromarray((np.clip(atlas,0,1)*255).astype(np.uint8)).save('/tmp/raft/atlas.png')
# Sail: cream cloth, 4x3 panel seams with cross stitches, 2 patches, grime at foot and edges.
S=1024
base=colorize(noise(S,S,60)*0.6+noise(S,S,6)*0.4,(0.74,0.64,0.47),(0.96,0.90,0.76))
vv=np.mgrid[0:S,0:S][0]/S; uu=np.mgrid[0:S,0:S][1]/S
grime=np.clip((vv-0.55)/0.45,0,1)**1.5*0.45+np.clip(0.06-np.minimum(uu,1-uu),0,0.06)/0.06*0.25+np.clip(0.05-vv,0,0.05)/0.05*0.2
stain=(noise(S,S,120)>0.72)*0.18
sail=base*(1-(grime+stain)[...,None]*0.6)+np.array([0.35,0.25,0.15])*(grime+stain)[...,None]*0.6
img=Image.fromarray((np.clip(sail,0,1)*255).astype(np.uint8)); d=ImageDraw.Draw(img)
st=(95,70,45)
def seam(x0,y0,x1,y1):
    d.line([x0,y0,x1,y1],fill=(150,130,100),width=3)
    n=int(max(abs(x1-x0),abs(y1-y0))/22)
    for i in range(n):
        t=(i+0.5)/n; x=x0+(x1-x0)*t; y=y0+(y1-y0)*t; k=7
        d.line([x-k,y-k,x+k,y+k],fill=st,width=3); d.line([x-k,y+k,x+k,y-k],fill=st,width=3)
for i in range(1,4): seam(S*i/4,0,S*i/4,S)
for j in range(1,3): seam(0,S*j/3,S,S*j/3)
for (x,y) in [(0.07,0.74),(0.74,0.38)]:
    w=int(0.63/4.1*S); h=int(0.47/3.2*S); X=int(x*S); Y=int(y*S)
    d.rectangle([X,Y,X+w,Y+h],fill=(176,146,105))
    for e in [(X,Y,X+w,Y),(X+w,Y,X+w,Y+h),(X,Y+h,X+w,Y+h),(X,Y,X,Y+h)]: seam(*e)
for e in [(4,4,S-4,4),(S-4,4,S-4,S-4),(4,S-4,S-4,S-4),(4,4,4,S-4)]: d.line(e,fill=(120,95,60),width=8)
img.filter(ImageFilter.GaussianBlur(0.6)).save('/tmp/raft/sail.png')
print('ok')
