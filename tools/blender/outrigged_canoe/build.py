# Outrigged Canoe model by script (docs/design/OutriggedCanoe.md s3, s4, s9).
# Script axes: x = starboard, y = up, z = bow, metres; origin = deck centre at the waterline.
# Contract (design thread, 13 Dec): glTF +Y up, +Z bow, +X PORT. So Blender vertex = (-x, -z, y).
import bpy, bmesh, math, random
from mathutils import Vector, Matrix
random.seed(7)
OUT='/tmp/canoe/out'
# ---- size parameters (s4; size is still open, keep them here) ----
P=dict(HULL_L=11.0, BEAM=1.2, DRAFT=0.45, GUNWALE=0.40, BOW_HORN=0.9, STERN_HORN=1.6,
       DECK_L=5.6, DECK_W=2.6, DECK_PORT=0.9, DECK_STBD=0.5, DECK_Y=0.48, HULL_Z=0.0,
       FLOAT_L=5.4, FLOAT_D=0.38, FLOAT_X=-3.0, FLOAT_Z=0.7, BOOM_D=0.14, BOOM_GAP=2.6,
       MAST_H=5.4, MAST_D0=0.18, MAST_D1=0.12, MAST_AT=0.40, UP_SPAR=8.2, LO_SPAR=5.6,
       SPAR_D0=0.12, SPAR_D1=0.11, SHAFT=2.4, BLADE_W=0.45, BLADE_L=1.1)
def G(p): return (-p[0],-p[2],p[1])
R_HULL=(0,0.5,1,1); R_DECK=(0,0.25,0.5,0.5); R_POLE=(0.5,0.25,1,0.5); R_ROPE=(0,0,0.5,0.25); R_END=(0.5,0,0.75,0.25); R_CRATE=(0.75,0,1,0.25)
def ruv(r,u,v): return (r[0]+(r[2]-r[0])*min(max(u,0),1), r[1]+(r[3]-r[1])*min(max(v,0),1))
bpy.ops.wm.read_factory_settings(use_empty=True)
def mat(name,img,double=False):
    m=bpy.data.materials.new(name); m.use_nodes=True; nt=m.node_tree; b=nt.nodes['Principled BSDF']
    t=nt.nodes.new('ShaderNodeTexImage'); t.image=bpy.data.images.load(img)
    nt.links.new(t.outputs['Color'],b.inputs['Base Color']); b.inputs['Roughness'].default_value=0.9
    m.use_backface_culling=not double; return m
M_WOOD=mat('CanoeWood','/tmp/canoe/atlas.png'); M_SAIL=mat('CanoeSail','/tmp/canoe/sail.png',True)
V=Vector
def frame(d):
    d=d.normalized(); up=V((0,1,0)) if abs(d.y)<0.95 else V((1,0,0))
    x=d.cross(up).normalized(); y=x.cross(d).normalized(); return x,y
class B:
    def __init__(s): s.bm=bmesh.new(); s.uv=s.bm.loops.layers.uv.new('UVMap'); s.mi=0
    def face(s,vs,uvs):
        try: f=s.bm.faces.new([s.bm.verts.new(G(v)) for v in vs])
        except ValueError: return
        f.material_index=s.mi
        for l,t in zip(f.loops,uvs): l[s.uv].uv=t
    def strip(s,rings,uvr):
        for i in range(len(rings)-1):
            a,b,ua,ub=rings[i],rings[i+1],uvr[i],uvr[i+1]
            for j in range(len(a)-1): s.face([a[j],b[j],b[j+1],a[j+1]],[ua[j],ub[j],ub[j+1],ua[j+1]])
    def sweep(s,path,radii,n=8,region=R_POLE,caps=True,ulen=4.0,flat=1.0):
        path=[V(p) for p in path]; rings=[];uvr=[];acc=0
        for i,p in enumerate(path):
            d=(path[min(i+1,len(path)-1)]-path[max(i-1,0)]); x,y=frame(d)
            if i: acc+=(p-path[i-1]).length
            r=radii[i] if isinstance(radii,(list,tuple)) else radii
            ring=[tuple(p+(x*math.cos(2*math.pi*j/n)*flat+y*math.sin(2*math.pi*j/n))*r) for j in range(n+1)]
            rings.append(ring); uvr.append([ruv(region,acc/ulen,j/n) for j in range(n+1)])
        s.strip(rings,uvr)
        if caps:
            for ring,c,fl in ((rings[0],path[0],True),(rings[-1],path[-1],False)):
                pts=ring[:-1][::-1] if not fl else ring[:-1]
                s.face(pts,[ruv(R_END,0.5+0.45*math.cos(2*math.pi*j/n),0.5+0.45*math.sin(2*math.pi*j/n)) for j in range(n)])
    def line(s,a,b,r,n=8,k=1,region=R_POLE,taper=1.0,caps=True):
        a,b=V(a),V(b); s.sweep([a+(b-a)*(i/k) for i in range(k+1)],[r*(1+(taper-1)*i/k) for i in range(k+1)],n,region,caps)
    def wrap(s,c,axis,R,r=0.02,turns=6,pitch=0.045,n=8,m=4):
        c=V(c); ax=V(axis).normalized(); x,y=frame(ax); steps=n*turns; path=[]
        for i in range(steps+1):
            t=i/n*2*math.pi; path.append(c+ax*((i/steps-0.5)*pitch*turns)+(x*math.cos(t)+y*math.sin(t))*R)
        s.sweep(path,r,m,R_ROPE,caps=False,ulen=1.0)
    def box(s,c,size,region=R_DECK,ry=0.0):
        c=V(c);h=V(size)/2;Rm=Matrix.Rotation(ry,3,'Y')
        def Q(a,b,d): return tuple(c+Rm@V((a*h.x,b*h.y,d*h.z)))
        F=[((-1,1,-1),(1,1,-1),(1,1,1),(-1,1,1)),((-1,-1,-1),(-1,-1,1),(1,-1,1),(1,-1,-1)),((-1,-1,1),(-1,1,1),(1,1,1),(1,-1,1)),
           ((1,-1,-1),(1,1,-1),(-1,1,-1),(-1,-1,-1)),((1,-1,1),(1,1,1),(1,1,-1),(1,-1,-1)),((-1,-1,-1),(-1,1,-1),(-1,1,1),(-1,-1,1))]
        L=max(size); 
        for f in F:
            pts=[V(Q(*p)) for p in f]; e1=(pts[1]-pts[0]).length; e2=(pts[2]-pts[1]).length
            u=min(max(e1,e2)/3,1); v=min(min(e1,e2)/0.5,1)
            q=((0,0),(u,0),(u,v),(0,v)) if e1>=e2 else ((0,0),(0,v),(u,v),(u,0))
            s.face([Q(*p) for p in f],[ruv(region,a,b) for a,b in q])
    def obj(s,name,m,parent,pivot=(0,0,0)):
        me=bpy.data.meshes.new(name); s.bm.to_mesh(me); s.bm.free()
        for p in me.polygons: p.use_smooth=True
        o=bpy.data.objects.new(name,me); bpy.context.collection.objects.link(o)
        for mm in (m if isinstance(m,list) else [m]): me.materials.append(mm)
        piv=V(G(pivot)); me.transform(Matrix.Translation(-piv))
        o.parent=parent; o.location=piv-(parent.matrix_world.translation if parent else V()); bpy.context.view_layer.update(); return o
def bez(a,c,b,k):
    a,c,b=V(a),V(c),V(b); return [a*(1-t)**2+c*2*t*(1-t)+b*t*t for t in (i/k for i in range(k+1))]
root=bpy.data.objects.new('OutriggedCanoe',None); bpy.context.collection.objects.link(root)
# ================= Hull: dugout + deck + rails + frame + deck things =================
H=B(); L=P['HULL_L']; HZ=P['HULL_Z']; DY=P['DECK_Y']
NS=44; NP=16; rings=[];uvr=[]
for i in range(NS+1):
    s=i/NS  # 0 = bow tip (+z), 1 = stern tip
    z=HZ+L/2-L*s
    e=abs(2*s-1)
    w=P['BEAM']/2*max(0.04,(1-e**3.2))**0.75
    top=P['GUNWALE']
    if s<0.16: top+=P['BOW_HORN']*((0.16-s)/0.16)**2.2
    if s>0.76: top+=P['STERN_HORN']*((s-0.76)/0.24)**2.4
    bot=-P['DRAFT']+ (P['DRAFT']+top-0.05)*max(0,(e-0.6)/0.4)**1.6
    if s>0.9: z+=0.55*((s-0.9)/0.1)**2   # stern tip curls inward
    if s<0.05: z-=0.15*((0.05-s)/0.05)**2
    ring=[];uv=[]
    for j in range(NP+1):
        a=2*math.pi*j/NP; ca,sa=math.cos(a),math.sin(a)
        x=w*math.copysign(abs(ca)**0.8,ca)
        y=(top+(top-bot)*0.02*sa) if sa>0 else top+(top-bot)*-(abs(sa)**0.85)
        ring.append((x,y,z)); uv.append(ruv(R_HULL,s,j/NP))
    rings.append(ring); uvr.append(uv)
H.strip(rings,uvr)
H.face([r for r in rings[0][:-1]][::-1],[ruv(R_END,0.5,0.5)]*NP); H.face(rings[-1][:-1],[ruv(R_END,0.5,0.5)]*NP)
def hull_top(z):
    s=(HZ+L/2-z)/L; t=P['GUNWALE']
    if s>0.76: t+=P['STERN_HORN']*((s-0.76)/0.24)**2.4
    return t
# gunwale rims
for sx in (-1,1):
    H.line((sx*0.56,P['GUNWALE']+0.01,3.4),(sx*0.56,P['GUNWALE']+0.01,-3.2),0.035,n=6,k=2,caps=False)
# stern horn collar
sz=HZ-L/2+0.95; H.wrap((0,hull_top(sz)+0.05-0.25,sz-0.15),(0,1,0.25),0.16,r=0.035,turns=9,pitch=0.04,n=10,m=5)
# deck: planks along the length in rows, ragged ends
DL=P['DECK_L']; DW=P['DECK_W']; FZ=-3.3; x0=-0.6-P['DECK_PORT']; x1=0.6+P['DECK_STBD']; T=0.06
x=x0+0.08
while x<x1-0.1:
    pw=random.uniform(0.17,0.24); z=DL/2-random.uniform(0,0.15)
    while z>-DL/2+0.1:
        pl=min(random.uniform(0.9,1.8),z+DL/2-0.05)
        H.box((x+pw/2,DY-T/2+random.uniform(-0.006,0.006),z-pl/2),(pw-0.02,T,pl-0.02))
        z-=pl
    x+=pw
for cz in (DL/2-0.3,-DL/2+0.4,0.0):  # cross bearers under the deck
    H.line((x0,DY-T-0.05,cz),(x1,DY-T-0.05,cz),0.06,n=6,caps=True)
# edge rails + lashings
for ex in (x0+0.05,x1-0.05):
    H.line((ex,DY+0.06,DL/2),(ex,DY+0.06,-DL/2-0.2),0.065,n=8,k=3)
    for k in range(7):
        rz=DL/2-0.3-k*0.85; H.wrap((ex,DY+0.03,rz),(0,0,1),0.1,r=0.018,turns=4,pitch=0.04,n=7,m=4)
# starboard long pole above deck edge, bow area to stern frame
H.line((x1-0.12,DY+0.32,DL/2+0.6),(x1-0.15,DY+0.32,FZ),0.05,n=7,k=2)
for z in (DL/2+0.3,0.5,-DL/2): H.line((x1-0.12,DY+0.05,z),(x1-0.12,DY+0.32,z),0.035,n=6)
# stern frame: 2 posts, 2 bars, lashings
gy=P['GUNWALE']
for sx in (-1,1):
    H.box((sx*0.38,gy+0.6,FZ),(0.12,1.25,0.12),region=R_POLE)
    for by in (gy+0.5,gy+1.2): H.wrap((sx*0.38,by,FZ),(0,1,0),0.1,r=0.02,turns=5,pitch=0.04,n=7,m=4)
for by in (gy+0.5,gy+1.2): H.line((-0.6,by,FZ),(0.6,by,FZ),0.055,n=7)
# crate, rolled mat, rope coil
mz=DL/2-P['MAST_AT']*DL
H.line((-0.65,DY+0.15,0.1),(-0.65,DY+0.15,-0.7),0.15,n=10,region=R_ROPE)
for k in range(3): H.wrap((-0.65,DY+0.15,-0.05-k*0.25),(0,0,1),0.155,r=0.012,turns=2,pitch=0.02,n=8,m=3)
c=V((-1.05,DY,mz+0.9)); path=[c+V((math.cos(t)*(0.4-0.045*(t//(2*math.pi))),0.03+0.035*(t//(2*math.pi)),math.sin(t)*(0.4-0.045*(t//(2*math.pi))))) for t in (i*2*math.pi/14 for i in range(14*4+1))]
H.sweep(path,0.025,5,R_ROPE,caps=False,ulen=1.0)
hull=H.obj('Hull',M_WOOD,root)
# ================= Float =================
F=B(); FL=P['FLOAT_L']; FR=P['FLOAT_D']/2; FX=P['FLOAT_X']; FZc=P['FLOAT_Z']
pts=[];rad=[]
for i in range(15):
    t=i/14; z=FZc+FL/2-FL*t; pts.append((FX,0.05,z))
    if t<0.15: rr=FR*(math.sin(t/0.15*math.pi/2))**0.6
    elif t>0.7: rr=FR*((1-t)/0.3)**0.8
    else: rr=FR
    rad.append(max(rr,0.01))
F.sweep(pts,rad,12,R_HULL,caps=False,ulen=FL)
Fo=F.obj('Float',M_WOOD,root,(FX,0,FZc))
Cr=B(); CZ=-0.3
Cr.box((0,DY+0.3,CZ),(0.7,0.6,0.7),region=R_CRATE)
for sx in (-1,1):
    for a in (1,-1): Cr.box((sx*0.355,DY+0.3,CZ),(0.02,0.8,0.06),region=R_POLE,ry=0) if False else Cr.line((sx*0.36,DY+0.05,CZ-0.3*a),(sx*0.36,DY+0.55,CZ+0.3*a),0.025,n=4)
Cr.box((0,DY+0.63,CZ),(0.14,0.06,0.08),region=R_POLE)
Crate=Cr.obj('Crate',M_WOOD,root,(0,DY,CZ))
# ================= Booms (+ float lashings, aft peg) =================
Bo=B(); bz=[2.0,-0.6]
for k,z in enumerate(bz):
    a=(x1+0.0,DY+0.08,z); b1=(x0-0.4,DY+0.12,z); c1=(FX+0.5,DY+0.12,z); e=(FX-(0.15 if k==0 else 0.0),FR+0.05,z)
    path=[V(a),V((x0+0.3,DY+0.12,z))]+bez(b1,(FX+0.2,DY+0.16,z),(FX+0.05,FR+0.12,z),6)[0:]
    path+= [V(e)] if k==0 else []
    Bo.sweep(path,P['BOOM_D']/2,8,R_POLE,ulen=3.0)
    Bo.wrap((x0+0.05,DY+0.06,z),(1,0,0),0.12,r=0.022,turns=7,pitch=0.045,n=7,m=4)
    for dx in (-0.09,0.09):
        Bo.wrap((FX+dx,FR*0.6+0.05,z),(0.35,0,1 if dx>0 else -1),0.21,r=0.028,turns=6,pitch=0.055,n=7,m=3)
    if k==1:
        Bo.line((FX+0.0,FR*0.9,z-0.22),(FX,FR+0.55,z-0.22),0.07,n=8)
Bom=Bo.obj('Booms',M_WOOD,root)
# ================= Mast (+ chocks, bands, stays, shrouds, halyard) =================
Mm=B(); MZ=mz; MT=DY+P['MAST_H']; tilt=math.radians(3)
mtop=V((0,MT,MZ+P['MAST_H']*math.tan(tilt)))
def mast_at(h): return V((0,DY,MZ)).lerp(mtop,h)
Mm.line((0,DY-0.1,MZ),tuple(mtop),P['MAST_D0']/2,n=9,k=4,taper=P['MAST_D1']/P['MAST_D0'])
for i in range(7):
    a=2*math.pi*i/7; d=V((math.cos(a),0,math.sin(a)))
    Mm.line(tuple(V((0,DY,MZ))+d*0.32),tuple(V((0,DY+0.42,MZ))+d*0.09),0.045,n=5)
for h in (0.08,0.25,0.45,0.9,0.985):
    p=mast_at(h); Mm.wrap(tuple(p),tuple(mtop-V((0,DY,MZ))),P['MAST_D0']/2*(1-0.33*h)+0.02,r=0.02,turns=7,pitch=0.04,n=9,m=4)
tack=V((0.05,DY+0.25,DL/2+0.25))
stays=[(mtop,tack),(mtop,V((0,gy+1.2,FZ))),(mtop,V((x0+0.1,DY+0.1,MZ-0.3))),(mtop,V((x1-0.1,DY+0.1,MZ-0.3))),(mtop+V((0,0,-0.08)),V((0.12,DY+0.3,MZ-0.15)))]
for a,b in stays: Mm.line(tuple(a),tuple(b),0.011,n=4,caps=False)
Mast=Mm.obj('Mast',M_WOOD,root,(0,DY,MZ))
# ================= Spars (upper + lower, lashings, sheet, vang) =================
def spar_paths():
    up=bez(tack,(0.12,DY+6.0,MZ+0.3),(0.15,DY+6.0,MZ-4.6),12)
    lo=bez(tack,(0.12,DY+0.9,MZ+0.4),(0.15,DY+2.0,MZ-3.6),10)
    return up,lo
def scale_len(path,target):
    Lp=sum((path[i+1]-path[i]).length for i in range(len(path)-1)); f=target/Lp
    return [path[0]+(p-path[0])*f for p in path]
UP,LO=spar_paths(); UP=scale_len(UP,P['UP_SPAR']); LO=scale_len(LO,P['LO_SPAR'])
Sp=B()
Sp.sweep(UP,[P['SPAR_D0']/2*(1-0.4*i/12) for i in range(13)],8,R_POLE,ulen=4)
Sp.wrap(tuple(tack),(0,0.5,-1),0.1,r=0.024,turns=5,pitch=0.045,n=6,m=3)
Sp.wrap(tuple(UP[-1]+(UP[-2]-UP[-1])*0.25),tuple(UP[-1]-UP[-2]),0.065,r=0.022,turns=5,pitch=0.045,n=6,m=3)
for path,cnt,Bd in ((UP,14,Sp),):
    for k in range(1,cnt):
        i=k/cnt*(len(path)-1); a=int(i); p=path[a].lerp(path[min(a+1,len(path)-1)],i-a); d=path[min(a+1,len(path)-1)]-path[a]
        Bd.wrap(tuple(p),tuple(d),0.075,r=0.014,turns=1,pitch=0.03,n=6,m=3)
Sp.line(tuple(UP[6]),(0.38,gy+1.2,FZ),0.011,n=4,caps=False)                 # vang
Sp.line(tuple(mast_at(0.9)),tuple(UP[5]),0.01,n=4,caps=False)                # halyard link
Spars=Sp.obj('Spars',M_WOOD,root,(0,DY,MZ))
# ================= SailFull: crab-claw, 12 x 8 grid =================
def lerp_path(path,t):
    i=t*(len(path)-1); a=min(int(i),len(path)-2); return path[a].lerp(path[a+1],i-a)
Sa=B(); NU=12; NV=8; grid=[];g_uv=[]
for i in range(NU+1):
    u=i/NU; row=[];ru=[]
    for j in range(NV+1):
        v=j/NV; uu=u*(1-0.22*math.sin(math.pi*v)*u**2)
        p=lerp_path(LO,uu).lerp(lerp_path(UP,uu),v)
        p=p+V((0.55*math.sin(math.pi*v)*math.sin(math.pi*min(uu*1.1,1))+0.03,0,0))
        row.append(tuple(p)); ru.append((u,v))
    grid.append(row); g_uv.append(ru)
Sa.strip(grid,g_uv)
# lower spar, its sail ties and the sheet belong to the open sail (wood material, index 1)
Sa.mi=1; Sa.sweep(LO,[P['SPAR_D1']/2*(1-0.3*i/10) for i in range(11)],8,R_POLE,ulen=4)
for k in range(1,10):
    i=k/10*(len(LO)-1); a=int(i); p=LO[a].lerp(LO[a+1],i-a); Sa.wrap(tuple(p),tuple(LO[a+1]-LO[a]),0.07,r=0.014,turns=1,pitch=0.03,n=6,m=3)
Sa.line(tuple(LO[-1]),(x0+0.1,DY+0.1,bz[1]),0.011,n=4,caps=False)
Sail=Sa.obj('SailFull',[M_SAIL,M_WOOD],Spars,(0,DY,MZ))

# ================= SailFurled: spars closed, sail rolled between =================
Fu=B()
LOc=[tack.lerp(p,1) for p in UP]
LOc=scale_len([p+V((0,-0.17,0)) for p in UP],P['LO_SPAR'])
Fu.sweep(UP,[P['SPAR_D0']/2*(1-0.4*i/12) for i in range(13)],8,R_POLE,ulen=4)
Fu.sweep(LOc,P['SPAR_D1']/2,8,R_POLE,ulen=4)
roll=scale_len([p+V((0.02,-0.085,0)) for p in UP],P['LO_SPAR']*0.95)
Fu.sweep(roll,[0.04+0.07*math.sin(math.pi*i/12)**0.5 for i in range(13)],8,R_ROPE,ulen=0.6)
for k in range(1,9):
    p=lerp_path(roll,k/9); d=lerp_path(roll,k/9+0.02)-p
    Fu.wrap(tuple(p),tuple(d),0.14,r=0.016,turns=1,pitch=0.03,n=6,m=3)
Furl=Fu.obj('SailFurled',M_WOOD,Spars,(0,DY,MZ))
# ================= Paddle: pivot at the upper cross-bar lashing =================
Pa=B(); piv=V((-0.5,gy+1.2,FZ)); dirv=V((0,-math.sin(math.radians(60)),-math.cos(math.radians(60))))
top=piv-dirv*0.4; bot=top+dirv*P['SHAFT']
Pa.line(tuple(top),tuple(bot),0.05,n=8,k=2)
Pa.wrap(tuple(piv),tuple(dirv),0.07,r=0.018,turns=5,pitch=0.04,n=7,m=4)
# blade: flat, widest at the bottom, rounded lower corners
side=V((1,0,0)); nrm=dirv.cross(side).normalized(); th=0.025
prof=[(0,0.05),(0.2,0.16),(0.6,P['BLADE_W']/2),(0.93,P['BLADE_W']/2),(1.0,P['BLADE_W']/2-0.06)]
rows=[]
for t,w in prof:
    c=bot+dirv*(t*P['BLADE_L'])
    rows.append([tuple(c+side*w),tuple(c+nrm*th),tuple(c-side*w),tuple(c-nrm*th),tuple(c+side*w)])
Pa.strip(rows,[[ruv(R_POLE,t,j/4) for j in range(5)] for t,w in prof])
Pa.face(rows[-1][:4],[ruv(R_POLE,0,0)]*4)
Paddle=Pa.obj('Paddle',M_WOOD,root,tuple(piv))
tot=0
for o in bpy.data.objects:
    if o.type=='MESH':
        n=sum(len(p.vertices)-2 for p in o.data.polygons); tot+=n; print(o.name,n)
print('TOTAL',tot)
bpy.ops.wm.save_as_mainfile(filepath=OUT+'.blend')
