local ADDON, NS = ...

-- Professionator: buying the shopping list on the auction house. One item at a time, a
-- click per step - the game wants a click for each purchase:
--   click 1: look the item up (its auctions now)        -> "Buy N for X"
--   stacked goods (commodities): click 2 asks the price  -> "OK X" (the price the auction house quotes; if it is more
--   than looked up, nothing is bought and the item is looked up again), click 3 buys
--   other items: each click buys the cheapest auction left
-- Nothing above the item's max unit price is bought: the dearest auction the list was planned with + "Tolerance" %.
-- Searches go through Send.lua's queue (the throttle), the purchase itself at the click.

local WAIT = 6
local buying -- { e = list entry, id, want, maxUnit, step, commodity, n, expect, total, list, pending, money0 }
local note = function(s) NS.msg(s) end

-- bought on the auction house: auction house items, and vendor items too (up to the vendor's price + Tolerance %)
function NS.OnAH(e) return e.src == "ah" or e.src == "vendor" end
function NS.TolFactor() return 1 + ((NS.db and NS.db.tolerance) or 30) / 100 end

local function itemKey(id)
  local A = C_AuctionHouse
  return A and A.MakeItemKey and A.MakeItemKey(id) or { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
end

local function timeout(b, step)
  b.step, b.t = step, GetTime()
  local t = b.t
  C_Timer.After(WAIT, function()
    if buying == b and b.t == t and b.step == step then
      -- a commodity list may come without its event: look at it once more
      if step == "search" and b.commodity ~= false and (C_AuctionHouse.GetNumCommoditySearchResults(b.id) or 0) > 0 then
        NS.GotCommodity(b); NS.Refresh(); return
      end
      if step == "buying" and b.commodity and b.money0 and GetMoney() <= b.money0 - (b.total or b.expect or 0) * 0.9 then
        NS.CommodityBought(b); NS.Refresh(); return
      end
      b.step = "fail"
      note(step == "buying" and "No answer - nothing seems bought (your gold has not changed)." or "No answer from the auction house.")
      NS.Refresh()
    end
  end)
end

-- the item's own page in the auction house window: all its auctions, to look at or buy with the game's buttons
-- OFF unless /pd showah: driving the game's auction house window from addon code taints it, and the game then blocks
-- other things until /reload - right-clicking a recipe in the bags to learn it ("blocked from an action only available
-- to the Blizzard UI"). The addon's own buttons buy without it.
function NS.ShowInAH(id)
  local ah = AuctionHouseFrame
  if not (NS.ahOpen and ah and ah:IsShown()) then note("Open the auction house first."); return false end
  if not (NS.db and NS.db.showInAH) then return true end
  local key = itemKey(id)
  local ok = pcall(function()
    if ah.SelectBrowseResult then ah:SelectBrowseResult({ itemKey = key, minPrice = 0 })
    else
      local info = C_AuctionHouse.GetItemKeyInfo(key)
      if info and info.isCommodity then
        ah:SetDisplayMode(AuctionHouseFrameDisplayMode.CommoditiesBuy)
        ah.CommoditiesBuyFrame:SetItemIDAndPrice(id, 0)
      else
        ah:SetDisplayMode(AuctionHouseFrameDisplayMode.ItemBuy)
        ah.ItemBuyFrame:SetItemKey(key)
      end
    end
  end)
  return ok
end

local function search(b)
  local A = C_AuctionHouse
  b.key = itemKey(b.id)
  if b.commodity == nil and A.GetItemKeyInfo then
    local ok, info = pcall(A.GetItemKeyInfo, b.key)
    if ok and type(info) == "table" and info.isCommodity ~= nil then b.commodity = info.isCommodity and true or false end
  end
  timeout(b, "search")
  NS.WhenFree("buy", NS.PRIO.buy, function()
    if buying ~= b or b.step ~= "search" then return end
    local order = Enum and Enum.AuctionHouseSortOrder
    local sorts = { { sortOrder = order and order.Price or 0, reverseSort = false } }
    if b.commodity == false then sorts = { { sortOrder = order and order.Buyout or 4, reverseSort = false } } end
    if not pcall(A.SendSearchQuery, b.key, sorts, true) then b.step = "fail"; note("The search failed."); NS.Refresh() end
  end, nil, 5)
end

function NS.GotCommodity(b)
  local A, all, n, cost = C_AuctionHouse, {}, 0, 0
  -- the limit: what the scan planned with + Tolerance, or the cheapest now + Tolerance if that is more (the scan may be
  -- 15 minutes old - what it saw may be gone)
  local first = A.GetCommoditySearchResultInfo(b.id, 1)
  if first and first.unitPrice then b.maxUnit = math.max(b.maxUnit0, math.floor(first.unitPrice * NS.TolFactor() + 0.5)) end
  for i = 1, A.GetNumCommoditySearchResults(b.id) or 0 do
    local a = A.GetCommoditySearchResultInfo(b.id, i)
    if a and a.unitPrice and a.unitPrice > 0 then
      all[#all + 1] = { a.unitPrice, a.quantity or 0 }
      if not a.containsOwnerItem and a.unitPrice <= b.maxUnit and n < b.want then
        local q = math.min(a.quantity or 0, b.want - n)
        n, cost = n + q, cost + q * a.unitPrice
      end
    end
  end
  NS.NotePrices(b.id, all)
  b.commodity, b.n, b.expect, b.cheapest = true, n, cost, all[1] and all[1][1]
  if n > 0 then b.step = "ready"
  else
    b.step = "none"
    note((NS.ItemName(b.id) or "It") .. ": none at " .. NS.money(b.maxUnit) .. " or less now"
      .. (b.cheapest and (" - the cheapest is " .. NS.money(b.cheapest)) or "") .. ".")
  end
end

local function gotItems(b)
  local A, list, all = C_AuctionHouse, {}, {}
  for i = 1, A.GetNumItemSearchResults(b.key) or 0 do
    local a = A.GetItemSearchResultInfo(b.key, i)
    if a and a.buyoutAmount and a.buyoutAmount > 0 then
      local q = (a.quantity and a.quantity > 0) and a.quantity or 1
      if NS.MaxStack(b.id) == 1 then q = 1 end
      local unit = a.buyoutAmount / q
      all[#all + 1] = { unit, q }
      if not a.containsOwnerItem and unit <= b.maxUnit then list[#list + 1] = { id = a.auctionID, price = a.buyoutAmount, q = q, unit = unit } end
    end
  end
  table.sort(all, function(x, y) return x[1] < y[1] end)
  -- (the limit as for stacked goods: the cheapest now + Tolerance when that is more than the scan's)
  if all[1] then
    b.maxUnit = math.max(b.maxUnit0, math.floor(all[1][1] * NS.TolFactor() + 0.5))
    local keep = {}
    for i = 1, A.GetNumItemSearchResults(b.key) or 0 do
      local a = A.GetItemSearchResultInfo(b.key, i)
      if a and a.buyoutAmount and a.buyoutAmount > 0 and not a.containsOwnerItem then
        local q = (a.quantity and a.quantity > 0) and a.quantity or 1
        if NS.MaxStack(b.id) == 1 then q = 1 end
        if a.buyoutAmount / q <= b.maxUnit then keep[#keep + 1] = { id = a.auctionID, price = a.buyoutAmount, q = q, unit = a.buyoutAmount / q } end
      end
    end
    list = keep
  end
  table.sort(list, function(x, y) return x.unit < y.unit end)
  NS.NotePrices(b.id, all)
  b.commodity, b.list = false, list
  if #list > 0 then b.step = "ready"
  else
    b.step = "none"
    note((NS.ItemName(b.id) or "It") .. ": none at " .. NS.money(b.maxUnit) .. " or less now.")
  end
end

local function start(e, quiet)
  if buying and (buying.step == "pricing" or buying.step == "confirm") then pcall(C_AuctionHouse.CancelCommoditiesPurchase) end
  buying = { e = e, id = e.id, want = e.buy, maxUnit = e.unitMax or math.huge, maxUnit0 = e.unitMax or 0, bought = 0 }
  if not quiet then NS.ShowInAH(e.id) end
  search(buying)
  NS.Refresh()
end

-- swept in the last few minutes: ready to buy from what the sweep saw, without a look-up click. Stacked goods: the
-- purchase asks the auction house for its price anyway (and buys nothing if that is above the limit); single auctions:
-- one that has gone fails and the next is tried.
local SWEPT_FRESH = 300
local function fromSweep(e)
  local sw = NS.swept and NS.swept[e.id]
  if not (sw and time() - sw.t < SWEPT_FRESH and e.buy > 0) then return nil end
  local b = { e = e, id = e.id, want = e.buy, maxUnit0 = e.unitMax or 0, bought = 0, key = sw.key, swept = true }
  if sw.commodity then
    local pr = NS.Listings(e.id)
    if not (pr and pr[1]) then return nil end
    b.maxUnit = math.max(b.maxUnit0, math.floor(pr[1] * NS.TolFactor() + 0.5))
    local n, cost = 0, 0
    for i = 1, #pr, 2 do
      if pr[i] <= b.maxUnit and n < b.want then
        local q = math.min(pr[i + 1], b.want - n)
        n, cost = n + q, cost + q * pr[i]
      end
    end
    if n == 0 then return nil end
    b.commodity, b.n, b.expect, b.step = true, n, cost, "ready"
  else
    local au = sw.auctions or {}
    if not au[1] then return nil end
    b.maxUnit = math.max(b.maxUnit0, math.floor(au[1].unit * NS.TolFactor() + 0.5))
    local list = {}
    for _, a in ipairs(au) do if a.unit <= b.maxUnit then list[#list + 1] = a end end
    if not list[1] then return nil end
    b.commodity, b.list, b.step = false, list, "ready"
  end
  return b
end
NS.FromSweep = fromSweep

-- a row clicked: its item on the auction house window, looked up for the Buy button
function NS.ShowRow(e)
  if not e then return end
  if NS.OnAH(e) and e.buy > 0 then
    local b = buying
    if not (b and b.id == e.id and (b.step == "ready" or b.step == "confirm")) then start(e) else NS.ShowInAH(e.id) end
  else
    NS.ShowInAH(e.id)
  end
end

function NS.BuyClick(e)
  local A = C_AuctionHouse
  if not (NS.ahOpen and A and A.SendSearchQuery) then note("Open the auction house first."); return end
  if not e or not NS.OnAH(e) then return end
  NS.RefreshHave()
  if e.buy <= 0 then return end
  local b = buying
  if not b or b.id ~= e.id or b.step == "none" or b.step == "fail" or b.step == "done" then
    -- swept a moment ago: straight to buying (no look-up click)
    local sb = not (b and b.id == e.id and b.swept and (b.step == "none" or b.step == "fail")) and fromSweep(e)
    if not sb then start(e); return end
    if buying and (buying.step == "pricing" or buying.step == "confirm") then pcall(A.CancelCommoditiesPurchase) end
    buying, b = sb, sb
  end
  b.e = e
  if b.step == "search" or b.step == "pricing" or b.step == "buying" then return end
  if b.step == "ready" and b.commodity then
    if GetMoney() < b.expect then note("Not enough gold."); return end
    if pcall(A.StartCommoditiesPurchase, b.id, b.n) then timeout(b, "pricing") else b.step = "fail" end
  elseif b.step == "ready" then
    local a = b.list[1]
    if not a then start(e); return end
    if GetMoney() < a.price then note("Not enough gold."); return end
    if A.IsThrottledMessageSystemReady and not A.IsThrottledMessageSystemReady() then
      note("The auction house is busy - click again."); return
    end
    b.pending, b.money0 = a, GetMoney()
    timeout(b, "buying")
    pcall(A.PlaceBid, a.id, a.price)
  elseif b.step == "confirm" then
    if GetMoney() < b.total then note("Not enough gold."); return end
    b.money0 = GetMoney() -- (the gold leaving is the proof it was bought, whatever the events say)
    timeout(b, "buying")
    if not pcall(A.ConfirmCommoditiesPurchase, b.id, b.n) then b.step = "fail" end
  end
  NS.Refresh()
end

-- short: for the row buttons (narrow) - "Buy 236", the price is in the row's Cost column then
function NS.BuyLabel(e, short)
  local b = buying
  if not NS.OnAH(e) then return "|cff808080-|r", false end
  if e.buy <= 0 then return "|cff40ff40Done|r", false end
  if not (b and b.id == e.id) or ((b.step == "done") and fromSweep(e)) then
    local sb = NS.ahOpen and fromSweep(e)
    if sb then b = sb else return NS.ahOpen and "Look up" or "Open the AH", NS.ahOpen end
  end
  if b.step == "search" or b.step == "pricing" or b.step == "buying" then return "...", false end
  if b.step == "ready" then
    if b.commodity then return "Buy " .. b.n .. (short and "" or (" for " .. NS.moneyShort(b.expect))), true end
    return "Buy " .. b.list[1].q .. (short and "" or (" for " .. NS.moneyShort(b.list[1].price))), true
  end
  if b.step == "confirm" then return short and "OK - buy" or ("OK " .. NS.moneyShort(b.total)), true end
  if b.step == "none" then return "|cffff5050None|r", true end
  return "Retry", true
end

-- what buying it costs now (looked up), or nil
function NS.LivePrice(e)
  local b = buying
  if not (b and e and b.id == e.id) then b = NS.ahOpen and e and fromSweep(e) end
  if not b then return nil end
  if b.step == "confirm" then return b.total end
  if b.step == "ready" then return b.commodity and b.expect or (b.list[1] and b.list[1].price) end
end

-- the next thing to click: the item being bought, else the first on the list still to buy
function NS.NextBuy()
  local b = buying
  if b and b.e and b.e.buy > 0 and (b.step == "ready" or b.step == "confirm") then return b.e end
  NS.RefreshHave()
  for _, e in ipairs(NS.SortedShop and NS.SortedShop() or {}) do
    if NS.OnAH(e) and e.buy > 0 and not e.skipBuy then
      if not (b and b.id == e.id and (b.step == "none" or b.step == "fail")) then return e end
    end
  end
end

-- the next item looked up ahead, on its own: a search needs no click, so the Buy button is ready with "Buy N for X"
-- when you get to it (at the auction house opening, after each purchase, after a sweep)
function NS.Prefetch()
  if not NS.ahOpen or (NS.Sweeping and NS.Sweeping()) or (NS.Scanning and NS.Scanning()) then return end
  local b = buying
  if b and b.step ~= "done" and b.step ~= "none" and b.step ~= "fail" then return end
  local e = NS.NextBuy()
  if not e or e.buy <= 0 then return end
  if b and b.id == e.id and (b.step == "none" or b.step == "fail") then return end -- (none at that price: not again)
  start(e, true)
end
local function prefetchSoon(s) C_Timer.After(s or 1, function() NS.Prefetch(); NS.Refresh() end) end
NS.PrefetchSoon = prefetchSoon

function NS.BuyNext()
  local b = buying
  if b and (b.step == "search" or b.step == "pricing" or b.step == "buying") then return end
  local e = NS.NextBuy()
  if e then NS.BuyClick(e) else note("Nothing left to buy on the auction house.") end
end

function NS.BuyNextLabel()
  if not NS.ahOpen then return "Open the auction house", false end
  local b = buying
  if b and (b.step == "search" or b.step == "pricing" or b.step == "buying") then return "...", false end
  local e = NS.NextBuy()
  if not e then return "All bought", false end
  local name = NS.ItemName(e.id) or "?"
  if #name > 14 then name = name:sub(1, 13) .. "." end
  local label = NS.BuyLabel(e)
  if label == "Look up" then return "Look up " .. name, true end
  return label, true
end

-- a commodity purchase done (once): counted, said, and what is bought counts as had until the mail is taken
function NS.CommodityBought(b)
  if b.counted then return end
  b.counted = true
  b.bought = b.bought + b.n
  -- (bought, in the mailbox: counted as had until the bags and bank hold that many more)
  NS.AddInMail(b.id, b.n, b.want)
  note(string.format("Bought %d x %s for %s - it comes by mail.", b.n, NS.ItemName(b.id) or "?", NS.money(b.total or b.expect)))
  b.step = "done"
  NS.Replan()
  prefetchSoon(1)
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "ITEM_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_PRICE_UPDATED",
  "COMMODITY_PRICE_UNAVAILABLE", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED", "AUCTION_HOUSE_SHOW_ERROR",
  "AUCTION_HOUSE_CLOSED", "PLAYER_MONEY", "AUCTION_HOUSE_SHOW" }) do
  pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, e, a1, a2)
  local b = buying
  if e == "AUCTION_HOUSE_CLOSED" then buying = nil; return end
  if e == "AUCTION_HOUSE_SHOW" then prefetchSoon(2); return end
  if not b then return end
  if e == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    if b.step == "search" and a1 == b.id then NS.GotCommodity(b); NS.Refresh() end
  elseif e == "ITEM_SEARCH_RESULTS_UPDATED" then
    if b.step == "search" and type(a1) == "table" and a1.itemID == b.id then b.key = a1; gotItems(b); NS.Refresh() end
  elseif e == "COMMODITY_PRICE_UPDATED" then
    if b.step ~= "pricing" then return end
    if a2 and a2 <= b.expect * 1.02 + 1 then b.total, b.step = a2, "confirm"
    else
      pcall(C_AuctionHouse.CancelCommoditiesPurchase)
      note("The price went up to " .. NS.money(a2 or 0) .. " - nothing bought.")
      search(b)
    end
    NS.Refresh()
  elseif e == "COMMODITY_PRICE_UNAVAILABLE" or e == "COMMODITY_PURCHASE_FAILED" then
    if b.step == "pricing" or b.step == "buying" then
      b.step = "fail"
      -- (the gold may still leave: PLAYER_MONEY then counts it as bought; only say "failed" if it has not after 3 s)
      C_Timer.After(3, function()
        if buying == b and b.step == "fail" and not b.counted then note("The purchase failed - nothing was bought."); NS.Refresh() end
      end)
      NS.Refresh()
    end
  elseif e == "COMMODITY_PURCHASE_SUCCEEDED" then
    if b.step == "buying" and b.commodity then NS.CommodityBought(b) end
  elseif e == "AUCTION_HOUSE_SHOW_ERROR" then
    if b.step == "buying" and b.pending then
      table.remove(b.list, 1)
      b.pending = nil
      b.step = #b.list > 0 and "ready" or "none"
      note("Not bought - someone was faster.")
      NS.Refresh()
    end
  elseif e == "PLAYER_MONEY" then
    -- stacked goods: the gold has gone - bought, even if the game's own "succeeded" never came (or "failed" did)
    if b.commodity and b.money0 and (b.step == "buying" or b.step == "fail") and GetMoney() <= b.money0 - (b.total or b.expect) * 0.9 then
      NS.CommodityBought(b)
      return
    end
    if b.step == "buying" and b.pending and b.money0 and GetMoney() <= b.money0 - b.pending.price then
      local q = NS.AddInMail(b.id, b.pending.q, b.want) or b.pending.q
      b.bought, b.want = b.bought + q, b.want - q
      table.remove(b.list, 1)
      b.pending = nil
      b.step = (b.want > 0 and #b.list > 0) and "ready" or "done"
      C_Timer.After(1, NS.Refresh)
      if b.step == "done" then prefetchSoon(1.5) end
    end
  end
end)
