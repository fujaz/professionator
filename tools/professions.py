#!/usr/bin/env python3
"""Professionator: every profession's ranks in WoW Forever - what each asks (skill, level, cost), who teaches it and where
they stand - in one list. Writes Professions.lua from the list below, with the trainers' positions on the Forever
client's maps from TrainersForever.lua (and, for book sellers / quest givers, the NPC positions given here).

usage: tools/professions.py <Professionator folder>"""
import os, re, sys

# ---- the list ---------------------------------------------------------------------------------------------------------
# rank: (name, skill cap, skill needed, character level needed, cost in copper)
CRAFT_RANKS = [("Apprentice", 75, 0, 0, 10), ("Journeyman", 150, 50, 10, 500), ("Expert", 225, 125, 20, 5000),
               ("Artisan", 300, 200, 35, 50000)]
SECONDARY_RANKS = [("Apprentice", 75, 0, 0, 100), ("Journeyman", 150, 50, 0, 500), ("Expert", 225, 125, 0, 10000),
                   ("Artisan", 300, 225, 35, 0)]

def names(s): return [n.strip() for n in s.split(",") if n.strip()]

PROFESSIONS = {
  2: ("Blacksmithing", CRAFT_RANKS, {
      1: names("Ug'thok, Thrag Stonehoof, Basil Frye, Dwukk, Gur'dok, Guillaume Sorouy, Angus Hammerhand, Aedi Thriceforged, Daeann Steelwind, Groum Stonebeard, Dane Lindgren, Alard Schmied, Delfrum Flintbeard, Tognus Flintfire, Smith Argus, Alphonse Dumas"),
      2: names("Snarl, Karn Stonehoof, James Van Brunt, Traugh, Angus Hammerhand, Daeann Steelwind, Rotgath Stonebeard, Therum Deepforge, Alard Schmied, Clarise Gnarltree"),
      3: names("Saru Steelfury, Bengus Deepforge, Alard Schmied"),
      4: names("Brikk Keencraft")}),
  3: ("Leatherworking", CRAFT_RANKS, {
      1: names("Kamari, Mak, Dan Golthas, Chaw Stronghide, Waldor, Shelene Rhobart, Emerii Tallgust, Indari Sunseam, Darianna, Gretta Finespindle, Randal Worth, Adele Fielder, Nadyia Maneweaver, Jarael"),
      2: names("Karolek, Tarn, Arthur Moore, Brawn, Krulmoo Fullmoon, Emerii Tallgust, Faldron, Fimble Finespindle, Simon Tanner, Aayndia Floralwind, Jarael"),
      3: names("Una, Telonis, Jarael"),
      4: names("Hahrana Ironhide, Drakk Stonehand")}),
  4: ("Alchemy", CRAFT_RANKS, {
      1: names("Whuut, Kray, Doctor Martin Felben, Miao'zan, Master Mycologist Shurome, Carolai Anise, Iaadaria Bitterwind, Nyassa Swiftdraught, Valiena Swiftgale, Milla Fairancora, Vosur Brakthel, Tel'Athir, Linzy Blackbolt, Alchemist Mallory, Ghak Healtouch, Cyndra Kindwhisper"),
      2: names("Yelmak, Bena Winterhoof, Doctor Marsh, Master Mycologist Shurome, Serge Hinott, Jaxin Chong, Sylvanna Forestmoon, Tally Berryfizz, Lilyssia Nightbreeze, Kylanna, Linzy Blackbolt, Alchemist Narett"),
      3: names("Doctor Herbert Halsey, Master Mycologist Shurome, Ainethil, Linzy Blackbolt"),
      4: names("Master Mycologist Shurome, Rogvar, Kylanna Windwhisper")}),
  8: ("Tailoring", CRAFT_RANKS, {
      1: names("Snang, Vhan, Victor Ward, Kil'hala, Bowen Brisboise, Othesia Evengale, Taleen Shimmerthread, Trianna, Uthrar Threx, Lawrence Schneider, Charles Worth, Grondal Moonbreeze, Eldrin, Melanori"),
      2: names("Magar, Tepa, Rhiannon Davis, Grarnik Goodstitch, Mahani, Othesia Evengale, Taleen Shimmerthread, Me'lynn, Jormund Stonebrow, Sellandus, Charles Worth, Melanori"),
      3: names("Josef Gregorian, Georgio Bolero, Charles Worth, Melanori"),
      4: names("Daryl Stack, Timothy Worthington")}),
  9: ("Engineering", CRAFT_RANKS, {
      1: names("Thund, Graham Van Talen, Mukdrak, Kaylaena Springwhisper, Twizwick Sprocketgrind, Tinkerwiz, Strange Hermit, Jemma Quikswitch, Sprite Jumpsprocket, Jenna Lemkenilli, Bronk Guzzlegear, Deek Fizzlebizz"),
      2: names("Nogg, Franklin Lloyd, Kaylaena Springwhisper, Trixie Quikswitch, Lilliam Sparkspindle, Finbus Geargrind"),
      3: names("Roxxik, Kaylaena Springwhisper, Springspindle Fizzlegear"),
      4: names("Kaylaena Springwhisper, Buzzek Bracketswing")}),
  10: ("Enchanting", CRAFT_RANKS, {
      1: names("Jhag, Mot Dawnstrider, Malcomb Wynn, Pa'zula, Vance Undergloom, Eaysaa Brightgust, Nasalanna Windsinger, Lalina Summermoon, Thonys Pillarstone, Betty Quin, Vanessa Sellers, Alanna Raveneye"),
      2: names("Godan, Teg Dawnstrider, Lavinia Crowe, Taladan, Gimble Thistlefuzz, Lucan Cordell, Vanessa Sellers, Xylinnia Starshine"),
      3: names("Hgarth, Vanessa Sellers, Kitta Firewind, Melanie Sable"),
      4: names("Annora")}),
  6: ("Cooking", SECONDARY_RANKS, {
      1: names("Zamja, Aska Mistrunner, Eunice Burch, Cook Torka, Pyall Silentstride, Gorg, Mudduk, Duhng, William Pickman, Nyalah Brightfire, Zerril Softbreeze, Alegorn, Daryl Riknussun, Stephen Ryback, Katherine Lee, Paige, Cook Ghilm, Gremlock Pilsnor, Tomas, Crystal Boughman, Zarrin"),
      2: "same as 1", 3: [], 4: []}),
  1: ("First Aid", SECONDARY_RANKS, {
      1: names("Arnok, Pand Stonebinder, Mary Edras, Rawrk, Vira Younghoof, Nurse Neela, Dannelor, Nissa Firestone, Shaina Fuller, Angelique Butler, Thamner Pol, Michelle Belle, Byancie, Fremal Doohickey, Melasa Fairmend, Naleeia Tattermend"),
      2: "same as 1", 3: [], 4: []}),
}

# a rank learned without a trainer: a book (and who sells it) or a quest (who gives it, what it takes)
# npc: (name, faction, zone, x, y, what) - positions on the Forever client's maps
BOOKS = {
  (6, 3): dict(item=16072, name="Expert Cookbook", cost=10000, npcs=[
      ("Shandrina", "A", "Ashenvale", 49.48, 67.09, "Expert Cookbook vendor, Silverwind Refuge"),
      ("Wulan", "H", "Desolace", 26.17, 69.65, "Expert Cookbook vendor, Shadowprey Village - top floor, eastern-most building")]),
  (1, 3): dict(item=16084, name="Expert First Aid - Under Wraps", cost=10000, npcs=[
      ("Deneb Walker", "A", "Arathi Highlands", 26.97, 58.83, "Expert First Aid book vendor, inside Stromgarde Keep"),
      ("Balai Lok'Wein", "H", "Dustwallow Marsh", 36.49, 30.36, "Expert First Aid book vendor, Brackenwall Village")]),
}
QUESTS = {
  (6, 4): dict(name="Clamlette Surprise", items=[(12207, 12), (7974, 10), (8932, 20)], npcs=[
      ("Dirge Quikcleave", "AH", "Tanaris", 52.63, 28.11, "quest giver, Gadgetzan inn")]),
  (1, 4): dict(name="Triage", items=[], teaches=True, npcs=[
      ("Doctor Gustaf VanHowzen", "A", "Dustwallow Marsh", 67.76, 48.97, "Triage quest giver, then bandage trainer"),
      ("Doctor Gregory Victor", "H", "Arathi Highlands", 73.41, 36.89, "Triage quest giver, then bandage trainer")]),
}

# trainers with something to know: place (where, when not on a map), dungeon, locked (cannot be spoken to yet), note
SPECIAL = {
  "Annora": dict(place="Uldaman (dungeon, Badlands)", dungeon=True),
  "Waldor": dict(place="Wailing Caverns (The Barrens)", dungeon=True),
  "Jarael": dict(place="Shen'dralas", locked=True, note="teaches only after a five-quest chain"),
  "Melanori": dict(place="Shen'dralas", locked=True, note="teaches only after a five-quest chain"),
  "Strange Hermit": dict(note="opens his trainer window after a short talk, every visit"),
}
TITLE = {1: "Journeyman", 2: "Expert", 3: "Artisan", 4: "Master"} # (a trainer's title: one rank above what they teach)
PROF_TITLE = {2: "Blacksmith", 3: "Leatherworker", 4: "Alchemist", 8: "Tailor", 9: "Engineer", 10: "Enchanter",
              6: "Cooking Trainer", 1: "First Aid Trainer"}

# ---- writing it ---------------------------------------------------------------------------------------------------------
root = sys.argv[1]
tf = open(os.path.join(root, "TrainersForever.lua"), encoding="utf-8").read()
npc = {}
for m in re.finditer(r'\[(\d+)\] = \{"((?:[^"\\]|\\.)*)",(\d+),"(\w*)",([-\d.]+|nil),([-\d.]+|nil)\}', tf):
    npc.setdefault(m.group(2), (int(m.group(1)), int(m.group(3)), m.group(4), m.group(5), m.group(6)))
tr = open(os.path.join(root, "Trainers.lua"), encoding="utf-8").read()
titles = {n: t for n, t in re.findall(r'\{ \d+, \d+, "\w*", "((?:[^"\\]|\\.)*)", "((?:[^"\\]|\\.)*)"', tr)}
zones = {n: z for n, z in re.findall(r'\{ \d+, \d+, "\w*", "((?:[^"\\]|\\.)*)", "(?:[^"\\]|\\.)*", "((?:[^"\\]|\\.)*)"', tr)}

def q(s): return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'
L = ["local ADDON, NS = ...", "",
     "-- Professionator: every profession's ranks in WoW Forever - what each asks, who teaches it, where they stand. Made",
     "-- by tools/professions.py from its list: change the list there and run it again, do not edit this file by hand.",
     "-- [profession] = { name, ranks = { [1..4] = { name, cap, skill, level, cost (copper), trainers = { npc, ... },",
     "--   book = { item, name, cost, npcs }, quest = { name, items = { { item, n } }, teaches, npcs } } },",
     "--   trainers = { [npc] = { name, title, faction, map, x, y, zone, place, dungeon, locked, note, ranks = { [rank] = true } } },",
     "--   npcs = { { name, faction, zone, x, y, what, rank } } (book sellers, quest givers) }",
     "NS.PROFESSIONS = {"]
missing = []
for p in [2, 3, 4, 8, 9, 10, 6, 1]:
    pname, ranks, lists = PROFESSIONS[p]
    tmap, rows = {}, []
    for k, (rn, cap, sk, lv, cost) in enumerate(ranks, 1):
        ids = []
        lst = lists[1] if lists.get(k) == "same as 1" else lists.get(k, [])
        for n in lst:
            if n not in npc: missing.append((pname, k, n)); continue
            i = npc[n][0]; ids.append(i)
            t = tmap.setdefault(i, {"name": n, "ranks": set()}); t["ranks"].add(k)
        extra = ""
        b = BOOKS.get((p, k))
        if b: extra += ", book = { item = %d, name = %s, cost = %d }" % (b["item"], q(b["name"]), b["cost"])
        qu = QUESTS.get((p, k))
        if qu:
            extra += ", quest = { name = %s, items = { %s }%s }" % (q(qu["name"]),
                ", ".join("{ %d, %d }" % it for it in qu["items"]), ", teaches = true" if qu.get("teaches") else "")
        rows.append('    [%d] = { name = %s, cap = %d, skill = %d, level = %d, cost = %d, trainers = { %s }%s },'
                    % (k, q(rn), cap, sk, lv, cost, ", ".join(map(str, ids)), extra))
    L.append("  [%d] = { name = %s," % (p, q(pname)))
    L.append("    ranks = {")
    L += ["  " + r for r in rows]
    L.append("    },")
    L.append("    trainers = {")
    for i, t in sorted(tmap.items(), key=lambda x: x[1]["name"]):
        n = t["name"]; _, m, fac, x, y = npc[n]
        sp = SPECIAL.get(n, {})
        top = max(t["ranks"])
        title = titles.get(n) or ((TITLE[top] + " " + PROF_TITLE[p]) if p not in (1, 6) else PROF_TITLE[p])
        f = ['name = %s' % q(n), 'title = %s' % q(title), 'faction = %s' % q(fac or "AH")]
        if m > 0 and x != "nil": f += ["map = %d" % m, "x = %s" % x, "y = %s" % y]
        if zones.get(n): f.append("zone = %s" % q(zones[n]))
        for key in ("place", "note"):
            if key in sp: f.append("%s = %s" % (key, q(sp[key])))
        for key in ("dungeon", "locked"):
            if sp.get(key): f.append("%s = true" % key)
        f.append("ranks = { %s }" % ", ".join("[%d] = true" % r for r in sorted(t["ranks"])))
        L.append("      [%d] = { %s }," % (i, ", ".join(f)))
    L.append("    },")
    npcs = []
    for (pp, k), d in list(BOOKS.items()) + list(QUESTS.items()):
        if pp == p:
            for (n, fac, z, x, y, what) in d["npcs"]:
                npcs.append('      { name = %s, faction = %s, zone = %s, x = %s, y = %s, what = %s, rank = %d },' % (q(n), q(fac), q(z), x, y, q(what), k))
    if npcs: L += ["    npcs = {"] + npcs + ["    },"]
    L.append("  },")
L.append("}")
open(os.path.join(root, "Professions.lua"), "w", encoding="utf-8").write("\n".join(L) + "\n")
print("missing", missing)
