-- Tooltip: the item's market data (ns.Item) and the recommendation, everywhere.
local ADDON, ns = ...

-- Crafting section ------------------------------------------------------------------
-- Every recipe that makes an item, from all professions (Data_Recipes.lua), built once (at
-- login, see prewarm below).
local byItem
local function buildByItem()
  if byItem then return end
  local t = {}
  for pid, data in pairs(ns.RecipeData or {}) do
    for _, rec in pairs(data.recipes) do
      if rec[2] then
        t[rec[2]] = t[rec[2]] or {}
        table.insert(t[rec[2]], { pid = pid, prof = data.name, rec = rec })
      end
    end
  end
  byItem = t
end
local function recipesFor(itemID)
  buildByItem()
  return byItem[itemID]
end

-- The indexes the lines need are heavy work: built at login (loading screen) or, if that did not
-- happen, where it is calm (Heavy.lua). Until then the tooltip leaves their lines out.
local function prewarm()
  buildByItem()
  if ns.Heavy then ns.Heavy.Yield() end
  if ns.RecipeIndexPrewarm then ns.RecipeIndexPrewarm() end
  if ns.Heavy then ns.Heavy.Yield() end
  if ns.Crates and ns.Crates.Prewarm then ns.Crates.Prewarm() end
end
local function indexesReady()
  return byItem ~= nil and (not ns.RecipeIndexReady or ns.RecipeIndexReady())
end
if ns.On then
  ns.On("PLAYER_LOGIN", function() if ns.Heavy then ns.Heavy.Run("prewarm", prewarm) else prewarm() end end)
end

-- The character's scan of a profession: learned state and spell id per crafted item.
local function scanned(pid, itemID)
  local prefix = ns.CharKey() .. ":"
  for key, scan in pairs(ns.db.recipes or {}) do
    if key:sub(1, #prefix) == prefix and scan.professionID == pid then
      local found
      for spellID, r in pairs(scan.recipes or {}) do
        if r.out == itemID and (not found or r.learned) then found = { id = spellID, learned = r.learned } end
      end
      return found, scan
    end
  end
end

local SOURCES = { ["6"] = "Lehrer", ["5"] = "Händler", ["2"] = "Drop", ["4"] = "Quest" }

-- "gelernt", "Lehrer ab 165 (24s)", "Drop ab 300" or "Quelle unbekannt".
local function source(pid, itemID)
  -- the household's knowledge and the recipe sources, as in "Alle Produkte" (Crafting.lua)
  if ns.RecipeLearnShort then return ns.RecipeLearnShort(pid, itemID) or "Quelle unbekannt" end
  local found = scanned(pid, itemID)
  if found and found.learned then return "|cff5fd38dgelernt|r" end
  local data = ns.DataBySkillLine and ns.DataBySkillLine[pid]
  local d = found and data and data[found.id]
  if not d then return "Quelle unbekannt" end
  local parts = {}
  for code in tostring(d[7] or ""):gmatch("[^+]+") do table.insert(parts, SOURCES[code] or code) end
  local text = (#parts > 0 and table.concat(parts, "/") or "Quelle ?") .. " ab " .. tostring(d[5] or d[1] or "?")
  if d[6] and d[6] > 0 then text = text .. " (" .. ns.FormatMoney(d[6]) .. ")" end
  return text
end

-- Material cost per unit of one recipe (merchant, else cheapest offer), nil if a price is missing.
local function recipeCost(rec)
  local cost = ns.Item.MaterialCost(rec[4])
  return cost and cost / (rec[3] or 1)
end

-- Recipes with a cooldown (transmutations, Mooncloth): one at a time, no way to make a stack.
local function hasCooldown(rec)
  local name = rec[1]
  return name ~= nil and (name:find("^Transmutieren") ~= nil or name == "Mondstoff")
end

-- Best recipe for the item: one without a cooldown first, then a learned one, then the
-- cheapest. Cached briefly (tooltips are redrawn constantly). Returns
-- { cost, prof, source, learned, cooldown } or nil.
local cache = {}
local function crafting(itemID)
  local c = cache[itemID]
  if c and GetTime() - c[2] < 30 then return c[1] or nil end
  local best
  for _, entry in ipairs(recipesFor(itemID) or {}) do
    local cost = recipeCost(entry.rec)
    local found = scanned(entry.pid, itemID)
    local learned = found and found.learned or false
    local cd = hasCooldown(entry.rec)
    local better = cost and (not best
      or (best.cooldown and not cd)
      or (cd == best.cooldown and ((learned and not best.learned)
        or (learned == best.learned and cost < best.cost))))
    if better then
      best = { cost = cost, prof = entry.prof, pid = entry.pid, learned = learned, cooldown = cd }
    end
  end
  if best then best.source = source(best.pid, itemID) end
  cache[itemID] = { best or false, GetTime() }
  return best
end

-- Best recipe for an item for other views (sniper detail): { cost (per unit), prof, source, learned } or nil.
ns.CraftInfo = crafting

-- The item's own lines (price, guild sales, crafting) are kept per item for LINES_TTL seconds:
-- the same items are hovered again and again (bags, lists). Kept as { method, args... }.
local LINES_TTL = 10
local linesCache, cached = {}, 0
local function settingsKey(show, ready)
  return tostring(show.price ~= false) .. tostring(show.guildSales ~= false) .. tostring(show.crafting ~= false)
    .. tostring(show.recipe ~= false) .. tostring(ready)
end

local function itemLines(itemID, on, C, ready)
  local out = {}
  local function add(method, ...) out[#out + 1] = { method, ... } end
  local item = ns.Item(itemID)
  if not on("price") then
    -- no price line
  elseif item.now then
    local unsure = ns.Item.Unsure(item)
    add("AddDoubleLine", C .. "AH jetzt", ns.FormatMoney(item.now) .. (unsure and "  unsicher" or ""),
      1, 1, 1, 1, unsure and 0.71 or 1, unsure and 0.28 or 1)
  else
    add("AddLine", C .. "nicht im AH", 0.7, 0.7, 0.7)
  end
  -- What guild members really sold it for (their ledgers, without names; ns.Item).
  local sold = on("guildSales") and ns.Item.GuildSaleText(item, true)
  if sold then
    add("AddDoubleLine", C .. "Gilde verkauft", sold, 0.7, 0.7, 0.7, 1, 1, 1)
  end
  -- Crafting: one line, the profit (or loss) of making it - for a recipe item of making what it
  -- teaches. Market value, trend, demand and the recipe's details: market data window. Only once
  -- the recipe indexes exist (see prewarm).
  local profit
  local craft = ready and on("crafting") and crafting(itemID)
  if craft then profit = ns.Item.SellNet(item) - craft.cost end
  local teach = ready and not profit and on("recipe") and ns.RecipeTeachInfo and ns.RecipeTeachInfo(itemID)
  if teach and teach.teaches.product then profit = teach.profit or false end
  if profit ~= nil then
    local text = profit == false and "|cffffb547? (ein Preis fehlt)|r"
      or ((profit >= 0 and "|cff5fd38d+" or "|cffff6b6b-") .. ns.FormatMoney(math.floor(math.abs(profit) + 0.5)) .. "|r")
    add("AddDoubleLine", C .. (teach and "Crafting (Produkt)" or "Crafting"), text, 0.7, 0.7, 0.7, 1, 1, 1)
  end
  return out
end

local function addLines(tooltip, itemID)
  if not itemID or tooltip.cfDone == itemID then return end
  -- Reduced-UI (settings, main window): no M4 lines in item tooltips.
  if ns.db.settings and ns.db.settings.reducedUI then return end
  tooltip.cfDone = itemID
  local C = "|cff4fc2a1M4|r "
  -- Lines can be switched off in the settings (ns.db.settings.tooltip, main window).
  local show = ns.db.settings and ns.db.settings.tooltip or {}
  local function on(key) return show[key] ~= false end
  local ready = indexesReady()
  if not ready and ns.Heavy then
    if ns.Heavy.Calm() or ns.Heavy.Loading() then prewarm(); ready = true else ns.Heavy.Run("prewarm", prewarm) end
  end
  local sig = settingsKey(show, ready)
  local now = GetTime()
  local c = linesCache[itemID]
  if not (c and c.sig == sig and now - c.t < LINES_TTL) then
    if cached > 1000 then linesCache, cached = {}, 0 end
    if not linesCache[itemID] then cached = cached + 1 end
    c = { t = now, sig = sig, lines = itemLines(itemID, on, C, ready) }
    linesCache[itemID] = c
  end
  for _, l in ipairs(c.lines) do tooltip[l[1]](tooltip, unpack(l, 2)) end
  -- Durotar crates and Craftsman's Writs: the price of each package, the cheapest framed green
  -- (Crates.lua)
  if on("crates") and ns.Crates then ns.Crates.AddLines(tooltip, itemID) end
  -- Where the full detail opens (ItemDetail.lua); switchable like the other lines.
  if on("hint") then tooltip:AddLine(C .. "Alt+Klick: Details", 0.55, 0.55, 0.55) end
  tooltip:Show()
end

-- The game tooltip (bags, AH, hovering a chat link) and the item link window a click on a
-- chat link opens (ItemRefTooltip). Both get the lines, on every client generation, and
-- both forget the shown item when cleared (else a second click on the same link stays bare).
local TOOLTIPS = { GameTooltip, ItemRefTooltip }
if TooltipDataProcessor and Enum and Enum.TooltipDataType then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
    if tooltip == GameTooltip or tooltip == ItemRefTooltip then
      ns.Safe(ns.Time, "tooltip", addLines, tooltip, data and data.id)
    end
  end)
end
for _, tt in ipairs(TOOLTIPS) do
  if tt and tt.HookScript then
    -- Older clients without the tooltip data processor, and as a fallback when it does not
    -- report the link window: the classic script (addLines runs once per shown item).
    if tt.HasScript == nil or tt:HasScript("OnTooltipSetItem") then
      tt:HookScript("OnTooltipSetItem", function(tooltip)
        local _, link = tooltip:GetItem()
        ns.Safe(ns.Time, "tooltip", addLines, tooltip, link and tonumber(link:match("item:(%d+)")))
      end)
    end
    tt:HookScript("OnTooltipCleared", function(tooltip) tooltip.cfDone = nil end)
  end
end
