local ADDON, NS = ...

-- Professionator: what it costs to take every crafting profession to 150 or 300 from where the character stands, the
-- recipes to craft on the way (Planner.lua), one shopping list for all of it and buying it on the auction house
-- (Buy.lua). This file: the saved data, the character's skills and known recipes, what trainers teach, what vendors
-- ask, and the prices of the full auction house scan.
--
-- Prices: Blizzard's full scan (C_AuctionHouse.ReplicateItems, once per 15 minutes for all addons together). A scan
-- made by another addon is read along. Only the items the recipes use are kept: per item its cheapest
-- auctions (unit price, quantity), so that buying 200 Linen Cloth costs what the 200 cheapest cost, not 200 x the
-- cheapest one.

local COOLDOWN, KEEP_LISTINGS, READ_MS, POLL = 900, 40, 60, 5

local db
NS.ahOpen = false

-- the item functions: global in classic clients, under C_Item in modern ones (WoW Forever)
local CI = C_Item or {}
NS.ItemCount = CI.GetItemCount or GetItemCount or function() return 0 end
NS.GetItemInfo = CI.GetItemInfo or GetItemInfo or function() return nil end
NS.IsEquipped = CI.IsEquippedItem or IsEquippedItem or function() return false end
-- a merchant's item: price, quantity per purchase, how many it has (-1: no limit), bought with something else than gold
function NS.MerchantInfo(i)
  if GetMerchantItemInfo then
    local _, _, price, qty, avail, _, ext = GetMerchantItemInfo(i)
    return price, qty, avail, ext
  end
  if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
    local t = C_MerchantFrame.GetItemInfo(i)
    if type(t) == "table" then return t.price, t.stackCount, t.numAvailable, t.hasExtendedCost end
  end
end

function NS.msg(s) print("|cff33ff99Professionator:|r " .. tostring(s)) end
local msg = NS.msg

function NS.money(c)
  if not c then return "|cff808080?|r" end
  c = math.floor(c + 0.5)
  local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g > 0 then return string.format("|cffffd700%dg|r |cffc7c7cf%02ds|r", g, s) end
  if s > 0 then return string.format("|cffc7c7cf%ds|r |cffeda55f%02dc|r", s, k) end
  return string.format("|cffeda55f%dc|r", k)
end

function NS.moneyShort(c)
  if not c then return "?" end
  c = math.floor(c + 0.5)
  local g, s, k, t = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100, {}
  if g > 0 then t[#t + 1] = g .. "g" end
  if s > 0 and g < 100 then t[#t + 1] = s .. "s" end
  if (k > 0 and g == 0) or #t == 0 then t[#t + 1] = k .. "c" end
  return table.concat(t, " ")
end

local function charKey()
  local r = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or "?"
  return (UnitName("player") or "?") .. "-" .. r
end
NS.CharKey = charKey

-- names ----------------------------------------------------------------------------------------------------------------
-- the profession's own spell: its name is the skill line's name in the client's language
local PROF_SPELL = { [1] = 3273, [2] = 2018, [3] = 2108, [4] = 2259, [6] = 2550, [8] = 3908, [9] = 4036, [10] = 7411 }
local PROF_EN = { [1] = "First Aid", [2] = "Blacksmithing", [3] = "Leatherworking", [4] = "Alchemy", [6] = "Cooking",
  [8] = "Tailoring", [9] = "Engineering", [10] = "Enchanting" }
NS.PROF_ORDER = { 4, 2, 10, 9, 3, 8, 6, 1 }

function NS.SpellName(id)
  if C_Spell and C_Spell.GetSpellName then
    local ok, n = pcall(C_Spell.GetSpellName, id)
    if ok and n then return n end
  end
  if GetSpellInfo then
    local n = GetSpellInfo(id)
    if n then return n end
  end
  return nil
end

function NS.SpellIcon(id)
  if C_Spell and C_Spell.GetSpellTexture then
    local ok, t = pcall(C_Spell.GetSpellTexture, id)
    if ok and t then return t end
  end
  return GetSpellTexture and GetSpellTexture(id) or nil
end

function NS.ProfName(p) return NS.SpellName(PROF_SPELL[p]) or PROF_EN[p] or ("Profession " .. tostring(p)) end
function NS.ProfIcon(p) return NS.SpellIcon(PROF_SPELL[p]) end

-- an item's name; not loaded yet: asked from the server, and the window is drawn again when it comes (the Item mixin's
-- callback, and GET_ITEM_INFO_RECEIVED below - whichever this client has)
local askedItems = {}
function NS.ItemName(id)
  if not id or id == 0 then return nil end
  local n = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or NS.GetItemInfo(id)
  if n then return n end
  if not askedItems[id] then
    askedItems[id] = true
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    if Item and Item.CreateFromItemID then
      pcall(function() Item:CreateFromItemID(id):ContinueOnItemLoad(function() NS.NamesArrived() end) end)
    end
  end
  return nil
end
local namesQueued
function NS.NamesArrived()
  if namesQueued then return end
  namesQueued = true
  C_Timer.After(0.3, function() namesQueued = nil; NS.ResetNames(); NS.Refresh() end)
end

function NS.ItemIcon(id)
  if not id or id == 0 then return nil end
  local f = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
  return f and f(id) or nil
end

function NS.ItemQualityColor(id)
  local q = select(3, NS.GetItemInfo(id))
  if q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] then return ITEM_QUALITY_COLORS[q].hex end
  return "|cffffffff"
end

-- a recipe's name: what it makes, else the spell (enchants)
function NS.RecipeName(sid)
  local r = NS.RECIPES[sid]
  local n = r and r[2] ~= 0 and NS.ItemName(r[2]) or nil
  return n or NS.SpellName(sid) or ("Recipe " .. sid)
end

-- indexes over the recipe data: by profession, by what they make, by name
NS.byProf, NS.byItem, NS.wanted = {}, {}, {}
for sid, r in pairs(NS.RECIPES) do
  local p = r[1]
  NS.byProf[p] = NS.byProf[p] or {}
  table.insert(NS.byProf[p], sid)
  if r[2] ~= 0 then
    NS.byItem[r[2]] = NS.byItem[r[2]] or {}
    table.insert(NS.byItem[r[2]], sid)
  end
  local reg = r[6]
  for i = 1, #reg, 2 do NS.wanted[reg[i]] = true end
  if r[8] ~= 0 then NS.wanted[r[8]] = true end
end
for id in pairs(NS.TOOLS or {}) do NS.wanted[id] = true end
for _, b in pairs(NS.RANK_BOOKS or {}) do NS.wanted[b.item] = true end
-- a recipe's materials { item, count, ... } and units made: as this client's profession window showed them (db.reagents,
-- db.made), else Forever's data (Data.lua, from the Forever client)
function NS.Reagents(sid)
  local g = NS.db and NS.db.reagents and NS.db.reagents[sid]
  if g then return g end
  return NS.RECIPES[sid][6]
end
function NS.Made(sid)
  local m = NS.db and NS.db.made and NS.db.made[sid]
  if m then return m end
  return NS.RECIPES[sid][7]
end
local byName
function NS.ResetNames() byName = nil end
local function nameIndex()
  if byName then return byName end
  byName = {}
  for sid, r in pairs(NS.RECIPES) do
    local n = NS.SpellName(sid)
    if n then byName[r[1] .. ":" .. n] = sid end
    local it = r[2] ~= 0 and NS.ItemName(r[2])
    if it and not byName[r[1] .. ":" .. it] then byName[r[1] .. ":" .. it] = sid end
  end
  return byName
end
local function profOfName(name)
  for p in pairs(PROF_SPELL) do if NS.ProfName(p) == name or PROF_EN[p] == name then return p end end
end
NS.ProfOfName = profOfName

-- the character ---------------------------------------------------------------------------------------------------------
local function me()
  local k = charKey()
  db.chars[k] = db.chars[k] or { skills = {}, known = {} }
  local c = db.chars[k]
  c.skills, c.known = c.skills or {}, c.known or {}
  return c
end
NS.Me = function() return db and me() end

-- a recipe this character knows: what its profession window listed, or the game's own spell book check (this works
-- whatever profession window the client has)
function NS.Knows(sid)
  local c = db and me()
  if c and c.known[sid] then return true end
  local ok, k = false, false
  if IsPlayerSpell then ok, k = pcall(IsPlayerSpell, sid) end
  if not (ok and k) and IsSpellKnown then ok, k = pcall(IsSpellKnown, sid) end
  if ok and k then
    if c then c.known[sid] = true end
    return true
  end
  return false
end

-- the skill lines: { rank, max } per profession; a profession not there is not learned (0)
function NS.ReadSkills()
  if not db then return end
  local c, found = me(), {}
  if GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() do
      local name, header, _, rank, _, _, maxRank = GetSkillLineInfo(i)
      local p = not header and name and profOfName(name)
      if p then found[p] = { rank or 0, maxRank or 0 } end
    end
  elseif GetProfessions and GetProfessionInfo then
    for _, ix in ipairs({ GetProfessions() }) do
      if ix then
        local name, _, rank, maxRank = GetProfessionInfo(ix)
        local p = profOfName(name)
        if p then found[p] = { rank or 0, maxRank or 0 } end
      end
    end
  else return end
  -- (the skill list read while its header is collapsed shows none: keep what we had then)
  local any = next(found) ~= nil
  if any or not next(c.skills) then c.skills = found end
  c.skillsT = time()
end

function NS.Level() return UnitLevel and UnitLevel("player") or 60 end

-- the skills as a string: changed -> plan again (read every few seconds as well as on the events)
local function skillSig()
  local c, t = me(), {}
  for p, s in pairs(c.skills) do t[#t + 1] = p .. "=" .. s[1] .. "/" .. s[2] end
  table.sort(t)
  return table.concat(t, ",")
end

-- a craft we cast and the skill before it: a rise of more than one point within 3 s is that recipe's gain
local lastCast
local function noteGain()
  if not lastCast or GetTime() - lastCast.t > 3 then return end
  local r = NS.RECIPES[lastCast.sid]
  local now = NS.Skill(r[1])
  local d = now - lastCast.rank
  if d > 1 and d <= 10 then db.gain[lastCast.sid] = math.max(db.gain[lastCast.sid] or 1, d) end
  if d ~= 0 then lastCast = nil end
end

local lastSig, lastSkills, lastLevel
function NS.PollSkills()
  if not db then return end
  NS.ReadSkills()
  noteGain()
  local sig = skillSig() .. "|" .. NS.Level()
  if sig ~= lastSig then
    -- one profession's skill moved (a craft): that one is planned again; anything else (a level, a new profession,
    -- the first look): all
    local c, only, n = me(), nil, 0
    if lastSkills and lastLevel == NS.Level() then
      for p, s in pairs(c.skills) do
        local o = lastSkills[p]
        if not o or o[1] ~= s[1] or o[2] ~= s[2] then only, n = p, n + 1 end
      end
      for p in pairs(lastSkills) do if not c.skills[p] then n = n + 2 end end
    else n = 2 end
    lastSig, lastLevel, lastSkills = sig, NS.Level(), {}
    for p, s in pairs(c.skills) do lastSkills[p] = { s[1], s[2] } end
    NS.Replan(n == 1 and only or nil)
  end
end

function NS.Skill(p)
  local c = db and me()
  local s = c and c.skills[p]
  if s then return s[1], s[2], true end
  return 0, 0, false
end

-- the recipes the open profession window lists: known to this character
local function recipeOf(p, link, name)
  local sid = link and tonumber(link:match("enchant:(%d+)"))
  if sid and NS.RECIPES[sid] then return sid end
  local item = link and tonumber(link:match("item:(%d+)"))
  if item and NS.byItem[item] then
    for _, s in ipairs(NS.byItem[item]) do if NS.RECIPES[s][1] == p then return s end end
  end
  return name and nameIndex()[p .. ":" .. name]
end

-- What the profession window says about a recipe at the skill we have now: its difficulty (optimal = orange, medium =
-- yellow, easy = green, trivial = grey), the skill points a craft gives (numSkillUps, the "arrows") and the tools it
-- needs. The colors are kept per skill (db.obs[sid][skill] = color): Planner.lua fits the recipe's yellow and grey to
-- them (NS.Eff). The gain goes to db.gain, the tools to db.tools.
local DIFF = { optimal = "orange", medium = "yellow", easy = "green", trivial = "grey" }
local function observe(sid, kind, rank, ups, tools)
  if not sid then return end
  if type(ups) == "number" and ups >= 1 then
    if ups > 1 or db.gain[sid] then db.gain[sid] = ups end
  end
  local col = DIFF[kind or ""]
  if col and rank and rank > 0 then
    db.obs[sid] = db.obs[sid] or {}
    db.obs[sid][rank] = col
  end
  if tools then db.tools[sid] = tools end
end

-- a recipe's tools from the window's own list (name, has it, name, has it ...): the names
local function toolNames(...)
  local t, n = {}, select("#", ...)
  for i = 1, n, 2 do
    local name, has = select(i, ...)
    if type(name) == "string" and name ~= "" then
      t[#t + 1] = name
      if has then db.toolMet[name] = time() else db.toolMet[name] = nil end
    end
  end
  return t
end

local readThisSession = {}
local function readTradeSkills()
  if not db then return end
  local c = me()
  if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs then
    local ok, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
    if ok and type(ids) == "table" and #ids > 0 then
      -- every recipe the window knows (learned or not), as this client has it: kept in db.forever for the data to be
      -- rebuilt from WoW Forever's own recipes (its info's plain fields, materials, what it makes)
      local okL, line = pcall(function() return C_TradeSkillUI.GetBaseProfessionInfo() end)
      local pName = okL and type(line) == "table" and line.professionName or nil
      local pOpen = pName and profOfName(pName)
      -- (no longer kept in the saved data: Data.lua has the client's recipes - it only made logging in slower)
      db.forever = nil
      local forever = {}
      for _, sid in ipairs(ids) do
        -- (a recipe's fixed facts are read once a session: the window updates after every craft)
        local okI, info
        if not readThisSession[sid] then okI, info = pcall(C_TradeSkillUI.GetRecipeInfo, sid) end
        if okI and type(info) == "table" then
          readThisSession[sid] = true
          -- (its profession: the classic data's, else the game's own line for the recipe - the open window's name is
          -- not reliable while windows change)
          local rp, rpn = NS.RECIPES[sid] and NS.RECIPES[sid][1], nil
          if C_TradeSkillUI.GetTradeSkillLineForRecipe then
            local okT, _, lineName, _, parentName = pcall(C_TradeSkillUI.GetTradeSkillLineForRecipe, sid)
            if okT then rpn = parentName or lineName end
          end
          rp = rp or (rpn and profOfName(rpn)) or pOpen
          local rec = { p = rp, pn = rpn or pName }
          -- what it needs where you craft (an anvil, a forge, a camp station like the Sewing Machine): db.reqs
          if C_TradeSkillUI.GetRecipeRequirements then
            local okR, reqs = pcall(C_TradeSkillUI.GetRecipeRequirements, sid)
            if okR and type(reqs) == "table" then
              local names = {}
              for _, q in ipairs(reqs) do if type(q) == "table" and type(q.name) == "string" then names[#names + 1] = q.name end end
              db.reqs = db.reqs or {}
              db.reqs[sid] = #names > 0 and names or nil
            end
          end
          for key, v in pairs(info) do
            local t = type(v)
            if t == "number" or t == "string" or t == "boolean" then rec[key] = v end
          end
          if C_TradeSkillUI.GetRecipeSchematic then
            local okS, sch = pcall(C_TradeSkillUI.GetRecipeSchematic, sid, false)
            if okS and type(sch) == "table" then
              rec.out, rec.qmin, rec.qmax = sch.outputItemID, sch.quantityMin, sch.quantityMax
              local reg = {}
              for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
                local first = type(slot.reagents) == "table" and slot.reagents[1]
                if first and first.itemID then
                  reg[#reg + 1] = { first.itemID, slot.quantityRequired, slot.reagentType, slot.required }
                end
              end
              rec.reg = reg
            end
          end
          if C_TradeSkillUI.GetRecipeRequirements then
            local okR, reqs = pcall(C_TradeSkillUI.GetRecipeRequirements, sid)
            if okR and type(reqs) == "table" then
              local names = {}
              for _, q in ipairs(reqs) do if type(q) == "table" and q.name then names[#names + 1] = q.name end end
              rec.req = names
            end
          end
          if C_TradeSkillUI.GetRecipeSourceText then
            local okT, src = pcall(C_TradeSkillUI.GetRecipeSourceText, sid)
            if okT and type(src) == "string" then rec.src = src end
          end
          forever[sid] = rec
        end
      end
      for _, sid in ipairs(ids) do
        local info = C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(sid)
        -- its materials and units made, as this client has them
        if NS.RECIPES[sid] and C_TradeSkillUI.GetRecipeSchematic then
          local okS, sch = pcall(C_TradeSkillUI.GetRecipeSchematic, sid, false)
          if okS and type(sch) == "table" and type(sch.reagentSlotSchematics) == "table" then
            local reg = {}
            for _, slot in ipairs(sch.reagentSlotSchematics) do
              -- required materials only (not optional / finishing reagents)
              local basic = slot.reagentType == nil or slot.reagentType == 1
                or (Enum and Enum.CraftingReagentType and slot.reagentType == Enum.CraftingReagentType.Basic)
              local first = type(slot.reagents) == "table" and slot.reagents[1]
              if basic and slot.required ~= false and first and first.itemID and (slot.quantityRequired or 0) > 0 then
                reg[#reg + 1], reg[#reg + 2] = first.itemID, slot.quantityRequired
                NS.wanted[first.itemID] = true
              end
            end
            if #reg > 0 then db.reagents[sid] = reg end
            if type(sch.quantityMin) == "number" and sch.quantityMin > 0 then db.made[sid] = sch.quantityMin end
          end
        end
        if NS.RECIPES[sid] and (not info or info.learned ~= false) then
          c.known[sid] = true
          local r = NS.RECIPES[sid]
          local rank = c.skills[r[1]] and c.skills[r[1]][1]
          local rel = info and info.relativeDifficulty
          local kind = rel == 0 and "optimal" or rel == 1 and "medium" or rel == 2 and "easy" or rel == 3 and "trivial" or nil
          -- the tools it needs and whether they are there (the window's "Requires: ...")
          local tools
          if C_TradeSkillUI.GetRecipeRequirements then
            local okR, reqs = pcall(C_TradeSkillUI.GetRecipeRequirements, sid)
            if okR and type(reqs) == "table" then
              tools = {}
              for _, q in ipairs(reqs) do
                if type(q) == "table" and q.name then
                  tools[#tools + 1] = q.name
                  if q.met then db.toolMet[q.name] = time() else db.toolMet[q.name] = nil end
                end
              end
            end
          end
          observe(sid, kind, rank, info and info.numSkillUps, tools)
        end
      end
      return
    end
  end
  if GetTradeSkillLine and GetNumTradeSkills then
    local line, rank, maxRank = GetTradeSkillLine()
    local p = line and profOfName(line)
    if p then
      if rank and rank > 0 then c.skills[p] = { rank, maxRank or 0 } end
      for i = 1, GetNumTradeSkills() do
        local name, kind, _, _, _, ups = GetTradeSkillInfo(i)
        if name and kind ~= "header" and kind ~= "subheader" then
          local link = (GetTradeSkillRecipeLink and GetTradeSkillRecipeLink(i)) or (GetTradeSkillItemLink and GetTradeSkillItemLink(i))
          local sid = recipeOf(p, link, name)
          if sid then
            c.known[sid] = true
            observe(sid, kind, rank, ups, GetTradeSkillTools and toolNames(GetTradeSkillTools(i)) or nil)
          end
        end
      end
    end
  end
end

local function readCrafts() -- enchanting has the craft window in classic
  if not (db and GetNumCrafts and GetCraftInfo) then return end
  local c = me()
  local line, rank, maxRank
  if GetCraftDisplaySkillLine then line, rank, maxRank = GetCraftDisplaySkillLine() end
  local p = (line and profOfName(line)) or 10
  if p ~= 10 then return end -- (beast training also uses this window)
  if rank and rank > 0 then c.skills[p] = { rank, maxRank or 0 } end
  for i = 1, GetNumCrafts() do
    local name, _, kind = GetCraftInfo(i)
    if name and kind ~= "header" then
      local link = GetCraftRecipeLink and GetCraftRecipeLink(i) or (GetCraftItemLink and GetCraftItemLink(i))
      local sid = recipeOf(p, link, name)
      if sid then
        c.known[sid] = true
        observe(sid, kind, rank, nil, GetCraftSpellFocus and toolNames(GetCraftSpellFocus(i)) or nil)
      end
    end
  end
end

-- the ranks a trainer teaches (17.12.2026: the data lists some trainers for ranks they do not teach - Lawrence Schneider
-- for Journeyman Tailoring): db.trainerRanks[name][rank] = true (listed) / false (not listed though you could learn it now)
local RANK_WORD = { Apprentice = 1, Journeyman = 2, Expert = 3, Artisan = 4 }
local RANK_NEED = { 0, 50, 125, 200 } -- the skill a rank asks for
local function readTrainerRanks(seen)
  local who = UnitName and UnitName("npc")
  local best, bn = nil, 0
  for p, n in pairs(seen) do if n > bn then best, bn = p, n end end
  if not (who and best) then return end
  local listed = {}
  for i = 1, GetNumTrainerServices() do
    local name, sub, kind = GetTrainerServiceInfo(i)
    if name and kind ~= "header" then
      for word, k in pairs(RANK_WORD) do
        if name:find(word, 1, true) or (type(sub) == "string" and sub:find(word, 1, true)) then listed[k] = true end
      end
    end
  end
  db.trainerRanks = db.trainerRanks or {}
  local t = db.trainerRanks[who] or {}
  db.trainerRanks[who] = t
  local skill, maxRank, learned = NS.Skill(best)
  for k = 1, 4 do
    if listed[k] then t[k] = true
    elseif learned and skill and maxRank and k > 1 and maxRank < k * 75 and maxRank >= (k - 1) * 75 and skill >= RANK_NEED[k] then
      -- the next rank, and you meet its skill: the trainer would list it (as one to learn) if they taught it
      t[k] = false
    end
  end
end

-- trainers: the recipes they teach. Once a profession's trainer was seen, a trainer recipe it did not list (a
-- specialization's, a quest's) is no longer planned.
local function readTrainer()
  if not (db and GetNumTrainerServices and GetTrainerServiceInfo) then return end
  -- (the trainer window's filters are left as they are: changing them from addon code taints the window)
  local idx, seen = nameIndex(), {}
  for i = 1, GetNumTrainerServices() do
    local name, _, kind = GetTrainerServiceInfo(i)
    if name and kind ~= "header" then
      for p in pairs(PROF_SPELL) do
        local sid = idx[p .. ":" .. name]
        if sid and NS.RECIPES[sid][8] == 0 then
          db.trainer[sid] = true
          local cost = GetTrainerServiceCost and GetTrainerServiceCost(i)
          if type(cost) == "number" then db.trainerCost[sid] = cost end
          seen[p] = (seen[p] or 0) + 1
        end
      end
    end
  end
  for p, n in pairs(seen) do
    if n >= 3 then db.trainerSeen[p] = true end
  end
  readTrainerRanks(seen)
  -- where this trainer stands, on this client's own map (you stand next to them): it replaces the list's position
  local who = UnitName and UnitName("npc")
  local best, bn = nil, 0
  for p, n in pairs(seen) do if n > bn then best, bn = p, n end end
  if who and best and C_Map and C_Map.GetBestMapForUnit then
    local mapID = C_Map.GetBestMapForUnit("player")
    local pos = mapID and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapID, "player")
    if pos then
      local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
      db.trainerPos[who] = { p = best, mapID = mapID, x = pos.x * 100, y = pos.y * 100, zone = info and info.name, t = time() }
      if NS.TrainerMoved then NS.TrainerMoved() end
    end
  end
end

-- vendors: what they ask for reagents and recipes (unlimited stock: always at that price)
local function readMerchant()
  if not (db and GetMerchantNumItems and GetMerchantItemLink) then return end
  for i = 1, GetMerchantNumItems() do
    local price, qty, avail, ext = NS.MerchantInfo(i)
    local link = GetMerchantItemLink(i)
    local id = link and tonumber(link:match("item:(%d+)"))
    if id and price and price > 0 and not ext and NS.wanted[id] then
      local unit = price / math.max(1, qty or 1)
      if avail == -1 then db.vendor[id] = unit
      else db.vendorLimited[id] = unit end -- (limited recipes: a price to plan with, not on the list as always there)
    end
  end
end

-- prices ---------------------------------------------------------------------------------------------------------------
-- db.prices[id] = { t = time of the scan, sorted unit prices and quantities: { p1, q1, p2, q2, ... } }
function NS.Listings(id) local e = db and db.prices[id]; return e end

-- what buying n units costs on the auction house: the n cheapest (nil: none listed); how many are listed
function NS.AHCost(id, n)
  local e = db and db.prices[id]
  if not e or not e[1] then return nil, 0 end
  local cost, got, last, total = 0, 0, nil, 0
  for i = 1, #e, 2 do
    local p, q = e[i], e[i + 1]
    total = total + q
    if got < n then
      local take = math.min(q, n - got)
      cost, got, last = cost + take * p, got + take, p
    end
  end
  if got < n then cost = cost + (n - got) * last * 1.25 end -- more than is listed: dearer (it will come back up)
  return cost, total
end

function NS.VendorPrice(id)
  -- seen at a vendor > the client's item data (Data.lua) > the few set by hand (Vendor.lua)
  local f = NS.VENDOR_FOREVER and NS.VENDOR_FOREVER[id]
  if not db then return f or NS.VENDOR[id] end
  return db.vendor[id] or f or NS.VENDOR[id]
end

function NS.ScanAge()
  return db and db.scanT and (time() - db.scanT) or nil
end

-- the scan's state: waiting (asked, the auction house has not sent it yet - big houses take a minute or more), then
-- reading (a % of the auctions); the window shows it (NS.ScanStatus) and is refreshed every second meanwhile
local scanning, waiting, token = false, false, 0
-- the scan comes in batches (133 120, 143 360 ... auctions): it is read once its size has stood still STABLE s
local STABLE, seenN, seenT, readN, watchUntil = 6, 0, 0, 0, 0
local waitT, readPct, readTotal = 0, 0, 0
local WAIT_MAX = 150
function NS.Scanning() return scanning or waiting end
function NS.ScanStatus()
  if waiting then
    if seenN > 0 then return string.format("receiving the scan: %d auctions... %d s", seenN, GetTime() - waitT) end
    return string.format("waiting for the auction house... %d s", GetTime() - waitT)
  end
  if scanning then return string.format("reading %d%% of %d auctions", readPct, readTotal) end
end

local function fingerprint()
  local A = C_AuctionHouse
  local n = A and A.GetNumReplicateItems and A.GetNumReplicateItems() or 0
  if n == 0 then return "0" end
  local parts = { n }
  for _, i in ipairs({ 0, math.floor(n / 3), math.floor(n * 2 / 3), n - 1 }) do
    local ok, _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = pcall(A.GetReplicateItemInfo, i)
    parts[#parts + 1] = ok and (tostring(id) .. "x" .. tostring(count) .. "@" .. tostring(buyout)) or "?"
  end
  return table.concat(parts, ",")
end

-- the scan the client holds, read a part each frame (60 ms) - only the items we want
local function readScan()
  local A = C_AuctionHouse
  if not (A and A.GetNumReplicateItems and A.GetReplicateItemInfo) then return end
  local total = A.GetNumReplicateItems() or 0
  if total == 0 then return end
  local fp = fingerprint()
  readN = total
  token = token + 1
  local my, data = token, {}
  scanning, waiting, readPct, readTotal = true, false, 0, total
  msg(string.format("Reading the scan: %d auctions...", total))
  NS.Refresh()
  local lastDraw = 0
  local clock = debugprofilestop
  local function finish()
    if my ~= token then return end
    local now = time()
    for id in pairs(NS.wanted) do
      local l = data[id]
      if l then
        table.sort(l, function(x, y) return x[1] < y[1] end)
        local e, n = { t = now }, 0
        for _, a in ipairs(l) do
          -- the same price twice: one entry
          if n > 0 and math.abs(e[n * 2 - 1] - a[1]) < 0.5 then e[n * 2] = e[n * 2] + a[2]
          else
            if n >= KEEP_LISTINGS then break end
            n = n + 1
            e[n * 2 - 1], e[n * 2] = math.floor(a[1] + 0.5), a[2]
          end
        end
        db.prices[id] = e
      else
        db.prices[id] = nil -- none listed now
      end
    end
    db.scanT, db.scanPrint, scanning = now, fp, false
    msg(string.format("Prices read from the full scan (%d auctions).", total))
    NS.Replan()
  end
  local function part(first)
    if my ~= token then return end
    local stop, i = clock() + READ_MS, first
    while i < total do
      local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = A.GetReplicateItemInfo(i)
      if id and NS.wanted[id] and buyout and buyout > 0 then
        count = (count and count > 0) and count or 1
        local l = data[id]
        if not l then l = {}; data[id] = l end
        l[#l + 1] = { buyout / count, count }
      end
      i = i + 1
      if i % 200 == 0 and clock() >= stop then break end
    end
    readPct = math.floor(i / total * 100)
    if GetTime() - lastDraw > 0.25 then lastDraw = GetTime(); NS.Refresh() end
    if i < total then C_Timer.After(0, function() part(i) end) else finish() end
  end
  part(0)
end

-- called every second while a scan is awaited or batches are coming: reads the list once it is complete
local function checkScan()
  if scanning or not db then return end
  local A = C_AuctionHouse
  local n = A and A.GetNumReplicateItems and A.GetNumReplicateItems() or 0
  if n == 0 then return end
  if n ~= seenN then seenN, seenT = n, GetTime(); NS.Refresh(); return end
  if GetTime() - seenT < STABLE then return end
  if n == readN then return end                          -- read already
  if readN == 0 and fingerprint() == db.scanPrint then readN = n; return end -- read before the last /reload
  readScan()
end
NS.ScanBatches = function() return seenN end

function NS.CooldownLeft()
  local last = db and db.lastScan or 0
  -- (another addon's scan time, read along)
  if type(AHDealsDB) == "table" and type(AHDealsDB.lastScan) == "number" and AHDealsDB.lastScan > last then
    last = AHDealsDB.lastScan
  end
  return math.max(0, COOLDOWN - (time() - last))
end

function NS.StartScan()
  if not NS.ahOpen then msg("Open the auction house first."); return end
  if scanning or waiting then return end
  if NS.CooldownLeft() > 0 then
    -- another addon's scan may be waiting to be read
    readN, watchUntil = 0, GetTime() + 15; checkScan()
    if not scanning then msg(string.format("The next full scan is possible in %d:%02d.", math.floor(NS.CooldownLeft() / 60), NS.CooldownLeft() % 60)) end
    return
  end
  if not (C_AuctionHouse and C_AuctionHouse.ReplicateItems) then msg("This client has no full scan."); return end
  db.lastScan = time()
  waiting, waitT = true, GetTime()
  local startN = C_AuctionHouse.GetNumReplicateItems and C_AuctionHouse.GetNumReplicateItems() or 0
  msg("Full scan asked - the auction house sends it in up to a minute or two (the % shows in the window).")
  NS.Refresh()
  C_AuctionHouse.ReplicateItems()
  -- every second: the window's counter, and the scan read as soon as it is there (its event is not waited for)
  local ticker
  ticker = C_Timer.NewTicker(1, function()
    if not waiting then ticker:Cancel(); return end
    checkScan()
    if waiting and seenN == startN and GetTime() - waitT > WAIT_MAX then
      waiting = false
      ticker:Cancel()
      msg("The auction house sent no scan. Only one full scan per 15 minutes is allowed for all addons together - "
        .. "if another addon scanned in that time, try again later (or that addon's scan is read when you open the window).")
    end
    NS.Refresh()
  end)
end

-- a commodity search seen while buying: its prices replace the scan's for that item
function NS.NotePrices(id, list)
  if not db or not NS.wanted[id] then return end
  local e = { t = time() }
  for _, a in ipairs(list) do
    if #e >= KEEP_LISTINGS * 2 then break end
    e[#e + 1], e[#e + 2] = a[1], a[2]
  end
  db.prices[id] = e
end

-- how many of an item go in one stack (recipes, tools and gear: 1)
function NS.MaxStack(id)
  local s = CI.GetItemMaxStackSizeByID and CI.GetItemMaxStackSizeByID(id)
  if not s then s = select(8, NS.GetItemInfo(id)) end
  local cls = select(12, NS.GetItemInfo(id))
  if cls == 9 then return 1 end -- (a recipe)
  return s
end

-- bought on the auction house, on its way by mail: never more than was wanted, and one at a time for things that
-- do not stack (one auction of a recipe is one recipe, whatever count the auction house shows for it)
function NS.AddInMail(id, q, want)
  if not (db and id and q and q > 0) then return end
  if want and want > 0 then q = math.min(q, want) end
  local stack = NS.MaxStack(id)
  if stack == 1 then q = 1 end
  db.inMail = db.inMail or {}
  local m = db.inMail[id]
  if m then m.n = m.n + q else db.inMail[id] = { base = NS.ItemCount(id, true) or 0, n = q, t = time() } end
  return q
end

-- seconds per craft: as timed while you crafted it, else its cast time (+ a short pause), else 3.5 s
function NS.CraftTime(sid)
  local t = db and db.ctime and db.ctime[sid]
  if t then return t end
  local ms
  if C_Spell and C_Spell.GetSpellInfo then
    local ok, info = pcall(C_Spell.GetSpellInfo, sid)
    if ok and type(info) == "table" then ms = info.castTime end
  elseif GetSpellInfo then
    ms = select(4, GetSpellInfo(sid))
  end
  if ms and ms > 0 then return ms / 1000 + 0.4 end
  return 3.5
end

function NS.Duration(s)
  s = math.floor((s or 0) + 0.5)
  if s < 60 then return s .. "s" end
  if s < 3600 then return string.format("%d:%02d", math.floor(s / 60), s % 60) end
  return string.format("%dh %02dm", math.floor(s / 3600), math.floor(s % 3600 / 60))
end

-- where an item you have is, when not in the bags: "bank", "mailbox", or nil
function NS.WhereIs(id)
  if (NS.ItemCount(id) or 0) > 0 then return "bags" end
  if (NS.ItemCount(id, true) or 0) > 0 then return "bank" end
  if NS.Have(id) > 0 then return "mailbox" end
end

-- bags and bank: what is already there
function NS.Have(id)
  local cur = NS.ItemCount(id, true) or 0
  -- bought on the auction house and still in the mailbox: counted too (until it is in the bags, or a day has passed)
  local m = db and db.inMail and db.inMail[id]
  if m then
    if NS.MaxStack(id) == 1 and m.n > 1 then m.n = 1 end -- (an old count from before: one recipe, not 36)
    if cur >= m.base + m.n or time() - (m.t or 0) > 86400 then db.inMail[id] = nil
    else return m.base + m.n end
  end
  return cur
end

-- events ---------------------------------------------------------------------------------------------------------------
local replanQueued = false
-- planning takes a moment (a fifth of a second for all professions): it is done while the window is open, or when
-- something needs the plan (a trainer, a vendor, Craft next) - otherwise it waits, marked as due (NS.planDue)
function NS.EnsurePlan()
  if NS.CraftAllRunning and NS.CraftAllRunning() then return end -- (frozen while Craft all runs)
  if NS.planDue and NS.PlanAll then NS.planDue = false; NS.PlanAll() end
end
-- p: only that profession changed (a skill-up) - the others are kept; nil: all of them
local replanOnly -- (the queued one: a profession, or false for all)
function NS.Replan(p)
  if not (NS.WindowShown and NS.WindowShown()) and NS.plans then NS.planDue = true; return end
  -- (while Craft all runs, the plan stays as it is: it is planned again when it stops)
  if NS.CraftAllRunning and NS.CraftAllRunning() then NS.replanAfterRun = true; NS.Refresh(); return end
  if replanQueued then
    if replanOnly ~= p then replanOnly = false end
    return
  end
  replanQueued, replanOnly = true, p or false
  C_Timer.After(0.3, function()
    replanQueued = false
    if NS.PlanAll then NS.PlanAll(replanOnly or nil) end
    NS.Refresh()
  end)
end
function NS.Refresh() if NS.RefreshUI then NS.RefreshUI() end end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_LEVEL_UP", "UNIT_SPELLCAST_SUCCEEDED", "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL", "TRADE_SKILL_SHOW",
  "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE", "CRAFT_SHOW", "CRAFT_UPDATE", "TRAINER_SHOW", "TRAINER_UPDATE",
  "MERCHANT_SHOW", "MERCHANT_UPDATE", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "REPLICATE_ITEM_LIST_UPDATE",
  "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED", "ZONE_CHANGED_NEW_AREA", "MAIL_CLOSED", "LEARNED_SPELL_IN_TAB", "NEW_RECIPE_LEARNED" }) do
  pcall(ev.RegisterEvent, ev, e)
end
local itemTimer, bagTimer, tsTimer
ev:SetScript("OnEvent", function(_, e, a1, ...)
  if e == "ADDON_LOADED" then
    if a1 ~= ADDON then return end
    ProfessionatorDB = type(ProfessionatorDB) == "table" and ProfessionatorDB or {}
    db = ProfessionatorDB
    NS.db = db
    for _, k in ipairs({ "chars", "prices", "vendor", "vendorLimited", "trainer", "trainerSeen", "skip", "include", "gain", "fix", "obs", "tools", "trainerCost", "toolMet", "reagents", "made", "trainerPos", "trainerRanks" }) do
      if type(db[k]) ~= "table" then db[k] = {} end
    end
    db.skip = {} -- (recipes left out by right-click: gone - the plan is only what the character's skills call for)
    if (db.v or 0) < 2 then db.fix = {}; db.v = 2 end -- (v1 moved yellow/grey too far on one color: refit from db.obs)
    if db.target ~= 150 and db.target ~= 300 then db.target = 300 end
    -- fixed (no settings in the window): a craft's time is worth 1g - speed over gold: recipes that stay orange (one
    -- craft a point) win over cheap ones turning yellow/green (2-4 crafts a point) unless those are far cheaper; buying
    -- up to 30 % over the planned price
    db.speed, db.buffer, db.tolerance = 10000, 10, 30
    if type(db.useOwned) ~= "boolean" then db.useOwned = true end
    db.autoReplace = false -- (no auto-replace: answer the game's "replace the enchant?" yourself)
    db.stopGreen = false -- (Craft all runs to the step's end; the plan's steps already account for the colors)
    for _, reg in pairs(db.reagents) do for i = 1, #reg, 2 do NS.wanted[reg[i]] = true end end -- (replace enchants without asking: on unless unticked)
    for p in pairs(PROF_SPELL) do if db.include[p] == nil then db.include[p] = true end end
    return
  end
  if not db then return end
  if e == "PLAYER_LOGIN" then
    NS.PollSkills()
    if C_Timer.NewTicker then
      C_Timer.NewTicker(POLL, NS.PollSkills)
      C_Timer.NewTicker(1, function() if NS.ahOpen and (waiting or GetTime() < watchUntil) then checkScan() end end)
    end
  elseif e == "SKILL_LINES_CHANGED" or e == "CHAT_MSG_SKILL" or e == "PLAYER_LEVEL_UP" then
    C_Timer.After(0.2, NS.PollSkills) -- (the skill line is updated right after the event)
  elseif e == "UNIT_SPELLCAST_SUCCEEDED" then
    local unit, _, sid = a1, ...
    if unit == "player" and sid and NS.RECIPES[sid] then
      -- the time one craft really takes (cast + the pause between two in a row): learned per recipe, as an average
      local now = GetTime()
      if lastCast and lastCast.sid == sid and db then
        local dt = now - lastCast.t
        if dt > 0.3 and dt < 15 then
          db.ctime = db.ctime or {}
          local o = db.ctime[sid]
          db.ctime[sid] = o and (o * 0.7 + dt * 0.3) or dt
        end
      end
      lastCast = { sid = sid, rank = NS.Skill(NS.RECIPES[sid][1]), t = now }
    end
  elseif e == "TRADE_SKILL_SHOW" or e == "TRADE_SKILL_UPDATE" or e == "TRADE_SKILL_LIST_UPDATE" then
    -- (these come in bursts, and after every craft: read the window once they settle)
    if tsTimer then tsTimer:Cancel() end
    local delay = (e == "TRADE_SKILL_SHOW") and 0.2 or 1.0
    tsTimer = C_Timer.NewTimer and C_Timer.NewTimer(delay, function() tsTimer = nil; readTradeSkills(); NS.Replan() end)
    if not tsTimer then readTradeSkills(); NS.Replan() end
  elseif e == "CRAFT_SHOW" or e == "CRAFT_UPDATE" then
    readCrafts(); NS.Replan()
  elseif e == "LEARNED_SPELL_IN_TAB" or e == "NEW_RECIPE_LEARNED" then
    if type(a1) == "number" and NS.RECIPES[a1] then me().known[a1] = true end
    if NS.ResetItemBlocks then NS.ResetItemBlocks() end -- (a new specialization may open recipes)
    NS.Replan()
  elseif e == "TRAINER_SHOW" or e == "TRAINER_UPDATE" then
    NS.EnsurePlan()
    readTrainer(); NS.Replan()
    if e == "TRAINER_SHOW" and NS.TrainerReminder then C_Timer.After(0.5, NS.TrainerReminder) end
  elseif e == "MERCHANT_SHOW" or e == "MERCHANT_UPDATE" then
    readMerchant()
    NS.EnsurePlan()
    if NS.OnMerchant then NS.OnMerchant() end
  elseif e == "AUCTION_HOUSE_SHOW" then
    NS.ahOpen = true
    if NS.OnAHShow then NS.OnAHShow() end
    watchUntil = GetTime() + 30
    NS.Refresh()
  elseif e == "AUCTION_HOUSE_CLOSED" then
    NS.ahOpen = false
    token = token + 1; scanning, waiting = false, false
    NS.Refresh()
  elseif e == "REPLICATE_ITEM_LIST_UPDATE" then
    watchUntil = GetTime() + 30 -- (a batch came: the poll below reads the list once it stops growing)
  elseif e == "BAG_UPDATE_DELAYED" then
    -- (17.12.2026: no planning on a bag change - a potion, loot, every craft froze the game for the plan of every
    -- profession.) The route stays as recommended anyway; the window's "have" counts are updated once the bags settle,
    -- and only while it shows. The plan itself follows at the next skill-up, trainer, vendor, mailbox or option.
    if NS.WindowShown and NS.WindowShown() then
      if bagTimer then bagTimer:Cancel() end
      local function update() bagTimer = nil; if NS.RefreshHave then NS.RefreshHave() end; NS.Refresh() end
      bagTimer = C_Timer.NewTimer and C_Timer.NewTimer(0.5, update)
      if not bagTimer then update() end
    end
    -- the Craft next key: only while a profession window is open (the only time it crafts)
    if NS.UpdateCraftNext and NS.GuideProf and NS.ProfWindowOpen and NS.ProfWindowOpen(NS.GuideProf()) then
      NS.UpdateCraftNext(NS.GuideProf())
    end
    if MerchantFrame and MerchantFrame:IsShown() and NS.OnMerchant then NS.OnMerchant() end
  elseif e == "MAIL_CLOSED" then
    -- the mailbox was open: what was bought is taken or used now - count what the bags and bank really hold
    if db.inMail then wipe(db.inMail) end
    NS.Replan()
  elseif e == "ZONE_CHANGED_NEW_AREA" then
    NS.Replan() -- (the nearest trainers change with the zone)
  elseif e == "GET_ITEM_INFO_RECEIVED" then
    if itemTimer then return end
    itemTimer = true
    C_Timer.After(0.5, function() itemTimer = nil; byName = nil; NS.Refresh() end)
  end
end)
