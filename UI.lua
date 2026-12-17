local ADDON, NS = ...

-- Professionator: the window. Overview (every profession: skill now, the target, what it costs), Guide (one
-- profession's steps), Shopping (one list for every ticked profession, bought from here).
-- /pd or /professionator opens it; it opens beside the auction house too.

local W, H, ROW_H = 680, 476, 20
local win, tabs, pages, current = nil, {}, {}, "overview"
local guideProf
local money, moneyShort = NS.money, NS.moneyShort

local function db() return NS.db end
function NS.SetGuideProf(p) guideProf = p; NS.shopProf = p; NS.RefreshUI() end
function NS.GuideProf()
  if guideProf then return guideProf end
  for _, p in ipairs(NS.PROF_ORDER or {}) do if select(3, NS.Skill(p)) then return p end end
end

-- a list with columns: cols = { { title, x, width, justify }, ... }; render(row, data, i) fills row.c[i]
local function makeList(parent, y, rows, cols, onClick, onEnter, opts)
  local L = { offset = 0, data = {}, rows = {} }
  opts = opts or {}
  for i, c in ipairs(cols) do
    local t = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    t:SetPoint("TOPLEFT", c[2], y)
    t:SetWidth(c[3]); t:SetJustifyH(c[4] or "LEFT")
    t:SetText(c[1])
  end
  for r = 1, rows do
    local b = CreateFrame("Button", nil, parent)
    b:SetPoint("TOPLEFT", 8, y - 16 - (r - 1) * ROW_H)
    b:SetSize(W - 16, ROW_H)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.08)
    b.mark = b:CreateTexture(nil, "BACKGROUND"); b.mark:SetAllPoints(); b.mark:SetColorTexture(0.2, 0.6, 1, 0.18); b.mark:Hide()
    -- a note row (a rank to learn, a tool, a gap): a faint band with a thin line above and below
    b.band = b:CreateTexture(nil, "BACKGROUND", nil, -1); b.band:SetPoint("TOPLEFT", 0, -2); b.band:SetPoint("BOTTOMRIGHT", 0, 2); b.band:Hide()
    b.bandTop = b:CreateTexture(nil, "BORDER"); b.bandTop:SetHeight(1); b.bandTop:SetPoint("TOPLEFT", 0, -2); b.bandTop:SetPoint("TOPRIGHT", 0, -2); b.bandTop:Hide()
    b.bandBot = b:CreateTexture(nil, "BORDER"); b.bandBot:SetHeight(1); b.bandBot:SetPoint("BOTTOMLEFT", 0, 2); b.bandBot:SetPoint("BOTTOMRIGHT", 0, 2); b.bandBot:Hide()
    b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetSize(16, 16); b.icon:SetPoint("LEFT", cols[1][2] - 8 - 18, 0)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.c = {}
    for i, c in ipairs(cols) do
      local t = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      t:SetPoint("LEFT", c[2] - 8, 0); t:SetWidth(c[3]); t:SetJustifyH(c[4] or "LEFT"); t:SetWordWrap(false)
      b.c[i] = t
    end
    b.wide = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.wide:SetPoint("LEFT", 8, 0); b.wide:SetPoint("RIGHT", -8, 0); b.wide:SetJustifyH("LEFT"); b.wide:SetWordWrap(false)
    if opts.button then
      b.btn = CreateFrame("Button", nil, b, "UIPanelButtonTemplate")
      b.btn:SetSize(opts.button[2], ROW_H - 2); b.btn:SetPoint("LEFT", opts.button[1] - 8, 0)
      b.btn:SetScript("OnClick", function() if b.data and opts.onButton then opts.onButton(b.data) end end)
    end
    b:SetScript("OnClick", function(self, button) if self.data and onClick then onClick(self.data, button) end end)
    b:SetScript("OnEnter", function(self) if self.data and onEnter then onEnter(self, self.data) end end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    L.rows[r] = b
  end
  parent:EnableMouseWheel(true)
  parent:SetScript("OnMouseWheel", function(_, d)
    local max = math.max(0, #L.data - (L.shown and L.shown > 0 and L.shown or rows))
    L.offset = math.min(max, math.max(0, L.offset - d * 3))
    L.draw()
  end)
  L.more = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  L.more:SetPoint("TOPRIGHT", -10, y - 16 - rows * ROW_H - 2)
  function L.set(data)
    L.data = data or {}
    L.offset = math.min(L.offset, math.max(0, #L.data - rows))
    L.draw()
  end
  -- rows can be taller than ROW_H (opts.pad(d): extra pixels, half above and half below); the list keeps its height,
  -- so fewer rows may fit
  local area = rows * ROW_H
  function L.draw()
    local yy, shown = 0, 0
    for r = 1, rows do
      local b, d = L.rows[r], L.data[L.offset + r]
      local h = ROW_H + (d and opts.pad and opts.pad(d) or 0)
      if d and yy + h > area then d = nil end
      if d then
        b:ClearAllPoints(); b:SetPoint("TOPLEFT", 8, y - 16 - yy); b:SetHeight(h)
        yy = yy + h; shown = shown + 1
      end
      b.data = d
      b.mark:Hide(); b.band:Hide(); b.bandTop:Hide(); b.bandBot:Hide(); b.icon:SetTexture(nil); b.wide:SetText("")
      for _, t in ipairs(b.c) do t:SetText("") end
      if b.btn then b.btn:Hide() end
      if d then
        b:Show()
        -- one row's error must not stop the rest (the rows after it would keep what they showed before)
        local ok, err = pcall(L.render, b, d)
        if not ok then
          b.wide:SetText("|cffff5050(row error - see chat)|r")
          if not L.errShown then L.errShown = true; NS.msg("|cffff5050Please send this to the developer:|r " .. tostring(err)) end
        end
      else b:Hide() end
    end
    L.shown = shown
    L.more:SetText(#L.data > shown and string.format("%d-%d of %d (scroll)", L.offset + 1, L.offset + shown, #L.data) or "")
  end
  return L
end

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

local function editBox(parent, w, get, set)
  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(w, 20); e:SetAutoFocus(false); e:SetNumeric(true)
  e:SetScript("OnShow", function(self) self:SetText(tostring(get())) end)
  e:SetScript("OnEnterPressed", function(self) set(tonumber(self:GetText()) or get()); self:ClearFocus(); NS.Replan() end)
  e:SetScript("OnEscapePressed", function(self) self:SetText(tostring(get())); self:ClearFocus() end)
  e:SetScript("OnEditFocusLost", function(self) self:SetText(tostring(get())) end)
  return e
end

local function crafts(n) return n and string.format("%d", math.ceil(n - 1e-9)) or "-" end

-- the profession icons (Guide and Shopping): pick one; withAll: an "All" button first (every ticked profession)
local function profRow(page, withAll, onPick)
  local btns, x = {}, 10
  local function add(p, icon, tip)
    local b = CreateFrame("Button", nil, page)
    b:SetSize(24, 24); b:SetPoint("TOPLEFT", x, -2)
    x = x + 28
    local t = b:CreateTexture(nil, "ARTWORK"); t:SetAllPoints(); t:SetTexture(icon); t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.sel = b:CreateTexture(nil, "OVERLAY"); b.sel:SetPoint("TOPLEFT", -2, 2); b.sel:SetPoint("BOTTOMRIGHT", 2, -2)
    b.sel:SetColorTexture(1, 0.82, 0, 0.35)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("OnClick", function() onPick(p) end)
    b:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); GameTooltip:SetText(tip); GameTooltip:Show() end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b.p = p
    btns[#btns + 1] = b
  end
  if withAll then add(false, "Interface\\Icons\\INV_Misc_Bag_10", "All ticked professions") end
  for _, p in ipairs(NS.PROF_ORDER) do add(p, NS.ProfIcon(p), NS.ProfName(p)) end
  return btns
end

-- tooltips ----------------------------------------------------------------------------------------------------------
local SRC = { vendor = "|cff80c0ffvendor|r", ah = "|cffffd100AH|r", craft = "|cff40ff40craft|r" }
local function recipeTooltip(owner, sid, seg, ctx)
  local r = NS.RECIPES[sid]
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if r[2] ~= 0 then GameTooltip:SetItemByID(r[2]) else GameTooltip:SetText(NS.RecipeName(sid)) end
  GameTooltip:AddLine(" ")
  local e = NS.Eff(sid)
  GameTooltip:AddLine(string.format("|cffff8040%d|r  |cffffff00%d|r  |cff40bf40%d|r  |cff808080%d|r%s", e[3], e[4],
    math.floor((e[4] + e[5]) / 2), e[5], e.fitted and "  (as your profession window showed)" or ""))
  local tools, exact = NS.ToolsFor(sid)
  if #tools > 0 then
    local names = {}
    for _, id in ipairs(tools) do names[#names + 1] = (NS.ItemName(id) or NS.TOOLS[id].name) .. (NS.HasTool(id) and " |cff40ff40(have)|r" or " |cffff5050(missing)|r") end
    GameTooltip:AddLine("Tool: " .. table.concat(names, ", ") .. (exact and "" or " |cff808080(guess - open the profession window)|r"), 1, 1, 1)
  end
  GameTooltip:AddLine("Reagents per craft" .. (NS.db.reagents[sid] and " (as your profession window shows):" or ":"), 1, 0.82, 0)
  local reg = NS.Reagents(sid)
  for i = 1, #reg, 2 do
    local id, n = reg[i], reg[i + 1]
    local unit, src = nil, nil
    if ctx and ctx.unit[id] then unit, src = ctx.unit[id][1], ctx.unit[id][2] end
    GameTooltip:AddDoubleLine(n .. " x " .. (NS.ItemName(id) or ("item " .. id)),
      (unit and moneyShort(unit * n) or "?") .. " " .. (SRC[src] or ""), 1, 1, 1, 1, 1, 1)
  end
  if seg then
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("Skill " .. seg.from .. " -> " .. seg.to, string.format("~%s crafts", crafts(seg.crafts)), 1, 1, 1, 1, 1, 1)
    if (seg.k or 1) > 1 then GameTooltip:AddLine("Each skill-up gives " .. seg.k .. " points.", 0.4, 1, 0.4) end
    if seg.buy and seg.buy.src == "trainer" then
      GameTooltip:AddLine("Learn at the trainer: about " .. moneyShort(seg.buy.price) .. (NS.db.trainerCost[sid] and "" or " (estimate - open the trainer)"), 0.5, 0.8, 1)
    elseif seg.buy and NS.Have(seg.buy.item) > 0 then
      GameTooltip:AddLine("Recipe: " .. (NS.ItemName(seg.buy.item) or "?") .. " - you have it: right-click it in your bags to learn it.", 0.25, 1, 0.25, true)
    elseif seg.buy then
      GameTooltip:AddLine("Recipe to buy: " .. (NS.ItemName(seg.buy.item) or "?") .. " - " .. moneyShort(seg.buy.price)
        .. (seg.buy.src == "vendor" and " (vendor)" or " (AH)"), 0.5, 0.8, 1)
    end
  end
  local srcText = NS.RECIPE_SOURCE and NS.RECIPE_SOURCE[sid]
  -- (a recipe item on the auction house: bought there - its vendor needs no mention)
  if srcText and r[8] ~= 0 and NS.AHCost(r[8], 1) then srcText = nil end
  if srcText and not NS.Knows(sid) then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(srcText, 0.5, 0.8, 1, true)
  end
  if not NS.Knows(sid) and r[8] == 0 and not srcText then
    local tr = NS.RecipeTrainer(sid)
    if tr then
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine("Nearest trainer: " .. NS.TrainerText(tr), 0.5, 0.8, 1, true)
    end
  end
  GameTooltip:Show()
end

-- pages ---------------------------------------------------------------------------------------------------------------
local overview, guide, shop

local function buildOverview(page)
  local cols = { { "Profession", 36, 130 }, { "Skill", 170, 60, "RIGHT" }, { "Target", 236, 50, "RIGHT" },
    { "Crafts", 280, 52, "RIGHT" }, { "Cost", 336, 84, "RIGHT" }, { "To buy", 424, 84, "RIGHT" }, { "Notes", 516, 106 },
    { "List", 620, 40, "CENTER" } }
  overview = makeList(page, -4, 8, cols, function(d, btn)
    if btn == "RightButton" then return end
    guideProf = d.p; NS.shopProf = d.p; NS.ShowPage("guide")
  end, function(self, d)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(NS.ProfName(d.p))
    GameTooltip:AddLine("Cost: everything bought on the auction house (enough to finish 9 times out of 10), with recipes and trainer fees. To buy: what is left after your bags, bank and mail.", 1, 1, 1, true)
    GameTooltip:AddLine("Click: the guide.  The box: on the shopping list or not.", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  for _, row in ipairs(overview.rows) do
    local cb = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    cb:SetSize(20, 20); cb:SetPoint("LEFT", 630, 0)
    cb:SetScript("OnClick", function(self)
      if row.data then db().include[row.data.p] = self:GetChecked() and true or false; NS.Replan() end
    end)
    row.cb = cb
  end
  overview.render = function(b, d)
    local plan = d.plan
    b.icon:SetTexture(NS.ProfIcon(d.p))
    local skill, maxRank, learned = NS.Skill(d.p)
    b.c[1]:SetText(NS.ProfName(d.p))
    b.c[2]:SetText(learned and string.format("%d/%d", skill, maxRank) or "|cff808080-|r")
    b.c[3]:SetText(tostring(db().target))
    if plan and plan.from >= plan.to then
      b.c[4]:SetText("-"); b.c[5]:SetText("|cff40ff40done|r")
    elseif plan then
      b.c[4]:SetText(crafts(NS.LiveCrafts(plan, skill)))
      b.c[5]:SetText(money(plan.fullCost or plan.cost) .. (plan.fullKnown == false and "|cffff5050+?|r" or ""))
      b.c[6]:SetText(money(plan.toBuy or 0))
    end
    local notes = {}
    if plan and #plan.gaps > 0 then notes[#notes + 1] = "|cffff5050" .. #plan.gaps .. " gap(s)|r" end
    local nb = 0
    for _ in pairs(plan and plan.buyRecipe or {}) do nb = nb + 1 end
    if nb > 0 then notes[#notes + 1] = nb .. " recipe(s) to buy" end
    if not learned then notes[#notes + 1] = "not learned" end
    local lc = NS.LevelCap(d.p)
    if plan and lc < plan.to and plan.from < plan.to then notes[#notes + 1] = "|cffff8040level caps at " .. lc .. "|r" end
    b.c[7]:SetText(table.concat(notes, ", "))
    b.cb:SetChecked(db().include[d.p] and true or false)
    b.cb:Show()
  end
  page.total = page:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  page.total:SetPoint("TOPLEFT", 12, -4 - 16 - 8 * ROW_H - 12)
  page.help = page:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  page.help:SetPoint("TOPLEFT", page.total, "BOTTOMLEFT", 0, -10)
  page.help:SetWidth(W - 30); page.help:SetJustifyH("LEFT")
  page.help:SetText("How it works: each profession is planned from this character's skill to the target with the "
    .. "cheapest recipe per skill point (reagent prices from the auction house scan, vendors and crafting the parts "
    .. "yourself), favouring recipes that need fewer crafts. Open each profession window once so the addon knows your "
    .. "recipes, and a trainer once so it knows what it teaches. Scan the auction house for prices (once per 15 min).")
end

local function buildGuide(page)
  page.profBtns = profRow(page, false, function(p) guideProf = p; NS.shopProf = p; NS.RefreshUI() end)
  page.head = page:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  page.head:SetPoint("LEFT", page.profBtns[#page.profBtns], "RIGHT", 12, 0)
  page.head:SetWidth(W - 260); page.head:SetJustifyH("LEFT")
  local cols = { { "Skill", 36, 64 }, { "Recipe", 104, 196 }, { "Crafts", 300, 44, "RIGHT" }, { "Color", 352, 88 },
    { "Per craft", 442, 58, "RIGHT" }, { "Cost", 502, 80, "RIGHT" } }
  guide = makeList(page, -32, 15, cols, function(d, btn)
    -- (a waypoint only from the pin icon)
    if d.kind ~= "step" then return end
    if btn == "RightButton" then return end
    if IsModifiedClick and IsModifiedClick("CHATLINK") then
      local r = NS.RECIPES[d.seg.sid]
      local link = r[2] ~= 0 and select(2, NS.GetItemInfo(r[2]))
      if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
    end
  end, function(self, d)
    local plan = NS.plans and NS.plans[guideProf]
    if d.kind == "step" then recipeTooltip(self, d.seg.sid, d.seg, plan and plan.ctx)
    elseif d.trainer then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText("Nearest trainer")
      GameTooltip:AddLine(NS.TrainerText(d.trainer), 1, 1, 1, true)
      GameTooltip:AddLine("The pin icon: a waypoint to the trainer", 0.6, 0.6, 0.6)
      GameTooltip:Show()
    elseif d.kind == "gap" and plan then
      -- why no recipe: each one that would fit these skills, and what stops it
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(string.format("Why nothing at %d-%d", d.gap.from, d.gap.to))
      local s, n = d.gap.from, 0
      for _, sid in ipairs(NS.byProf[guideProf] or {}) do
        local r = NS.RECIPES[sid]
        if r[3] <= s and r[5] > s then
          local why = NS.WhyNot(sid, s, plan.ctx)
          GameTooltip:AddDoubleLine(NS.RecipeName(sid), why or "?", 1, 1, 1, 1, 0.5, 0.5)
          n = n + 1
        end
      end
      if n == 0 then GameTooltip:AddLine("The data has no recipe for these skills.", 1, 0.5, 0.5) end
      GameTooltip:Show()
    end
  end, { pad = function(d) return d.kind ~= "step" and 10 or 0 end })
  -- the Craft / Enchant button of each row (Craft.lua): a secure macro button
  for _, row in ipairs(guide.rows) do
    local cb = CreateFrame("Button", nil, row, "SecureActionButtonTemplate,UIPanelButtonTemplate")
    cb:SetSize(76, ROW_H - 2); cb:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    cb:RegisterForClicks("AnyUp", "AnyDown")
    cb:SetAttribute("type", "macro")
    cb:SetScript("PreClick", function(self) NS.CraftClicked(); if NS.MODERN_CRAFT and self.sid and not NS.confirmMacro then NS.DoCraft(self.sid) end end)
    cb:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:SetText(self.tip or "")
      GameTooltip:Show()
    end)
    cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    cb:Hide()
    row.craft = cb
    -- the waypoint pin: on rows naming a trainer (a click puts the game's map pin on that trainer)
    local pin = CreateFrame("Button", nil, row)
    pin:SetSize(18, 18); pin:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    local tex = pin:CreateTexture(nil, "ARTWORK"); tex:SetAllPoints()
    if not (tex.SetAtlas and pcall(tex.SetAtlas, tex, "Waypoint-MapPin-Untracked")) or not tex:GetAtlas() then
      tex:SetTexture("Interface\\Icons\\INV_Misc_Map_01"); tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    pin:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    pin:SetScript("OnClick", function(self) if self.trainer then NS.WaypointTo(self.trainer) end end)
    pin:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:SetText("Waypoint to the trainer")
      if self.trainer then GameTooltip:AddLine(NS.TrainerText(self.trainer), 1, 1, 1, true) end
      GameTooltip:Show()
    end)
    pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
    pin:Hide()
    row.pin = pin
  end
  guide.render = function(b, d)
    if b.pin then b.pin:Hide(); b.pin.trainer = nil end
    b.wide:SetPoint("RIGHT", -8, 0)
    if d.kind ~= "step" then
      local cb = b.craft
      local learnBag, learnSlot
      if d.learnItem then learnBag, learnSlot = NS.FindInBags(d.learnItem) end
      if cb and not (InCombatLockdown and InCombatLockdown()) then
        if learnBag then
          -- a rank book in the bags (Expert Cookbook, Expert First Aid): "Learn" uses it, like a right-click in the bag
          cb:SetAttribute("type", "item")
          cb:SetAttribute("item", learnBag .. " " .. learnSlot)
          cb.sid = nil
          cb:SetText("Learn")
          cb.tip = "Use " .. (NS.ItemName(d.learnItem) or "the book") .. " from your bag"
          cb:Enable(); cb:Show()
        else
          cb:Hide()
        end
      end
      if learnBag then
        b.wide:SetPoint("RIGHT", -100, 0)
      elseif d.trainer and b.pin then
        b.pin.trainer = d.trainer; b.pin:Show()
        b.wide:SetPoint("RIGHT", -28, 0)
      end
      local cap = d.kind == "train" and NS.CapBlocked(guideProf)
      if cap and d.at == cap then
        -- the rank to learn now: you are at its cap - nothing else moves until it is learned
        b.wide:SetText("|cffff8000>> DO THIS NOW:|r |cffffe080" .. d.text .. "|r")
        b.band:SetColorTexture(1, 0.5, 0, 0.16); b.band:Show()
        b.bandTop:SetColorTexture(1, 0.5, 0, 0.6); b.bandTop:Show()
        b.bandBot:SetColorTexture(1, 0.5, 0, 0.6); b.bandBot:Show()
        return
      end
      local col = (d.kind == "gap" or d.blocked) and "|cffff6060" or d.kind == "train" and "|cffb0dcff"
        or d.kind == "tool" and "|cffd8a8ff" or "|cffffd100"
      b.wide:SetText(col .. d.text .. "|r")
      local r, g, bl = 0.35, 0.65, 1
      if d.kind == "gap" or d.blocked then r, g, bl = 1, 0.3, 0.3 elseif d.kind == "tool" then r, g, bl = 0.75, 0.5, 1 end
      b.band:SetColorTexture(r, g, bl, 0.10); b.band:Show()
      b.bandTop:SetColorTexture(r, g, bl, 0.35); b.bandTop:Show()
      b.bandBot:SetColorTexture(r, g, bl, 0.35); b.bandBot:Show()
      return
    end
    local skill = NS.Skill(guideProf)
    local seg = NS.LiveSeg(d.seg, skill) -- (the step you are on: from your skill now)
    if skill >= seg.from and skill < seg.to then b.mark:Show() end
    local r = NS.RECIPES[seg.sid]
    b.icon:SetTexture(r[2] ~= 0 and NS.ItemIcon(r[2]) or NS.SpellIcon(seg.sid))
    b.c[1]:SetText(string.format("%d - %d", seg.from, seg.to))
    local name = NS.RecipeName(seg.sid)
    if seg.buy and seg.buy.src ~= "trainer" then
      -- the recipe item already bought: in the bags (use it) or the bank (fetch it)
      local inBags = (NS.ItemCount(seg.buy.item) or 0) > 0
      if inBags then name = name .. " |cff40ff40(recipe in bag)|r"
      elseif NS.Have(seg.buy.item) > 0 then name = name .. " |cff40ff40(recipe in " .. (NS.WhereIs(seg.buy.item) == "mailbox" and "mailbox" or "bank") .. ")|r"
      else name = name .. " |cff80c0ff(buy recipe)|r" end
    end
    local c = NS.Me()
    if not NS.Knows(seg.sid) and not (seg.buy and seg.buy.src ~= "trainer") then
      name = name .. " |cff808080(train " .. moneyShort(NS.TrainerFee(seg.sid)) .. ")|r"
    end
    b.c[2]:SetText(name)
    local can = NS.CanMake(seg.sid)
    b.c[3]:SetText(((seg.n and tostring(seg.n)) or crafts(seg.crafts)) .. ((seg.k or 1) > 1 and (" |cff40ff40+" .. seg.k .. "|r") or "")
      .. (can > 0 and (" |cff40ff40(" .. can .. ")|r") or ""))
    b.c[4]:SetText(NS.COLOR_HEX[seg.color] .. seg.color .. "|r" .. (seg.endColor ~= seg.color and (" > " .. NS.COLOR_HEX[seg.endColor] .. seg.endColor .. "|r") or ""))
    b.c[5]:SetText(moneyShort(seg.unit))
    b.c[6]:SetText(money(seg.cost))
    -- the button: only for a recipe this character knows (not in combat: secure buttons do not change then)
    local cb = b.craft
    if cb and not (InCombatLockdown and InCombatLockdown()) then
      local c2 = NS.Me()
      -- a recipe item in the bags, and the skill to learn it: "Learn" uses it (a secure "item" click - like a
      -- right-click in the bag)
      local learnBag, learnSlot = nil, nil
      local r = NS.RECIPES[seg.sid]
      if not NS.Knows(seg.sid) and r[8] ~= 0 and NS.Skill(guideProf) >= r[3] then
        learnBag, learnSlot = NS.FindInBags(r[8])
      end
      if learnBag then
        cb:SetAttribute("type", "item")
        cb:SetAttribute("item", learnBag .. " " .. learnSlot)
        cb.sid = nil
        cb:SetText("Learn")
        cb.tip = "Learn " .. NS.RecipeName(seg.sid) .. " (uses " .. (NS.ItemName(r[8]) or "the recipe") .. " from your bag)"
        cb:Enable(); cb:Show()
      elseif NS.Knows(seg.sid) then
        cb:SetAttribute("type", "macro")
        local macro, what = NS.CraftMacro(seg.sid)
        cb:SetAttribute("macrotext", NS.confirmMacro or (not NS.MODERN_CRAFT and macro) or "")
        cb.sid = macro and seg.sid or nil
        cb:SetText(NS.confirmMacro and "Yes" or (NS.RECIPES[seg.sid][2] == 0 and "Enchant" or "Craft"))
        local open = NS.ProfWindowOpen(guideProf)
        local cap = NS.CapBlocked(guideProf)
        cb.tip = NS.RecipeName(seg.sid) .. ": " .. (what or "")
          .. (cap and ("\n|cffff5050At your cap (" .. cap .. "): learn the next rank first - these crafts would give no skill.|r")
            or open and "" or ("\n|cffff5050Open the " .. NS.ProfName(guideProf) .. " window to craft.|r"))
        if macro and open and not cap then cb:Enable() else cb:Disable() end
        cb:Show()
      else
        cb:Hide()
        -- a recipe still to learn at the trainer (the "(train ...)" rows): the pin to its nearest trainer
        if b.pin and not (seg.buy and seg.buy.src ~= "trainer") then
          b.pin.trainer = NS.RecipeTrainer(seg.sid)
          if b.pin.trainer then b.pin:Show() end
        end
      end
    end
  end
  -- the next step, under the list: what to craft now, how many, what the bags allow, what is missing
  page.foot = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  page.foot:SetPoint("TOPLEFT", 12, -32 - 16 - 15 * ROW_H - 4)
  page.foot:SetWidth(W - 290); page.foot:SetJustifyH("LEFT"); page.foot:SetWordWrap(true)
  -- "Craft next" (the same as the key binding / ProfessionatorCraftNext)
  page.next = CreateFrame("Button", nil, page, "SecureActionButtonTemplate,UIPanelButtonTemplate")
  page.next:SetSize(120, 24); page.next:SetPoint("TOPRIGHT", -10, -32 - 16 - 15 * ROW_H - 2)
  page.next:RegisterForClicks("AnyUp", "AnyDown")
  page.next:SetAttribute("type", "macro")
  page.next:SetText("Craft next")
  page.next:SetScript("PreClick", function(self) NS.CraftClicked(); if NS.MODERN_CRAFT and self.sid and not NS.confirmMacro then NS.DoCraft(self.sid) end end)
  page.next:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Crafts the current step")
    GameTooltip:AddLine("A key for it: Key Bindings > AddOns > Professionator, or a macro: /click ProfessionatorCraftNext", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  page.next:SetScript("OnLeave", function() GameTooltip:Hide() end)
  NS.AddNextButton(page.next)
  -- "Craft all": the current step until its skill range is done (Craft.lua)
  page.all = button(page, "Craft all", 120, function() NS.CraftAll(guideProf) end)
  page.all:SetPoint("RIGHT", page.next, "LEFT", -6, 0)
  page.all:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Craft all")
    GameTooltip:AddLine("Crafts the current step's recipe one after another and stops when your skill reaches the end of the step. Click again to stop.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  page.all:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- "Open Cooking": the profession's window (a secure spell click - the same as its icon in the spellbook)
  page.open = CreateFrame("Button", "ProfessionatorOpenProf", page, "SecureActionButtonTemplate,UIPanelButtonTemplate")
  page.open:SetSize(246, 22); page.open:SetPoint("TOPLEFT", page.all, "BOTTOMLEFT", 0, -4)
  page.open:RegisterForClicks("AnyUp", "AnyDown")
  page.open:SetAttribute("type", "spell")
  page.open:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Opens the profession's window - the game crafts only from it")
    GameTooltip:Show()
  end)
  page.open:SetScript("OnLeave", function() GameTooltip:Hide() end)
  page.open:Hide()
  -- the time it takes: this step (Craft all) and the whole way to the target
  page.eta = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  page.eta:SetJustifyH("LEFT")
  page.etaUnder = function(below)
    page.eta:ClearAllPoints()
    page.eta:SetPoint("TOPLEFT", below, "BOTTOMLEFT", 2, -4)
  end
  page.eta:SetWidth(244)
  page.etaUnder(page.all)
end

local SORTED
function NS.SortedShop()
  local cur = NS.CurrentShop and NS.CurrentShop()
  if not cur then return {} end
  local list = {}
  for _, e in ipairs(cur.list) do list[#list + 1] = e end
  local order = { ah = 1, vendor = 2, none = 3 }
  table.sort(list, function(a, b)
    if (a.buy > 0) ~= (b.buy > 0) then return a.buy > 0 end
    if order[a.src] ~= order[b.src] then return order[a.src] < order[b.src] end
    return (a.cost or 0) > (b.cost or 0)
  end)
  SORTED = list
  return list
end

local function buildShop(page)
  local cols = { { "Item", 36, 190 }, { "Need", 228, 46, "RIGHT" }, { "Have", 276, 64, "RIGHT" }, { "Buy", 342, 50, "RIGHT" },
    { "From", 400, 50 }, { "Cost", 452, 90, "RIGHT" } }
  page.profBtns = profRow(page, true, function(p)
    NS.shopProf = p or nil
    if p then guideProf = p end
    NS.RefreshUI()
  end)
  page.head = page:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  page.head:SetPoint("LEFT", page.profBtns[#page.profBtns], "RIGHT", 12, 0)
  page.head:SetWidth(W - 300); page.head:SetJustifyH("LEFT")
  -- how far ahead to buy (db.shopSpan): the rest of the current step, the next 10 / 25 / 50 / 100 skill levels, or all
  -- the way - one button each, the chosen one lit
  local SPANS = { { "step", "Step" }, { 10, "10" }, { 25, "25" }, { 50, "50" }, { 100, "100" }, { false, "All" } }
  page.spanBtns = {}
  local prevB
  for k = #SPANS, 1, -1 do
    local val, label = SPANS[k][1], SPANS[k][2]
    local b = button(page, label, (val == "step") and 66 or (val == false and 34 or 32), function()
      db().shopSpan = val or nil
      NS.Replan()
    end)
    b.val = val
    if prevB then b:SetPoint("RIGHT", prevB, "LEFT", -2, 0) end -- (the first: beside Buy next, below)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:SetText("How far ahead to buy")
      GameTooltip:AddLine(val == "step" and "What the rest of the step you are on needs - each profession's current step."
        or val and ("What the next " .. val .. " skill levels need.") or "Everything, all the way to the target.", 1, 1, 1, true)
      GameTooltip:AddLine("Less in your bags at once - buy again when you get there.", 0.8, 0.8, 0.8, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    page.spanBtns[#page.spanBtns + 1] = b
    prevB = b
  end
  page.spanLabel = page:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  page.spanLabel:SetPoint("RIGHT", prevB, "LEFT", -6, 0); page.spanLabel:SetText("Levels:")
  shop = makeList(page, -32, 14, cols, function(d, btn)
    if btn == "LeftButton" then NS.ShowRow(d) end -- its auctions in the auction house window
  end, function(self, d)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(d.id)
    -- where the "Have" is: bags and bank (mail from the auction house is not counted until it is taken)
    local bags = NS.ItemCount(d.id) or 0
    local all = NS.ItemCount(d.id, true) or 0
    GameTooltip:AddLine(" ")
    local mail = (d.have or 0) - all
    GameTooltip:AddLine(string.format("Have %d: %d in your bags, %d in the bank%s.", d.have or all, bags, all - bags,
      mail > 0 and string.format(", %d bought and waiting in the mailbox", mail) or ""), 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine("Click: show its auctions in the auction house window", 0.6, 0.6, 0.6)
    GameTooltip:AddLine(" ")
    -- what it is for: each step, its recipe and skills, how many (through a part crafted from it: that part)
    if d.uses and #d.uses > 0 then
      GameTooltip:AddLine("Used for:", 1, 0.82, 0)
      table.sort(d.uses, function(a, b) if a.p ~= b.p then return a.p < b.p end return a.from < b.from end)
      local shown = 0
      for _, u in ipairs(d.uses) do
        shown = shown + 1
        if shown > 18 then GameTooltip:AddLine("... and " .. (#d.uses - 18) .. " more", 0.6, 0.6, 0.6); break end
        GameTooltip:AddDoubleLine(string.format("%s %d-%d: %s%s%s", NS.ProfName(u.p), u.from, u.to, u.tool and "tool for " or "", u.text or NS.RecipeName(u.sid),
          u.via and (" |cff40ff40(via " .. NS.RecipeName(u.via) .. ")|r") or ""), tostring(u.n), 1, 1, 1, 1, 1, 1)
      end
    else
      local names = {}
      for p in pairs(d.profs) do names[#names + 1] = NS.ProfName(p) end
      GameTooltip:AddLine("For: " .. table.concat(names, ", "), 1, 1, 1)
    end
    if d.recipe then GameTooltip:AddLine("A recipe for the plan.", 0.5, 0.8, 1) end
    if d.src == "ah" then
      GameTooltip:AddLine(string.format("%d listed at the last scan; bought up to %s each.", d.listed or 0, moneyShort(d.unitMax)), 1, 1, 1)
    elseif d.src == "vendor" then
      GameTooltip:AddLine("Sold by trade supply vendors: " .. moneyShort(NS.VendorPrice(d.id)) .. " each.", 1, 1, 1)
      GameTooltip:AddLine(string.format("Also bought on the auction house up to %s each (%d listed at the last scan).",
        moneyShort(d.unitMax), d.listed or 0), 1, 1, 1)
    else
      GameTooltip:AddLine("Not on the auction house at the last scan and no vendor known.", 1, 0.3, 0.3)
    end
    GameTooltip:Show()
  end, { button = { 560, 104 }, onButton = function(d) NS.BuyClick(d) end })
  shop.render = function(b, d)
    b.icon:SetTexture(NS.ItemIcon(d.id))
    b.c[1]:SetText(NS.ItemQualityColor(d.id) .. (NS.ItemName(d.id) or ("item " .. d.id)) .. "|r")
    b.c[2]:SetText(tostring(d.need))
    -- what you have: in the bags, and in grey what is in the bank (or on its way by mail) - fetch it before crafting
    local inBags = NS.ItemCount(d.id) or 0
    local elsewhere = (d.have or 0) - inBags
    b.c[3]:SetText(d.have > 0 and (elsewhere > 0 and string.format("%d|cff808080+%d|r", inBags, elsewhere) or tostring(inBags)) or "")
    b.c[4]:SetText(d.buy > 0 and tostring(d.buy) or "|cff40ff40-|r")
    b.c[5]:SetText(d.src == "ah" and "AH" or d.src == "vendor" and "|cff80c0ffVendor|r" or "|cffff5050?|r")
    -- looked up: what this purchase costs now (the button says only "Buy 236")
    local live = NS.LivePrice(d)
    b.c[6]:SetText(live and ("|cffffff00" .. money(live) .. "|r") or d.buy > 0 and money(d.cost) or "")
    local label, on = NS.BuyLabel(d, true)
    if NS.OnAH(d) and d.buy > 0 then
      -- "Look up": small and grey (a step before buying); "Buy" / "OK": full size, white / green (it buys)
      local plain = label:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
      if plain:find("^Buy") then
        b.btn:SetNormalFontObject("GameFontHighlight"); label = "|cffffffff" .. plain .. "|r"
      elseif plain:find("^OK") then
        b.btn:SetNormalFontObject("GameFontHighlight"); label = "|cff40ff40" .. plain .. "|r"
      elseif plain == "Look up" then
        b.btn:SetNormalFontObject("GameFontHighlightSmall"); label = "|cffb0b0b0" .. plain .. "|r"
      else
        b.btn:SetNormalFontObject("GameFontNormal")
      end
      b.btn:SetText(label); b.btn:Show()
      if on then b.btn:Enable() else b.btn:Disable() end
    end
  end
  page.total = page:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  page.total:SetPoint("TOPLEFT", 12, -32 - 16 - 14 * ROW_H - 8)
  page.craft = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  page.craft:SetPoint("TOPLEFT", page.total, "BOTTOMLEFT", 0, -4)
  page.craft:SetWidth(W - 200); page.craft:SetJustifyH("LEFT"); page.craft:SetWordWrap(true)
  -- the one button (a macro: /click ProfessionatorBuyNext)
  page.next = CreateFrame("Button", "ProfessionatorBuyNext", page, "UIPanelButtonTemplate")
  page.next:SetSize(170, 26); page.next:SetPoint("TOPRIGHT", -10, -32 - 16 - 14 * ROW_H - 4)
  page.spanBtns[1]:SetPoint("RIGHT", page.next, "LEFT", -14, 0)
  page.next:SetScript("OnClick", function() NS.BuyNext() end)
  page.owned = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
  page.owned:SetSize(20, 20); page.owned:SetPoint("TOPRIGHT", page.next, "BOTTOMRIGHT", -150, -2)
  page.owned.text = page.owned:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  page.owned.text:SetPoint("LEFT", page.owned, "RIGHT", 2, 0); page.owned.text:SetText("Count bags + bank")
  page.owned:SetScript("OnClick", function(self) db().useOwned = self:GetChecked() and true or false; NS.Replan() end)
end

-- the window ----------------------------------------------------------------------------------------------------------
local function build()
  if win then return end
  win = CreateFrame("Frame", "ProfessionatorFrame", UIParent)
  win:SetSize(W, H); win:SetFrameStrata("HIGH"); win:SetClampedToScreen(true)
  win:EnableMouse(true); win:SetMovable(true); win:RegisterForDrag("LeftButton")
  win:SetScript("OnDragStart", win.StartMoving)
  win:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, rel, x, y = self:GetPoint()
    db().pos = { point, rel, math.floor(x + 0.5), math.floor(y + 0.5) }
  end)
  table.insert(UISpecialFrames, "ProfessionatorFrame")
  local edge = win:CreateTexture(nil, "BACKGROUND", nil, -1)
  edge:SetColorTexture(0.45, 0.38, 0.2, 1); edge:SetPoint("TOPLEFT", -1, 1); edge:SetPoint("BOTTOMRIGHT", 1, -1)
  local bg = win:CreateTexture(nil, "BACKGROUND", nil, 0)
  bg:SetColorTexture(0.05, 0.05, 0.07, 0.96); bg:SetAllPoints()
  local icon = win:CreateTexture(nil, "ARTWORK")
  icon:SetSize(16, 16); icon:SetPoint("TOPLEFT", 8, -6); icon:SetTexture("Interface\\Icons\\Trade_BlackSmithing")
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local title = win:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  title:SetPoint("LEFT", icon, "RIGHT", 5, 0); title:SetText("Professionator")
  local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)
  for i, k in ipairs({ { "overview", "Overview" }, { "guide", "Guide" }, { "shop", "Shopping" } }) do
    local t = button(win, k[2], 84, function() NS.ShowPage(k[1]) end)
    t:SetPoint("TOPLEFT", 140 + (i - 1) * 88, -4)
    tabs[k[1]] = t
  end
  -- settings
  local y = -32
  local lt = win:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); lt:SetPoint("TOPLEFT", 12, y - 4); lt:SetText("Target")
  win.t150 = button(win, "150", 44, function() db().target = 150; NS.Replan() end); win.t150:SetPoint("TOPLEFT", 52, y)
  win.t300 = button(win, "300", 44, function() db().target = 300; NS.Replan() end); win.t300:SetPoint("LEFT", win.t150, "RIGHT", 2, 0)
  -- no trips for trainer recipes: only when nothing else can do those skill points (ranks are still trained)
  win.noTrips = CreateFrame("CheckButton", nil, win, "UICheckButtonTemplate")
  win.noTrips:SetSize(22, 22); win.noTrips:SetPoint("LEFT", win.t300, "RIGHT", 12, 0)
  win.noTrips.text = win.noTrips:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  win.noTrips.text:SetPoint("LEFT", win.noTrips, "RIGHT", 1, 0); win.noTrips.text:SetText("Avoid trainer trips")
  win.noTrips:SetScript("OnClick", function(self) db().noTrips = self:GetChecked() and true or false; NS.Replan() end)
  win.noTrips:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Avoid trainer trips")
    GameTooltip:AddLine("Plans with the recipes you know and those on the auction house. A trainer recipe is used only "
      .. "where nothing else can take your skill further. Learning the next rank (Journeyman, Expert, Artisan) still "
      .. "needs a trainer.", 1, 1, 1, true)
    GameTooltip:AddLine("Materials may cost more, without the trips.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  win.noTrips:SetScript("OnLeave", function() GameTooltip:Hide() end)
  win.scan = button(win, "Scan AH", 80, function() NS.StartScan() end); win.scan:SetPoint("TOPRIGHT", -10, y)
  -- the sweep: fresh prices for just the shopping list (no cooldown)
  win.sweep = button(win, "Sweep list", 90, function() NS.StartSweep() end); win.sweep:SetPoint("RIGHT", win.scan, "LEFT", -6, 0)
  win.sweep:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Sweep list")
    GameTooltip:AddLine("Looks up the items still to buy on the list shown (this profession, or All) one by one for fresh prices - no 15-minute cooldown.", 1, 1, 1, true)
    GameTooltip:AddLine("Scan AH prices everything the plan could use; the sweep refreshes what you are about to buy. Click again to stop.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  win.sweep:SetScript("OnLeave", function() GameTooltip:Hide() end)
  win.scanNote = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  win.scanNote:SetPoint("RIGHT", win.sweep, "LEFT", -8, 0)
  -- the prices' age, or the scan's progress: in the title bar, right of the tabs
  win.age = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"); win.age:SetPoint("TOPRIGHT", -30, -10)
  win.age:SetWidth(240); win.age:SetJustifyH("RIGHT")
  local line = win:CreateTexture(nil, "BORDER"); line:SetColorTexture(0.45, 0.38, 0.2, 0.6)
  line:SetHeight(1); line:SetPoint("TOPLEFT", 6, -58); line:SetPoint("TOPRIGHT", -6, -58)
  for _, k in ipairs({ "overview", "guide", "shop" }) do
    local p = CreateFrame("Frame", nil, win)
    p:SetPoint("TOPLEFT", 0, -62); p:SetPoint("BOTTOMRIGHT", 0, 0)
    p:Hide()
    pages[k] = p
  end
  buildOverview(pages.overview)
  buildGuide(pages.guide)
  buildShop(pages.shop)
  win:SetScript("OnShow", function() if not NS.plans then NS.PlanAll() end; NS.RefreshUI() end)
  win:Hide()
end

local function place()
  win:ClearAllPoints()
  local p = db().pos
  if type(p) == "table" and p[1] then win:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  elseif AuctionHouseFrame and AuctionHouseFrame:IsShown() then win:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 6, 0)
  else win:SetPoint("CENTER") end
end

function NS.ShowPage(k)
  build()
  current = k
  for name, p in pairs(pages) do p:SetShown(name == k) end
  for name, t in pairs(tabs) do if name == k then t:LockHighlight() else t:UnlockHighlight() end end
  if not win:IsShown() then place(); win:Show() end
  NS.RefreshUI()
end

function NS.Toggle(show)
  build()
  if show == nil then show = not win:IsShown() end
  if show then place(); win:Show(); NS.ShowPage(current) else win:Hide() end
end

function NS.WindowShown() return win and win:IsShown() end

function NS.RefreshUI()
  if not (win and win:IsShown() and db()) then return end
  if not NS.plans then NS.PlanAll() end
  NS.EnsurePlan()
  local d = db()
  win.noTrips:SetChecked(d.noTrips and true or false)
  if d.target == 150 then win.t150:LockHighlight(); win.t300:UnlockHighlight() else win.t300:LockHighlight(); win.t150:UnlockHighlight() end
  local age = NS.ScanAge()
  local function ago(s) return s < 3600 and (math.floor(s / 60) .. " min") or (math.floor(s / 3600) .. " h") end
  local swept = d.sweepT and (time() - d.sweepT)
  local ageText = age and string.format("prices %s old", ago(age)) or "no prices yet - scan"
  if swept and (not age or swept < age) then ageText = ageText .. string.format(", list swept %s ago", ago(swept)) end
  win.age:SetText(NS.Sweeping() and ("|cffffd100" .. NS.SweepStatus() .. "|r") or NS.Scanning() and ("|cffffd100" .. (NS.ScanStatus() or "scanning...") .. "|r") or ageText)
  if NS.ahOpen and not NS.Scanning() and not NS.Sweeping() then win.scan:Enable() else win.scan:Disable() end
  -- (the sweep belongs to the Shopping page - shown elsewhere only while it runs, to stop it)
  local showSweep = current == "shop" or NS.Sweeping()
  win.sweep:SetShown(showSweep)
  win.scanNote:ClearAllPoints()
  win.scanNote:SetPoint("RIGHT", showSweep and win.sweep or win.scan, "LEFT", -8, 0)
  win.sweep:SetText(NS.Sweeping() and "Stop sweep" or "Sweep list")
  if NS.ahOpen and not NS.Scanning() then win.sweep:Enable() else win.sweep:Disable() end
  win.scanNote:SetText(NS.ahOpen and "" or "|cffff5050Open the AH to scan or buy.|r")
  if current == "overview" then
    local list, total, left = {}, 0, 0
    for _, p in ipairs(NS.PROF_ORDER) do
      local plan = NS.plans[p]
      list[#list + 1] = { p = p, plan = plan }
      if d.include[p] and plan then total, left = total + (plan.fullCost or plan.cost), left + (plan.toBuy or 0) end
    end
    overview.set(list)
    pages.overview.total:SetText("Ticked professions to " .. d.target .. ": " .. money(total)
      .. "   |cffffffffto buy: " .. money(left) .. " (the Shopping page)|r")
  elseif current == "guide" then
    if not guideProf then
      guideProf = NS.PROF_ORDER[1]
      for _, p in ipairs(NS.PROF_ORDER) do if select(3, NS.Skill(p)) then guideProf = p; break end end
    end
    for _, b in ipairs(pages.guide.profBtns) do b.sel:SetShown(b.p == guideProf) end
    local plan = NS.plans[guideProf]
    local skill = NS.Skill(guideProf)
    pages.guide.head:SetText(string.format("%s  %d -> %d   |cffffffff~%s crafts|r   %s", NS.ProfName(guideProf), skill, d.target,
      crafts(plan and NS.LiveCrafts(plan, skill)), money(plan and plan.cost or 0)))
    guide.set(NS.GuideRows(plan))
    -- the next step
    local okNow, errNow = pcall(function()
    local seg = NS.CurrentStep(guideProf)
    local foot = ""
    if seg then
      seg = NS.LiveSeg(seg, NS.Skill(guideProf))
      local n = math.ceil(seg.crafts - 1e-9)
      local can = NS.CanMake(seg.sid)
      local miss = NS.Missing(seg.sid, n)
      local mt = {}
      for _, m in ipairs(miss) do mt[#mt + 1] = m[2] .. " " .. (NS.ItemName(m[1]) or "?") end
      local _, _, why = NS.NextCraft(guideProf)
      if why and why:find("^learn") then
        local tr = NS.RecipeTrainer(seg.sid)
        if tr then why = why .. " - " .. NS.TrainerText(tr) end
      end
      -- two separate limits, said apart: the materials in your bags, and the room in them for what you make
      local room = NS.BagRoomCrafts and NS.BagRoomCrafts(seg.sid, math.max(n, can))
      local roomTxt = ""
      if room then
        local col = room < math.min(n, math.max(can, 1)) and "|cffff5050" or "|cff40ff40"
        roomTxt = string.format("  Bag room for %s%d|r.", col, room)
      end
      local canCol = can < n and "|cffff8040" or "|cff40ff40"
      foot = string.format("|cffffd100Now:|r %s - ~%d crafts to %d.  Materials for %s%d|r.%s%s%s", NS.RecipeName(seg.sid), n, seg.to,
        canCol, can, roomTxt,
        #mt > 0 and ("  |cffff8040Missing:|r " .. table.concat(mt, ", ")) or "",
        (why and not why:find("^enchants") and not why:find("^crafts")) and ("  |cffff5050(" .. why .. ")|r") or "")
    elseif plan and plan.from >= plan.to then
      foot = "|cff40ff40" .. NS.ProfName(guideProf) .. " is at the target.|r"
    end
    -- the place: an anvil, a forge, a fire... (only known with the profession window open)
    if seg and NS.ProfWindowOpen(guideProf) and NS.UnmetRequirements then
      local un = NS.UnmetRequirements(seg.sid)
      if un then foot = foot .. "  |cffff5050Needs nearby: " .. table.concat(un, ", ") .. "|r" end
    end
    local capNow = NS.CapBlocked(guideProf)
    if capNow then
      foot = string.format("|cffff8000Skill capped at %d:|r learn the next rank first (the orange row above) - crafting now gives no skill.", capNow)
    end
    pages.guide.foot:SetText(foot)
    NS.UpdateCraftNext(guideProf)
    local cur = NS.CurrentStep(guideProf)
    local open = NS.ProfWindowOpen(guideProf)
    local cap = NS.CapBlocked(guideProf)
    if not (InCombatLockdown and InCombatLockdown()) then
      if open and not cap then pages.guide.next:Enable() else pages.guide.next:Disable() end
    end
    if NS.CraftAllRunning() then pages.guide.all:SetText("Stop"); pages.guide.all:Enable()
    elseif not open or cap then
      pages.guide.all:SetText("Craft all"); pages.guide.all:Disable()
    elseif cur and NS.Knows(cur.sid) and NS.CanMake(cur.sid) > 0 then
      pages.guide.all:SetText("Craft all (" .. math.min(NS.CanMake(cur.sid), math.ceil(NS.LiveSeg(cur, NS.Skill(guideProf)).crafts * 1.3)) .. ")"); pages.guide.all:Enable()
    else pages.guide.all:SetText("Craft all"); pages.guide.all:Disable() end
    -- ETA: this step's crafts left (what the bags allow), and every step to the target
    local eta = ""
    if cur then
      local sk = NS.Skill(guideProf)
      local live = NS.LiveSeg(cur, sk)
      local n = math.ceil(live.crafts - 1e-9)
      local can = NS.CanMake(cur.sid)
      local stepT = math.min(n, can > 0 and can or n) * NS.CraftTime(cur.sid)
      local allT = 0
      for _, s in ipairs(plan.segs) do
        if sk < s.to then allT = allT + NS.LiveSeg(s, sk).crafts * NS.CraftTime(s.sid) end
      end
      eta = string.format("|cffffd100ETA:|r step %s%s  |cff808080-|r  to %d %s", NS.Duration(stepT),
        (can > 0 and can < n) and " |cff808080(what you have)|r" or "", plan.to, NS.Duration(allT))
      -- bag space: what Craft all would make against what fits (the products of a run need room)
      local run = math.min(can, math.ceil(live.crafts * 1.3))
      local fit, free, matsOut = NS.BagRoomCrafts(cur.sid, run)
      if fit and run > 0 and fit < run and not matsOut then
        eta = string.format("|cffff5050Bags nearly full: %d free slot%s - room for ~%d craft%s.|r\n", free,
          free == 1 and "" or "s", fit, fit == 1 and "" or "s") .. eta
      end
    end
    -- the window closed: a button that opens it (out of combat - a secure button changes only then)
    local g = pages.guide
    if not (InCombatLockdown and InCombatLockdown()) then
      if not open and not NS.CraftAllRunning() and select(3, NS.Skill(guideProf)) then
        g.open:SetAttribute("spell", NS.ProfName(guideProf))
        g.open:SetText("|cffff5050Closed:|r open " .. NS.ProfName(guideProf))
        g.open:Show()
      else
        g.open:Hide()
      end
    end
    if g.open:IsShown() then g.etaUnder(g.open) else g.etaUnder(g.all) end
    g.eta:SetText(eta)
    end)
    if not okNow then pages.guide.foot:SetText("|cffff5050" .. tostring(errNow) .. "|r") end
  elseif current == "shop" then
    NS.RefreshHave()
    local list, left = NS.SortedShop(), 0
    for _, e in ipairs(list) do if e.buy > 0 then left = left + (e.cost or 0) end end
    shop.set(list)
    pages.shop.total:SetText("To buy: " .. money(left))
    for _, b in ipairs(pages.shop.profBtns) do b.sel:SetShown((b.p or nil) == NS.shopProf) end
    local reach
    local stepEnd
    if NS.shopProf then
      local cur = NS.CurrentStep and NS.CurrentStep(NS.shopProf)
      stepEnd = cur and cur.to
    end
    local sk = NS.shopProf and (NS.Skill(NS.shopProf) or 0)
    if d.shopSpan == "step" then
      reach = (NS.shopProf and stepEnd) and string.format("|cffffffff%d -> %d|r (this step)", sk, stepEnd) or "|cffffffffthe current step|r"
    elseif d.shopSpan then
      reach = NS.shopProf and string.format("|cffffffff%d -> %d|r", sk, math.min(d.target, sk + d.shopSpan))
        or ("|cffffffffnext " .. d.shopSpan .. " levels|r")
    else
      reach = "|cffffffffto " .. d.target .. "|r"
    end
    pages.shop.head:SetText((NS.shopProf and NS.ProfName(NS.shopProf) or "All ticked professions") .. " " .. reach)
    for _, b in ipairs(pages.shop.spanBtns) do
      if b.val == (d.shopSpan or false) then b:LockHighlight() else b:UnlockHighlight() end
      if b.val == "step" then
        b:SetText((NS.shopProf and stepEnd and sk) and ("Step (" .. math.max(0, stepEnd - sk) .. ")") or "Step")
      end
    end
    -- the parts to craft, per profession (the list is for every ticked profession together)
    local byProf, parts = {}, {}
    for _, c in ipairs((NS.CurrentShop() or {}).crafts or {}) do
      byProf[c.p] = byProf[c.p] or {}
      table.insert(byProf[c.p], c.n .. " x " .. NS.RecipeName(c.sid))
    end
    for _, p in ipairs(NS.PROF_ORDER) do
      if byProf[p] then parts[#parts + 1] = "|cffffd100" .. NS.ProfName(p) .. ":|r " .. table.concat(byProf[p], ", ") end
    end
    -- recipes the plan uses that this character has not learned: from the trainer (no item - not on the list above)
    local learn, c = {}, NS.Me()
    for _, p in ipairs(NS.PROF_ORDER) do
      local plan = NS.plans and NS.plans[p]
      if plan and (NS.shopProf == p or (not NS.shopProf and d.include[p])) then
        local names = {}
        for _, seg in ipairs(plan.segs) do
          if not NS.Knows(seg.sid) and not (seg.buy and seg.buy.src ~= "trainer") and not names[seg.sid] then
            names[seg.sid] = true
            names[#names + 1] = NS.RecipeName(seg.sid)
          end
        end
        for _, cr in ipairs((NS.CurrentShop() or {}).crafts or {}) do
          if cr.p == p and not NS.Knows(cr.sid) and not names[cr.sid] then
            names[cr.sid] = true
            names[#names + 1] = NS.RecipeName(cr.sid)
          end
        end
        if #names > 0 then learn[#learn + 1] = "|cffffd100" .. NS.ProfName(p) .. ":|r " .. table.concat(names, ", ") end
      end
    end
    local text = {}
    if #learn > 0 then text[#text + 1] = "|cff80c0ffLearn at the trainer|r - " .. table.concat(learn, ";  ") end
    if #parts > 0 then text[#text + 1] = "|cff40ff40Craft these parts yourself|r - " .. table.concat(parts, ";  ") end
    pages.shop.craft:SetText(table.concat(text, "\n"))
    local label, on = NS.BuyNextLabel()
    pages.shop.next:SetText(label)
    if on then pages.shop.next:Enable() else pages.shop.next:Disable() end
    pages.shop.owned:SetChecked(d.useOwned)
  end
end

-- the button above the auction house, and slash commands
function NS.OnAHShow()
  if not NS.ahButton and AuctionHouseFrame then
    local b = CreateFrame("Button", nil, AuctionHouseFrame, "UIPanelButtonTemplate")
    b:SetSize(120, 22); b:SetText("Professionator")
    b:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "TOPRIGHT", -84, 2) -- (room for another addon's button on the right)
    b:SetScript("OnClick", function() NS.Toggle() end)
    NS.ahButton = b
  end
end

SLASH_PROFESSIONATOR1 = "/pd"
SLASH_PROFESSIONATOR2 = "/professionator"
SlashCmdList.PROFESSIONATOR = function(arg)
  arg = (arg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if arg == "scan" then NS.StartScan()
  elseif arg == "150" or arg == "300" then NS.db.target = tonumber(arg); NS.Replan(); NS.msg("Target: " .. arg)
  elseif arg == "next" then NS.BuyNext()
  elseif arg == "tools" then NS.ToolReport()
  elseif arg == "popup" then NS.PopupReport()
  elseif arg:match("^recipe") then
    -- /pd recipe <name part>: where its materials come from (the profession window or the Forever data)
    local q = arg:match("^recipe%s+(.+)$")
    local n = 0
    for k in pairs(NS.db.reagents) do n = n + 1 end
    NS.msg(n .. " recipe(s) with materials read from the profession window.")
    for sid in pairs(NS.RECIPES) do
      local name = (NS.RecipeName(sid) or ""):lower()
      if q and name:find(q, 1, true) then
        local reg, t = NS.Reagents(sid), {}
        for i = 1, #reg, 2 do t[#t + 1] = reg[i + 1] .. " " .. (NS.ItemName(reg[i]) or reg[i]) end
        NS.msg(NS.RecipeName(sid) .. ": " .. table.concat(t, ", ") .. (NS.db.reagents[sid] and " (from the window)" or " (Forever data)"))
      end
    end
  elseif arg == "bagroom" then
    -- what the bag-room count sees: free slots, and the current step's materials in the bags
    local C = C_Container
    local free, found = 0, {}
    local seg = NS.GuideProf and NS.CurrentStep(NS.GuideProf())
    local need = {}
    if seg then local reg = NS.Reagents(seg.sid); for i = 1, #reg, 2 do need[reg[i]] = reg[i + 1] end end
    for bag = 0, 5 do
      local n, fam = C.GetContainerNumFreeSlots(bag)
      NS.msg(string.format("bag %d: %s slots, %s free, type %s", bag, tostring(C.GetContainerNumSlots(bag)), tostring(n), tostring(fam)))
      for slot = 1, C.GetContainerNumSlots(bag) or 0 do
        local info = C.GetContainerItemInfo(bag, slot)
        if info and need[info.itemID] then found[info.itemID] = (found[info.itemID] or 0) + (info.stackCount or 0) end
      end
    end
    for id, n in pairs(need) do
      NS.msg(string.format("%s: %d a craft, found %d in bag slots, count says %d", NS.ItemName(id) or id, n, found[id] or 0, NS.ItemCount(id) or 0))
    end
    if seg then NS.msg("bag room: " .. tostring(NS.BagRoomCrafts(seg.sid, 50))) end
  elseif arg == "showah" then
    -- clicking a row shows the item in the game's auction house window - off by default: it taints that window, and
    -- the game then blocks e.g. learning a recipe from the bags until /reload
    NS.db.showInAH = not NS.db.showInAH
    NS.msg(NS.db.showInAH and "Rows now show their item in the auction house window. (This can make the game block "
      .. "other actions - like learning a recipe from your bags - until /reload. /pd showah turns it off.)"
      or "Rows no longer drive the auction house window.")
  elseif arg == "guide" or arg == "shop" or arg == "overview" then NS.ShowPage(arg)
  elseif arg == "help" then
    NS.msg("/pd - the window;  /pd 150 | 300 - the target;  /pd scan - full auction house scan;  /pd next - buy the next item")
  else NS.Toggle() end
end
