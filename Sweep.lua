local ADDON, NS = ...

-- Professionator: the sweep - fresh prices for what is on the shopping list, one search per item (no 15-minute
-- cooldown, unlike the full scan). The full scan prices everything the planner could use; the sweep refreshes what
-- you are about to buy. Each item's prices replace the scan's (db.prices), and the plan is made again at the end.

local WAIT = 4        -- s for one item's results, then on to the next
local FRESH = 60      -- s: prices this new are not looked up again
local sweep           -- { ids = {...}, i, cur, t, token, got }
local token = 0

local function itemKey(id)
  local A = C_AuctionHouse
  return A and A.MakeItemKey and A.MakeItemKey(id) or { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
end

function NS.Sweeping() return sweep ~= nil end
function NS.SweepStatus()
  if not sweep then return nil end
  return string.format("sweeping %d / %d: %s", math.min(sweep.i, #sweep.ids), #sweep.ids,
    NS.ItemName(sweep.ids[sweep.i] or 0) or "...")
end

-- what the sweep looks at: every auction house (and vendor) item still to buy on the list the Shopping page shows -
-- the profession picked there, or All (every ticked profession)
local function listIds()
  local seen, ids = {}, {}
  local function add(shop)
    if not shop then return end
    for _, e in ipairs(shop.list or {}) do
      if NS.OnAH(e) and (e.buy or 0) > 0 and not seen[e.id] then -- (what you have already costs nothing)
        seen[e.id] = true
        local pr = NS.Listings(e.id)
        if not (pr and pr.t and time() - pr.t < FRESH) then ids[#ids + 1] = e.id end
      end
    end
  end
  add(NS.CurrentShop and NS.CurrentShop() or NS.shop) -- (the list you are looking at: one profession, or All)
  -- still to buy first (the prices that matter most), then the rest
  table.sort(ids, function(a, b)
    local function buy(id)
      for _, s in ipairs({ NS.CurrentShop and NS.CurrentShop() or NS.shop }) do
        for _, e in ipairs(s and s.list or {}) do if e.id == id then return e.buy or 0 end end
      end
      return 0
    end
    local ba, bb = buy(a) > 0, buy(b) > 0
    if ba ~= bb then return ba end
    return a < b
  end)
  return ids
end

local function finish(stopped)
  local s = sweep
  sweep = nil
  if not s then return end
  if s.got > 0 then
    NS.msg(string.format("Sweep %s: fresh prices for %d item%s.", stopped and "stopped" or "done", s.got, s.got == 1 and "" or "s"))
    NS.db.sweepT = time()
    NS.Replan()
    if not stopped and NS.PrefetchSoon then NS.PrefetchSoon(1) end
  else
    NS.msg(stopped and "Sweep stopped." or "Sweep done - nothing new.")
    NS.Refresh()
  end
end

local nextItem

local function store(id, all)
  table.sort(all, function(x, y) return x[1] < y[1] end)
  NS.NotePrices(id, all)
  sweep.got = sweep.got + 1
end

-- one item's results: stacked goods (commodities) or single auctions
-- what a sweep saw, for buying without looking up again: NS.swept[id] = { t, commodity, auctions = { {id, price, q, unit} } }
NS.swept = {}

local function readCommodity(id)
  NS.swept[id] = { t = time(), commodity = true }
  local A, all = C_AuctionHouse, {}
  for i = 1, A.GetNumCommoditySearchResults(id) or 0 do
    local a = A.GetCommoditySearchResultInfo(id, i)
    if a and a.unitPrice and a.unitPrice > 0 and not a.containsOwnerItem then all[#all + 1] = { a.unitPrice, a.quantity or 0 } end
  end
  store(id, all)
end

local function readItems(id, key)
  local A, all, auctions = C_AuctionHouse, {}, {}
  for i = 1, A.GetNumItemSearchResults(key) or 0 do
    local a = A.GetItemSearchResultInfo(key, i)
    if a and a.buyoutAmount and a.buyoutAmount > 0 and not a.containsOwnerItem then
      local q = (a.quantity and a.quantity > 0) and a.quantity or 1
      if NS.MaxStack(id) == 1 then q = 1 end
      all[#all + 1] = { a.buyoutAmount / q, q }
      if a.auctionID then auctions[#auctions + 1] = { id = a.auctionID, price = a.buyoutAmount, q = q, unit = a.buyoutAmount / q } end
    end
  end
  table.sort(auctions, function(x, y) return x.unit < y.unit end)
  NS.swept[id] = { t = time(), commodity = false, auctions = auctions, key = key }
  store(id, all)
end

local function done(s, id)
  if sweep ~= s or s.cur ~= id then return end
  s.cur = nil
  s.i = s.i + 1
  NS.Refresh()
  nextItem(s)
end

nextItem = function(s)
  if sweep ~= s then return end
  if not NS.ahOpen then finish(true); return end
  local id = s.ids[s.i]
  if not id then finish(false); return end
  s.cur, s.t = id, GetTime()
  local key = itemKey(id)
  s.key = key
  local A = C_AuctionHouse
  local isCommodity
  if A.GetItemKeyInfo then
    local ok, info = pcall(A.GetItemKeyInfo, key)
    if ok and type(info) == "table" then isCommodity = info.isCommodity end
  end
  s.commodity = isCommodity
  NS.WhenFree("sweep", NS.PRIO.browse, function()
    if sweep ~= s or s.cur ~= id then return end
    local order = Enum and Enum.AuctionHouseSortOrder
    local sorts = { { sortOrder = order and (isCommodity == false and order.Buyout or order.Price) or 0, reverseSort = false } }
    s.t = GetTime()
    if not pcall(A.SendSearchQuery, key, sorts, true) then done(s, id); return end
    -- no answer in WAIT s: a commodity list may have come without its event - read it, else go on
    C_Timer.After(WAIT, function()
      if sweep ~= s or s.cur ~= id then return end
      if isCommodity ~= false and (A.GetNumCommoditySearchResults(id) or 0) > 0 then readCommodity(id) end
      done(s, id)
    end)
  end, nil, 10)
end

function NS.StartSweep()
  if not NS.ahOpen then NS.msg("Open the auction house first."); return end
  if sweep then finish(true); return end -- (the button stops it)
  if NS.Scanning and NS.Scanning() then NS.msg("A full scan is running - wait for it."); return end
  local ids = listIds()
  if #ids == 0 then NS.msg("Nothing on the shopping list to sweep (or its prices are under a minute old)."); return end
  token = token + 1
  sweep = { ids = ids, i = 1, got = 0, token = token }
  NS.msg(string.format("Sweeping %d items on the shopping list...", #ids))
  NS.Refresh()
  nextItem(sweep)
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_CLOSED" }) do
  pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, e, a1)
  local s = sweep
  if not s then return end
  if e == "AUCTION_HOUSE_CLOSED" then finish(true); return end
  local id = s.cur
  if not id then return end
  if e == "COMMODITY_SEARCH_RESULTS_UPDATED" and a1 == id then
    readCommodity(id); done(s, id)
  elseif e == "ITEM_SEARCH_RESULTS_UPDATED" and type(a1) == "table" and a1.itemID == id then
    readItems(id, a1); done(s, id)
  end
end)
