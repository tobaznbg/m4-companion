-- Heavy: heavy work only where a hitch does not hurt, and a recorder of what still hitches.
--
-- Rule (Tobias, 3 Dec 2026): no hitches in the open world and in combat. Recomputations that may
-- take long (overlay, live channel, indexes, big tables) run only while the player rests (inn,
-- town, village: IsResting) or stands at an auction house, merchant, bank or mailbox - and never
-- in combat. Elsewhere they wait (once per key) and run as soon as it is calm again, spread over
-- frames (BUDGET ms per frame). What the player opens himself (tooltip, a window) is computed at
-- once, but from caches; out of the calm places views may show older figures ("Stand: vor …").
--
--   ns.Heavy.Run(key, fn[, onError])  run fn when calm. A second request of the same key before
--                     it ran replaces fn (one run); during its run it runs once more afterwards.
--                     fn runs in a coroutine: ns.Heavy.Yield() inside gives the frame back when
--                     the budget is spent. Never call Yield under pcall / xpcall / ns.Safe inside
--                     the job (Lua 5.1 cannot yield across them) - call such parts directly.
--                     While the game loads (login, reload) jobs run at once (loading screen).
--   ns.Heavy.Every(key, seconds, fn)  Run(key, fn) every few seconds.
--   ns.Heavy.Calm()   whether heavy work may run now.
--
-- Lag recorder (read-only): ns.Time(name, fn, ...) times a call (event handlers are timed by
-- Core.lua's dispatch, jobs per slice as "heavy:<key>"). Kept in M4CompanionDB.perf for this
-- session (reset at login): per name calls / total / longest; every own call of SLOW_MS or more
-- (with time, zone, resting, combat); every frame longer than HITCH with the own share and who.
-- "/m4 perf" prints the longest ones, "/m4 perf reset" starts anew.
local ADDON, ns = ...

local Heavy = {}
ns.Heavy = Heavy
local Perf = {}
ns.Perf = Perf

Heavy.BUDGET = 4                 -- ms of heavy work per frame
local SLOW_MS = 25               -- an own call this long is kept
local HITCH, LOADING = 0.08, 5   -- frame seconds: a hitch / a loading screen
local KEEP = 200                 -- kept slow calls and hitches each

local clock = debugprofilestop or function() return os.clock() * 1000 end
local inCoroutine = coroutine.isyieldable or function() return coroutine.running() ~= nil end

local function inCombat()
  return (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player")) or false
end

local function resting() return (IsResting and IsResting()) or false end

-- Perf ------------------------------------------------------------------------------------

local perf
local frameMs, frameWho, depth = 0, {}, 0
local loading = true           -- login / reload / zoning: the loading screen hides any hitch

local function record()
  if perf then return perf end
  local db = ns.db
  if not db then return nil end
  perf = { v = 1, since = date("%Y-%m-%d %H:%M:%S"), frames = 0, fn = {}, slow = {}, hitches = {} }
  db.perf = perf
  return perf
end

local function push(list, entry)
  list[#list + 1] = entry
  if #list > KEEP then table.remove(list, 1) end
end

local function note(name, ms)
  if depth == 0 then
    frameMs = frameMs + ms
    if ms >= 1 then frameWho[name] = (frameWho[name] or 0) + ms end
  end
  local p = record()
  if not p then return end
  local f = p.fn[name]
  if not f then f = { n = 0, total = 0, max = 0 }; p.fn[name] = f end
  f.n, f.total = f.n + 1, f.total + ms
  if ms > f.max then f.max = ms end
  if ms >= SLOW_MS and not loading then
    push(p.slow, { at = date("%H:%M:%S"), ms = math.floor(ms * 10 + 0.5) / 10, name = name,
      rest = resting() or nil, combat = inCombat() or nil, zone = GetZoneText and GetZoneText() or nil })
  end
end
Perf.Note = note

local function finish(name, t0, ...)
  depth = depth - 1
  note(name, clock() - t0)
  return ...
end

-- Times fn(...) under name; returns fn's results.
function ns.Time(name, fn, ...)
  depth = depth + 1
  return finish(name, clock(), fn(...))
end

-- fn wrapped in ns.Time (for scripts and timers).
function ns.Timed(name, fn)
  return function(...) return ns.Time(name, fn, ...) end
end

local watch = CreateFrame("Frame")
watch:SetScript("OnUpdate", function(_, elapsed)
  depth = 0 -- a call that failed never finished its timing
  local p = perf or record()
  if p then
    p.frames = p.frames + 1
    if elapsed > HITCH and elapsed < LOADING and not loading then
      local who = {}
      for name, ms in pairs(frameWho) do who[#who + 1] = string.format("%s %.0f", name, ms) end
      push(p.hitches, { at = date("%H:%M:%S"), ms = math.floor(elapsed * 1000), ours = math.floor(frameMs * 10 + 0.5) / 10,
        who = #who > 0 and table.concat(who, ", ") or nil, zone = GetZoneText and GetZoneText() or nil,
        rest = resting() or nil, combat = inCombat() or nil })
    end
  end
  frameMs = 0
  if next(frameWho) then wipe(frameWho) end
end)

local function yesNo(v) return v and "ja" or "nein" end

-- "/m4 perf": the longest own calls, the slowest names and the hitches with an own share.
function Perf.Report(arg)
  local p = record()
  if not p then return end
  local Y, M = "|cffffd100", "|cff999999"
  if arg == "reset" then
    perf = nil
    record()
    print(Y .. "M4 perf:|r neu gestartet.")
    return
  end
  print(string.format("%sM4 perf|r seit %s, %d Frames. Schwere Arbeit jetzt: %s, wartend: %s", Y, p.since, p.frames,
    Heavy.Calm() and "|cff5fd38derlaubt|r" or "|cffff6b6bgesperrt|r", Heavy.PendingText()))
  local slow = {}
  for _, s in ipairs(p.slow) do slow[#slow + 1] = s end
  table.sort(slow, function(a, b) return a.ms > b.ms end)
  print(string.format("%sLängste Aufrufe (ab %d ms):|r %d", Y, SLOW_MS, #slow))
  for i = 1, math.min(10, #slow) do
    local s = slow[i]
    print(string.format("  %5.1f ms  %s  %s%s · Ruhe %s · Kampf %s · %s|r", s.ms, s.name, M, s.at,
      yesNo(s.rest), yesNo(s.combat), s.zone or "?"))
  end
  local names = {}
  for name, f in pairs(p.fn) do names[#names + 1] = { name = name, f = f } end
  table.sort(names, function(a, b) return a.f.total > b.f.total end)
  print(Y .. "Meiste Zeit insgesamt:|r")
  for i = 1, math.min(8, #names) do
    local n = names[i]
    print(string.format("  %7.0f ms  %s  %s(%d×, max %.1f ms)|r", n.f.total, n.name, M, n.f.n, n.f.max))
  end
  local ours = 0
  for _, h in ipairs(p.hitches) do if h.ours >= 5 then ours = ours + 1 end end
  print(string.format("%sHänger über %d ms:|r %d, davon %d mit m4-Anteil ab 5 ms", Y, HITCH * 1000, #p.hitches, ours))
  local shown = 0
  for i = #p.hitches, 1, -1 do
    local h = p.hitches[i]
    if h.ours >= 5 and shown < 5 then
      shown = shown + 1
      print(string.format("  %d ms (m4 %.0f ms: %s)  %s%s · Ruhe %s · Kampf %s|r", h.ms, h.ours, h.who or "?", M, h.at,
        yesNo(h.rest), yesNo(h.combat)))
    end
  end
end

-- Scheduler -------------------------------------------------------------------------------

local queue, jobs = {}, {}     -- keys in order; key -> { fn, co, again, onError, since }
local running = nil            -- key of the job in its slice
local deadline = 0
local driver = CreateFrame("Frame")
driver:Hide()

local function shown(name)
  local f = rawget(_G, name)
  return type(f) == "table" and f.IsShown and f:IsShown() or false
end

-- At an auction house, merchant, bank or mailbox (in towns, and the player stands still).
local function atService()
  if ns.AuctionHouse and ns.AuctionHouse.IsOpen and ns.AuctionHouse.IsOpen() then return true end
  return shown("MerchantFrame") or shown("BankFrame") or shown("MailFrame") or shown("AuctionHouseFrame")
end

function Heavy.Calm()
  if inCombat() then return false end
  return resting() or atService()
end

local function free() return loading or Heavy.Calm() end

function Heavy.Loading() return loading end

local function fail(j, err, co)
  if j.onError then pcall(j.onError, err) return end
  local stack = co and debugstack and select(2, pcall(debugstack, co, 1, 12, 0)) or nil
  if ns.LogError then ns.LogError(err, type(stack) == "string" and stack or nil) end
end

local function drop(key)
  jobs[key] = nil
  for i, k in ipairs(queue) do
    if k == key then table.remove(queue, i) break end
  end
end

-- Runs jobs from the head of the queue until the frame's budget is spent.
local function pump(budget)
  if running then return end
  deadline = clock() + (budget or Heavy.BUDGET)
  while queue[1] do
    if clock() >= deadline or not free() then break end
    local key = queue[1]
    local j = jobs[key]
    if not j.co then
      local fn = j.fn
      j.co = coroutine.create(function() fn() end)
    end
    running = key
    local noYield = ns.noYield
    ns.noYield = nil
    local t0 = clock()
    local ok, err = coroutine.resume(j.co)
    ns.noYield = noYield
    running = nil
    note("heavy:" .. key, clock() - t0)
    if not ok then fail(j, err, j.co) end
    if not ok or coroutine.status(j.co) == "dead" then
      if j.again then
        j.again, j.co = nil, nil -- requested meanwhile: once more, with the newest fn
      else
        drop(key)
      end
    end
  end
  if not queue[1] then driver:Hide() end
end

-- Inside a job: gives the frame back once the budget is spent (resumed in a later calm frame).
-- Not under ns.Safe (ns.noYield, Core.lua): there it does nothing and the job just runs on.
function Heavy.Yield()
  if running and not ns.noYield and clock() >= deadline and inCoroutine() then coroutine.yield() end
end

function Heavy.Run(key, fn, onError)
  if loading and not running then
    -- the game is loading: at once (a waiting run of the same key is replaced by this one)
    if jobs[key] and not jobs[key].co then drop(key) end
    local ok, err = pcall(fn)
    if not ok then fail({ onError = onError }, err) end
    return
  end
  local j = jobs[key]
  if j then
    j.fn, j.onError = fn, onError or j.onError
    if j.co then j.again = true end
  else
    jobs[key] = { fn = fn, onError = onError, since = GetTime and GetTime() or 0 }
    queue[#queue + 1] = key
  end
  driver:Show()
  if not running and Heavy.Calm() then pump() end
end

-- Run(key, fn) every `seconds` (a ticker; nothing piles up while it is not calm).
function Heavy.Every(key, seconds, fn, onError)
  if not (C_Timer and C_Timer.NewTicker) then return end
  return C_Timer.NewTicker(seconds, function() Heavy.Run(key, fn, onError) end)
end

function Heavy.Pending(key)
  if key then return jobs[key] ~= nil end
  return #queue
end

function Heavy.PendingText()
  if #queue == 0 then return "nichts" end
  return table.concat(queue, ", ")
end

local wait = 0
driver:SetScript("OnUpdate", function(self, dt)
  if not queue[1] then self:Hide() return end
  -- out of the calm places: look again twice a second (nothing runs meanwhile)
  wait = wait - (dt or 0)
  if wait > 0 then return end
  if not free() then wait = 0.5 return end
  wait = 0
  pump()
end)

-- A loading screen (zoning): what waits may run now, the screen hides it (up to 250 ms; the
-- rest, and what is asked for meanwhile, at once until the screen goes).
local function flush()
  if inCombat() then return end
  loading = true
  pump(250)
end

local function loaded()
  loading = false
  if queue[1] then driver:Show() end
end

if ns.On then
  -- not every client knows these events: an unknown one must not break the load
  pcall(ns.On, "LOADING_SCREEN_DISABLED", loaded)
  pcall(ns.On, "LOADING_SCREEN_ENABLED", flush)
  ns.On("PLAYER_ENTERING_WORLD", function()
    if loading and C_Timer then C_Timer.After(2, loaded) end
  end)
  -- the calm comes back: start right away instead of at the next check
  local function calmAgain() if queue[1] then wait = 0; driver:Show() end end
  for _, event in ipairs({ "PLAYER_UPDATE_RESTING", "PLAYER_REGEN_ENABLED", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS",
      "ZONE_CHANGED_NEW_AREA", "AUCTION_HOUSE_SHOW", "MERCHANT_SHOW", "BANKFRAME_OPENED", "MAIL_SHOW" }) do
    pcall(ns.On, event, calmAgain)
  end
end

-- Test hooks (tools/test_heavy.lua and tools/test_smoke.lua next to the repo, outside the game).
Heavy._state = function() return { queue = queue, jobs = jobs, loading = loading, running = running } end
Heavy._setLoading = function(v) loading = v end
