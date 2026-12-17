local ADDON, NS = ...

-- Professionator: the Guide's Craft / Enchant button. One click casts the step's recipe; an enchant goes onto an item
-- of its slot - the one you wear, else the first in your bags - as the macro "/cast <enchant>" + "/use <slot>" would.
-- The game's "replace the enchant?" question is answered Yes by itself when "Auto-replace" is ticked (and only for an
-- enchant this button started, within 5 s).
-- The button is a secure action button (casting needs one): it cannot change in combat - the guide waits until after.

-- the slot an enchant goes on, by the English name of the spell ("Enchant Bracer - Minor Health"): the inventory slot
-- and the equip locations an item there must have
local SLOTS = {
  { "Enchant 2H Weapon", 16, { INVTYPE_2HWEAPON = true } },
  { "Enchant Weapon", 16, { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_2HWEAPON = true } },
  { "Enchant Shield", 17, { INVTYPE_SHIELD = true } },
  { "Enchant Bracer", 9, { INVTYPE_WRIST = true } },
  { "Enchant Chest", 5, { INVTYPE_CHEST = true, INVTYPE_ROBE = true } },
  { "Enchant Cloak", 15, { INVTYPE_CLOAK = true } },
  { "Enchant Boots", 8, { INVTYPE_FEET = true } },
  { "Enchant Gloves", 10, { INVTYPE_HAND = true } },
}

local function slotOf(sid)
  local r = NS.RECIPES[sid]
  if not r or r[1] ~= 10 or r[2] ~= 0 then return nil end
  local name = NS.SpellName(sid) or ""
  for _, s in ipairs(SLOTS) do
    if name:find(s[1], 1, true) == 1 then return s end
  end
end

local function containerAPI()
  local C = C_Container
  local num = (C and C.GetContainerNumSlots) or GetContainerNumSlots
  local id = (C and C.GetContainerItemID) or GetContainerItemID
  return num, id
end

-- the item to enchant: "/use" text for the macro, and its name (nil: none of that slot)
function NS.EnchantTarget(sid)
  local s = slotOf(sid)
  if not s then return nil end
  local worn = GetInventoryItemID and GetInventoryItemID("player", s[2])
  if worn then
    local loc = select(9, NS.GetItemInfo(worn))
    if not loc or s[3][loc] then return tostring(s[2]), NS.ItemName(worn) or "your item", s, { slot = s[2] } end
  end
  local num, id = containerAPI()
  if num and id then
    for bag = 0, 4 do
      for slot = 1, num(bag) or 0 do
        local item = id(bag, slot)
        local loc = item and select(9, NS.GetItemInfo(item))
        if loc and s[3][loc] then return bag .. " " .. slot, NS.ItemName(item) or "an item in your bags", s, { bag = bag, slot = slot } end
      end
    end
  end
  return nil, nil, s
end

-- the macro of a step: what the button casts, and what it says it will do
function NS.CraftMacro(sid)
  local name = NS.SpellName(sid)
  if not name then return nil, "no spell name" end
  local s = slotOf(sid)
  if s then
    local use, what = NS.EnchantTarget(sid)
    if not use then return nil, "no " .. s[1]:gsub("^Enchant ", ""):lower() .. " item worn or in your bags" end
    return "/cast " .. name .. "\n/use " .. use, "enchants " .. what
  end
  return "/cast " .. name, "crafts one"
end

-- Crafting with the modern profession system (WoW Forever: recipes cannot be cast with /cast): C_TradeSkillUI's
-- CraftRecipe, and CraftEnchant with the item to enchant. Called from the buttons' click (the game wants a click), with
-- the profession window open on that profession. Classic clients keep the macro.
local MODERN = C_TradeSkillUI and C_TradeSkillUI.CraftRecipe and true or false
NS.MODERN_CRAFT = MODERN

local function itemLocation(where)
  if not (where and ItemLocation) then return nil end
  if where.bag then return ItemLocation:CreateFromBagAndSlot(where.bag, where.slot) end
  return ItemLocation:CreateFromEquipmentSlot(where.slot)
end

function NS.DoCraft(sid, count)
  count = math.max(1, count or 1)
  if not (MODERN and sid) then return end
  local r = NS.RECIPES[sid]
  if not r then return end
  local cap = NS.CapBlocked and NS.CapBlocked(r[1])
  if cap then
    NS.msg("Your " .. NS.ProfName(r[1]) .. " is at its cap (" .. cap .. ") - learn the next rank first, or the crafts give no skill.")
    return
  end
  -- the profession window must be open on this profession
  local ready = C_TradeSkillUI.IsTradeSkillReady and C_TradeSkillUI.IsTradeSkillReady()
  local info = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
  local openP = info and info.professionName and NS.ProfOfName(info.professionName)
  if ready == false or (openP and openP ~= r[1]) or not openP then
    NS.msg("Open the " .. NS.ProfName(r[1]) .. " window first (the game crafts from it).")
    return
  end
  if r[1] == 10 and r[2] == 0 then
    local _, what, s, where = NS.EnchantTarget(sid)
    local loc = itemLocation(where)
    if not loc then NS.msg("No " .. (s and s[1]:gsub("^Enchant ", ""):lower() or "") .. " item worn or in your bags to enchant."); return end
    local ok, err
    if C_TradeSkillUI.CraftEnchant then
      ok, err = pcall(C_TradeSkillUI.CraftEnchant, sid, count, {}, loc)
    else
      ok, err = pcall(C_TradeSkillUI.CraftRecipe, sid, count, {}, nil, loc)
    end
    if not ok then NS.msg("Could not enchant: " .. tostring(err)) end
    return
  end
  local ok, err = pcall(C_TradeSkillUI.CraftRecipe, sid, count)
  if not ok then NS.msg("Could not craft: " .. tostring(err)) end
  return ok
end

-- "Craft all": the current step's recipe, as many as the bags allow, until the skill reaches the step's end - or the
-- recipe turns green ("Stop at green"). The game crafts them one after another (C_TradeSkillUI's repeat) and starts
-- the next craft the moment one ends, and an addon cannot cancel a craft that has begun - so the repeat is ended one
-- craft ahead: once the craft under way can reach the stop (skill + its gain), it is the last. A yellow/green craft
-- that then gives no skill-up leaves you a point short: the chat says so (press Craft all again).
local run -- { sid, p, to (the stop), why, t (last sign of life), ending }
local runTicker

-- the skill now, fresh from the open profession window when it can (the skill lines lag behind)
local function skillNow(p)
  if C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo then
    local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
    if ok and type(info) == "table" and info.skillLevel and info.professionName and NS.ProfOfName(info.professionName) == p then
      return info.skillLevel
    end
  end
  NS.ReadSkills()
  return (NS.Skill(p))
end

local function greenAt(sid)
  local e = NS.Eff(sid)
  return math.ceil((e[4] + e[5]) / 2)
end

local function finish(msg)
  run = nil
  if runTicker then runTicker:Cancel(); runTicker = nil end
  if msg then NS.msg(msg) end
  NS.replanAfterRun = nil
  NS.Replan()
end
local function stopRun(why)
  if run and C_TradeSkillUI and C_TradeSkillUI.StopRecipeRepeat then pcall(C_TradeSkillUI.StopRecipeRepeat) end
  finish(why)
end
function NS.CraftAllRunning() return run ~= nil end
function NS.StopCraftAll() stopRun("Crafting stopped.") end

-- checked on every skill change and every half second: end the repeat in time, and say how it ended
local function check()
  if not run then return end
  local now = skillNow(run.p)
  local gain = (NS.Eff(run.sid).k or 1)
  local green = false
  if NS.db.stopGreen then
    local okI, info = pcall(C_TradeSkillUI.GetRecipeInfo, run.sid)
    green = okI and type(info) == "table" and info.relativeDifficulty ~= nil and info.relativeDifficulty >= 2
  end
  if now >= run.to or green then
    if C_TradeSkillUI.StopRecipeRepeat then pcall(C_TradeSkillUI.StopRecipeRepeat) end
    finish(green and now < run.to and string.format("%s turned green at %d - stopped.", NS.RecipeName(run.sid), now)
      or string.format("%s reached %d - stopped.%s", NS.ProfName(run.p), now, run.why == "green" and " (the recipe is green now)" or ""))
    return
  end
  -- the craft under way can reach the stop: no more after it - only when it surely gives a point (orange): a
  -- yellow/green craft may not, and the game does not let an addon start another craft by itself, so there the
  -- repeat runs on and is stopped when the skill arrives (at worst one craft more)
  local ch = NS.Chance(NS.Eff(run.sid), now)
  if not run.ending and now + gain >= run.to and ch and ch >= 1 then
    run.ending = true
    if C_TradeSkillUI.StopRecipeRepeat then pcall(C_TradeSkillUI.StopRecipeRepeat) end
  end
  local casting = (UnitCastingInfo and UnitCastingInfo("player")) or (C_TradeSkillUI.IsRecipeRepeating and C_TradeSkillUI.IsRecipeRepeating())
  if casting or (NS.ReplacePopup and NS.ReplacePopup()) then
    run.t = GetTime()
  elseif GetTime() - run.t > (run.ending and 1.2 or 4) then
    if run.ending then
      finish(string.format("Stopped at %d: the last craft gave no skill-up - press Craft all again for the last point.", now))
    elseif NS.CanMake(run.sid) == 0 then
      finish(string.format("Stopped at %d: out of materials for %s.", now, NS.RecipeName(run.sid)))
    else
      finish(nil) -- (out of materials, or stopped by hand)
    end
  end
end
local runEv = CreateFrame("Frame")
for _, e in ipairs({ "CHAT_MSG_SKILL", "SKILL_LINES_CHANGED", "TRADE_SKILL_ITEM_CRAFTED_RESULT", "UNIT_SPELLCAST_SUCCEEDED" }) do
  pcall(runEv.RegisterEvent, runEv, e)
end
runEv:SetScript("OnEvent", function() if run then check(); C_Timer.After(0.05, check) end end)

function NS.CraftAll(p)
  if run then NS.StopCraftAll(); return end
  if not MODERN then NS.msg("Craft all needs the modern profession window."); return end
  local seg = p and NS.CurrentStep(p)
  if not seg then return end
  if not NS.Knows(seg.sid) then NS.msg("Learn " .. NS.RecipeName(seg.sid) .. " first."); return end
  local n = NS.CanMake(seg.sid)
  if n == 0 then NS.msg("No materials for " .. NS.RecipeName(seg.sid) .. " in your bags."); return end
  local skill = skillNow(p)
  local stop, why = seg.to, "step"
  if NS.db.stopGreen then
    local g = greenAt(seg.sid)
    if g > skill and g < stop then stop, why = g, "green" end
  end
  local gain = (NS.Eff(seg.sid).k or 1)
  -- one craft can reach the stop and surely gives a point (orange): just one
  local ch0 = NS.Chance(NS.Eff(seg.sid), skill)
  if skill + gain >= stop and ch0 and ch0 >= 1 then n = 1 end
  run = { sid = seg.sid, p = p, to = stop, why = why, t = GetTime(), ending = n == 1 }
  NS.msg(string.format("Crafting %s until %d%s (up to %d, skill %d now).", NS.RecipeName(seg.sid), stop,
    why == "green" and " (where it turns green)" or "", n, skill))
  if NS.DoCraft(seg.sid, n) == false then run = nil; return end
  runTicker = C_Timer.NewTicker(0.5, check)
  NS.Refresh()
end

-- auto-replace: the game's "replace the existing enchant?" answered Yes while "Auto-replace enchants" is ticked. The
-- addon presses Yes itself; if the game does not let it (the question stays), the next press of Enchant / Craft next
-- (or its key) clicks Yes instead - a real click, which the game allows (NS.confirmMacro: their macro meanwhile).
local lastClick = 0
function NS.CraftClicked() lastClick = GetTime() end

-- the question's frame and its Yes button. Old clients: StaticPopup1-4 with which = "REPLACE_ENCHANT". The Midnight
-- client (Forever) builds dialogs differently: then any shown dialog-level frame whose text reads like the question
-- (the game's own REPLACE_ENCHANT text, "Do you want to replace ... with ...?"), and in it the button saying Yes.
local pattern
local function questionPattern()
  if pattern then return pattern end
  local t = (StaticPopupDialogs and StaticPopupDialogs.REPLACE_ENCHANT and StaticPopupDialogs.REPLACE_ENCHANT.text)
    or REPLACE_ENCHANT or 'Do you want to replace "%s" with "%s"?'
  t = t:gsub("%%%d?%$?s", "\001"):gsub("%%%d?%$?d", "\002")       -- (the game's %s / %d, also %1$s)
  t = t:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("\001", ".-"):gsub("\002", "%%d+")
  pattern = t
  return pattern
end

local function regionsMatch(f, depth)
  local ok, regions = pcall(function() return { f:GetRegions() } end)
  if ok then
    for _, r in ipairs(regions) do
      if r.GetObjectType and r:GetObjectType() == "FontString" then
        local t = r:GetText()
        if type(t) == "string" and t:find(questionPattern()) then return true end
      end
    end
  end
  if depth > 0 then
    local okC, kids = pcall(function() return { f:GetChildren() } end)
    if okC then for _, k in ipairs(kids) do if regionsMatch(k, depth - 1) then return true end end end
  end
  return false
end

local YES_TEXT = { [YES or "Yes"] = true, ["Yes"] = true, [ACCEPT or "Accept"] = true, [OKAY or "Okay"] = true }
local function yesButton(f, depth)
  local okC, kids = pcall(function() return { f:GetChildren() } end)
  if not okC then return nil end
  for _, k in ipairs(kids) do
    if k.GetObjectType and k:GetObjectType() == "Button" and k.GetText and YES_TEXT[k:GetText() or ""] then return k end
  end
  if depth > 0 then
    for _, k in ipairs(kids) do local b = yesButton(k, depth - 1); if b then return b end end
  end
end

local cached
local function replacePopup(scanAll)
  for i = 1, (STATICPOPUP_NUMDIALOGS or 4) do
    local f = _G["StaticPopup" .. i]
    if f and f:IsShown() and (f.which == "REPLACE_ENCHANT" or regionsMatch(f, 1)) then
      return f, f.button1 or _G["StaticPopup" .. i .. "Button1"] or yesButton(f, 2)
    end
  end
  if cached and cached:IsShown() and regionsMatch(cached, 2) then return cached, yesButton(cached, 2) end
  if not (scanAll and EnumerateFrames) then return nil end
  local f = EnumerateFrames()
  while f do
    if f:IsShown() and not (f.IsForbidden and f:IsForbidden()) then
      local strata = f:GetFrameStrata()
      if (strata == "DIALOG" or strata == "FULLSCREEN_DIALOG") and regionsMatch(f, 1) then
        cached = f
        return f, yesButton(f, 2)
      end
    end
    f = EnumerateFrames(f)
  end
end
NS.ReplacePopup = replacePopup

local tried, poll = nil, 0
local watcher = CreateFrame("Frame")
watcher:SetScript("OnUpdate", function(_, dt)
  -- (only with auto-replace on - never touch the game's dialogs otherwise)
  if not (NS.db and NS.db.autoReplace) and not NS.confirmMacro then return end
  poll = poll + dt
  if poll < 0.1 then return end
  poll = 0
  local f, b = replacePopup(NS.db and NS.db.autoReplace and (GetTime() - lastClick < 6))
  if not f then
    if tried or NS.confirmMacro then
      tried = nil
      if NS.confirmMacro and not (InCombatLockdown and InCombatLockdown()) then
        NS.confirmMacro = nil
        if NS.UpdateCraftNext and NS.GuideProf then NS.UpdateCraftNext(NS.GuideProf()) end
        NS.Refresh()
      end
    end
    return
  end
  if not (NS.db and NS.db.autoReplace) then return end
  -- (the addon does not press Yes itself: clicking the game's own dialog from addon code taints the interface - then
  -- the game blocks other actions, like using an item from the bags. The next press of our buttons is the Yes.)
  if not NS.confirmMacro and not (InCombatLockdown and InCombatLockdown()) then
    -- still there: the game wants a real click - the next press of our buttons is that click
    local name = b and b.GetName and b:GetName()
    if name then
      NS.confirmMacro = "/click " .. name
      if NS.UpdateCraftNext and NS.GuideProf then NS.UpdateCraftNext(NS.GuideProf()) end
      NS.Refresh()
      NS.msg("Press Enchant / Craft next again to answer Yes.")
    end
  end
end)

-- an item in the bags: its bag and slot (nil: not there)
function NS.FindInBags(id)
  local C = C_Container
  local num = (C and C.GetContainerNumSlots) or GetContainerNumSlots
  local get = (C and C.GetContainerItemID) or GetContainerItemID
  if not (num and get) then return nil end
  for bag = 0, 4 do
    for slot = 1, num(bag) or 0 do
      if get(bag, slot) == id then return bag, slot end
    end
  end
end

-- /pd popup: what the addon sees of the question (to find it on clients that build dialogs differently)
function NS.PopupReport()
  local f, b = replacePopup(true)
  if not f then NS.msg("No replace-enchant question found (the text it looks for: " .. questionPattern() .. ")."); return end
  NS.msg(string.format("Question: %s (strata %s, which %s); Yes button: %s", tostring(f:GetName() or "no name"),
    tostring(f:GetFrameStrata()), tostring(f.which), b and tostring(b:GetName() or "no name") or "not found"))
end

-- a tool in the bags, bank or worn (also a profession tool slot): by its ID, by its name in any bag slot (a client
-- may give the same tool another item ID), or as the game itself said for a recipe that needs it (db.toolMet: the
-- profession window's "Requires: ..." met)
local function bagHasName(name)
  local C = C_Container
  local num = (C and C.GetContainerNumSlots) or GetContainerNumSlots
  local link = (C and C.GetContainerItemLink) or GetContainerItemLink
  if not (num and link) then return false end
  for bag = 0, 4 do
    for slot = 1, num(bag) or 0 do
      local l = link(bag, slot)
      if l and l:match("%[(.-)%]") == name then return true end
    end
  end
  return false
end
function NS.HasTool(id)
  if (NS.ItemCount(id, true) or 0) > 0 then return true end
  if NS.IsEquipped(id) then return true end
  local names = { NS.ItemName(id), NS.TOOLS[id] and NS.TOOLS[id].name }
  for _, name in ipairs(names) do
    if name then
      if NS.IsEquipped(name) then return true end
      if bagHasName(name) then return true end
      local met = NS.db and NS.db.toolMet and NS.db.toolMet[name]
      if met and time() - met < 600 then return true end -- (the window said so in the last 10 minutes)
    end
  end
  return false
end

-- /pd tools: what the addon sees of the tools
function NS.ToolReport()
  for id, t in pairs(NS.TOOLS) do
    local met = NS.db.toolMet and NS.db.toolMet[t.name]
    NS.msg(string.format("%s (%d): count %d, in bags by name %s, window said met %s -> %s", t.name, id,
      NS.ItemCount(id, true) or 0, tostring(bagHasName(NS.ItemName(id) or t.name)),
      met and (math.floor((time() - met) / 60) .. " min ago") or "never", NS.HasTool(id) and "HAVE" or "missing"))
  end
end

-- the buttons wait for the end of combat to change
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:SetScript("OnEvent", function() NS.Refresh() end)

-- what the bags allow: crafts of a recipe with the reagents in the bags now (the bank does not count), and what is
-- missing for n crafts ({ { id, count }, ... })
function NS.CanMake(sid)
  local reg, n = NS.Reagents(sid), math.huge
  for i = 1, #reg, 2 do
    local have = NS.ItemCount(reg[i]) or 0
    n = math.min(n, math.floor(have / reg[i + 1]))
  end
  return n == math.huge and 0 or n
end

function NS.Missing(sid, crafts)
  local reg, out = NS.Reagents(sid), {}
  for i = 1, #reg, 2 do
    local need = reg[i + 1] * crafts - (NS.ItemCount(reg[i]) or 0)
    if need > 0 then out[#out + 1] = { reg[i], need } end
  end
  return out
end

-- the step to do now in a profession: the first of its plan (the plan starts at the skill you have)
function NS.CurrentStep(p)
  if NS.EnsurePlan then NS.EnsurePlan() end
  local plan = NS.plans and NS.plans[p]
  if not plan then return nil end
  -- (the first step not yet done: while Craft all runs the plan waits, and your skill moves on through it)
  local skill = NS.Skill(p)
  for _, seg in ipairs(plan.segs) do if skill < seg.to then return seg end end
end

-- "Craft next": one button (and a key - Key Bindings > AddOns > Professionator, or /click ProfessionatorCraftNext)
-- that casts the current step of the profession picked in the Guide. Kept up to date out of combat.
local nextBtn = CreateFrame("Button", "ProfessionatorCraftNext", UIParent, "SecureActionButtonTemplate")
nextBtn:RegisterForClicks("AnyUp", "AnyDown")
nextBtn:SetAttribute("type", "macro")
nextBtn:SetScript("PreClick", function(self) NS.CraftClicked(); if MODERN and self.sid and not NS.confirmMacro then NS.DoCraft(self.sid) end end)
nextBtn:Hide()
BINDING_HEADER_PROFESSIONATOR = "Professionator"
_G["BINDING_NAME_CLICK ProfessionatorCraftNext:LeftButton"] = "Craft the next step"

-- the macro and text of the current step (nil: nothing to craft now) for the given profession
function NS.NextCraft(p)
  local seg = p and NS.CurrentStep(p)
  if not seg then return nil end
  local c = NS.Me()
  if not NS.Knows(seg.sid) then return nil, seg, "learn " .. NS.RecipeName(seg.sid) .. " first" end
  if NS.CanMake(seg.sid) == 0 then return nil, seg, "no reagents in your bags" end
  local macro, what = NS.CraftMacro(seg.sid)
  return macro, seg, what
end

local extra = {} -- other buttons that cast the same (the Guide's own "Craft next")
function NS.AddNextButton(b) extra[#extra + 1] = b end
function NS.UpdateCraftNext(p)
  if InCombatLockdown and InCombatLockdown() then return end
  local macro, seg = NS.NextCraft(p)
  local sid = macro and seg and seg.sid or nil
  -- (modern clients: the click crafts through C_TradeSkillUI - PreClick - and the macro stays empty)
  local text = NS.confirmMacro or (not MODERN and macro) or ""
  nextBtn:SetAttribute("macrotext", text)
  nextBtn.sid = sid
  for _, b in ipairs(extra) do
    b:SetAttribute("macrotext", text)
    b.sid = sid
    if macro or NS.confirmMacro then b:Enable() else b:Disable() end
    b:SetText(NS.confirmMacro and "Yes - replace" or "Craft next")
  end
end

-- at a trainer: the recipes the plans need that it teaches and you have not learned
function NS.TrainerReminder()
  local c, want = NS.Me(), {}
  if not (NS.plans and c and GetNumTrainerServices) then return end
  local teaches = {}
  for i = 1, GetNumTrainerServices() do
    local name, _, kind = GetTrainerServiceInfo(i)
    if name and kind ~= "header" then teaches[name] = kind end
  end
  for _, p in ipairs(NS.PROF_ORDER) do
    local plan = NS.plans[p]
    for _, seg in ipairs(plan and plan.segs or {}) do
      local n = NS.SpellName(seg.sid)
      if n and teaches[n] and teaches[n] ~= "used" and not NS.Knows(seg.sid) and not want[n] then
        want[n] = true
        want[#want + 1] = n .. (teaches[n] == "unavailable" and " |cff808080(later)|r" or "")
      end
    end
  end
  if #want > 0 then NS.msg("Learn here for your plan: " .. table.concat(want, ", ")) end
end

-- at a vendor: one button that buys the vendor materials still on the list (the Shopping page's list)
local vendorBtn
local function vendorList()
  local out, total = {}, 0
  local shop = NS.CurrentShop and NS.CurrentShop()
  if not (shop and GetMerchantNumItems) then return out, 0 end
  local need = {}
  NS.RefreshHave()
  for _, e in ipairs(shop.list) do if e.buy > 0 then need[e.id] = e.buy end end
  for i = 1, GetMerchantNumItems() do
    local link = GetMerchantItemLink(i)
    local id = link and tonumber(link:match("item:(%d+)"))
    local price, qty, avail, ext = NS.MerchantInfo(i)
    if id and need[id] and price and price > 0 and not ext and avail ~= 0 then
      local n = need[id]
      out[#out + 1] = { index = i, id = id, n = n, price = price / math.max(1, qty or 1) }
      total = total + n * price / math.max(1, qty or 1)
    end
  end
  return out, total
end

local function buyVendor()
  local list, total = vendorList()
  if #list == 0 then return end
  if GetMoney() < total then NS.msg("Not enough gold for the vendor materials (" .. NS.money(total) .. ")."); return end
  for _, it in ipairs(list) do
    local stack = (GetMerchantItemMaxStack and GetMerchantItemMaxStack(it.index)) or 20
    local left = it.n
    while left > 0 do
      local q = math.min(left, math.max(1, stack))
      BuyMerchantItem(it.index, q)
      left = left - q
    end
  end
  NS.msg(string.format("Bought %d vendor material(s) for %s.", #list, NS.money(total)))
  C_Timer.After(1, NS.Refresh)
end

function NS.OnMerchant()
  if not MerchantFrame then return end
  if not vendorBtn then
    vendorBtn = CreateFrame("Button", nil, MerchantFrame, "UIPanelButtonTemplate")
    vendorBtn:SetSize(170, 22)
    vendorBtn:SetPoint("TOPRIGHT", MerchantFrame, "BOTTOMRIGHT", 0, -2)
    vendorBtn:SetScript("OnClick", buyVendor)
    vendorBtn:SetScript("OnEnter", function(self)
      local list, total = vendorList()
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText("Professionator: the vendor materials on your shopping list")
      for _, it in ipairs(list) do
        GameTooltip:AddDoubleLine(it.n .. " x " .. (NS.ItemName(it.id) or "?"), NS.moneyShort(it.n * it.price), 1, 1, 1, 1, 1, 1)
      end
      GameTooltip:AddDoubleLine("Total", NS.moneyShort(total), 1, 0.82, 0, 1, 0.82, 0)
      GameTooltip:Show()
    end)
    vendorBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  local list, total = vendorList()
  if #list > 0 then
    vendorBtn:SetText(string.format("Buy %d mats (%s)", #list, NS.moneyShort(total)))
    vendorBtn:Show()
  else
    vendorBtn:Hide()
  end
end

-- a Professionator button on the profession window (as above the auction house): opens the Guide of that profession
local function currentProfession()
  local name
  if C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo then
    local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
    if ok and type(info) == "table" then name = info.professionName end
  end
  if not name and C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillLine then
    local ok, _, n = pcall(C_TradeSkillUI.GetTradeSkillLine)
    if ok and type(n) == "string" then name = n end
  end
  if not name and GetTradeSkillLine then name = GetTradeSkillLine() end
  local p = name and NS.ProfOfName(name)
  if not p and CraftFrame and CraftFrame:IsShown() then p = 10 end
  return p
end

local profButtons = {}
local function attach()
  for _, frameName in ipairs({ "ProfessionsFrame", "TradeSkillFrame", "CraftFrame" }) do
    local fr = _G[frameName]
    if fr and not profButtons[frameName] then
      local b = CreateFrame("Button", nil, fr, "UIPanelButtonTemplate")
      b:SetSize(120, 22); b:SetText("Professionator")
      b:SetPoint("BOTTOMRIGHT", fr, "TOPRIGHT", -24, 2)
      b:SetFrameStrata("HIGH")
      b:SetScript("OnClick", function()
        local p = currentProfession()
        if NS.ShowPage then NS.ShowPage("guide") end
        if p and NS.SetGuideProf then NS.SetGuideProf(p) end
      end)
      b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Professionator: the guide for this profession")
        GameTooltip:Show()
      end)
      b:SetScript("OnLeave", function() GameTooltip:Hide() end)
      profButtons[frameName] = b
      -- (opened or closed: the craft buttons follow)
      fr:HookScript("OnShow", function() C_Timer.After(0.2, NS.Refresh) end)
      fr:HookScript("OnHide", function() C_Timer.After(0, NS.Refresh) end)
    end
  end
end

-- at the skill cap of your rank (225/225) with the plan going on past it: crafting gives nothing until the next rank
-- is learned. Returns the cap, or nil.
function NS.CapBlocked(p)
  local skill, maxRank, learned = NS.Skill(p)
  local plan = NS.plans and NS.plans[p]
  if learned and maxRank and maxRank > 0 and skill >= maxRank and plan and plan.to > maxRank then return maxRank end
end

-- bag room for a recipe's products, craft by craft: the products fill the stacks of them you carry, then free slots;
-- the materials each craft uses come out of their stacks in bag order (bag 0 first), and a stack used up frees its slot
-- for the products (in an ordinary bag - not a profession bag). Returns how many crafts fit (up to `limit`; nil: an
-- enchant, nothing to count) and the free slots now.
function NS.BagRoomCrafts(sid, limit)
  local r = NS.RECIPES[sid]
  if not r or not r[2] or r[2] == 0 then return nil end
  local C = C_Container
  if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo and C.GetContainerNumFreeSlots) then return nil end
  local product = r[2]
  local stack = NS.MaxStack(product) or 1
  local made = math.max(1, NS.Made(sid) or 1)
  local reg = NS.Reagents(sid)
  local need = {}
  for i = 1, #reg, 2 do need[reg[i]] = (need[reg[i]] or 0) + reg[i + 1] end
  local free, partial = 0, 0
  local stacks = {} -- [item] = { { count, in an ordinary bag }, ... } in bag order
  -- (bags 0-4, and the reagent bag (5): materials can sit there, but nothing crafted goes in it)
  local last = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5
  for bag = 0, math.max(4, last) do
    local nFree, family = C.GetContainerNumFreeSlots(bag)
    local ordinary = (family or 0) == 0 and bag <= 4
    if ordinary then free = free + (nFree or 0) end
    for slot = 1, C.GetContainerNumSlots(bag) or 0 do
      local info = C.GetContainerItemInfo(bag, slot)
      if info and info.itemID then
        if info.itemID == product and ordinary and stack > 1 then
          partial = partial + math.max(0, stack - (info.stackCount or 0))
        end
        if need[info.itemID] then
          stacks[info.itemID] = stacks[info.itemID] or {}
          table.insert(stacks[info.itemID], { info.stackCount or 0, ordinary })
        end
      end
    end
  end
  local free0 = free
  limit = limit or 200
  local crafts = 0
  while crafts < limit do
    -- the materials: out of their stacks, first one first
    for id, n in pairs(need) do
      local left = n
      for _, st in ipairs(stacks[id] or {}) do
        if left <= 0 then break end
        if st[1] > 0 then
          local take = math.min(st[1], left)
          st[1] = st[1] - take; left = left - take
          if st[1] == 0 and st[2] then free = free + 1 end -- (an emptied slot)
        end
      end
      -- (what the bags do not hold is not this count's business - "Materials for" says it; it frees no slot)
    end
    -- the products: into stacks already there, then new slots
    local put = made
    local into = math.min(partial, put); partial = partial - into; put = put - into
    while put > 0 do
      if free <= 0 then return crafts, free0 end
      free = free - 1
      local into2 = math.min(stack, put); put = put - into2
      partial = partial + (stack - into2)
    end
    crafts = crafts + 1
  end
  return crafts, free0
end

-- what the game says a recipe needs right where you stand and you lack (an anvil, a forge, a cooking fire): names
function NS.UnmetRequirements(sid)
  local T = C_TradeSkillUI
  if not (T and T.GetRecipeRequirements) then return nil end
  local ok, reqs = pcall(T.GetRecipeRequirements, sid)
  if not ok or type(reqs) ~= "table" then return nil end
  local out = {}
  for _, q in ipairs(reqs) do
    if type(q) == "table" and q.met == false and q.name then out[#out + 1] = q.name end
  end
  return #out > 0 and out or nil
end

-- is this profession's window open? (the game crafts only from it)
function NS.ProfWindowOpen(p)
  local shown = false
  for _, frameName in ipairs({ "ProfessionsFrame", "TradeSkillFrame", "CraftFrame" }) do
    local fr = _G[frameName]
    if fr and fr:IsShown() then shown = true end
  end
  return shown and currentProfession() == p
end

local pf = CreateFrame("Frame")
for _, e in ipairs({ "TRADE_SKILL_SHOW", "CRAFT_SHOW", "ADDON_LOADED", "TRADE_SKILL_CLOSE", "CRAFT_CLOSE" }) do pcall(pf.RegisterEvent, pf, e) end
pf:SetScript("OnEvent", function(_, e, name)
  if e == "TRADE_SKILL_CLOSE" or e == "CRAFT_CLOSE" then C_Timer.After(0, NS.Refresh); return end
  if e == "ADDON_LOADED" and not (name == "Blizzard_Professions" or name == "Blizzard_TradeSkillUI" or name == "Blizzard_CraftUI") then return end
  C_Timer.After(0, attach)
  -- (the window open: its profession's guide follows, if the guide is shown)
  if e ~= "ADDON_LOADED" then
    C_Timer.After(0.2, function()
      local p = currentProfession()
      if p and NS.SetGuideProf and ProfessionatorFrame and ProfessionatorFrame:IsShown() then NS.SetGuideProf(p) end
    end)
  end
end)

-- The nearest trainer (Trainers.lua): for a profession and the rank needed - Journeyman to go past 75, Expert past 150,
-- Artisan past 225; a recipe needs a trainer that teaches its tier - of your faction, by distance from where you stand
-- (the world map's coordinates). The zone names of the list are found on the map once (name -> map ID).
local mapByName
local function buildMaps()
  if mapByName or not (C_Map and C_Map.GetBestMapForUnit) then return mapByName end
  mapByName = {}
  local here = C_Map.GetBestMapForUnit("player")
  local root, guard = here, 0
  while root and guard < 10 do
    local info = C_Map.GetMapInfo(root)
    if not info or not info.parentMapID or info.parentMapID == 0 then break end
    root, guard = info.parentMapID, guard + 1
  end
  if not root then mapByName = nil; return nil end
  local ok, kids = pcall(C_Map.GetMapChildrenInfo, root, nil, true)
  if ok and type(kids) == "table" then
    for _, m in ipairs(kids) do
      local prev = mapByName[m.name]
      -- (a name used twice - a zone and its town: the zone, the lower map type)
      if not prev or (m.mapType and prev.mapType and m.mapType < prev.mapType) then mapByName[m.name] = m end
    end
  end
  return mapByName
end

local worldCache = {}
local function worldPos(mapID, x, y)
  if not (C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
  local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
  if ok and cont and pos then return cont, pos.x, pos.y end
end

-- a trainer's place: where you stood when you last opened them (db.trainerPos - this client's own map), else the list's
local function placeOf(t)
  local seen = NS.db and NS.db.trainerPos and NS.db.trainerPos[t[4]]
  if seen and seen.mapID then return seen.mapID, seen.x, seen.y, seen.zone or t[6], true end
  if t.map and t[7] then return t.map, t[7], t[8], t[6], false end -- (the data's own map)
  local maps = buildMaps()
  local m = maps and maps[t[6]]
  if m and t[7] then return m.mapID, t[7], t[8], t[6], false end
end

local function trainerWorld(t)
  local c = worldCache[t]
  if c ~= nil then return c end
  local mapID, x, y, zone, exact = placeOf(t)
  if not mapID then worldCache[t] = false; return false end
  local cont, wx, wy = worldPos(mapID, x / 100, y / 100)
  c = cont and { cont = cont, x = wx, y = wy, mapID = mapID, mx = x, my = y, zone = zone, exact = exact } or false
  worldCache[t] = c
  return c
end
function NS.TrainerMoved() wipe(worldCache) end

-- who teaches a recipe: First Aid's artisan bandages (Heavy Mageweave, Runecloth, Heavy Runecloth - learned at 240+)
-- only the Triage doctors in Theramore / Hammerfall; else the nearest trainer of
-- that profession who teaches the recipe's tier
-- trainers by NPC id (TrainersForever.lua) as trainer entries
local npcLists = {}
-- trainers inside a dungeon: the data has no map position for them - the dungeon instead
local IN_DUNGEON = { [11073] = "Uldaman (dungeon, Badlands)", [5784] = "Wailing Caverns (The Barrens)",
  [255721] = "Dire Maul (Feralas)", [255724] = "Dire Maul (Feralas)" }
local function npcList(p, ids)
  local key = p .. ":" .. table.concat(ids, ",")
  if npcLists[key] then return npcLists[key] end
  local titles = {}
  for _, t in ipairs(NS.TRAINERS or {}) do titles[t[4]] = t[5] end
  local list = {}
  for _, id in ipairs(ids) do
    local n = NS.TRAINER_NPC and NS.TRAINER_NPC[id]
    if n then
      local zone
      if n[2] and n[2] > 0 and C_Map and C_Map.GetMapInfo then
        local info = C_Map.GetMapInfo(n[2]); zone = info and info.name
      end
      list[#list + 1] = { p, 9, (n[3] == "" and "AH" or n[3]), n[1], titles[n[1]] or (NS.ProfName(p) .. " Trainer"),
        IN_DUNGEON[id] or zone or "?", n[4], n[5], map = (n[2] and n[2] > 0) and n[2] or nil, dungeon = IN_DUNGEON[id] and true }
    end
  end
  npcLists[key] = list
  return list
end

-- who teaches a recipe: the trainers the data names for it; else (First Aid's artisan bandages) the
-- Triage doctors; else the nearest trainer of that profession who teaches the recipe's tier
function NS.RecipeTrainer(sid)
  local r = NS.RECIPES[sid]
  local ids = NS.TAUGHT_BY and NS.TAUGHT_BY[sid]
  if ids and #ids > 0 then
    local t = NS.NearestTrainer(r[1], 0, npcList(r[1], ids))
    if t then return t end
  end
  if r[1] == 1 and r[3] >= 240 then return NS.NearestRankNPC(1, 225) end
  return NS.NearestTrainer(r[1], NS.RankForRecipe(sid))
end

-- cooking / first aid past 150 or 225: who sells the book or gives the quest (NS.RANK_NPCS), the nearest of your faction
function NS.NearestRankNPC(p, cap)
  if not NS.RANK_NPCS then return nil end
  local list = {}
  for _, t in ipairs(NS.RANK_NPCS) do if t[1] == p and t[2] == cap then list[#list + 1] = t end end
  return NS.NearestTrainer(p, 0, list)
end

-- the rank a trainer must teach: for a skill cap (75 -> 2 ...) or a recipe learned at a skill
function NS.RankForCap(cap) return cap >= 225 and 4 or cap >= 150 and 3 or cap >= 75 and 2 or 1 end
function NS.RankForRecipe(sid)
  -- (cooking and first aid: every trainer teaches all their trainer recipes - the ranks come from a book and a quest)
  if NS.RECIPES[sid][1] == 1 or NS.RECIPES[sid][1] == 6 then return 1 end
  local lo = NS.RECIPES[sid][3]
  return lo >= 225 and 4 or lo >= 150 and 3 or lo >= 75 and 2 or 1
end

-- trainers the rank lists name but who do not teach that rank: seen at their window (db.trainerRanks), or known
-- (Journeyman Tailoring is Sellandus's in Stormwind, not Lawrence Schneider's or Georgio Bolero's). Known ones who do (KNOWN_RANK, or seen) are picked before the unconfirmed.
local NOT_RANK = { ["Lawrence Schneider"] = { [8] = { [2] = true } }, ["Georgio Bolero"] = { [8] = { [2] = true } } }
local KNOWN_RANK = { ["Sellandus"] = { [8] = { [2] = true } } }
local function rankSeen(name, rank)
  local seen = NS.db and NS.db.trainerRanks and NS.db.trainerRanks[name]
  if seen then return seen[rank] end
end
function NS.NotRankTrainer(name, p, rank)
  local s = rankSeen(name, rank)
  if s ~= nil then return s == false end
  return NOT_RANK[name] and NOT_RANK[name][p] and NOT_RANK[name][p][rank] or false
end
function NS.SureRankTrainer(name, p, rank)
  local s = rankSeen(name, rank)
  if s ~= nil then return s end
  return KNOWN_RANK[name] and KNOWN_RANK[name][p] and KNOWN_RANK[name][p][rank] or false
end

-- the nearest trainer: { name, title, zone, x, y, dist (yards; nil: another continent), mapID }
function NS.NearestTrainer(p, rank, list)
  -- a rank: the trainers the data names for it
  local wantRank
  if not list and rank and rank > 0 then
    local ids = NS.RANK_TRAINERS and NS.RANK_TRAINERS[p] and NS.RANK_TRAINERS[p][rank]
    if ids and #ids > 0 then list, wantRank, rank = npcList(p, ids), rank, 0 end
  end
  list = list or NS.TRAINERS
  if not list then return nil end
  local fac = UnitFactionGroup and UnitFactionGroup("player")
  local f = fac == "Alliance" and "A" or fac == "Horde" and "H" or nil
  local px, py, pc
  if C_Map and C_Map.GetBestMapForUnit then
    local here = C_Map.GetBestMapForUnit("player")
    local pos = here and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(here, "player")
    if pos then pc, px, py = worldPos(here, pos.x, pos.y) end
  end
  local best, bd, other, sure
  for _, t in ipairs(list) do
    if t[1] == p and t[2] >= rank and (not f or t[3]:find(f, 1, true)) and not (wantRank and NS.NotRankTrainer(t[4], p, wantRank)) then
      local w = trainerWorld(t)
      -- on this continent: a trainer known to teach the rank before one the data only names
      local s = wantRank and NS.SureRankTrainer(t[4], p, wantRank) or false
      if w and pc and w.cont == pc then
        local d = math.sqrt((w.x - px) ^ 2 + (w.y - py) ^ 2)
        if not bd or (s and not sure) or (s == sure and d < bd) then best, bd, sure = t, d, s end
      elseif not other then
        other = t
      end
    end
  end
  local t = best or other
  if not t then return nil end
  local w = trainerWorld(t)
  return { name = t[4], title = t[5], zone = w and w.zone or t[6], x = w and w.mx or t[7], y = w and w.my or t[8],
    dist = best and bd or nil, mapID = w and w.mapID, exact = w and w.exact, dungeon = t.dungeon }
end

function NS.TrainerText(tr)
  if not tr then return "" end
  -- (no position: a trainer inside a dungeon, or one the data has no place for - the zone alone)
  if not (tr.x and tr.y) then
    return string.format("%s (%s), %s", tr.name or "?", tr.title or "?", tr.zone or "?")
  end
  return string.format("%s (%s), %s %d, %d%s%s", tr.name, tr.title, tr.zone, math.floor(tr.x + 0.5), math.floor(tr.y + 0.5),
    tr.dist and string.format(" - %d yd", tr.dist) or " - another continent", "")
end

-- a map pin on the trainer (the game's own waypoint, shown on the map and the screen)
function NS.WaypointTo(tr)
  if not (tr and tr.mapID and tr.x and tr.y and C_Map and C_Map.SetUserWaypoint and UiMapPoint) then
    if tr then NS.msg("Trainer: " .. NS.TrainerText(tr)) end
    return
  end
  local ok = pcall(function()
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(tr.mapID, tr.x / 100, tr.y / 100))
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
  end)
  local mi = C_Map.GetMapInfo and C_Map.GetMapInfo(tr.mapID)
  NS.msg((ok and "Waypoint set: " or "Trainer: ") .. NS.TrainerText(tr)
    .. string.format(" |cff808080(map %s #%d)|r", mi and mi.name or "?", tr.mapID))
end
