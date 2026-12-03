-- BagMarks: small markers on the bag slots of the game's own bag windows.
--   quest items  bright violet border and "Q" (no tint over the icon)
--   sell on AH   green "AH"
--   sell to vendor  beige "H"
-- Items can't be hidden by an addon; marking is what is possible.
-- Cheap on purpose (bags are open in the open world and in combat): redrawn once per burst of bag
-- changes (not on quest log updates), the advice per item and stack kept for ADVICE_TTL seconds.
local ADDON, ns = ...

local ADVICE_TTL = 30
local DEBOUNCE = 0.1

local QUEST_CLASS = 12
local COLORS = {
  quest = { 0.62, 0.38, 0.95 },
  AH = { 0.37, 0.83, 0.55 },
  vendor = { 0.85, 0.79, 0.64 },
}

-- The quest frame: a bright violet border around the slot (2 px), the icon itself stays clear.
local function questFrame(button)
  local f = CreateFrame("Frame", nil, button)
  f:SetAllPoints()
  f:SetFrameLevel(button:GetFrameLevel() + 2)
  local r, g, b = 0.72, 0.42, 1
  for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT", "h" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "h" },
    { "TOPLEFT", "BOTTOMLEFT", "v" }, { "TOPRIGHT", "BOTTOMRIGHT", "v" } }) do
    local t = f:CreateTexture(nil, "OVERLAY", nil, 7)
    t:SetColorTexture(r, g, b, 1)
    t:SetPoint(e[1])
    t:SetPoint(e[2])
    if e[3] == "h" then t:SetHeight(2) else t:SetWidth(2) end
  end
  f:Hide()
  return f
end

local function marker(button)
  if button.cfMark then return button.cfMark end
  local m = {}
  m.tint = questFrame(button)
  m.text = button:CreateFontString(nil, "OVERLAY")
  m.text:SetFont("Fonts\\ARIALN.TTF", 11, "OUTLINE")
  m.text:SetPoint("TOPLEFT", 2, -2)
  button.cfMark = m
  return m
end

local function isQuestItem(bag, slot, itemID)
  if C_Container and C_Container.GetContainerItemQuestInfo then
    local q = C_Container.GetContainerItemQuestInfo(bag, slot)
    if q and (q.isQuestItem or q.questID) then return true end
  end
  local getInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  return getInstant and select(6, getInstant(itemID)) == QUEST_CLASS
end

-- The advice of a stack (Inventory.Advise), cached by item, count, quality, binding and loot.
local adviceCache, adviceAt = {}, 0
local function advice(info)
  local now = GetTime()
  if now - adviceAt > ADVICE_TTL then adviceCache, adviceAt = {}, now end
  local key = info.itemID .. ":" .. (info.stackCount or 1) .. ":" .. tostring(info.quality) .. ":"
    .. tostring(info.isBound) .. ":" .. tostring(info.hasLoot)
  local a = adviceCache[key]
  if a == nil then
    local entry = { n = info.stackCount or 1, q = info.quality, bound = info.isBound, loot = info.hasLoot }
    a = ns.Inventory.Advise(info.itemID, entry) or false
    adviceCache[key] = a
  end
  return a or nil
end

local function markButton(button)
  if not button or not button.GetBagID then return end
  local bag, slot = button:GetBagID(), button:GetID()
  local info = bag and slot and C_Container.GetContainerItemInfo(bag, slot)
  local m = marker(button)
  m.tint:Hide()
  m.text:SetText("")
  if not info or not info.itemID then return end
  -- Reduced-UI (settings, main window): no markers on the bag slots.
  if ns.db.settings and ns.db.settings.reducedUI then return end
  if isQuestItem(bag, slot, info.itemID) then
    m.tint:Show()
    m.text:SetText("Q")
    m.text:SetTextColor(unpack(COLORS.quest))
    return
  end
  local action = advice(info)
  if action == "AH" then
    m.text:SetText("AH")
    m.text:SetTextColor(unpack(COLORS.AH))
  elseif action == "Händler" then
    m.text:SetText("H")
    m.text:SetTextColor(unpack(COLORS.vendor))
  end
end

local function markFrame(frame)
  if not frame or not frame:IsShown() then return end
  if frame.EnumerateValidItems then
    for _, button in frame:EnumerateValidItems() do ns.Safe(markButton, button) end
  elseif frame.Items then
    for _, button in ipairs(frame.Items) do ns.Safe(markButton, button) end
  end
end

local function containerFrames()
  local frames = {}
  if ContainerFrameCombinedBags then table.insert(frames, ContainerFrameCombinedBags) end
  for i = 1, (NUM_CONTAINER_FRAMES or 13) do
    local f = _G["ContainerFrame" .. i]
    if f then table.insert(frames, f) end
  end
  return frames
end

local function markAll()
  for _, frame in ipairs(containerFrames()) do markFrame(frame) end
end

-- Frames to redraw, once per burst (the game updates a bag window on every single slot change).
local dirty, scheduled, all = {}, false, false
local function flush()
  scheduled = false
  if all then
    all = false
    wipe(dirty)
    ns.Safe(ns.Time, "bagmarks", markAll)
    return
  end
  for frame in pairs(dirty) do ns.Safe(ns.Time, "bagmarks", markFrame, frame) end
  wipe(dirty)
end
local function markSoon(frame)
  if frame then dirty[frame] = true else all = true end
  if scheduled then return end
  scheduled = true
  C_Timer.After(DEBOUNCE, flush)
end

-- Redraws the markers of the open bags (after the Reduced-UI switch).
ns.BagMarks = { Refresh = function() adviceCache = {}; ns.Safe(markAll) end }

local hooked = false
local function hook()
  if hooked then return end
  hooked = true
  for _, frame in ipairs(containerFrames()) do
    if frame.UpdateItems then
      hooksecurefunc(frame, "UpdateItems", function(self) markSoon(self) end)
    end
    frame:HookScript("OnShow", function(self) markSoon(self) end)
  end
end

ns.On("PLAYER_ENTERING_WORLD", function() ns.Safe(hook) end)
ns.On("BAG_UPDATE_DELAYED", function() markSoon() end)
