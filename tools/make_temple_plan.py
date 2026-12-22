# Temple (rustic), the town temple (DESIGN_IDEAS.md 8.11, TODO G6; thread pick of the look, open to Dave): a 12 x 8 m hall on 3 x 2
# Rustic foundations, a 12 x 4 m porch in front (pillars and a ceiling), a Roof 45 gable roof like the blacksmith shop's.
# Front = +z (toward the founding stone), anchor = the porch's front-left foundation. Two doorways with doors in the middle of the
# front wall, windows on every wall. Inside: Log Backed benches in 3 rows each side of a middle aisle, all facing the altar table at the
# back wall, standing lanterns by the altar and on the porch. The keeper stands behind the altar (town.json works.temple.work_at).
# Writes data/npcs/plans/temple.json (the town's plan format: {name, pieces: [{bp, dx, dy, dz, yaw}]}). Run from the repo root.
import json, sys
B = dict(found=55, wall=16, door_way=57, door=276, window=61, pillar4=80, roof45=18, gable45=399, wall22=432, ceiling=17,
         bench=355, table=43, lantern=107)
P = []
def add(k, x, y, z, yaw=0): P.append((k, x, y, z, yaw))
G = 0.3; U = 4.3   # foundation top, wall top
for z in (0, -4, -8):
    for x in (0, 4, 8): add('found', x, 0, z)
XS = (-1, 1, 3, 5, 7, 9)
for x, k in zip(XS, ('wall', 'window', 'door_way', 'door_way', 'window', 'wall')): add(k, x, G, -2)      # front
for x, k in zip(XS, ('wall', 'window', 'wall', 'wall', 'window', 'wall')): add(k, x, G, -10)             # back
for z, k in zip((-3, -5, -7, -9), ('wall', 'window', 'window', 'wall')):
    add(k, -2, G, z, 90); add(k, 10, G, z, 90)                                                           # the ends
add('door', 3, G, -2); add('door', 5, G, -2)
for x, z in ((-2, 2), (2, 2), (6, 2), (10, 2), (-2, -2), (10, -2), (-2, -10), (10, -10)): add('pillar4', x, G, z)
for z in (-1, 1):
    for x in XS: add('ceiling', x, U, z)                                                                  # the porch ceiling
for x in XS:                                                                                              # gable roof over the hall
    add('roof45', x, U + 1, -3, 0); add('roof45', x, U + 1, -9, 180)
    add('roof45', x, U + 3, -5, 0); add('roof45', x, U + 3, -7, 180)
for xe in (-2, 10):
    add('wall22', xe, U, -5, 90); add('wall22', xe, U, -7, 90)
    add('gable45', xe, U, -3, 270); add('gable45', xe, U, -9, 90)
    add('gable45', xe, U + 2, -5, 270); add('gable45', xe, U + 2, -7, 90)
for z in (-4.0, -5.4, -6.8):                                                                              # benches face the altar (yaw 0 faces -z)
    add('bench', 1.0, G, z); add('bench', 7.0, G, z)
add('table', 4, G, -8.4)                                                                                   # the altar
for x, z in ((1.0, -9.2), (7.0, -9.2), (-1.5, 1.5), (9.5, 1.5)): add('lantern', x, G, z)
pieces = [{"bp": B[k], "dx": x, "dy": y, "dz": z, "yaw": float(yaw)} for k, x, y, z, yaw in P]
out = sys.argv[1] if len(sys.argv) > 1 else 'data/npcs/plans/temple.json'
json.dump({"name": "Temple (rustic)", "pieces": pieces}, open(out, 'w'))
print(len(pieces), "pieces ->", out)
