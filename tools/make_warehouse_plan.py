# Warehouse (rustic), 12 x 20 m on 3 x 5 Rustic foundations (Dave 20 Dec 2026): a horse and wagon drive in the front and straight out the back.
# Front = +z (toward the player), anchor = front-left foundation. A 4 m aisle down the middle (x -2..2) with a Rustic - Barn doorway
# (3.2 m wide, 3.4 m high) and Rustic - Barn doors at each end. Each side bay (x 2..6) holds two rows of Warehouse crates with a 1.45 m walk
# between them, a gap at the middle to walk in from the aisle; the Warehouse desk (the manager's, it sees every store within 16 m) stands on
# the east wall in that gap. Four aisle posts a side carry hanging lanterns. Roof: a Roof 65 hip from the 4 m wall tops, a Roof 45 eave band
# down the long sides only (none over the doors: a rider clears 3.4 m), closed at the ends with Gable 45 pieces.
# Writes the plan (data/npcs/plans/warehouse.json, the town's plan format) and the crate layout beside it (crate_layout.json) (each crate's place and the goods group the thread picked for it, for the warehouse manager).
import json, sys
B=dict(found=55,wall=16,barn=512,bdoor=513,window=61,pillar4=80,roof45=18,roof65=310,corner=85,gable45=399,lantern=107,crate=234,desk=235)
P=[]
def add(k,x,y,z,yaw): P.append((k,x,y,z,yaw))
G=0.3; U=4.3   # foundation top, wall top
ZS=(-9,-7,-5,-3,-1,1,3,5,7,9)
add('found',-4,0,8,0)
for z in (8,4,0,-4,-8):
    for x in (-4,0,4):
        if (x,z)!=(-4,8): add('found',x,0,z,0)
# end walls with the barn doorway in the middle, long walls with two windows a side in each half
for zz in (10,-10):
    for x in (-5,-3,3,5): add('wall',x,G,zz,0)
    add('barn',0,G,zz,0)
for z in ZS:
    k='window' if z in (7,3,-3,-7) else 'wall'
    add(k,-6,G,z,90); add(k,6,G,z,90)
add('bdoor',0,G,10,0); add('bdoor',0,G,-10,0)
# aisle posts at the foundation corners, lanterns hung on their aisle side
for z in (6,2,-2,-6):
    for x in (-2,2): add('pillar4',x,G,z,0)
# hip roof, Roof 65: three rings inward from the wall tops; a panel's yaw: its -Z is the way it rises (0 rises -z, 90 -x, 180 +z, 270 +x);
# a corner's yaw: its -Z and -X rise (0 front-right, 90 back-right, 180 back-left, 270 front-left)
def ring(r, y):
    e=5-2*r; f=9-2*r
    for z in range(-f+2,f-1,2): add('roof65',e,y,z,90); add('roof65',-e,y,z,270)
    for x in range(-e+2,e-1,2): add('roof65',x,y,-f,180); add('roof65',x,y,f,0)
    add('corner',e,y,-f,90); add('corner',-e,y,-f,180); add('corner',e,y,f,0); add('corner',-e,y,f,270)
for r in range(3): ring(r, U+0.5+r)
# Roof 45 eave band down the long sides, falling 2 m out and 2 m down from the wall tops; Gable 45 under each end of it
for z in ZS: add('roof45',7,U-1,z,90); add('roof45',-7,U-1,z,270)
for zz in (10,-10): add('gable45',-7,U-2,zz,180); add('gable45',7,U-2,zz,0)
for z in (6,2,-2,-6): add('lantern',-1.6,2.2,z,0); add('lantern',1.6,2.2,z,0)
# crates: a wall row (snug, its box clear of the wall's) and an inner row each side; z gap -1.65..1.65 to walk in; the desk on the east wall in the gap
CZ=(2.2,3.3,4.4,5.5,6.6,7.7,8.8)
CZ=[-z for z in CZ][::-1]+list(CZ)
GROUPS={('w','wall',1):'ore',('w','wall',-1):'stone',('w','inner',1):'metal',('w','inner',-1):'tools',
        ('e','wall',1):'wood',('e','wall',-1):'food',('e','inner',1):'hides and cloth',('e','inner',-1):'other'}
layout=[]
for side,sx in (('w',-1),('e',1)):
    for row,ax in (('wall',5.35),('inner',2.9)):
        for z in CZ:
            add('crate',sx*ax,G,z,90); layout.append({"side":side,"row":row,"x":sx*ax,"z":z,"group":GROUPS[(side,row,1 if z>0 else -1)]})
add('desk',5.4,G,0,90)
ax,ay,az=P[0][1],P[0][2],P[0][3]
pieces=[{"bp":B[k],"dx":round(x-ax,3),"dy":round(y-ay,3),"dz":round(z-az,3),"yaw":float(yaw)} for k,x,y,z,yaw in P]
out=sys.argv[1] if len(sys.argv)>1 else 'data/npcs/plans/warehouse.json'   # run from the repo root
json.dump({"name":"Warehouse (rustic)","pieces":pieces},open(out,'w'))
lay={"plan":"Warehouse (rustic)","note":"Building space: x across (west -, east +), z along (front +z, the anchor's foundation centre at x -4, z 8); plan dx = x + 4, dz = z - 8. Aisle x -2..2, drive-through front to back. Groups are the thread's picks, open to Dave: 7 crates a group, 8 groups.",
     "aisle":{"x":[-2,2],"doors_z":[10,-10],"unload_spots":[[0,6],[0,0],[0,-6]]},"desk":{"x":5.4,"z":0,"yaw":90,"view_m":16},"crates":layout}
import os
json.dump(lay,open(os.path.join(os.path.dirname(out),'crate_layout.json'),'w'),indent=1)
from collections import Counter
print(len(pieces),'pieces ->',out); print(Counter(k for k,*_ in P))
