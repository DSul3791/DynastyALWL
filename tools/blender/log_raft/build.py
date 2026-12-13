# Log raft model by script (docs/design/LOG_RAFT.md s3, s9; contract from the raft code thread 13 Dec 2026).
# Blender axes: X = width (port +X), Y = length (bow -Y, stern +Y), Z = up. glTF export: Y up, bow +Z.
import bpy, bmesh, math, random
from mathutils import Vector, Matrix
random.seed(11)
OUT = '/tmp/raft/out'
bpy.ops.wm.read_factory_settings(use_empty=True)
DECK = 0.36
# atlas regions (u0,v0,u1,v1)
R_LOG=(0,0.5,0.5,1); R_DECK=(0.5,0.5,1,1); R_END=(0,0,0.5,0.5); R_ROPE=(0.5,0,1,0.5); R_POST=(0.02,0.86,0.48,0.99)
def ruv(r,u,v): return (r[0]+(r[2]-r[0])*u, r[1]+(r[3]-r[1])*v)

def mat(name, img, double=False):
    m=bpy.data.materials.new(name); m.use_nodes=True
    nt=m.node_tree; b=nt.nodes['Principled BSDF']
    t=nt.nodes.new('ShaderNodeTexImage'); t.image=bpy.data.images.load(img)
    nt.links.new(t.outputs['Color'], b.inputs['Base Color'])
    b.inputs['Roughness'].default_value=0.9
    m.use_backface_culling = not double
    return m
M_WOOD=mat('RaftWood','/tmp/raft/atlas.png')
M_SAIL=mat('RaftSail','/tmp/raft/sail.png',True)

class Builder:
    def __init__(s): s.bm=bmesh.new(); s.uv=s.bm.loops.layers.uv.new('UVMap')
    def face(s,vs,uvs):
        f=s.bm.faces.new([s.bm.verts.new(v) for v in vs])
        for l,t in zip(f.loops,uvs): l[s.uv].uv=t
        return f
    def quad_strip(s,rings,uvrings):
        for i in range(len(rings)-1):
            a,b=rings[i],rings[i+1]; ua,ub=uvrings[i],uvrings[i+1]
            for j in range(len(a)-1):
                s.face([a[j],a[j+1],b[j+1],b[j]],[ua[j],ua[j+1],ub[j+1],ub[j]])
    def log(s,x,z,y0,y1,r,n=12,k=5,axis='y',caps=True,region=R_LOG,taper=1.0,wob=0.025):
        rings=[];uvr=[]; L=abs(y1-y0)
        for i in range(k+1):
            t=i/k; yy=y0+(y1-y0)*t; rr=r*(1+(taper-1)*t)*(1+random.uniform(-wob,wob))
            ring=[];uvs=[]
            for j in range(n+1):
                th=2*math.pi*j/n
                c,sn=math.cos(th)*rr,math.sin(th)*rr
                if axis=='y': p=(x+c,yy,z+sn)
                elif axis=='x': p=(yy,x+c,z+sn)
                else: p=(x+c,z+sn,yy)
                ring.append(p)
                vl=((th+math.pi/2)/(2*math.pi)+0.5)%1.0 if j<n else ((-math.pi/2+math.pi/2)/(2*math.pi)+0.5+ (1 if False else 0))
                vl=(j/n+0.75)%1.0 if j<n else 0.75+1.0-1.0
                uvs.append(ruv(region,min(t*L/6.0+0.0,1.0),(j/n)))
            rings.append(ring);uvr.append(uvs)
        s.quad_strip(rings,uvr)
        if caps:
            for ring,flip in ((rings[0],True),(rings[-1],False)):
                pts=ring[:-1]; 
                if flip: pts=pts[::-1]
                cuv=[]
                for p in pts:
                    if axis=='y': dx,dz=p[0]-x,p[2]-z
                    elif axis=='x': dx,dz=p[1]-x,p[2]-z
                    else: dx,dz=p[0]-x,p[1]-z
                    cuv.append(ruv(R_END,0.5+0.48*dx/r,0.5+0.48*dz/r))
                s.face(pts,cuv)
    def box(s,c,size,region=R_POST,rot=0.0):
        cx,cy,cz=c; hx,hy,hz=size[0]/2,size[1]/2,size[2]/2
        R=Matrix.Rotation(rot,3,'Z')
        def P(a,b,d): v=R@Vector((a,b,d)); return (cx+v.x,cy+v.y,cz+v.z)
        fs=[((-hx,-hy,hz),(hx,-hy,hz),(hx,hy,hz),(-hx,hy,hz)),((-hx,-hy,-hz),(-hx,hy,-hz),(hx,hy,-hz),(hx,-hy,-hz)),
            ((-hx,-hy,-hz),(hx,-hy,-hz),(hx,-hy,hz),(-hx,-hy,hz)),((hx,hy,-hz),(-hx,hy,-hz),(-hx,hy,hz),(hx,hy,hz)),
            ((hx,-hy,-hz),(hx,hy,-hz),(hx,hy,hz),(hx,-hy,hz)),((-hx,hy,-hz),(-hx,-hy,-hz),(-hx,-hy,hz),(-hx,hy,hz))]
        top_end = size[2] < max(size[0],size[1])
        for i,f in enumerate(fs):
            if i<2 and not top_end and region is R_POST:
                uv=[ruv(R_END,0.15+0.7*u,0.15+0.7*v) for u,v in ((0,0),(1,0),(1,1),(0,1))]
            else:
                pts=[Vector(P(*p)) for p in f]; e1=(pts[1]-pts[0]).length; e2=(pts[2]-pts[1]).length
                lu=min(max(e1,e2)/3.0,1.0); lv=min(min(e1,e2)/0.6,1.0)
                if e1>=e2: q=((0,0),(lu,0),(lu,lv),(0,lv))
                else: q=((0,0),(0,lv),(lu,lv),(lu,0))
                uv=[ruv(region,u,v) for u,v in q]
            s.face([P(*p) for p in f],uv)
    def wrap(s,center,axis,R,r=0.018,turns=4,pitch=0.04,n=10,m=5,squash=1.0):
        # a lashing: helix of rope around an axis ('x','y','z')
        steps=n*turns; rings=[];uvr=[]
        for i in range(steps+1):
            t=i/n*2*math.pi; off=(i/steps-0.5)*pitch*turns
            cc=Vector((math.cos(t)*R,math.sin(t)*R*squash,off))
            tang=Vector((-math.sin(t)*R,math.cos(t)*R*squash,pitch/(2*math.pi))).normalized()
            nrm=Vector((math.cos(t),math.sin(t),0)); bi=tang.cross(nrm)
            ring=[];uvs=[]
            for j in range(m+1):
                a=2*math.pi*j/m; p=cc+(nrm*math.cos(a)+bi*math.sin(a))*r
                if axis=='x': p=Vector((p.z,p.x,p.y))
                elif axis=='y': p=Vector((p.x,p.z,p.y))
                ring.append(tuple(Vector(center)+p)); uvs.append(ruv(R_ROPE,(i/n)%1.0*0+i/steps,j/m))
            rings.append(ring);uvr.append(uvs)
        s.quad_strip(rings,uvr)
    def tube(s,a,b,r=0.012,n=5):
        a=Vector(a);b=Vector(b);d=(b-a);L=d.length;d.normalize()
        up=Vector((0,0,1)) if abs(d.z)<0.9 else Vector((1,0,0))
        x=d.cross(up).normalized(); y=d.cross(x)
        rings=[];uvr=[]
        for t in (0,1):
            c=a+(b-a)*t; rings.append([tuple(c+(x*math.cos(2*math.pi*j/n)+y*math.sin(2*math.pi*j/n))*r) for j in range(n+1)])
            uvr.append([ruv(R_ROPE,t*min(L/2,1),j/n) for j in range(n+1)])
        s.quad_strip(rings,uvr)
    def obj(s,name,material,parent=None,origin=(0,0,0)):
        me=bpy.data.meshes.new(name)
        bmesh.ops.remove_doubles(s.bm,verts=s.bm.verts,dist=0.0001) if False else None
        s.bm.to_mesh(me); s.bm.free()
        for p in me.polygons: p.use_smooth=True
        o=bpy.data.objects.new(name,me); bpy.context.collection.objects.link(o)
        o.data.materials.append(material)
        if origin!=(0,0,0):
            me.transform(Matrix.Translation(-Vector(origin))); o.location=origin
        if parent: o.parent=parent; o.location=Vector(origin)-parent.matrix_world.translation if origin!=(0,0,0) else -parent.matrix_world.translation
        return o

root=bpy.data.objects.new('LogRaft',None); bpy.context.collection.objects.link(root)
L=5.8; W=4.2; BOW=-L/2; STERN=L/2
# ---------------- Hull ----------------
H=Builder()
for i in range(7):
    x=-W/2+0.3+i*0.6; r=0.31 if i in (0,6) else 0.29
    y0=BOW+random.uniform(-0.1,0.1); y1=STERN-0.1+random.uniform(-0.1,0.1)
    H.log(x,0.0,y0,y1,r,n=14,k=6)
# side rails on the outer logs, bow cross log
for sx in (-1,1):
    H.log(sx*(W/2-0.3),0.30+0.10,BOW+0.05,STERN-0.2,0.14,n=10,k=4)
H.log(BOW+0.25,0.40,-W/2+0.1,W/2-0.1,0.13,n=10,k=4,axis='x')
# deck planks across (along X), varied widths with gaps
y=BOW+0.45
while y<STERN-0.35:
    w=random.uniform(0.20,0.28)
    H.box((random.uniform(-0.03,0.03),y+w/2,DECK-0.035),(W-0.75,w-0.02,0.07+random.uniform(-0.01,0.01)),region=R_DECK)
    y+=w+random.uniform(0.01,0.03)
# posts: corners + about every 1.4 m along each side; tall port-bow post
post_y=[BOW+0.25,BOW+1.55,BOW+2.95,BOW+4.35,STERN-0.45]
for sx in (-1,1):
    for k,py in enumerate(post_y):
        h=0.36 if not (sx==1 and k==0) else 0.9
        H.box((sx*(W/2-0.3),py,0.40+h/2),(0.2,0.2,h+0.14))
        H.wrap((sx*(W/2-0.3),py,0.25),'x',0.27,r=0.026,turns=4,pitch=0.06,squash=1.35)
        H.box((sx*(W/2-0.3),py+0.13,0.47),(0.035,0.035,0.06),region=R_END)  # treenail peg
# stern posts and cross beam
for sx in (-1,1):
    H.box((sx*0.55,STERN-0.05,DECK+0.8),(0.24,0.24,1.6+0.4))
    H.wrap((sx*0.55,STERN-0.05,DECK+0.95),'z',0.17,r=0.02,turns=5,pitch=0.045)
    H.wrap((sx*0.55,STERN-0.05,DECK+0.15),'z',0.17,r=0.02,turns=4,pitch=0.045)
H.box((0,STERN-0.05,DECK+0.95),(1.34,0.16,0.16),region=R_LOG)
H.box((0,STERN+0.25,DECK-0.06),(0.18,0.55,0.12))   # brace plank to the rudder post
# rope coil at the port bow
for t in range(4):
    H.wrap((1.15,BOW+0.95,DECK+0.03+t*0.035),'z',0.35-t*0.03,r=0.02,turns=1,pitch=0.0,n=16)
H.obj('Hull',M_WOOD,root)
# ---------------- Mast (with chocks, bands and standing rigging) ----------------
MY=BOW+0.4*L; MTOP=DECK+5.15; YARDZ=MTOP-0.3
Mb=Builder()
Mb.log(0,MY,DECK-0.05,MTOP,0.14,n=12,k=6,axis='z',taper=0.64,wob=0.01)
for k in range(7):
    a=2*math.pi*k/7; d=Vector((math.cos(a),math.sin(a),0))
    c=Vector((0,MY,DECK+0.12))+d*0.22
    Mb.box(tuple(c),(0.40,0.09,0.09),region=R_POST,rot=a)
for hz in (0.30,1.0,2.7,4.8):
    Mb.wrap((0,MY,DECK+hz),'z',0.14*(1-0.36*hz/5.15)+0.02,r=0.018,turns=7,pitch=0.036)
top=(0,MY,MTOP-0.05)
Mb.tube(top,(0,BOW+0.25,0.55),0.011)                    # forestay
for sx in (-1,1): Mb.tube(top,(sx*0.55,STERN-0.05,DECK+1.55),0.011)  # backstays
Mb.tube((0,MY-0.13,YARDZ),(0,MY-0.13,DECK+0.4),0.009)     # halyard
Mb.obj('Mast',M_WOOD,root)
# ---------------- Yard (pivot on the mast line) ----------------
Yb=Builder()
YY=MY-0.20
Yb.log(YY,YARDZ,-4.75/2,4.75/2,0.06,n=10,k=4,axis='x')
Yb.wrap((0,MY-0.12,YARDZ),'y',0.13,r=0.02,turns=3,pitch=0.04,n=8,m=4)   # parrel collar
for i in range(15):
    x=-1.9+i*0.27; Yb.wrap((x,YY,YARDZ),'x',0.075,r=0.012,turns=1,pitch=0.03,n=4,m=3)
Yy=Yb.obj('Yard',M_WOOD,root,origin=(0,MY,YARDZ))
# ---------------- SailFull: origin on the yard line, hangs down (glTF -Y) ----------------
Sb=Builder(); NX,NZ=10,8
grid=[];uvg=[]
for j in range(NZ+1):
    t=j/NZ; z=-0.08-3.2*t; half=(4.1-(4.1-3.8)*t)/2
    row=[];ur=[]
    for i in range(NX+1):
        u=i/NX; x=-half+2*half*u
        belly=0.42*math.sin(math.pi*u)*math.sin(math.pi*min(t*1.1,1))   # fills toward the bow (-Y)
        row.append((x,YY-0.02-belly,YARDZ+z)); ur.append((u,t))
    grid.append(row);uvg.append(ur)
Sb.quad_strip(grid,uvg)
# sheets from the lower corners to the side posts (go with the sail)
Sb.tube(grid[-1][0],(-(W/2-0.3),BOW+1.55,DECK+0.45),0.011)
Sb.tube(grid[-1][-1],((W/2-0.3),BOW+0.25,DECK+0.95),0.011)
Sail=Sb.obj('SailFull',M_SAIL,root,origin=(0,YY,YARDZ))
# ---------------- SailFurled: tight roll under the yard ----------------
Fb=Builder()
Fb.log(YY,YARDZ-0.13,-1.95,1.95,0.10,n=10,k=6,axis='x',region=(0.05,0.2,0.95,0.8),wob=0.12)
for i in range(6):
    Fb.wrap((-1.6+i*0.64,YY,YARDZ-0.10),'x',0.125,r=0.012,turns=2,pitch=0.03,n=6,m=4)
Fu=Fb.obj('SailFurled',M_SAIL,root,origin=(0,YY,YARDZ))
Fu.location=(0,YY,YARDZ)
# ---------------- Rudder (pivot at the stern post line, turns about up) and Tiller ----------------
RY=STERN+0.15
Rb=Builder()
# 5 vertical planks forming a blade that extends aft (+Y); lower aft edge slants
for k in range(5):
    y0=RY+0.05+k*0.16; top=DECK+0.75; bot=-1.25+ (0.35 if k==4 else 0.2*k/4)
    Rb.box((0,y0+0.08,(top+bot)/2),(0.08,0.155,top-bot),region=R_DECK)
for hz in (0.0,-0.8):
    Rb.box((0.06,RY+0.45,hz),(0.05,0.85,0.12),region=R_POST)
Rb.log(0,RY,-0.2,DECK+1.0,0.09,n=8,k=2,axis='z',wob=0.0)   # stock
Rb.wrap((0,RY,DECK+0.55),'z',0.11,r=0.02,turns=5,pitch=0.04)
Rud=Rb.obj('Rudder',M_WOOD,root,origin=(0,RY,0))
Tb=Builder()
TZ=DECK+0.95
Tb.log(0,TZ,RY+0.05,RY-2.4,0.07,n=8,k=4,taper=0.85,wob=0.02)
Tb.wrap((0,RY-0.1,TZ),'y',0.10,r=0.02,turns=8,pitch=0.04)
Til=Tb.obj('Tiller',M_WOOD,None,origin=(0,RY,TZ))
Til.parent=Rud; Til.location=Vector((0,RY,TZ))-Vector((0,RY,0))
for o in bpy.data.objects:
    if o.type=='MESH': print(o.name, sum(len(p.vertices)-2 for p in o.data.polygons))
print('TOTAL', sum(sum(len(p.vertices)-2 for p in o.data.polygons) for o in bpy.data.objects if o.type=='MESH'))
bpy.ops.wm.save_as_mainfile(filepath=OUT+'.blend')
