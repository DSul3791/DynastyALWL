# Barn (rustic), trade stage T3e (Dave 22 Dec 2026: "the town will build their houses, barns and fences for them. this is all calculated into
# the price of the lease"). 12 x 8 m, one storey (4 m walls): the Rustic barn doorway and doors on the front, a window each side, 2 chests on
# the back wall (the farmer's store). The roof as the Shop (rustic) plan (make_shop_plan.py): 45 degree, ridge along x, gables at both ends.
# Front = +z, anchor = the front-left foundation. Writes data/npcs/plans/barn.json.
import json, pathlib
B=dict(found=55,wall=16,window=61,barn_doorway=512,barn_door=513,roof=18,gable=399,wall2=432,chest=27)
G=0.3; T=4.3   # foundation top, wall top

def plan():
    P=[]
    def add(k,x,y,z,yaw): P.append((k,x,y,z,yaw))
    for x in (-4,0,4):
        for z in (2,-2): add('found',x,0,z,0)
    for x in (-5,-3,3,5): add('wall',x,G,4,0)
    add('barn_doorway',0,G,4,0); add('barn_door',0,G,4,0)
    for x in (-5,-3,-1,1,3,5): add('wall',x,G,-4,0)
    for x in (-6,6):
        for z in (3,1,-1,-3): add('window' if z == 1 else 'wall',x,G,z,90)
    add('chest',-4.5,G,-3.56,0); add('chest',-3.5,G,-3.56,0)
    for x in (-5,-3,-1,1,3,5): add('roof',x,T+1,3,0); add('roof',x,T+1,-3,180)
    for x in (-5,-3,-1,1,3,5): add('roof',x,T+3,1,0); add('roof',x,T+3,-1,180)
    for x in (-6,6): add('wall2',x,T,1,90); add('wall2',x,T,-1,90)
    for x in (-6,6):
        add('gable',x,T,3,270); add('gable',x,T,-3,90); add('gable',x,T+2,1,270); add('gable',x,T+2,-1,90)
    ax,ay,az=P[0][1],P[0][2],P[0][3]
    return [{"bp":B[k],"dx":round(x-ax,2),"dy":round(y-ay,2),"dz":round(z-az,2),"yaw":float(yaw)} for k,x,y,z,yaw in P]

out=pathlib.Path(__file__).resolve().parent.parent/"data/npcs/plans/barn.json"
pcs=plan()
out.write_text(json.dumps({"name":"Barn (rustic)","pieces":pcs})+"\n")
print(len(pcs))
