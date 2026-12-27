# Shop (rustic), Town_Trades_Design.md sections 2 and 4 (Dave 22 Dec 2026: each trade gets a shop, the 2-storey office/apartment; the yard
# holds the stations, the smithy's outside under a roof). The "Office (rustic)" plan (8 x 8 m, 2 storeys) with a back door to the yard, the
# desk as the counter, 2 stock chests on the right wall, 2 straw beds upstairs; behind it a work shed (8 x 4 m: back wall, 3 pillars on the
# front, a flat roof of 8 ceilings, open front and ends, so a fire under it always vents). Type B: a 3 m open strip between the shop and the
# shed (plan 8 x 15 m; 2 m was inside a foundation's 2.5 m snap reach, so the shed's floor snapped onto the shop: Dave 27 Dec 2026, its back
# wall stood apart and its roof did not go on). Type C: an 8 m open yard (plan 8 x 20 m). No stations: each trade's stage adds its own.
# Front = +z (the road), anchor = the shop's front-left foundation. Writes data/npcs/plans/shop_b.json and shop_c.json.
import json, pathlib
B=dict(found=55,wall=16,doorway=57,window=61,door=276,stairs=99,ceiling=17,roof=18,gable=399,wall2=432,pillar4=80,
       fireplace=23,chair=42,table=43,chest=27,bed=46,lantern=107)
G=0.3; U=4.3; UF=4.42; T=8.3   # foundation top, upper wall foot, upstairs floor top, upper wall top

def plan(yard):
    P=[]
    def add(k,x,y,z,yaw): P.append((k,x,y,z,yaw))
    for x,z in [(-2,2),(2,2),(-2,-2),(2,-2)]: add('found',x,0,z,0)
    add('wall',-3,G,4,0); add('wall',-1,G,4,0); add('window',1,G,4,0); add('doorway',3,G,4,0)
    add('doorway',-3,G,-4,0)                                      # the back door to the yard, clear of the stairs (x -2..2)
    for x in (-1,1,3): add('wall',x,G,-4,0)
    for z in (3,1,-1,-3): add('wall',-4,G,z,90); add('wall',4,G,z,90)
    add('door',3,G,4,0); add('door',-3,G,-4,0)
    add('table',1.2,G,1.2,0); add('chair',1.2,G,0.45,180)        # the counter, the tradesperson's chair behind it
    add('chest',3.56,G,-2.0,270); add('chest',3.56,G,-3.0,270)  # shop stock S1, S2 on the right wall
    add('fireplace',-3.35,G,0,90)
    for x,z in [(-3,3),(-1,3),(1,3),(3,3),(-3,1),(3,1),(-3,-1),(3,-1),(-3,-3),(3,-3),(-1,1),(1,1),(-1,-1),(1,-1)]:
        add('ceiling',x,U,z,0)
    add('stairs',0,G,-3.5,270)
    for x in (-3,-1,1,3): add('window' if x == 1 else 'wall',x,U,4,0); add('wall',x,U,-4,0)
    for z in (3,1,-1,-3): add('wall',-4,U,z,90); add('wall',4,U,z,90)
    add('bed',-2.8,UF,3.3,0); add('bed',-2.8,UF,2.2,0)           # a couple (Dave 20 Dec 2026)
    add('table',3.2,UF,1.0,90); add('chair',2.35,UF,1.0,270)
    add('lantern',3.4,UF,2.2,0)
    add('chest',2.0,UF,3.56,180); add('chest',3.0,UF,3.56,180)
    for x in (-3,-1,1,3): add('roof',x,T+1,3,0); add('roof',x,T+1,-3,180)
    for x in (-3,-1,1,3): add('roof',x,T+3,1,0); add('roof',x,T+3,-1,180)
    for x in (-4,4): add('wall2',x,T,1,90); add('wall2',x,T,-1,90)
    for x in (-4,4):
        add('gable',x,T,3,270); add('gable',x,T,-3,90); add('gable',x,T+2,1,270); add('gable',x,T+2,-1,90)
    f=-4-yard; b=f-4                                              # the shed's front and back lines
    for x in (-2,2): add('found',x,0,f-2,0)
    for x in (-3,-1,1,3): add('wall',x,G,b,0)
    for x in (-4,0,4): add('pillar4',x,G,f,0)
    for z in (b+1,f-1):                                           # the back row on the wall first, then the front row on the pillars
        for x in (-3,-1,1,3): add('ceiling',x,U,z,0)
    ax,ay,az=P[0][1],P[0][2],P[0][3]
    return [{"bp":B[k],"dx":round(x-ax,2),"dy":round(y-ay,2),"dz":round(z-az,2),"yaw":float(yaw)} for k,x,y,z,yaw in P]

out=pathlib.Path(__file__).resolve().parent.parent/"data/npcs/plans"
for t,yard in (("b",3),("c",8)):
    pcs=plan(yard)
    (out/f"shop_{t}.json").write_text(json.dumps({"name":f"Shop (rustic), type {t.upper()}","pieces":pcs})+"\n")
    print(t, len(pcs))
