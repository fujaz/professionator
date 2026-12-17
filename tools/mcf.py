#!/usr/bin/env python3
"""Professionator: WoW Forever data (Forever client 1.60.1 - recipes, levels, reagents, items, trainers).
Writes Data.lua and TrainersForever.lua.

usage: tools/mcf.py <source data folder> <Professionator folder>"""
import re, sys, os

src, out = sys.argv[1], sys.argv[2]
read = lambda p: open(os.path.join(src, p), encoding="utf-8").read()

SKILL = {129: 1, 164: 2, 165: 3, 171: 4, 185: 6, 197: 8, 202: 9, 333: 10}
NAMES = {1: "FirstAid", 2: "Blacksmithing", 3: "Leatherworking", 4: "Alchemy", 6: "Cooking", 8: "Tailoring",
         9: "Engineering", 10: "Enchanting"}

def table(text, name):
    """the body of `ns.<name> = { ... }` (top level, balanced braces)"""
    i = text.index("ns.%s = {" % name) + len("ns.%s = " % name)
    depth = 0
    for j in range(i, len(text)):
        if text[j] == "{": depth += 1
        elif text[j] == "}":
            depth -= 1
            if depth == 0: return text[i + 1:j]
    raise ValueError(name)

def nums(s): return [int(x) for x in re.findall(r"-?\d+", s)]

# recipes: [skill]={ [spell]={req, yellow, grey, reqEstimated, item, count, recipeItem, flags, {reagents}, category}, ...}
rec_text = read("Data/Recipes.lua")
build = re.search(r'BUILD_DATA = "([^"]+)"', rec_text).group(1)
body = table(rec_text, "Recipes")
recipes = {}
for m in re.finditer(r"^\[(\d+)\]=\{\n(.*?)^\},?$", body, re.S | re.M):
    skill = int(m.group(1))
    if skill not in SKILL: continue
    for line in m.group(2).splitlines():
        lm = re.match(r"\[(\d+)\]=\{([-\d,]+),\{([-\d,]*)\},?(-?\d*)\},?$", line.strip())
        if not lm: continue
        sid = int(lm.group(1))
        f = nums(lm.group(2))
        recipes[sid] = dict(p=SKILL[skill], req=f[0], y=f[1], g=f[2], est=f[3], item=f[4], made=f[5], ritem=f[6],
                            flags=f[7], reg=nums(lm.group(3)))

# sources: [spell]={r=, s="TVDQOC", c=, i=, b=1, ...}
srcs = {}
for m in re.finditer(r"^\[(\d+)\]=\{(.*)\},?$", table(read("Data/Sources.lua"), "Sources"), re.M):
    t = m.group(2)
    d = {}
    for k in ("r", "c", "i", "b", "l"):
        km = re.search(r"(?:^|,)%s=(\d+)" % k, t)
        if km: d[k] = int(km.group(1))
    sm = re.search(r'(?:^|,)s="([A-Z]*)"', t)
    d["s"] = sm.group(1) if sm else ""
    srcs[int(m.group(1))] = d

# items: [id]={sell, buy, soldByVendor, quality, icon, bop}
items = {}
for m in re.finditer(r"^\[(\d+)\]=\{([-\d,]+)\},?$", table(read("Data/Items.lua"), "Items"), re.M):
    items[int(m.group(1))] = nums(m.group(2))

# trainers: NPCs, who teaches what, who teaches each rank; area -> uiMap
tt = read("Data/TrainerTeach.lua")
npcs = {}
for m in re.finditer(r'^\[(\d+)\]=\{"((?:[^"\\]|\\.)*)",(\d+),"([AH]*)",([-\d.]+|nil),([-\d.]+|nil)', table(tt, "TrainerNPC"), re.M):
    npcs[int(m.group(1))] = (m.group(2), int(m.group(3)), m.group(4), m.group(5), m.group(6))
taught = {int(m.group(1)): nums(m.group(2)) for m in re.finditer(r"^\[(\d+)\]=\{([\d,]*)\}", table(tt, "TaughtBy"), re.M)}
ranks = {}
for m in re.finditer(r"^\[(\d+)\]=\{(.*)\},?$", table(tt, "RankTrainers"), re.M):
    skill = int(m.group(1))
    if skill in SKILL:
        ranks[SKILL[skill]] = {int(r): nums(ids) for r, ids in re.findall(r"\[(\d)\]=\{([\d,]*)\}", m.group(2))}
areamap = {int(a): int(b) for a, b in re.findall(r"^\[(\d+)\]=(\d+)", table(read("Data/Sources.lua"), "AreaMap"), re.M)}

# the client's "sold by a vendor" flag is set for far more than vendors really stock (leather, herbs, dust, crafted
# parts - limited or odd vendors): only the trade supplies, drinks and spices that vendors do sell count
TRADE_SUPPLIES = {
    159, 1179, 2320, 2321, 2324, 2325, 2596, 2604, 2605, 2665, 2678, 2692, 2880, 2894, 3371, 3372, 3466, 3713, 4289,
    4291, 4340, 4341, 4342, 4399, 4400, 4470, 6217, 6260, 6261, 6530, 8343, 8925, 10290, 10647, 10648, 11291, 14341,
    17034, 17035, 18256, 247786,
    1205, 1645, 1708, 2594, 2723, 4536, 8766, 17194, 17196, 18567, 16583,
}

# ---- Data.lua ------------------------------------------------------------------------------------------------------
L = []
w = L.append
w("local ADDON, NS = ...")
w("")
w("-- Professionator: WoW Forever's recipes, from the Forever client (build %s) - made by tools/mcf.py." % build)
w("-- Do not edit by hand: run the tool again.")
w("-- [spellID] = { profession, created item (0: an enchant), skill to learn, yellow from, grey from,")
w("--   { reagent item, count, ... }, units made, recipe item (0: a trainer teaches it, or it comes with the profession) }")
w("-- green starts halfway between yellow and grey.")
w("NS.DATA_BUILD = %r" % build)
w("NS.PROFS = {")
for p in sorted(NAMES): w('  [%d] = "%s",' % (p, NAMES[p]))
w("}")
w("NS.RECIPES = {")
src_out, fee_out, season_out, new_out, est_out, bound = {}, {}, [], [], [], set()
for sid in sorted(recipes):
    r = recipes[sid]
    s = srcs.get(sid, {})
    kinds = s.get("s", "")
    # the client's skill to learn, unless the client data only estimated it (then the source's)
    req = r["req"] if r["est"] != 1 else (s.get("r") or r["req"])
    ritem = r["ritem"] or s.get("i", 0)
    auto = r["flags"] & 4 != 0
    trainer = "T" in kinds or sid in taught
    if auto: kinds = kinds + "A"
    # taught by a trainer (or with the profession): no recipe item to buy
    item_for_list = 0 if (trainer or auto or not ritem) else ritem
    w("  [%d] = {%d,%d,%d,%d,%d,{%s},%d,%d}," % (sid, r["p"], r["item"], req, max(req, r["y"]), max(r["y"], r["g"]),
        ",".join(map(str, r["reg"])), r["made"], item_for_list))
    if not kinds and not ritem: kinds = "?"
    elif not kinds and ritem: kinds = "I"
    src_out[sid] = kinds
    if "c" in s: fee_out[sid] = s["c"]
    if r["flags"] & 1: season_out.append(sid)
    if r["flags"] & 2: new_out.append(sid)
    if r["est"] == 1 and not s.get("r"): est_out.append(sid)
    if ritem and (s.get("b") or (items.get(ritem) and items[ritem][5] == 1)): bound.add(ritem)
w("}")
w("-- how each recipe is learned: T trainer, V vendor, D drop, Q quest, O world object, C crafted, A comes with the")
w("-- profession, I a recipe item (source unknown), ? unknown")
w("NS.RECIPE_SRC = {")
for sid in sorted(src_out): w('  [%d] = "%s",' % (sid, src_out[sid]))
w("}")
w("-- trainer fees (copper)")
w("NS.TRAINER_FEES = {")
for sid in sorted(fee_out): w("  [%d] = %d," % (sid, fee_out[sid]))
w("}")
w("-- seasonal recipes (not always to be had), new in Forever, skill to learn only estimated")
w("NS.SEASONAL = {" + ",".join("[%d]=true" % s for s in season_out) + "}")
w("NS.FOREVER_ONLY = {" + ",".join("[%d]=true" % s for s in new_out) + "}")
w("NS.REQ_ESTIMATED = {" + ",".join("[%d]=true" % s for s in est_out) + "}")
w("-- recipe items that bind when picked up: never on the auction house")
w("NS.BOUND_RECIPE = {" + ",".join("[%d]=true" % i for i in sorted(bound)) + "}")
# vendor prices of everything a recipe uses
used = set()
for r in recipes.values():
    for i in range(0, len(r["reg"]), 2): used.add(r["reg"][i])
w("-- what vendors ask (copper), for the reagents vendors sell - from the client's item data")
w("NS.VENDOR_FOREVER = {")
for i in sorted(used):
    it = items.get(i)
    if it and it[2] == 1 and it[1] > 0 and i in TRADE_SUPPLIES: w("  [%d] = %d," % (i, it[1]))
w("}")
open(os.path.join(out, "Data.lua"), "w", encoding="utf-8").write("\n".join(L) + "\n")

# ---- TrainersForever.lua --------------------------------------------------------------------------------------------
L = []
w = L.append
w("local ADDON, NS = ...")
w("")
w("-- Professionator: who teaches what on WoW Forever - made by")
w("-- tools/mcf.py. Do not edit by hand.")
w("-- [npc] = { name, uiMap, faction (A / H / \"\" both), x, y (0-100) }")
w("NS.TRAINER_NPC = {")
for i in sorted(npcs):
    name, area, fac, x, y = npcs[i]
    um = areamap.get(area, 0)
    w('  [%d] = {"%s",%d,"%s",%s,%s},' % (i, name, um, fac, x if x != "nil" else "nil", y if y != "nil" else "nil"))
w("}")
w("-- [spell] = { npc, ... }: the trainers who teach it")
w("NS.TAUGHT_BY = {")
for sid in sorted(taught):
    if sid in recipes: w("  [%d] = {%s}," % (sid, ",".join(map(str, taught[sid]))))
w("}")
w("-- [profession] = { [rank 1-4] = { npc, ... } }: who teaches each rank (none: a book or a quest)")
w("NS.RANK_TRAINERS = {")
for p in sorted(ranks):
    w("  [%d] = {%s}," % (p, ",".join("[%d]={%s}" % (r, ",".join(map(str, ids))) for r, ids in sorted(ranks[p].items()))))
w("}")
open(os.path.join(out, "TrainersForever.lua"), "w", encoding="utf-8").write("\n".join(L) + "\n")

print("build", build, "recipes", len(recipes), "sources", len(srcs), "items", len(items), "npcs", len(npcs),
      "taught", len(taught), "seasonal", len(season_out), "forever-only", len(new_out), "bound", len(bound))
