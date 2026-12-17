"""Builds Trainers.lua for Professionator from a WoW Forever NPC database (positions on Forever's own maps) and a
zone name list.
usage: python3 trainers.py <npc database .lua> <zone names .lua> <out Trainers.lua>"""
import re, sys
s = open(sys.argv[1], encoding="utf-8").read()
zn = open(sys.argv[2], encoding="utf-8").read()
zones = {int(a): b for a, b in re.findall(r'\[(\d+)\] = "([^"]*)"', zn)}
PROF = {'Enchanter': 10, 'Alchemist': 4, 'Blacksmith': 2, 'Leatherworker': 3, 'Tailor': 8, 'Engineer': 9, 'Cook': 6,
        'Chef': 6, 'First Aid': 1, 'Physician': 1}
RANK = {'Apprentice': 1, 'Journeyman': 2, 'Expert': 3, 'Artisan': 4}
out = []
for line in s.splitlines():
    m = re.match(r"^\[(\d+)\] = \{'((?:[^'\\]|\\.)*)',", line)
    if not m:
        continue
    sub = re.search(r',("A"|"H"|"AH"|nil),"([^"]*)",(\d+)\},?$', line)
    if not sub:
        continue
    fac, subname, flags = sub.group(1).strip('"'), sub.group(2), int(sub.group(3))
    if not (flags & 16) or fac == 'nil':  # 16: trainer
        continue
    p = None
    for k, v in PROF.items():
        if subname.endswith(k) or (k in subname and 'Trainer' in subname):
            p = v
    if p is None or 'World ' in m.group(2):
        continue
    rk = 0
    for k, v in RANK.items():
        if subname.startswith(k):
            rk = v
    if rk == 0:
        rk = 2 if 'Trainer' in subname else 1
    sp = re.search(r"\{\[(\d+)\]=\{\{([\d.]+),([\d.]+)\}", line)
    if not sp:
        continue
    z, x, y = int(sp.group(1)), float(sp.group(2)), float(sp.group(3))
    name = m.group(2).replace("\\'", "'").replace('"', '\\"')
    out.append(f'  {{ {p}, {rk}, "{fac}", "{name}", "{subname}", "{zones.get(z, "?")}", {x}, {y} }},')
hdr = '''local ADDON, NS = ...

-- Professionator: the profession trainers of WoW Forever (made by tools/trainers.py). { profession, the highest rank it teaches (1
-- Apprentice, 2 Journeyman, 3 Expert, 4 Artisan), faction (A, H, AH), name, title, zone, x, y }
NS.TRAINERS = {
'''
open(sys.argv[3], 'w', encoding='utf-8', newline='\n').write(hdr + '\n'.join(out) + '\n}\n')
print(len(out), "trainers")
