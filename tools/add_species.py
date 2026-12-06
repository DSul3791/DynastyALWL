"""Add one new animal species to every place the game needs it (the donkey's recipe, design/ANIMALS_BATCHES.md).

    python tools/add_species.py spec.json        (run from the project folder)

spec.json (one species):
{
  "kind": "chamois", "number": 23, "name": "Chamois",
  "copy": "deer",                         server row to start from (data/animals/animals.json)
  "row": {...},                           keys laid over the copy; a nested dict (defend, habitat) is merged, biomes/active/herd replaced; null removes a key
  "model": {...},                         the models.json row (scene, pack, clips, materials, length_m ...)
  "carcass_look": {...},                  data/animals/carcass.json look (len, width, coat ...)
  "carcass_items": "wild_sheep" or {...}, data/items/carcass.json species row, or the kind to copy it from (skipped when one is there)
  "season": "year round",                 data/items/seasons.json game note (skipped when one is there)
  "sign": {...} or "deer",                data/animals/animal_sign.json row, or the kind to copy (skipped when one is there)
  "step": ["deer", -13],                  a <kind>_step slot borrowing that animal's step clips at that level
  "stand_in": ["_make_deer(id)", 0.6],    the code-built body drawn until the model files are there, and its scale
  "progress": "| Kind | n | done | ... |"  its row for design/CREATURE_PROGRESS.md (added before the notes under the table)
  "taming": {"days": 8, "eats": [...]} or "why never",  data/animals/taming.json kinds row, or a never row with its reason
  "eyes": "big_herbivore",                its eyesight kind (animals.json senses.eyes.species); the copy's when left out
}
Run it again on a fresh copy of main to rebuild a branch after main moved (a merge that conflicts on these files: take
main's side of every conflicted file, then run this for each species the branch adds).
Each file is rewritten in its own style (tab JSON, or text insertion where the file is hand-formatted); run it once per species.
"""
import copy, json, os, re, sys

spec = json.load(open(sys.argv[1], encoding="utf8"))
kind, number = spec["kind"], int(spec["number"])


def load(p):
    return json.load(open(p, encoding="utf8"))


def save(p, d):
    open(p, "w", encoding="utf8", newline="\n").write(json.dumps(d, indent="\t", ensure_ascii=False) + "\n")


# Text insertion (6 Dec 2026): animals.json and models.json are hand-formatted (inline defend rows, one-line tables), so a whole-file
# json.dumps rewrote some 1,500 lines for one species. A new member is put in as text at the end of the object at `path` instead.
def _span(t, path):
    """(start, end) of the object at key path `path` in JSON text t: t[start] == '{', t[end] == its closing '}'."""
    i, depth, keys, stack = 0, 0, [], []
    pending = None
    while i < len(t):
        ch = t[i]
        if ch == '"':
            j = i + 1
            while t[j] != '"':
                j += 2 if t[j] == "\\" else 1
            s = json.loads(t[i:j + 1])
            k = j + 1
            while t[k] in " \t\r\n":
                k += 1
            if t[k] == ":":
                pending = s
            i = j + 1
            continue
        if ch in "{[":
            stack.append((pending if ch == "{" else None, i))
            pending = None
        elif ch in "}]":
            key, start = stack.pop()
            names = [k for k, _ in stack] + [key]
            if ch == "}" and names[1:] == list(path):
                return start, i
        elif ch == ",":
            pending = None
        i += 1
    raise KeyError(path)


def insert_member(p, path, key, value, inline=False):
    """Add "key": value as the last member of the object at `path` in file p, as text, in the file's tab style."""
    t = open(p, encoding="utf8").read()
    start, end = _span(t, path)
    indent = "\t" * (len(path) + 1)
    body = json.dumps(value, ensure_ascii=False) if inline else json.dumps(value, indent="\t", ensure_ascii=False).replace("\n", "\n" + indent)
    head = t[:end].rstrip()
    sep = "" if head.endswith("{") else ","
    t = head + sep + "\n" + indent + json.dumps(key) + ": " + body + "\n" + "\t" * len(path) + t[end:]
    json.loads(t)
    open(p, "w", encoding="utf8", newline="\n").write(t)


# Server row
A = "data/animals/animals.json"
a = load(A)
sp = a["species"]
already = kind in sp      # a rebuild after main moved: every step below skips what is already there
assert already or all(int(v.get("number", -1)) != number for v in sp.values() if isinstance(v, dict)), "number %d is taken" % number
assert not already or int(sp[kind].get("number", -1)) == number, kind + " is already a species with another number"
row = copy.deepcopy(sp[spec["copy"]]) if not already else sp[kind]
for k in ("note", "note_temperament", "model", "den"):
    row.pop(k, None)
row["number"] = number
row["name"] = spec["name"]
for k, v in ({} if already else spec.get("row", {})).items():
    if v is None:
        row.pop(k, None)
    elif isinstance(v, dict) and isinstance(row.get(k), dict) and k not in ("biomes", "active", "temperament"):
        row[k].update(v)
        for kk in [kk for kk, vv in v.items() if vv is None]:
            row[k].pop(kk)   # null inside a nested row removes that key (a sheep's strike: no attack clip yet)
    else:
        row[k] = v
# Reaction distances live in one table (reactions.notice_flee_safe_m, Dave 19 Nov 2026): the new species starts from its copy's row, and
# alert_m / spook_m / safe_m given in the spec's row go there, not into the species row.
table = a["reactions"]["notice_flee_safe_m"]
distances = list(table[spec["copy"]])
for i, k in enumerate(("alert_m", "spook_m", "safe_m")):
    if k in row:
        distances[i] = float(row.pop(k))
for k in ("alert_m", "spook_m", "safe_m"):
    row.pop(k, None)
if not already:
    insert_member(A, ["species"], kind, row)
if kind not in table:
    insert_member(A, ["reactions", "notice_flee_safe_m"], kind, distances, inline=True)
eyes = a["senses"]["eyes"]["species"]
if kind not in eyes and (spec.get("eyes") or spec["copy"] in eyes):
    insert_member(A, ["senses", "eyes", "species"], kind, spec.get("eyes") or eyes[spec["copy"]], inline=True)

# Model row
if "model" in spec:
    M = "data/animals/models.json"
    if kind not in load(M)["species"]:
        insert_member(M, ["species"], kind, spec["model"])

# Carcass look (hand-formatted: one line per species)
if "carcass_look" in spec:
    K = "data/animals/carcass.json"
    t = open(K, encoding="utf8").read()
    if '"%s":' % kind not in t:
        line = '\t\t"%s": %s' % (kind, json.dumps(spec["carcass_look"], ensure_ascii=False))
        t = t.replace('\t\t"bear": {', line + ',\n\t\t"bear": {', 1)
        json.loads(t)
        open(K, "w", encoding="utf8", newline="\n").write(t)

# Items: carcass parts, season
C = "data/items/carcass.json"
c = load(C)
if kind not in c["species"] and "carcass_items" in spec:
    src = spec["carcass_items"]
    insert_member(C, ["species"], kind, copy.deepcopy(c["species"][src]) if isinstance(src, str) else src)
S = "data/items/seasons.json"
s = load(S)
if kind not in s["game"]:
    s["game"][kind] = {"seasons": ["all"], "months": "all year", "note": spec.get("season", "year round")}
    save(S, s)

# Taming (R-ANIMAL-TAME-FEEDING: every kind is tamed by feeding, or listed under never with why)
T = "data/animals/taming.json"
tm = load(T)
if "taming" in spec and kind not in tm["kinds"] and kind not in tm["never"]:
    if isinstance(spec["taming"], str):
        insert_member(T, ["never"], kind, spec["taming"], inline=True)
    else:
        insert_member(T, ["kinds"], kind, spec["taming"])

# Sign
G = "data/animals/animal_sign.json"
g = load(G)
if kind not in g["species"] and "sign" in spec:
    src = spec["sign"]
    g["species"][kind] = copy.deepcopy(g["species"][src]) if isinstance(src, str) else src
    save(G, g)

# Step sound (hand-formatted)
if "step" in spec:
    P = "data/sound/batch1_slots.json"
    t = open(P, encoding="utf8").read()
    if '"%s_step"' % kind not in t:
        src, db = spec["step"]
        assert os.path.exists("assets/audio/batch1/%s_step_0.ogg" % src), "no recorded steps for %s: borrow deer, duck, fox, horse, moose or wolf" % src
        slot = ('  "%s_step": {\n   "group": "creature step",\n   "files": [\n    "res://assets/audio/batch1/%s_step_0.ogg",\n    "res://assets/audio/batch1/%s_step_1.ogg",\n    "res://assets/audio/batch1/%s_step_2.ogg"\n   ],\n   "loop": false,\n   "peak_db": %d,\n   "status": "filled",\n   "note": "borrowed from %s"\n  },\n' % (kind, src, src, src, db, src))
        t = t.replace('  "ladder_rung": {', slot + '  "ladder_rung": {', 1)
        json.loads(t)
        open(P, "w", encoding="utf8", newline="\n").write(t)

# Animal view: the kind's number, and a code-built stand-in
V = "src/client/animal_view.gd"
t = open(V, encoding="utf8").read()
if '%d: "%s"' % (number, kind) not in t:
    t, n = re.subn(r'(const KIND_OF_SPECIES := \{[^}]*)\}', lambda mm: mm.group(1) + ', %d: "%s"}' % (number, kind), t, count=1)
    assert n == 1
if "stand_in" in spec and ("\t\t%d:\n" % number) not in t:
    call, scale = spec["stand_in"]
    anchor = '\n\treturn null   # a species number with no model is not drawn'
    assert anchor in t
    block = '\t\t%d:\n\t\t\tvar %s: Node3D = %s      # stand-in until the model files are there\n\t\t\t%s.scale = Vector3.ONE * %s\n\t\t\treturn %s\n' % (number, kind, call, kind, scale, kind)
    head, tail = t.split(anchor, 1)
    head = head.rstrip("\n") + "\n" + block
    t = head + "\n" + anchor + tail
open(V, "w", encoding="utf8", newline="\n").write(t)

# The animal tests' newer-species lists keep their seeded counts
for f in ("test_animal_senses", "test_animals", "test_big_game", "test_flocks", "test_thieves", "test_wolves"):
    p = "src/worldgen/tools/%s.gd" % f
    t = open(p, encoding="utf8").read()
    if ('"%s"]' % kind) not in t and (', "%s",' % kind) not in t:
        t2, n = re.subn(r'("beaver"(?:, "[a-z_]+")*)\]', lambda mm: mm.group(1) + ', "%s"]' % kind, t, count=1)
        assert n == 1, p
    else:
        t2 = t
    open(p, "w", encoding="utf8", newline="\n").write(t2)

if "progress" in spec:
    P = "design/CREATURE_PROGRESS.md"
    t = open(P, encoding="utf8").read()
    if spec["progress"] not in t:
        lines = t.split("\n")
        last = max(i for i, l in enumerate(lines) if l.startswith("| ") and not l.startswith("| Creature") and not l.startswith("|---"))
        lines.insert(last + 1, spec["progress"])
        open(P, "w", encoding="utf8", newline="\n").write("\n".join(lines))

print("added", kind, number)
