# Writes a light copy of a .glb with its images shrunk (Dave 2 Dec 2026: a cheaper Hob's wagon for Low). Same mesh and materials; the
# base colour image (texture_0) becomes JPEG, the rest stay PNG. Needs Pillow.
#   python3 tools/slim_glb.py SRC.glb DST.glb 1024
import json,struct,sys,io
from PIL import Image
src,dst,size=sys.argv[1],sys.argv[2],int(sys.argv[3])
b=open(src,'rb').read()
jl=struct.unpack('<I',b[12:16])[0]; j=json.loads(b[20:20+jl])
bo=20+jl; bl=struct.unpack('<I',b[bo:bo+4])[0]; binc=b[bo+8:bo+8+bl]
imgviews={im['bufferView']:k for k,im in enumerate(j['images'])}
out=bytearray(); newviews=[]
for i,bv in enumerate(j['bufferViews']):
    data=binc[bv.get('byteOffset',0):bv.get('byteOffset',0)+bv['byteLength']]
    if i in imgviews:
        im=Image.open(io.BytesIO(data)); im.load()
        im=im.resize((size,size),Image.LANCZOS)
        buf=io.BytesIO()
        name=j['images'][imgviews[i]].get('name','')
        if name=='texture_0':
            im.convert('RGB').save(buf,'JPEG',quality=88); j['images'][imgviews[i]]['mimeType']='image/jpeg'
        else:
            im.save(buf,'PNG',optimize=True)
        data=buf.getvalue()
    while len(out)%4: out.append(0)
    nb=dict(bv); nb['byteOffset']=len(out); nb['byteLength']=len(data); out+=data; newviews.append(nb)
while len(out)%4: out.append(0)
j['bufferViews']=newviews; j['buffers']=[{'byteLength':len(out)}]
js=json.dumps(j,separators=(',',':')).encode()
while len(js)%4: js+=b' '
total=12+8+len(js)+8+len(out)
f=open(dst,'wb'); f.write(struct.pack('<4sII',b'glTF',2,total)); f.write(struct.pack('<I4s',len(js),b'JSON')); f.write(js); f.write(struct.pack('<I4s',len(out),b'BIN\x00')); f.write(out); f.close()
print(dst,total)
