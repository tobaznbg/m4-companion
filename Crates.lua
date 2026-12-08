-- Crates (Kistassist): the price of filling a Durotar crate ("Abgefangene Kiste: …", use: fills
-- the crate with any one package of a list) and of a Craftsman's Writ ("Handwerksverfügung: X").
-- The tooltip gets one line per candidate: count × item, the total and the unit price; the
-- cheapest by the data gets a green frame.
--   Candidates: every tooltip line "- <count> <name>" (the crate's package list). A writ without
--   such a list: the item of its name, one unit (the count the quest asks for is not in the tooltip).
--   Price per unit: Item.BuyCost (merchant, else AH now, else R); for an item with a recipe the
--   material cost (ns.CraftInfo) when that is lower ("Herstellen").
--   Names in the list are declined German plurals ("4 große Mystikeressenzen" for "Große
--   Mystikeressenz"): matched by word stems (lower case, umlauts folded, endings dropped) against
--   ns.ItemNames.
local ADDON, ns = ...

local Crates = {}
ns.Crates = Crates

local WRIT = "^Handwerksverfügung: (.+)$"
local CRATE = "^Abgefangene Kiste"

-- Word stem: "großer" / "große" -> "groß", "mystikeressenzen" -> "mystikeressenz",
-- "kräuter" -> "kraut". The same rule on both sides, so it only has to be consistent.
local ENDINGS = { "en", "er", "es", "em", "e", "n", "s" }
local function stem(word)
  word = word:gsub("ä", "a"):gsub("ö", "o"):gsub("ü", "u"):gsub("Ä", "a"):gsub("Ö", "o"):gsub("Ü", "u")
  word = word:lower()
  if #word > 4 then
    for _, e in ipairs(ENDINGS) do
      if #word - #e >= 4 and word:sub(-#e) == e then return word:sub(1, -#e - 1) end
    end
  end
  return word
end

local function key(name)
  local parts = {}
  for w in tostring(name):gsub("[%-:,%.]", " "):gmatch("%S+") do parts[#parts + 1] = stem(w) end
  return table.concat(parts, " ")
end

-- name key -> itemID, built once from the shipped names (exact names win over stems). ~7700
-- names: heavy work, built at login (Crates.Prewarm, a job of Heavy.lua that gives the frame back
-- in between); into its own tables, taken over only when complete.
local exact, byKey
local function index()
  if byKey then return end
  local ex, bk, n = {}, {}, 0
  for id, name in pairs(ns.ItemNames or {}) do
    ex[name:lower()] = ex[name:lower()] or id
    local k = key(name)
    if not bk[k] or id < bk[k] then bk[k] = id end
    n = n + 1
    if n % 200 == 0 and ns.Heavy then ns.Heavy.Yield() end
  end
  if not byKey then exact, byKey = ex, bk end
end
Crates.Prewarm = index
function Crates.Ready() return byKey ~= nil end

-- The item of a listed name; a plural the stems miss ("Lotusse") by the one item whose key
-- starts the query's key (or the other way round), at least 5 letters. Cached per name.
local found = {}
local function idOf(name)
  index()
  name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s+$", ""):gsub("%.$", "")
  if found[name] ~= nil then return found[name] or nil end
  local k = key(name)
  local id = exact[name:lower()] or byKey[k]
  if not id and #k >= 5 then
    local hit, many
    for other, oid in pairs(byKey) do
      if #other >= 5 and (k:sub(1, #other) == other or other:sub(1, #k) == k) then
        if hit and hit ~= oid then many = true break end
        hit = oid
      end
    end
    id = not many and hit or nil
  end
  found[name] = id or false
  return id
end
Crates.IdOf = idOf

local function itemName(itemID)
  local get = (C_Item and C_Item.GetItemNameByID) or (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local n = get and get(itemID)
  return n or (ns.ItemName and ns.ItemName(itemID)) or (ns.ItemNames and ns.ItemNames[itemID])
end

-- The tooltip's text lines (left column), multi-line texts split.
local function lines(tooltip)
  local out, name = {}, tooltip.GetName and tooltip:GetName()
  if not name then return out end
  for i = 1, tooltip:NumLines() do
    local fs = _G[name .. "TextLeft" .. i]
    local text = fs and fs:GetText()
    if text then
      for part in text:gmatch("[^\n]+") do out[#out + 1] = part end
    end
  end
  return out
end

-- Whether the item binds when picked up (bindType 1): it cannot be bought, only made. An item
-- with an AH price is never bound (it was sold there). nil while the client has not loaded the item.
local function boundOnPickup(itemID)
  local e = ns.Item(itemID)
  if e.now or e.ref then return false end
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not get then return nil end
  local bind = select(14, get(itemID))
  if bind == nil then return nil end
  return bind == 1
end
Crates.BoundOnPickup = boundOnPickup

-- Price per unit: buying it, or making it when that is cheaper; an item bound on pickup only made.
-- Returns copper, how ("AH", "Händler", "Herstellen", "Ø") or nil without any price.
local function unitPrice(itemID)
  local craft = ns.CraftInfo and ns.CraftInfo(itemID)
  -- a recipe with a cooldown (transmutation) makes one at a time, never the package's stack
  if craft and craft.cooldown then craft = nil end
  if boundOnPickup(itemID) then return craft and craft.cost, craft and craft.cost and "Herstellen" or nil end
  local e = ns.Item(itemID)
  local buy, vendor = ns.Item.BuyCost(e)
  local how = buy and (vendor and "Händler" or (e.now and "AH" or "Ø")) or nil
  if craft and craft.cost and (not buy or craft.cost < buy) then return craft.cost, "Herstellen" end
  return buy, how
end

-- The item's tooltip lines without a tooltip frame (C_TooltipInfo), nil while the client has not
-- loaded the item yet (asked to load it then; GET_ITEM_INFO_RECEIVED follows).
local function dataLines(itemID)
  local get = C_TooltipInfo and C_TooltipInfo.GetItemByID
  if not get then return nil end
  local ok, data = pcall(get, itemID)
  local out = {}
  for _, line in ipairs(ok and data and data.lines or {}) do
    if type(line.leftText) == "string" then
      for part in line.leftText:gmatch("[^\n]+") do out[#out + 1] = part end
    end
  end
  if #out <= 1 then
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
    return nil
  end
  return out
end

-- The candidates of an item from its tooltip lines: { { id, name, n } … }, nil when it is
-- neither crate nor writ.
local function candidates(textLines, itemID)
  local name = itemName(itemID) or ""
  local writ = name:match(WRIT)
  local list = {}
  for _, text in ipairs(textLines or {}) do
    local clean = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local n, what = clean:match("^%s*%-%s*(%d+)%s*x?%s+(.+)$")
    if n then list[#list + 1] = { id = idOf(what), name = what, n = tonumber(n) } end
  end
  if #list == 0 and writ then list[1] = { id = idOf(writ), name = writ, n = 1 } end
  if #list == 0 or not (writ or name:match(CRATE) or #list > 1) then return nil end
  return list
end

-- Prices the candidates (c.unit, c.how, c.total) and returns the cheapest one (nil without prices).
local function priced(list)
  local best
  for _, c in ipairs(list) do
    if c.id then c.unit, c.how = unitPrice(c.id); c.bop = boundOnPickup(c.id) end
    c.total = c.unit and c.unit * c.n
    if c.total and (not best or c.total < best.total) then best = c end
  end
  return best
end

-- The green frame around the cheapest line (one per tooltip, reused).
local function frameFor(tooltip)
  if tooltip.m4CrateFrame then return tooltip.m4CrateFrame end
  -- (four plain textures, no BackdropTemplate: its OnSizeChanged does arithmetic on the size, which is a secret
  -- value when anchored to a tooltip -> "attempt to perform arithmetic on local 'width'" error)
  local f = CreateFrame("Frame", nil, tooltip)
  for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
    local t = f:CreateTexture(nil, "OVERLAY")
    t:SetColorTexture(0.2, 1, 0.35, 0.9)
    if side == "TOP" or side == "BOTTOM" then
      t:SetPoint(side .. "LEFT"); t:SetPoint(side .. "RIGHT"); t:SetHeight(1)
    else
      t:SetPoint("TOP" .. side); t:SetPoint("BOTTOM" .. side); t:SetWidth(1)
    end
  end
  f:Hide()
  tooltip.m4CrateFrame = f
  tooltip:HookScript("OnTooltipCleared", function() f:Hide() end)
  tooltip:HookScript("OnHide", function() f:Hide() end)
  return f
end

-- Adds the candidate lines to the tooltip (Tooltip.lua, before the hint). true when it did.
-- Before the name index exists (login builds it) it is only built here where it is calm.
function Crates.AddLines(tooltip, itemID)
  if not byKey and ns.Heavy and not (ns.Heavy.Calm() or ns.Heavy.Loading()) then
    ns.Heavy.Run("prewarm:crates", index)
    return false
  end
  local list = candidates(lines(tooltip), itemID)
  if not list then return false end
  local C = "|cff4fc2a1M4|r "
  local money = ns.FormatMoney
  local best = priced(list)
  tooltip:AddLine(C .. (#list > 1 and "Pakete (nach Preis)" or "Kosten"), 0.7, 0.7, 0.7)
  local tname = tooltip:GetName()
  local bestLine
  for _, c in ipairs(list) do
    local label = c.n .. "× " .. (c.id and itemName(c.id) or c.name)
    local right
    if c.total then
      right = money(math.floor(c.total + 0.5))
      if c.n > 1 then right = right .. "|cff8c8c8c (je " .. money(math.floor(c.unit + 0.5)) .. ")|r" end
      if c.how and c.how ~= "AH" then right = right .. "|cff8c8c8c " .. c.how .. "|r" end
    else
      right = c.id and "|cffffb547kein Preis|r" or "|cffffb547Item unbekannt|r"
    end
    local isBest = c == best and #list > 1
    if isBest then
      tooltip:AddDoubleLine(label, right, 0.37, 0.83, 0.55, 1, 1, 1)
      bestLine = tooltip:NumLines()
    else
      tooltip:AddDoubleLine(label, right, 1, 1, 1, 1, 1, 1)
    end
  end
  -- a writ: on which continent it is turned in (learned, see the end of this file)
  local spot = Crates.Spot and Crates.Spot(itemID)
  if spot then
    local where = (Crates.CONTINENTS[spot.cont or ""] or "?") .. (spot.zone and (" – " .. spot.zone) or "")
    tooltip:AddDoubleLine(C .. "Abgabe", (spot.npc and (spot.npc .. ", ") or "") .. where, 0.7, 0.7, 0.7, 1, 1, 1)
  end
  local f = frameFor(tooltip)
  f:Hide()
  local left = bestLine and tname and _G[tname .. "TextLeft" .. bestLine]
  if left then
    f:ClearAllPoints()
    f:SetPoint("TOP", left, "TOP", 0, 3)
    f:SetPoint("BOTTOM", left, "BOTTOM", 0, -3)
    f:SetPoint("LEFT", tooltip, "LEFT", 6, 0)
    f:SetPoint("RIGHT", tooltip, "RIGHT", -6, 0)
    f:Show()
  end
  return true
end

-- Overview (Handelsbuch tab "Kisten") -----------------------------------------------------------
-- Every crate and writ with the cost of its cheapest package and what the turn-in brings:
--   Ruf      reputation (Durotar Supply and Logistics / Azeroth Commerce Authority)
--   Marken   Merchant's Favor ("Händlergunst")
-- Rewards from the WoW Forever guides (zockify.com, wow-professions.com, wowcalc.net, Nov 2026):
--   Crates give no reputation; Merchant's Favor for the sealed crate by rank: 5 / 10 / 15 / 20
--   (Lehrling / Geselle / Experte / Fachmann) for raw goods (Kräuter, Erz, Textilien,
--   Kuriositäten), double for made goods (Stoffe, Barren, Bauteile). A green sealed crate
--   doubles it as well (not known in advance: the white value counts).
--   Writs give no Merchant's Favor; reputation by rank: Geselle 75, Experte 125, Fachmann 200.
--   The rank of a writ is not in the data: the skill the product's recipe is learned at gives it
--   (below 150 Geselle, below 225 Experte, else Fachmann; there are no Lehrling writs).
local CRATE_RANKS = { { "des Lehrlings", "Lehrling", 5 }, { "des Gesellen", "Geselle", 10 },
  { "des Experten", "Experte", 15 }, { "des Fachmanns", "Fachmann", 20 } }
local MADE_GOODS = { "Stoffe", "Barren", "Bauteile" }
local WRIT_REP = { Geselle = 75, Experte = 125, Fachmann = 200 }

-- product itemID -> lowest skill a recipe for it is learned at (Data_Skill.lua), built once
local skillOf
local function recipeSkill(itemID)
  if not skillOf then
    skillOf = {}
    for _, prof in pairs(ns.SkillData or {}) do
      for _, r in pairs(prof.recipes or {}) do
        local s = r.out and (r[5] or r[1])
        if s and (not skillOf[r.out] or s < skillOf[r.out]) then skillOf[r.out] = s end
      end
    end
  end
  return skillOf[itemID]
end

local function writRank(productID)
  local s = productID and recipeSkill(productID)
  if not s then return nil end
  return s < 150 and "Geselle" or (s < 225 and "Experte" or "Fachmann")
end

-- One overview entry: { itemID, name, kind = "crate"/"writ", rank, rep, favor, list, best,
-- own (the crate / writ in the AH), fill (the cheapest package), cost (own + fill, copper),
-- pending (tooltip not loaded yet) }
local function entry(itemID, name)
  local writ = name:match(WRIT)
  local e = { itemID = itemID, name = name, kind = writ and "writ" or "crate", rep = 0, favor = 0 }
  local textLines = not writ and dataLines(itemID) or {}
  if not textLines then
    e.pending = true
    return e
  end
  e.list = candidates(textLines, itemID)
  e.best = e.list and priced(e.list)
  -- the crate / writ itself bought in the AH (Item.BuyCost), plus the cheapest package; without
  -- an AH price of its own only the package counts (e.own nil)
  e.own = ns.Item.BuyCost(ns.Item(itemID))
  e.fill = e.best and e.best.total
  e.cost = e.fill and (e.own or 0) + e.fill
  if writ then
    e.rank = writRank(e.list and e.list[1] and e.list[1].id)
    e.rep = WRIT_REP[e.rank or ""] or 0
    e.spot = Crates.Spot(itemID)
  else
    for _, r in ipairs(CRATE_RANKS) do
      if name:find(r[1], 1, true) then e.rank, e.favor = r[2], r[3] end
    end
    for _, g in ipairs(MADE_GOODS) do
      if name:find(": " .. g, 1, true) then e.favor = e.favor * 2 end
    end
  end
  return e
end

-- All crates and writs of the shipped names, crates first. Cached for 30 s (prices move slowly);
-- Crates.Invalidate() drops the cache (an item loaded).
local cache, cacheT
function Crates.Overview()
  if cache and GetTime() - cacheT < 30 then return cache end
  local out = {}
  for id, name in pairs(ns.ItemNames or {}) do
    if name:match(WRIT) or name:match(CRATE) then out[#out + 1] = entry(id, name) end
  end
  cache, cacheT = out, GetTime()
  return out
end
function Crates.Invalidate() cache = nil end

-- an item the overview waits for has loaded: rebuild (Crates.OnChange, set by the tab)
if ns.On then
  ns.On("GET_ITEM_INFO_RECEIVED", function()
    if not (cache and Crates.OnChange) then return end
    local waiting = false
    for _, e in ipairs(cache) do if e.pending then waiting = true break end end
    if not waiting or Crates.refreshQueued then return end
    Crates.refreshQueued = true
    C_Timer.After(0.5, function()
      Crates.refreshQueued = nil
      cache = nil
      ns.Safe(Crates.OnChange)
    end)
  end)
end

-- Turn-in continent of the writs --------------------------------------------------------------------
-- Every writ goes to its own customer somewhere in the world (not to a camp). Known in advance for
-- the best ones (Data_Writs.lua, ns.WritSpots, from the guides); besides, the addon learns it (ns.db.writSpots[writ itemID] = { cont, zone, npc, x, y, map, t, from }):
--   - when a writ quest is accepted: the quest's waypoint (C_QuestLog.GetNextWaypoint), if the
--     client gives one (from = "quest");
--   - at the turn-in (reward window): where the player stands and the NPC (from = "turnin",
--     wins over the waypoint: it is what really happened).
-- cont: "K" Kalimdor, "O" Östliche Königreiche. x, y: map coordinates in per cent.
local CONTINENT_IDS = { [1414] = "K", [1415] = "O" } -- uiMapIDs of Kalimdor / Eastern Kingdoms
local CONTINENT_NAMES = { Kalimdor = "K", ["Östliche Königreiche"] = "O", ["Eastern Kingdoms"] = "O" }
Crates.CONTINENTS = { K = "Kalimdor", O = "Östliche Königreiche" }

-- The continent of a map (walking up its parents), "K" / "O" or nil.
local function continentOf(mapID)
  if not (C_Map and C_Map.GetMapInfo) then return nil end
  for _ = 1, 10 do
    if not mapID or mapID == 0 then return nil end
    if CONTINENT_IDS[mapID] then return CONTINENT_IDS[mapID] end
    local info = C_Map.GetMapInfo(mapID)
    if not info then return nil end
    if CONTINENT_NAMES[info.name] then return CONTINENT_NAMES[info.name] end
    mapID = info.parentMapID
  end
end
Crates.ContinentOf = continentOf

-- Where a writ (item ID) is turned in: { cont, zone, npc, x, y, ... } or nil.
function Crates.Spot(itemID)
  local learned = ns.db and ns.db.writSpots and ns.db.writSpots[itemID]
  return learned or (ns.WritSpots and ns.WritSpots[itemID]) or nil
end

local function pct(v) return v and math.floor(v * 1000 + 0.5) / 10 or nil end

local function keep(itemID, spot)
  ns.db.writSpots = ns.db.writSpots or {}
  ns.db.writSpots[itemID] = spot
  Crates.Invalidate()
end

-- A writ quest was accepted: its waypoint, if the client knows one (never over a turn-in).
local function learnFromQuest(...)
  local questID
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if type(v) == "number" then questID = v end -- (questID) or (logIndex, questID)
  end
  if not questID or not C_QuestLog then return end
  local title = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(questID)
  if not (title and title:match(WRIT)) then return end
  local itemID = idOf(title)
  if not itemID then return end
  local old = Crates.Spot(itemID)
  if old and old.from == "turnin" then return end
  local mapID, x, y
  if C_QuestLog.GetNextWaypoint then mapID, x, y = C_QuestLog.GetNextWaypoint(questID) end
  local cont = continentOf(mapID)
  if not cont then return end
  local info = C_Map.GetMapInfo(mapID)
  keep(itemID, { cont = cont, zone = info and info.name or nil, x = pct(x), y = pct(y), map = mapID,
    t = time(), from = "quest" })
end

-- A writ quest's reward window is open: keep where it is turned in. The quest bears the writ's
-- name ("Handwerksverfügung: X"), so the writ item is found by name.
local function learnFromTurnIn()
  local title = GetTitleText and GetTitleText()
  if not (title and title:match(WRIT)) then return end
  local itemID = idOf(title)
  if not itemID then return end
  local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  local pos = mapID and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapID, "player")
  local x, y
  if pos then x, y = pos:GetXY() end
  local info = mapID and C_Map.GetMapInfo(mapID)
  keep(itemID, {
    cont = continentOf(mapID),
    zone = (GetZoneText and GetZoneText() ~= "" and GetZoneText()) or (info and info.name) or nil,
    npc = UnitName and UnitName("npc") or nil,
    x = pct(x), y = pct(y), map = mapID, t = time(), from = "turnin",
  })
end
if ns.On then
  ns.On("QUEST_ACCEPTED", function(_, ...) learnFromQuest(...) end)
  ns.On("QUEST_COMPLETE", function() learnFromTurnIn() end)
end
