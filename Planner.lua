local ADDON, NS = ...

-- Professionator: the plan. For each profession, from the character's skill to the target (150 or 300), which recipe
-- to craft at each skill point and how many times; then one shopping list for every profession that is ticked.
--
-- The chance a craft gives a point (the classic rule): orange (below "yellow") always; from yellow to grey it falls in a
-- straight line, (grey - skill) / (grey - yellow); grey never. So a point at skill s takes 1 / chance crafts on average.
-- A point costs (what one craft's reagents cost + the time a craft is worth, "Time/craft") / chance. Each point is
-- independent, so the cheapest plan takes the cheapest recipe at every point; runs of 1-2 points are then folded into
-- their neighbours (less switching) when that costs at most 25 % more for those points.
--
-- Recipes: those the character knows, those the trainer teaches (once that profession's trainer was opened: only what
-- it listed), and those taught by a recipe item (pattern, plans ...) that is on the auction house or at a vendor whose
-- price we saw - such a recipe is bought only when the points it makes cheaper save more than it costs.
--
-- Reagent prices: a vendor's when a vendor sells it, else the auction house's for the quantity the whole plan needs (the
-- cheapest auctions first), else crafting it with this profession (Bolt of Linen Cloth, Rough Blasting Powder ...) when
-- that is cheaper. An item with none of these has no price: recipes that need it are left out.

local GAP = 1e9      -- a point without any recipe
local TRIP = 1e7     -- "Avoid trainer trips": what a trainer recipe counts as costing (1000g - more than any saving, less than a gap)
local MIN_RUN, FOLD_COST = 3, 1.25

-- the ranks, from NS.PROFESSIONS (Professions.lua) ----------------------------------------------------------------------
function NS.RankOf(p, k) local d = NS.PROFESSIONS[p]; return d and d.ranks[k] end
-- the rank-ups of a profession, in order: { at = the cap you reach before it, k, name, skill, level, book, quest }
local stepsCache = {}
function NS.RankSteps(p)
  if stepsCache[p] then return stepsCache[p] end
  local out, d = {}, NS.PROFESSIONS[p]
  for k = 2, 4 do
    local rk, prev = d and d.ranks[k], d and d.ranks[k - 1]
    if rk and prev then
      out[#out + 1] = { at = prev.cap, k = k, name = rk.name, skill = rk.skill, level = rk.level, book = rk.book, quest = rk.quest }
    end
  end
  stepsCache[p] = out
  return out
end
-- the rank that opens skill past cap (75 -> 2); the rank a recipe learned at a skill belongs to
function NS.RankForCap(cap)
  local d = NS.PROFESSIONS[8] -- (the caps are the same for every profession)
  for k, rk in ipairs(d.ranks) do if cap < rk.cap then return k end end
  return #d.ranks
end
function NS.RankForSkill(p, s)
  local d = NS.PROFESSIONS[p]
  if not d then return 1 end
  for k, rk in ipairs(d.ranks) do if s < rk.cap then return k end end
  return #d.ranks
end
-- the caps where a step ends (a rank to learn there): every rank's cap but the last
local CAPS = {}
for k, rk in ipairs(NS.PROFESSIONS[8].ranks) do if k < #NS.PROFESSIONS[8].ranks then CAPS[rk.cap] = true end end
function NS.RankLevel(p, cap)
  for _, st in ipairs(NS.RankSteps(p)) do if st.at == cap then return math.max(1, st.level) end end
  return 1
end
-- the highest skill this character's level allows (the ranks it can learn)
function NS.LevelCap(p)
  local d, lvl = NS.PROFESSIONS[p], NS.Level()
  local cap = d and d.ranks[1].cap or 75
  for _, st in ipairs(NS.RankSteps(p)) do if lvl >= st.level then cap = NS.RankOf(p, st.k).cap end end
  return cap
end
-- how a rank is had when it is not at a trainer: the book, the quest (its items: on the Shopping list)
local function rankHow(p, st)
  if st.book then return "the " .. st.book.name .. " book" end
  if st.quest then
    local items = {}
    for _, it in ipairs(st.quest.items or {}) do items[#items + 1] = it[2] .. " " .. (NS.ItemName(it[1]) or ("item " .. it[1])) end
    return "the " .. st.quest.name .. " quest" .. (#items > 0 and (" - bring " .. table.concat(items, ", ") .. ": on the Shopping list") or "")
  end
end

-- the lookups the rest reads, built once from NS.PROFESSIONS: who teaches each rank (NS.RANK_TRAINERS), the rank books
-- and quests (NS.RANK_BOOKS, NS.RANK_QUESTS: { cap it lifts, ... }), their sellers and givers (NS.RANK_NPCS); and a
-- trainer recipe is only pointed to trainers who teach its rank or a higher one (the others come off NS.TAUGHT_BY)
do
  NS.RANK_TRAINERS, NS.RANK_BOOKS, NS.RANK_QUESTS, NS.RANK_NPCS = {}, {}, {}, {}
  local top = {}
  for p, d in pairs(NS.PROFESSIONS) do
    NS.RANK_TRAINERS[p], top[p] = {}, {}
    for k, rk in pairs(d.ranks) do
      local ids = {}
      for _, id in ipairs(rk.trainers) do
        local t = d.trainers[id]
        if t and not t.locked then
          ids[#ids + 1] = id
          if (top[p][id] or 0) < k then top[p][id] = k end
        elseif t then top[p][id] = 0 end
      end
      NS.RANK_TRAINERS[p][k] = ids
      local prev = d.ranks[k - 1]
      if rk.book and prev then NS.RANK_BOOKS[p] = { item = rk.book.item, cap = prev.cap, name = rk.book.name } end
      if rk.quest and prev then NS.RANK_QUESTS[p] = { cap = prev.cap, name = rk.quest.name, items = rk.quest.items, teaches = rk.quest.teaches } end
    end
    for _, n in ipairs(d.npcs or {}) do
      local prev = d.ranks[n.rank - 1]
      NS.RANK_NPCS[#NS.RANK_NPCS + 1] = { p, prev and prev.cap or 0, n.faction, n.name, n.what, n.zone, n.x, n.y }
    end
  end
  if NS.TAUGHT_BY and NS.RECIPES then
    for sid, ids in pairs(NS.TAUGHT_BY) do
      local rec = NS.RECIPES[sid]
      local t = rec and top[rec[1]]
      if t then
        local tier = NS.RankForSkill(rec[1], rec[3] or 0)
        local keep = {}
        for _, id in ipairs(ids) do
          if (t[id] or 4) >= tier then keep[#keep + 1] = id end -- (one not in the profession's list: kept)
        end
        if #keep > 0 and #keep < #ids then NS.TAUGHT_BY[sid] = keep end
      end
    end
  end
end

-- a recipe as the plan sees it: { profession, item, learn, yellow, grey, reagents, made, recipe item, k = skill points a
-- craft gives } - yellow and grey as the profession window showed them (db.fix), k as it said or a craft showed (db.gain)
-- yellow and grey fitted to the colors the profession window showed (db.obs): the data's span (grey - yellow) is kept
-- and the whole range shifted as little as possible so that every color seen falls where it belongs (orange below
-- yellow, yellow in the first half, green in the second, grey from grey on). Colors that cannot all fit: the latest
-- skill's color only.
local function fit(r, obs)
  local y0, w = r[4], math.max(1, r[5] - r[4])
  local function range(s, col)
    local h = math.floor(w / 2)
    if col == "orange" then return s + 1, math.huge end         -- y > s
    if col == "yellow" then return s - h + 1, s end              -- y <= s < y + h
    if col == "green" then return s - w + 1, s - h end           -- y + h <= s < y + w
    if col == "grey" then return -math.huge, s - w end           -- y + w <= s
  end
  local lo, hi, best, bestS = -math.huge, math.huge, nil, -1
  for s, col in pairs(obs) do
    local a, b = range(s, col)
    if a then lo, hi = math.max(lo, a), math.min(hi, b) end
    if s > bestS then best, bestS = col, s end
  end
  if lo > hi then lo, hi = range(bestS, best) end
  local y = math.min(hi, math.max(lo, y0))
  if y == y0 then return nil end
  return y, y + w
end

-- camp stations: WoW Forever's crafting stations that a player places at a campsite, not found in the world (Sewing
-- Machine, Tanning Rack, Loom, ...). A recipe that needs one is not planned - the game reports what a recipe needs
-- when its profession window is open (db.reqs).
NS.CAMP_STATIONS = {
  ["Tanning Rack"] = true, ["Sewing Machine"] = true, ["Spinning Wheel"] = true, ["Loom"] = true,
  ["Master Forge"] = true, ["Arcane Forge"] = true, ["Anarchist's Workbench"] = true, ["Molten Foundry"] = true,
  ["Iron Oven"] = true, ["Alchemy Lab"] = true, ["Trapper's Workbench"] = true, ["Seed Hybridizer"] = true,
}
function NS.CampStation(sid)
  local r = NS.db and NS.db.reqs and NS.db.reqs[sid]
  if not r then return nil end
  for _, name in ipairs(r) do if NS.CAMP_STATIONS[name] then return name end end
end

-- what a recipe item's tooltip says you lack, besides skill and level: "Requires Tribal Leatherworking" and the like
-- (specializations: the game shows them in red when you do not have them). nil: nothing in the way (or not known yet)
local blockCache = {}
function NS.RecipeItemBlock(item)
  if not item or item == 0 then return nil end
  local c = blockCache[item]
  if c ~= nil then return c or nil end
  local TI = C_TooltipInfo
  if not (TI and TI.GetItemByID) then return nil end
  local ok, data = pcall(TI.GetItemByID, item)
  if not ok or type(data) ~= "table" or not data.lines then return nil end -- (not loaded yet: ask again later)
  local found = false
  for _, line in ipairs(data.lines) do
    local txt, col = line.leftText, line.leftColor
    if type(txt) == "string" and col and col.r and col.r > 0.9 and col.g < 0.3 and col.b < 0.3
        and txt:find("^Requires ") and not txt:find("%(%d+%)") and not txt:find("^Requires Level") then
      found = txt
      break
    end
  end
  blockCache[item] = found
  return found or nil
end
function NS.ResetItemBlocks() blockCache = {} end

-- a recipe's levels: Forever's data (Data.lua, from the client), corrected by the colors its profession window has
-- shown (db.obs) - and how many points a craft gives (db.gain)
function NS.Eff(sid)
  local r, db = NS.RECIPES[sid], NS.db
  local k = db and db.gain[sid] or (NS.GAIN and NS.GAIN[sid]) or 1
  local y, g
  if db and db.obs[sid] then y, g = fit(r, db.obs[sid]) end
  if not y and k == 1 then return r end
  return { r[1], r[2], r[3], y or r[4], g or r[5], r[6], r[7], r[8], k = k, fitted = y ~= nil }
end

-- the tools a recipe needs (item IDs): as its profession window listed them, else a guess - enchants by the skill they
-- are learned at (a rod per tier), blacksmithing the hammer; engineering only once its window was read
-- (Copper up to 155, Silver from 100, Golden 155-200, Truesilver 200-290, Arcanite)
local ROD_TIERS = { { 0, 6218 }, { 100, 6339 }, { 155, 11130 }, { 200, 11145 }, { 290, 16207 } }
local toolByName
function NS.ToolsFor(sid)
  local r, db = NS.RECIPES[sid], NS.db
  local names = db and db.tools[sid]
  if names then
    if not toolByName then
      toolByName = {}
      for id, t in pairs(NS.TOOLS) do toolByName[t.name] = id end
    end
    for id in pairs(NS.TOOLS) do local n = NS.ItemName(id); if n then toolByName[n] = id end end
    local out = {}
    for _, n in ipairs(names) do if toolByName[n] then out[#out + 1] = toolByName[n] end end
    return out, true
  end
  if r[1] == 10 and r[2] == 0 then
    local rod
    for _, t in ipairs(ROD_TIERS) do if r[3] >= t[1] then rod = t[2] end end
    return { rod }, false
  end
  if r[1] == 2 then return { 5956 }, false end
  return {}, false
end

function NS.Chance(r, s)
  local lo, y, g = r[3], r[4], r[5]
  if s < lo then return nil end
  if s >= g then return 0 end
  if s < y or g <= y then return 1 end
  return (g - s) / (g - y)
end

function NS.Color(r, s)
  local y, g = r[4], r[5]
  if s < y then return "orange" end
  if s >= g then return "grey" end
  if s < (y + g) / 2 then return "yellow" end
  return "green"
end
NS.COLOR_HEX = { orange = "|cffff8040", yellow = "|cffffff00", green = "|cff40bf40", grey = "|cff808080" }

-- prices ---------------------------------------------------------------------------------------------------------------
-- ctx: { hint = { [item] = units the plan needs }, unit = memo, craftOf = memo, p = profession }
local unitPrice

local function recipeAvailable(sid, ctx)
  local db, r = NS.db, NS.RECIPES[sid]
  local c = NS.Me()
  -- needs a camp station (Sewing Machine, Tanning Rack, ...): left out, learned or not
  if NS.CampStation(sid) then return false end
  if NS.Knows(sid) then return true, 0 end
  -- seasonal recipes (Forever events): only once learned
  if NS.SEASONAL and NS.SEASONAL[sid] then return false end
  if r[8] == 0 then
    -- no recipe item: a trainer teaches it, or it comes with the profession - else (a quest, unknown) not to be had
    -- taught by an ordinary trainer on Forever (TrainersForever.lua), or seen at one of yours. A recipe only a special
    -- trainer teaches - a specialization's (Goblin / Gnomish engineering, Armorsmith, Weaponsmith, Dragonscale /
    -- Elemental / Tribal leatherworking) - is not: those need the specialization
    local src = NS.RECIPE_SRC and NS.RECIPE_SRC[sid] or "T"
    local taught = (NS.TAUGHT_BY and NS.TAUGHT_BY[sid]) or db.trainer[sid] or (not NS.TAUGHT_BY and src:find("T"))
    if src:find("A") and not taught then return true, 0, "trainer" end -- (comes with the profession rank)
    if not taught then return false end
    if db.trainerSeen[r[1]] and not db.trainer[sid] then return false end
    -- not learned yet: the trainer's fee (as its window said, else an estimate) - a known recipe is kept unless
    -- learning this one saves more than the fee
    return true, NS.TrainerFee(sid), "trainer"
  end
  -- a recipe item (pattern, plans, formula ...) already in your bags or bank: free (use it to learn the recipe)
  -- a recipe item with a requirement your character does not meet, beyond skill and level - a specialization
  -- ("Requires Tribal Leatherworking"): never
  if NS.RecipeItemBlock and NS.RecipeItemBlock(r[8]) then return false end
  -- a recipe item your character is too low to use (its own "Requires Level"): not yet
  local minLevel = select(5, NS.GetItemInfo(r[8]))
  if minLevel and UnitLevel and minLevel > (UnitLevel("player") or 0) then return false end
  if NS.Have(r[8]) > 0 then return true, 1, "owned" end
  -- bound when picked up: never on the auction house
  if NS.BOUND_RECIPE and NS.BOUND_RECIPE[r[8]] then return false end
  -- else only one on the auction house counts (vendor recipes are left out)
  local ah = NS.AHCost(r[8], 1)
  if ah then return true, ah, "ah" end
  return false
end
NS.RecipeAvailable = recipeAvailable

-- a trainer's fee for a recipe: read at the trainer (db.trainerCost), else about 0.6 x skill^2 copper (1g at 130)
function NS.TrainerFee(sid)
  local db, r = NS.db, NS.RECIPES[sid]
  local f = db and db.trainerCost and db.trainerCost[sid]
  if f then return math.max(1, f) end
  f = NS.TRAINER_FEES and NS.TRAINER_FEES[sid]
  if f then return math.max(1, f) end
  return math.max(10, math.floor(0.6 * r[3] * r[3]))
end

-- crafting an intermediate (a reagent this profession makes with a recipe it has for free): the unit cost
local function craftPrice(id, ctx, depth)
  local list = NS.byItem[id]
  if not list or depth > 3 then return nil end
  local best, bestSid, bestT = nil, nil, 0
  for _, sid in ipairs(list) do
    local r = NS.RECIPES[sid]
    if r[1] == ctx.p and r[3] <= ctx.to then
      local ok, price, src = recipeAvailable(sid, ctx)
      if ok and (price == 0 or src == "trainer") then
        local cost, reg = 0, NS.Reagents(sid)
        for i = 1, #reg, 2 do
          local u = unitPrice(reg[i], ctx, depth + 1)
          if not u then cost = nil; break end
          cost = cost + u * reg[i + 1]
        end
        if cost then
          local made = math.max(1, NS.Made(sid))
          cost = cost / made
          -- (the time it takes counts in the choice: a craft each - db.speed - but not in the gold it costs)
          local tp = (NS.db.speed or 0) / made
          if not best or cost + tp < best + bestT then best, bestSid, bestT = cost, sid, tp end
        end
      end
    end
  end
  return best, bestSid, bestT
end

-- one unit of an item: its price and where it comes from ("vendor", "ah", "craft"); nil: no price
unitPrice = function(id, ctx, depth)
  depth = depth or 0
  local memo = ctx.unit[id]
  if memo then return memo[1], memo[2], memo[3] end
  ctx.unit[id] = { nil } -- (a loop through crafts: no price)
  local best, src, via
  local n = math.max(1, math.ceil(ctx.hint[id] or 20))
  -- what is in the bags and bank costs nothing ("Count bags + bank"): only the rest is paid for, spread over all n
  local have = (NS.db.useOwned and not ctx.full and NS.Have(id)) or 0
  local pay = math.max(0, n - have)
  local v = NS.VendorPrice(id)
  if v then best, src = v * pay / n, "vendor" end
  local ah = pay == 0 and 0 or NS.AHCost(id, pay)
  if ah and (not best or ah / n < best) then best, src = ah / n, "ah" end
  -- none for sale that we know of (no scan yet, none listed), but some in the bags: the recipe stays usable - what is
  -- missing shows as "?" on the list (a known recipe with your own materials beats one you would have to train)
  if not best and have > 0 then best, src = 0, "owned" end
  -- crafting a part yourself: only when it beats buying even with its crafting time counted (speed over gold)
  local cp, csid, ct = craftPrice(id, ctx, depth)
  if cp and (not best or cp + (ct or 0) < best) then best, src, via = cp, "craft", csid end
  ctx.unit[id] = { best, src, via }
  return best, src, via
end

local function craftCost(sid, ctx)
  local memo = ctx.cost[sid]
  if memo ~= nil then return memo or nil end
  local r, cost = NS.RECIPES[sid], 0
  local reg = NS.Reagents(sid)
  for i = 1, #reg, 2 do
    local u = unitPrice(reg[i], ctx)
    if not u then cost = nil; break end
    cost = cost + u * reg[i + 1]
  end
  ctx.cost[sid] = cost or false
  return cost
end
NS.CraftCost = craftCost

-- the plan of one profession ---------------------------------------------------------------------------------------------
-- the best recipe per point with the given recipe set: picks[s] = sid, and the total score
-- the recipe the character is on (the first step of the last plan): kept unless another is clearly cheaper - small
-- changes (materials used up, crafted food in the bags) must not make the guide jump between recipes mid-step
local STICKY = 0.6 -- the rest of the last route: another recipe has to be clearly better
-- the recipe per point, as a whole: the cheapest path through the skill range where every change of recipe costs
-- SWITCH crafts' worth of time (other materials to buy, another recipe to learn) - so a recipe is kept a little longer
-- rather than hopping between two for a point or two. Dynamic programming over (point, recipe): O(points x recipes).
local SWITCH = 3 -- crafts
local function pointPicks(cands, ctx, from, to)
  local picks, total, speed = {}, 0, NS.db.speed
  local switch = SWITCH * speed
  local n = #cands
  local prev, back = {}, {}
  local prevBest, prevBestI
  -- what was already recommended and is locked (ctx.locks): only that recipe at those points while it is orange or
  -- yellow (green: 2+ crafts a point - not worth the time; the plan may move on from there)
  local lockAt = {}
  for _, l in ipairs(ctx.locks or {}) do
    for i = 1, n do
      if cands[i].sid == l.sid then
        for s = math.max(from, l.from), math.min(to, l.to) - 1 do
          local col = NS.Color(cands[i].r, s)
          if (col == "orange" or col == "yellow") and not lockAt[s] then lockAt[s] = i end
        end
      end
    end
  end
  ctx.lockAt = {}
  for s, i in pairs(lockAt) do ctx.lockAt[s] = cands[i].sid end
  for s = from, to - 1 do
    local cur, bk = {}, {}
    local bestV, bestI
    for i = 1, n do
      local c = cands[i]
      local ch = (not lockAt[s] or lockAt[s] == i) and NS.Chance(c.r, s)
      if ch and ch > 0 then
        local score = (c.cost + speed) / (ch * (c.r.k or 1))
        if ctx.prevPicks and ctx.prevPicks[s] == c.sid then score = score * STICKY end
        local v, from_i
        if s == from or not prevBest then v, from_i = score, nil
        else
          local stay = prev[i]
          local move = prevBest and (prevBest + switch) or nil
          if stay and (not move or stay <= move) then v, from_i = stay + score, i
          elseif move then v, from_i = move + score, prevBestI end
        end
        if v then
          cur[i], bk[i] = v, from_i
          if not bestV or v < bestV then bestV, bestI = v, i end
        end
      end
    end
    if not bestV then
      -- a gap: no recipe here - start again after it
      back[s] = false
      prev, prevBest, prevBestI = {}, nil, nil
      total = total + GAP
    else
      back[s] = { cur = cur, bk = bk, best = bestI }
      prev, prevBest, prevBestI = cur, bestV, bestI
      total = bestV
    end
  end
  -- walk back from the end (each gap cuts the chain: the part before it ends at its own best)
  local i
  for s = to - 1, from, -1 do
    local b = back[s]
    if not b then picks[s] = false; i = nil
    else
      if not i or not b.cur[i] then i = b.best end
      picks[s] = cands[i].sid
      i = b.bk[i]
    end
  end
  return picks, total
end

local function fold(picks, cands, from, to, ctxLock)
  local bySid = {}
  for _, c in ipairs(cands) do bySid[c.sid] = c end
  local speed = NS.db.speed
  local function runCost(sid, a, b)
    local c, t = bySid[sid], 0
    if not c then return nil end
    for s = a, b do
      local ch = NS.Chance(c.r, s)
      if not ch or ch <= 0 then return nil end
      t = t + (c.cost + speed) / (ch * (c.r.k or 1))
    end
    return t
  end
  local changed = true
  local guard = 0
  while changed and guard < 20 do
    changed, guard = false, guard + 1
    local s = from
    while s < to do
      local sid, e = picks[s], s
      while e + 1 < to and picks[e + 1] == sid do e = e + 1 end
      local locked = ctxLock and ctxLock[s] == sid
      if sid and e - s + 1 < MIN_RUN and not locked then
        local own = runCost(sid, s, e)
        local prev, nxt = s > from and picks[s - 1] or nil, e + 1 < to and picks[e + 1] or nil
        local best, bc
        for _, alt in ipairs({ prev, nxt }) do
          if alt and alt ~= sid then
            local c = runCost(alt, s, e)
            if c and c <= own * FOLD_COST and (not bc or c < bc) then best, bc = alt, c end
          end
        end
        if best then
          for x = s, e do picks[x] = best end
          changed = true
        end
      end
      s = e + 1
    end
  end
end

-- the planner's version: a route made by an older planner (other rules, other costs) is not kept - planned again
NS.PLAN_V = 2

-- what you bought from the Shopping list, and for which step: db.bought[sid] = { p, to, recipe = true (its recipe),
-- items = { [id] = n } }. Each purchase goes to the steps on the list that use the item, the earliest first. The plan
-- keeps a later step whose purchases you still hold - what you bought for it is what it crafts.
function NS.NoteBought(id, q)
  local db = NS.db
  if not (db and id and q and q > 0) then return end
  local e
  for _, lst in ipairs({ NS.shop, NS.shopBy and NS.GuideProf and NS.shopBy[NS.GuideProf()] }) do
    for _, x in ipairs(lst and lst.list or {}) do if x.id == id then e = x end end
    if e then break end
  end
  if not e then return end
  db.bought = db.bought or {}
  local function rec(sid, p, to)
    local b = db.bought[sid]
    if not b then b = { p = p, to = to, items = {} }; db.bought[sid] = b end
    if to and (not b.to or to > b.to) then b.to = to end
    return b
  end
  if e.recipe then
    local r = NS.RECIPES[e.recipe]
    rec(e.recipe, r and r[1], nil).recipe = true
    return
  end
  local uses = {}
  for _, u in ipairs(e.uses or {}) do if u.sid and not u.tool then uses[#uses + 1] = u end end
  table.sort(uses, function(a, b) return (a.from or 0) < (b.from or 0) end)
  local left = q
  for _, u in ipairs(uses) do
    if left <= 0 then break end
    local take = math.min(left, math.ceil(u.n or left))
    local b = rec(u.sid, u.p, u.stepTo or u.to)
    b.items[id] = (b.items[id] or 0) + take
    left = left - take
  end
end
-- a step's purchases still held: its recipe bought (known or in your bags), or materials bought for it in your bags
local function boughtFor(sid, from)
  local b = NS.db.bought and NS.db.bought[sid]
  if not b then return false end
  if b.to and b.to <= from then NS.db.bought[sid] = nil; return false end -- (a step you are past)
  local r = NS.RECIPES[sid]
  if b.recipe and (NS.Knows(sid) or (r and r[8] > 0 and NS.Have(r[8]) > 0)) then return true end
  for id, n in pairs(b.items or {}) do if n > 0 and NS.Have(id) > 0 then return true end end
  return false
end

function NS.PlanProf(p, from, to, hint)
  local ctx = { hint = hint or {}, unit = {}, cost = {}, p = p, to = to }
  -- what was already recommended stays (17.12.2026, the owner: "it shouldn't change what it already recommended"):
  -- the last route - this session's, or the one saved with the character (a /reload) - for the same target and options.
  --  * the step at your skill: locked (its recipe only, while orange or yellow) - not only the route's first step: at
  --    150 the first had ended, and a pattern from the mail took over the step you had bought for
  --  * a later step you bought for from the Shopping list (NS.NoteBought) and still hold it: locked too
  --  * the rest: kept unless another recipe is clearly better (STICKY)
  local trips = NS.db.noTrips and true or false
  local old = NS.plans and NS.plans[p]
  if not (old and old.segs) then
    local me = NS.Me and NS.Me()
    old = me and me.route and me.route[p]
  end
  if old and (old.to ~= to or (old.trips or false) ~= trips or old.v ~= NS.PLAN_V or not old.segs) then old = nil end
  if old then
    ctx.prevPicks, ctx.locks = {}, {}
    for _, seg in ipairs(old.segs) do
      for s = seg.from, seg.to - 1 do ctx.prevPicks[s] = seg.sid end
      if seg.to > from then
        -- (a later step: what you bought for it from the Shopping list and still hold - not just materials in the bags:
        -- shared ones, Bolts of Runecloth for three recipes, do not say which step they were for)
        local lock = from >= seg.from or boughtFor(seg.sid, from)
        if lock then ctx.locks[#ctx.locks + 1] = { sid = seg.sid, from = math.max(from, seg.from), to = seg.to } end
      end
    end
  end
  from = math.max(1, from)
  local plan = { p = p, from = from, to = to, trips = trips, v = NS.PLAN_V, segs = {}, gaps = {}, buyRecipe = {}, cost = 0, crafts = 0, ctx = ctx }
  if from >= to then return plan end
  local base, extra = {}, {}
  for _, sid in ipairs(NS.byProf[p] or {}) do
    local r = NS.Eff(sid)
    if r[3] < to and r[5] > from then
      local ok, price, src = recipeAvailable(sid, ctx)
      local cost = ok and craftCost(sid, ctx)
      if cost then
        local c = { sid = sid, r = r, cost = cost, price = price, src = src }
        if price == 0 then base[#base + 1] = c else extra[#extra + 1] = c end
      end
    end
  end
  -- recipes to buy: one at a time, the one that saves the most over what it costs, while one pays for itself. A recipe
  -- only changes the points where it beats the best so far, so its saving is summed over those points.
  local cands = {}
  for _, c in ipairs(base) do cands[#cands + 1] = c end
  if #extra > 0 then
    local speed, best = NS.db.speed, {}
    local function score(c, s)
      local ch = NS.Chance(c.r, s)
      return ch and ch > 0 and (c.cost + speed) / (ch * (c.r.k or 1)) or nil
    end
    for s = from, to - 1 do
      local b = GAP
      for _, c in ipairs(base) do
        local x = score(c, s)
        if x and x < b then b = x end
      end
      best[s] = b
    end
    local left = {}
    for _, c in ipairs(extra) do left[#left + 1] = c end
    while #left > 0 do
      local bg, bi
      for i, c in ipairs(left) do
        -- "Avoid trainer trips": a trainer recipe counts as a very dear one, so it wins only where nothing else can
        -- craft at all (a gap) - its real fee is still what the plan costs
        local gain = -c.price - ((NS.db.noTrips and c.src == "trainer") and TRIP or 0)
        for s = math.max(from, c.r[3]), math.min(to, c.r[5]) - 1 do
          local x = score(c, s)
          if x and x < best[s] then gain = gain + best[s] - x end
        end
        if gain > 0 and (not bg or gain > bg) then bg, bi = gain, i end
      end
      if not bg then break end
      local c = table.remove(left, bi)
      cands[#cands + 1] = c
      for s = math.max(from, c.r[3]), math.min(to, c.r[5]) - 1 do
        local x = score(c, s)
        if x and x < best[s] then best[s] = x end
      end
      plan.buyRecipe[c.sid] = { price = c.price, src = c.src, item = c.r[8] }
    end
  end
  -- a locked recipe that is to be bought: a candidate whatever the selection above thought (it was recommended)
  for _, l in ipairs(ctx.locks or {}) do
    local inC = false
    for _, c in ipairs(cands) do if c.sid == l.sid then inC = true end end
    if not inC then
      for _, c in ipairs(extra) do
        if c.sid == l.sid then
          cands[#cands + 1] = c
          plan.buyRecipe[c.sid] = { price = c.price, src = c.src, item = c.r[8] }
        end
      end
    end
  end
  local picks = pointPicks(cands, ctx, from, to)
  fold(picks, cands, from, to, ctx.lockAt)
  local bySid = {}
  for _, c in ipairs(cands) do bySid[c.sid] = c end
  -- runs into steps (a step ends at a trainer's rank: 75, 150, 225)
  local s = from
  while s < to do
    local sid, e = picks[s], s
    while e + 1 < to and picks[e + 1] == sid and not CAPS[e + 1] do e = e + 1 end
    if sid then
      -- crafts: on average, and their spread - each point takes a geometric number of crafts (chance ch: mean 1/ch,
      -- variance (1 - ch)/ch^2); a craft giving k points counts 1/k of a craft per point
      local c, crafts, var = bySid[sid], 0, 0
      local k = c.r.k or 1
      for x = s, e do
        local ch = NS.Chance(c.r, x)
        crafts = crafts + 1 / (ch * k)
        var = var + (1 - ch) / (ch * ch) / (k * k)
      end
      local seg = { sid = sid, from = s, to = e + 1, crafts = crafts, var = var, unit = c.cost, cost = crafts * c.cost,
        color = NS.Color(c.r, s), endColor = NS.Color(c.r, e), buy = plan.buyRecipe[sid], k = c.r.k or 1 }
      plan.segs[#plan.segs + 1] = seg
      plan.crafts, plan.cost = plan.crafts + crafts, plan.cost + seg.cost
    else
      plan.gaps[#plan.gaps + 1] = { from = s, to = e + 1 }
    end
    s = e + 1
  end
  for _, b in pairs(plan.buyRecipe) do plan.cost = plan.cost + b.price end
  return plan
end

-- why a recipe is not in the plan at skill s (nil: it could be)
function NS.WhyNot(sid, s, ctx)
  local db, r, c = NS.db, NS.Eff(sid), NS.Me()
  local ch = NS.Chance(r, s)
  if not ch then return "learned at " .. r[3] end
  if ch == 0 then return "grey from " .. r[5] .. (r.fitted and " (as your profession window showed)" or "") end
  local camp = NS.CampStation(sid)
  if camp then return "needs a " .. camp .. " (a camp station)" end
  if not NS.Knows(sid) then
    local src = NS.RECIPE_SRC and NS.RECIPE_SRC[sid] or ""
    if NS.SEASONAL and NS.SEASONAL[sid] then return "a seasonal recipe" end
    if r[8] == 0 then
      if not ((NS.TAUGHT_BY and NS.TAUGHT_BY[sid]) or db.trainer[sid] or src:find("A")) then
        return src:find("Q") and "learned from a quest"
          or src:find("T") and "only a specialization's trainer teaches it" or "not taught by trainers"
      end
      if db.trainerSeen[r[1]] and not db.trainer[sid] then return "your trainer did not list it" end
    else
      local ok = recipeAvailable(sid, ctx)
      if not ok then
        local block = NS.RecipeItemBlock and NS.RecipeItemBlock(r[8])
        if block then return block .. " - you do not have it" end
        local minLevel = select(5, NS.GetItemInfo(r[8]))
        if minLevel and UnitLevel and minLevel > (UnitLevel("player") or 0) then
          return (NS.ItemName(r[8]) or "its recipe") .. " needs level " .. minLevel
        end
        if NS.BOUND_RECIPE and NS.BOUND_RECIPE[r[8]] then return "its recipe item binds when picked up (not on the AH)" end
        return "needs " .. (NS.ItemName(r[8]) or "a recipe item") .. " - not on the AH at the last scan"
      end
    end
  end
  local reg = NS.Reagents(sid)
  for i = 1, #reg, 2 do
    if not unitPrice(reg[i], ctx) then return "no price for " .. (NS.ItemName(reg[i]) or ("item " .. reg[i])) .. " (not on the AH at the last scan)" end
  end
  return nil
end

-- the guide's rows: the steps, with the trainer's ranks and the recipes to buy where they come
function NS.GuideRows(plan)
  local rows = {}
  if not plan then return rows end
  local p = plan.p
  local _, maxRank, learned = NS.Skill(p)
  if not learned then
    local tr = NS.NearestTrainer and NS.NearestTrainer(p, 1)
    rows[#rows + 1] = { kind = "note", at = 0, trainer = tr, text = "Learn " .. NS.ProfName(p) .. " (" .. NS.RankOf(p, 1).name .. ", skill 1-" .. NS.RankOf(p, 1).cap .. ")"
      .. (tr and (" - " .. NS.TrainerText(tr)) or " at a trainer") }
  end
  local marks = {}
  for _, st in ipairs(NS.RankSteps(p)) do
    local rk = { st.at, st.name, st.skill }
    if plan.to > rk[1] and plan.from <= rk[1] and (maxRank or 0) <= rk[1] then
      local how = rankHow(p, st)
      local need = NS.RankLevel(p, rk[1])
      local lvl = NS.Level()
      -- the nearest trainer who teaches that rank (cooking / first aid past 150: a book or a quest, no trainer)
      local tr
      local book = NS.RANK_BOOKS and NS.RANK_BOOKS[p]
      if book and book.cap == rk[1] then
        -- the book: had, on the auction house (its price), or from its vendor
        local ah = NS.AHCost(book.item, 1)
        if (NS.ItemCount(book.item) or 0) > 0 then how = "|cff40ff40the " .. book.name .. " book is in your bags - use it|r"
        elseif NS.Have(book.item) > 0 then
          how = "|cff40ff40the " .. book.name .. " book is in your " .. (NS.WhereIs(book.item) == "mailbox" and "mailbox" or "bank")
            .. " - fetch it and use it|r"
        elseif ah then how = "buy the " .. book.name .. " book on the AH (" .. NS.moneyShort(ah) .. ", on the Shopping list) or from"
        else how = "the " .. book.name .. " book - not on the AH at the last scan; sold by" end
      end
      local hasBook = book and book.cap == rk[1] and NS.Have(book.item) > 0
      if how and not hasBook then tr = NS.NearestRankNPC and NS.NearestRankNPC(p, rk[1]) -- (the book's seller, the quest giver)
      else tr = NS.NearestTrainer and NS.NearestTrainer(p, NS.RankForCap(rk[1])) end
      marks[#marks + 1] = { kind = "train", at = rk[1], blocked = lvl < need, trainer = tr,
        learnItem = hasBook and lvl >= need and book.item or nil, text = string.format("Before %d: %s (skill %d%s)%s%s",
        rk[1], rk[2], rk[3], need > 1 and (", level " .. need) or "", how and (" - " .. how .. (tr and (": " .. NS.TrainerText(tr)) or "")) or (tr and (" - " .. NS.TrainerText(tr)) or " at the trainer"),
        lvl < need and string.format(" |cffff5050- you are level %d|r", lvl) or "") }
    end
  end
  local items = {}
  for _, seg in ipairs(plan.segs) do items[#items + 1] = { kind = "step", at = seg.from, seg = seg } end
  for _, g in ipairs(plan.gaps) do
    items[#items + 1] = { kind = "gap", at = g.from, gap = g, text = string.format("%d-%d: no recipe available - learn one, or scan the auction house for patterns", g.from, g.to) }
  end
  for _, m in ipairs(marks) do items[#items + 1] = m end
  for _, t in ipairs(NS.PlanTools(plan)) do
    local have = NS.HasTool(t.id)
    local tool = NS.TOOLS[t.id]
    local how = have and "|cff40ff40in your bags|r" or (tool and tool.spell and ("craft one: " .. NS.RecipeName(tool.spell)) or "buy one at a vendor")
    items[#items + 1] = { kind = "tool", at = t.from, text = string.format("Tool from %d: %s - %s", t.from,
      NS.ItemName(t.id) or (tool and tool.name) or ("item " .. t.id), how) }
  end
  table.sort(items, function(a, b)
    if a.at ~= b.at then return a.at < b.at end
    local o = { train = 0, tool = 1 }
    return (o[a.kind] or 2) < (o[b.kind] or 2)
  end)
  for _, it in ipairs(items) do rows[#rows + 1] = it end
  return rows
end

-- the shopping list ------------------------------------------------------------------------------------------------------
-- use: the step it is for { p, sid, from, to } (the tooltip's "Used for"); via: the part it is crafted into
local function addNeed(need, id, n, p, ctx, crafts, depth, use, via)
  local _, src, viaSid = unitPrice(id, ctx)
  if src == "craft" and viaSid and depth < 4 then
    local times = math.ceil(n / math.max(1, NS.Made(viaSid)))
    crafts[viaSid] = crafts[viaSid] or { sid = viaSid, n = 0, p = p }
    crafts[viaSid].n = crafts[viaSid].n + times
    local reg = NS.Reagents(viaSid)
    for i = 1, #reg, 2 do addNeed(need, reg[i], reg[i + 1] * times, p, ctx, crafts, depth + 1, use, viaSid) end
    return
  end
  local e = need[id]
  if not e then e = { id = id, need = 0, profs = {}, uses = {} }; need[id] = e end
  e.need = e.need + n
  e.profs[p] = true
  if use then e.uses[#e.uses + 1] = { p = use.p, sid = use.sid, from = use.from, to = use.to, stepTo = use.stepTo, n = n, via = via, tool = use.tool } end
end

-- the tools a plan needs: { id, from (the first step needing it), sid (that step's recipe) }
function NS.PlanTools(plan)
  local seen, out = {}, {}
  for _, seg in ipairs(plan.segs) do
    for _, id in ipairs((NS.ToolsFor(seg.sid))) do
      if not seen[id] then
        seen[id] = true
        out[#out + 1] = { id = id, from = seg.from, to = seg.to, sid = seg.sid }
      end
    end
  end
  return out
end

-- a step as it stands now: the plan is fixed (the same recipe while you craft), but what is left of it follows your
-- skill - from where you are to the step's end (the "from", the crafts, the spread)
-- part of a step: skill a to b (crafts, spread, what to buy for it)
function NS.SubSeg(seg, a, b)
  local r = NS.Eff(seg.sid)
  local k = (r and r.k) or seg.k or 1
  local crafts, var = 0, 0
  for x = a, b - 1 do
    local ch = r and NS.Chance(r, x)
    if ch and ch > 0 then
      crafts = crafts + 1 / (ch * k)
      var = var + (1 - ch) / (ch * ch) / (k * k)
    end
  end
  local part = setmetatable({ from = a, to = b, crafts = crafts, var = var, orig = seg }, { __index = seg })
  part.n = NS.SafeCrafts(part)
  return part
end

function NS.LiveSeg(seg, skill)
  if not (seg and skill and skill > seg.from and skill < seg.to) then return seg end
  local r = NS.Eff(seg.sid)
  if not r then return seg end
  local k = r.k or seg.k or 1
  local crafts, var = 0, 0
  for x = skill, seg.to - 1 do
    local ch = NS.Chance(r, x)
    if ch and ch > 0 then
      crafts = crafts + 1 / (ch * k)
      var = var + (1 - ch) / (ch * ch) / (k * k)
    end
  end
  local live = setmetatable({ from = skill, crafts = crafts, var = var, orig = seg, color = NS.Color(r, skill) }, { __index = seg })
  live.n = NS.SafeCrafts(live)
  return live
end

-- a plan's crafts left: its steps from your skill now
function NS.LiveCrafts(plan, skill)
  if not plan then return nil end
  local n = 0
  for _, seg in ipairs(plan.segs) do
    if skill < seg.to then n = n + NS.LiveSeg(seg, skill).crafts end
  end
  return n
end

-- the crafts to buy materials for: enough to finish the step 9 times out of 10 (the average + 1.28 standard deviations -
-- the last yellow/green points of a step can take many more crafts than the average), at least the average + 1 for a
-- step that is not all orange
-- the crafts to buy materials for: the expected crafts plus a margin that grows with the luck the step needs.
-- Orange: no luck, no margin. Into yellow: enough 98 times out of 100 (and 2 spare at least). Into green, where
-- each point can take many tries: 99.5 times out of 100, 3 spare at least and a tenth more - running dry halfway
-- through means a trip to the auction house.
function NS.SafeCrafts(seg)
  local sd = math.sqrt(seg.var or 0)
  if sd <= 0 then return math.ceil(seg.crafts - 1e-9) end
  local r = NS.Eff(seg.sid)
  local endCh = r and NS.Chance(r, seg.to - 1) or 0.5
  local n
  if endCh <= 0.5 then -- (green at the end)
    n = math.max(seg.crafts * 1.1 + 2.58 * sd, seg.crafts + 3)
  else
    n = math.max(seg.crafts + 2.05 * sd, seg.crafts + 2)
  end
  return math.ceil(n - 1e-9)
end

-- only: one profession (ticked or not); nil: every ticked profession
-- full: everything the plans need, whatever the Shopping page's span (the planner's own count of what you own)
local function shopping(plans, only, full)
  local need, crafts = {}, {}

  for _, p in ipairs(NS.PROF_ORDER) do
    local plan = plans[p]
    if plan and (only == p or (not only and NS.db.include[p])) then
      -- "the next N levels" (db.shopSpan): only what takes you from your skill now to skill + N
      -- ("step": to the end of the step you are on)
      local span = not full and NS.db.shopSpan or nil
      local here = math.max(plan.from, NS.Skill(p) or plan.from)
      local H = math.huge
      if span == "step" then
        for _, seg in ipairs(plan.segs) do if here < seg.to then H = seg.to; break end end
      elseif type(span) == "number" then H = here + span end
      local inSpan = {}
      for _, seg in ipairs(plan.segs) do
        local n = NS.SafeCrafts(seg)
        seg.n = n
        if seg.from < H then
          inSpan[seg.sid] = true
          local to = math.min(seg.to, H)
          if to < seg.to then n = NS.SubSeg(seg, seg.from, to).n end
          local reg = NS.Reagents(seg.sid)
          local use = { p = p, sid = seg.sid, from = seg.from, to = to, stepTo = seg.to }
          for i = 1, #reg, 2 do addNeed(need, reg[i], reg[i + 1] * n, p, plan.ctx, crafts, 0, use) end
        end
      end
      -- tools: one of each the steps need, unless it is in the bags (a rod is crafted: its materials go on the list)
      for _, t in ipairs(NS.PlanTools(plan)) do
        if not NS.HasTool(t.id) and t.from < H then
          addNeed(need, t.id, 1, p, plan.ctx, crafts, 0, { p = p, sid = t.sid, from = t.from, to = t.to, tool = true })
        end
      end
      -- the Expert book (first aid, cooking) when the plan goes past its cap and the character has not got Expert yet
      local book = NS.RANK_BOOKS and NS.RANK_BOOKS[p]
      local _, maxRank = NS.Skill(p)
      if book and plan.from <= book.cap and plan.to > book.cap and (maxRank or 0) <= book.cap and book.cap < H then
        local e = need[book.item]
        if not e then e = { id = book.item, need = 0, profs = {}, uses = {} }; need[book.item] = e end
        e.need = e.need + 1
        e.profs[p] = true
        e.uses[#e.uses + 1] = { p = p, from = book.cap, to = book.cap, n = 1, text = "learn Expert (past " .. book.cap .. ")" }
      end
      -- a rank quest's items (Artisan Cooking: Clamlette Surprise) when the plan goes past its cap
      local q = NS.RANK_QUESTS and NS.RANK_QUESTS[p]
      if q and plan.from <= q.cap and plan.to > q.cap and (maxRank or 0) <= q.cap and q.cap < H then
        for _, it in ipairs(q.items) do
          local e = need[it[1]]
          if not e then e = { id = it[1], need = 0, profs = {}, uses = {} }; need[it[1]] = e end
          e.need = e.need + it[2]
          e.profs[p] = true
          e.uses[#e.uses + 1] = { p = p, from = q.cap, to = q.cap, n = it[2], text = "the " .. q.name .. " quest (past " .. q.cap .. ")" }
        end
      end
      for sid, b in pairs(plan.buyRecipe) do
        if b.src ~= "trainer" and inSpan[sid] then -- (a trainer's recipe is learned, not bought: the "Learn at the trainer" line)
          local e = need[b.item]
          if not e then e = { id = b.item, need = 0, profs = {}, recipe = sid, uses = {} }; need[b.item] = e end
          e.need = e.need + 1
          e.profs[p] = true
        end
      end
    end
  end
  return need, crafts
end

-- only: plan that profession alone and keep the others as they are (a skill-up: the rest did not change)
function NS.PlanAll(only)
  local db = NS.db
  if not db then return end
  local plans, target = {}, db.target
  if only and not (NS.plans and NS.plans[only] and NS.plans[only].to == target) then only = nil end
  local function run(hint)
    for _, p in ipairs(NS.PROF_ORDER) do
      if only and p ~= only and NS.plans[p] then plans[p] = NS.plans[p]
      else plans[p] = NS.PlanProf(p, NS.Skill(p), target, hint) end
    end
  end
  run(nil)
  -- again with the quantities the whole list needs (one Linen Cloth for first aid and tailoring alike)
  -- (17.12.2026: with the whole route's needs, not the Shopping page's span - with "Step" the materials in the bags
  -- looked enough for every later step: all of them free, 0c a craft, and the route chosen as if nothing cost a thing)
  local need = shopping(plans, nil, true)
  local hint = {}
  for id, e in pairs(need) do hint[id] = e.need end
  run(hint)
  -- the lists: every ticked profession together, and each profession alone (the Shopping page's icons)
  local function makeList(only)
    local need2, crafts = shopping(plans, only)
    local list, total = {}, 0
    for id, e in pairs(need2) do
      e.have = db.useOwned and NS.Have(id) or 0
      e.buy = math.max(0, e.need - e.have)
      local v = NS.VendorPrice(id)
      local ah, listed = NS.AHCost(id, math.max(1, e.buy))
      if v and (not ah or v * math.max(1, e.buy) <= ah) then
        -- cheaper at a vendor: still bought on the auction house too when you like, up to the vendor's price +
        -- Tolerance % (one stop for everything)
        e.src, e.cost, e.listed = "vendor", v * e.buy, listed
        e.unitMax = math.floor(v * (1 + (db.tolerance or 0) / 100) + 0.5)
      elseif ah then
        e.src, e.cost, e.listed = "ah", e.buy > 0 and ah or 0, listed
        -- the dearest auction the list needs, and the tolerance over it: nothing dearer is bought
        local L, got, last = NS.Listings(id), 0, nil
        for i = 1, #L, 2 do
          if got >= e.buy then break end
          got, last = got + L[i + 1], L[i]
        end
        e.unitMax = math.floor((last or L[1]) * (1 + (db.tolerance or 0) / 100) + 0.5)
      else
        e.src, e.cost = "none", nil
      end
      total = total + (e.cost or 0)
      list[#list + 1] = e
    end
    local craftList = {}
    for _, c in pairs(crafts) do craftList[#craftList + 1] = c end
    return { list = list, total = total, crafts = craftList, only = only }
  end
  -- each plan's full price: every material bought on the auction house (or a vendor) for the safe number of crafts,
  -- nothing counted as had - plus its recipes and trainer fees. And what is left to buy (the per-profession list).
  for _, p in ipairs(NS.PROF_ORDER) do
    local plan = plans[p]
    if plan then
      local ctx = { hint = hint, unit = {}, cost = {}, p = p, to = plan.to, full = true }
      local full, ok = 0, true
      for _, seg in ipairs(plan.segs) do
        local c = NS.CraftCost(seg.sid, ctx)
        if c then full = full + NS.SafeCrafts(seg) * c else ok = false end
      end
      for sid, b in pairs(plan.buyRecipe) do
        full = full + (b.src == "owned" and (NS.AHCost(b.item, 1) or 0) or b.price)
      end
      local q = NS.RANK_QUESTS and NS.RANK_QUESTS[p]
      local _, maxRank = NS.Skill(p)
      if q and plan.from <= q.cap and plan.to > q.cap and (maxRank or 0) <= q.cap then
        for _, it in ipairs(q.items) do
          local v = NS.VendorPrice(it[1])
          local ah = NS.AHCost(it[1], it[2])
          local c = (v and (not ah or v * it[2] <= ah)) and v * it[2] or ah
          if c then full = full + c else ok = false end
        end
      end
      plan.fullCost, plan.fullKnown = full, ok
    end
  end
  NS.plans = plans
  -- the route, kept with the character: after a /reload the guide goes on with what it recommended
  local me = NS.Me and NS.Me()
  if me then
    me.route = {}
    for p, pl in pairs(plans) do
      local segs = {}
      for _, s in ipairs(pl.segs or {}) do segs[#segs + 1] = { sid = s.sid, from = s.from, to = s.to } end
      me.route[p] = { to = pl.to, trips = pl.trips, v = pl.v, segs = segs }
    end
  end
  NS.shop = makeList(nil)
  NS.shopBy = {}
  for _, p in ipairs(NS.PROF_ORDER) do
    NS.shopBy[p] = makeList(p)
    if plans[p] then plans[p].toBuy = NS.shopBy[p].total end
  end
  -- (seg.n as the all-list counted it: each profession's own list counts the same crafts)
end

-- the list the Shopping page shows: one profession, or every ticked one
function NS.CurrentShop()
  if NS.EnsurePlan then NS.EnsurePlan() end
  local p = NS.shopProf
  if p and NS.shopBy and NS.shopBy[p] then return NS.shopBy[p] end
  return NS.shop
end

-- what is still to buy now (bags change as you buy)
function NS.RefreshHave()
  local shop = NS.CurrentShop and NS.CurrentShop()
  if not shop then return end
  for _, e in ipairs(shop.list) do
    e.have = NS.db.useOwned and NS.Have(e.id) or 0
    e.buy = math.max(0, e.need - e.have)
  end
end
