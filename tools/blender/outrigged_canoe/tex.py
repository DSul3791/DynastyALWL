# Canoe textures: atlas.png (wood+rope) and sail.png (woven mat). 1024 px.
import random, math
from PIL import Image, ImageDraw, ImageFilter
random.seed(5); S=1024
A=Image.new('RGB',(S,S)); d=ImageDraw.Draw(A)
def noise_fill(box,base,var,streak_h=True,n=4000,dark=0.6):
    x0,y0,x1,y1=box; d.rectangle(box,fill=base)
    for _ in range(n):
        x=random.randint(x0,x1);y=random.randint(y0,y1);k=random.uniform(1-var,1+var)
        c=tuple(min(255,int(v*k)) for v in base)
        if streak_h: d.line((x,y,x+random.randint(8,60),y),fill=c,width=1)
        else: d.line((x,y,x,y+random.randint(8,60)),fill=c,width=1)
# hull: red-brown, rows of adze cuts, cracks, darker wet band at v low (bottom of hull = v 0.5..0.6 of image)
H=(0,0,S,S//2)  # image rows 0..511 -> UV v 0.5..1 (top)
noise_fill(H,(150,78,40),0.18,n=9000)
for row in range(0,512,9):
    for x in range(random.randint(0,20),S,random.randint(26,40)):
        y=row+random.randint(-3,3); w=random.randint(14,30)
        d.arc((x,y,x+w,y+8),200,340,fill=(95,46,22),width=2)
        d.line((x+2,y+6,x+w-2,y+6),fill=(178,100,56),width=1)
for _ in range(60):
    x=random.randint(0,S);y=random.randint(0,511);L=random.randint(60,260)
    d.line((x,y,x+L,y+random.randint(-3,3)),fill=(60,30,15),width=1)
for _ in range(80):
    x=random.randint(0,S);y=random.randint(0,511);r=random.randint(2,5); d.ellipse((x-r,y-r,x+r,y+r),fill=(55,28,14))
# wet band: hull v around: v=0 bottom keel... we map v 0..1 around section starting at gunwale port -> bottom -> starboard; bottom near middle row 256
band=Image.new('L',(S,512),0); bd=ImageDraw.Draw(band)
bd.rectangle((0,150,S,362),fill=110); band=band.filter(ImageFilter.GaussianBlur(30))
wet=Image.new('RGB',(S,512),(62,58,30)); hull=A.crop((0,0,S,512)); hull=Image.composite(wet,hull,band); A.paste(hull,(0,0))
# deck planks (rows 512..767, x 0..511): tan, long grain horizontal
noise_fill((0,512,511,767),(196,150,98),0.12,n=3000)
for y in range(512,768,32): d.line((0,y,511,y),fill=(110,78,45),width=2)
# poles (x 512..1023, rows 512..767): mid brown bark, grain horizontal
noise_fill((512,512,1023,767),(118,82,52),0.22,n=5000)
for _ in range(40):
    x=random.randint(512,1000);y=random.randint(512,767);r=random.randint(3,7); d.ellipse((x-r,y-r//2,x+r,y+r//2),fill=(70,45,25))
# rope (x 0..511, rows 768..1023): golden tan twisted stripes
for x in range(0,512):
    for y in range(768,1024):
        t=((x*0.9+y*1.6)%22)/22.0; k=0.75+0.35*math.sin(t*math.pi)
        A.putpixel((x,y),(int(196*k),int(158*k),int(96*k)))
# end grain (x 512..767, rows 768..1023)
cx,cy=640,896
noise_fill((512,768,767,1023),(170,110,66),0.1,n=500)
for r in range(6,128,7): d.ellipse((cx-r,cy-r,cx+r,cy+r),outline=(120,72,40),width=2)
# crate boards (x 768..1023)
noise_fill((768,768,1023,1023),(92,62,38),0.2,n=1500)
for y in range(768,1024,42): d.line((768,y,1023,y),fill=(48,30,18),width=3)
A=A.filter(ImageFilter.GaussianBlur(0.6)); A.save('atlas.png')
# ---- sail: woven plant mat
B=Image.new('RGB',(S,S),(214,184,136)); e=ImageDraw.Draw(B)
for i in range(-S,2*S,6):
    e.line((i,0,i+S,S),fill=(192,162,116),width=2); e.line((i,S,i+S,0),fill=(222,196,150),width=1)
for _ in range(25000):
    x=random.randint(0,S-1);y=random.randint(0,S-1);k=random.uniform(0.88,1.06)
    c=B.getpixel((x,y)); B.putpixel((x,y),tuple(min(255,int(v*k)) for v in c))
# patches
e.rectangle((140,620,290,740),fill=(176,140,92))
for i in range(140,290,5): e.line((i,620,i+40,740),fill=(160,124,80))
e.rectangle((520,250,700,410),fill=(236,220,184))
def stitches(pts,st=16):
    for (x0,y0),(x1,y1) in zip(pts,pts[1:]):
        L=math.hypot(x1-x0,y1-y0); n=int(L/st)
        for k in range(n):
            x=x0+(x1-x0)*k/n;y=y0+(y1-y0)*k/n
            e.line((x-4,y-4,x+4,y+4),fill=(110,72,40),width=2); e.line((x-4,y+4,x+4,y-4),fill=(110,72,40),width=2)
for b in ((140,620,290,740),(520,250,700,410)):
    x0,y0,x1,y1=b; stitches([(x0,y0),(x1,y0),(x1,y1),(x0,y1),(x0,y0)],14)
# diagonal seams at 45 deg
for c in range(-S,2*S,300):
    stitches([(c,0),(c+S,S)],20)
for c in range(300,2*S,340):
    stitches([(c,0),(c-S,S)],20)
# grime near edges (spars = u-left/top in sail uv)
g=Image.new('L',(S,S),0); gd=ImageDraw.Draw(g)
gd.rectangle((0,0,S,60),fill=120); gd.rectangle((0,S-60,S,S),fill=120); gd.rectangle((0,0,50,S),fill=90)
g=g.filter(ImageFilter.GaussianBlur(40))
B=Image.composite(Image.new('RGB',(S,S),(160,128,86)),B,g)
B.filter(ImageFilter.GaussianBlur(0.5)).save('sail.png')
print('ok')
