-- Rolling personal event trails. Only a death freezes a trail into the fight.
-- Keep the actual victim even when the damage meter credits a pet to its owner.
local recap = {}
local TRAIL, DEATHS, EVENTS = 256, 96, 4096
local MAX_ACTORS = 192
local function buffer(F, name)
  local trails = F.trails
  if not trails then trails = {} F.trails, F.trail_count = trails, 0 end
  if not trails[name] then
    if F.trail_count >= MAX_ACTORS then
      local oldest
      for n, t in pairs(trails) do
        if not oldest or t.last < trails[oldest].last then oldest = n end
      end
      trails[oldest] = nil
      F.trail_count = F.trail_count - 1
    end
    trails[name] = { first = 1, n = 0, last = 0 }
    F.trail_count = F.trail_count + 1
  end
  return trails[name]
end

local function push(t, now, kind, src, ability, amount, hp)
  if t.n == TRAIL then
    t.dropped = t[t.first].at
    t.first, t.n = t.first % TRAIL + 1, t.n - 1
  end
  t[(t.first + t.n - 1) % TRAIL + 1] = {
    at = now, kind = kind, src = src, ability = ability, amount = amount, hp = hp,
  }
  t.n, t.last = t.n + 1, now
end

local function tank(f, name)
  if not f.tanks then f.tanks = {} end
  local a = f.tanks[name]
  if not a then
    a = { taken = 0, hits = 0, melee_hits = 0, misses = 0, max = 0, spike = 0 }
    f.tanks[name] = a
  end
  return a
end

function recap.miss(F, f, victim)
  local a = tank(f, victim)
  a.misses = a.misses + 1
  F.rev = F.rev + 1
end

function recap.hit(F, now, victim, src, ev, paired)
  local t = buffer(F, victim)
  local label = ev.special or ev.ability or ev.kind
  if paired then
    -- OP_Damage can arrive before the named spell line. Upgrade one matching event, never its amount.
    if ev.unknown then return end
    for i = 0, t.n - 1 do
      local e = t[(t.first + i - 1) % TRAIL + 1]
      if e.anon and now - e.at <= 200 and ev.amount == e.amount then
        e.src, e.ability, e.anon = src, label, nil
        return
      end
    end
    return
  end
  local a = tank(F.current, victim)
  a.taken, a.hits, a.max = a.taken + ev.amount, a.hits + 1, math.max(a.max, ev.amount)
  if ev.kind == "melee" then a.melee_hits = a.melee_hits + 1 end
  -- Keep a separate queue of distinct hit times so HP samples cannot evict damage from the 3 s peak.
  local q = t.burst
  if not q then q = { first = 1, sum = 0 } t.burst = q end
  while q.first <= #q and now - q[q.first].at >= 3000 do
    q.sum = q.sum - q[q.first].amount
    q.first = q.first + 1
  end
  if q.first > 64 then
    local n = { first = 1, sum = q.sum }
    table.move(q, q.first, #q, 1, n)
    t.burst, q = n, n
  end
  if #q >= q.first and q[#q].at == now then q[#q].amount = q[#q].amount + ev.amount
  else q[#q + 1] = { at = now, amount = ev.amount } end
  q.sum = q.sum + ev.amount
  a.spike = math.max(a.spike, q.sum)
  push(t, now, "hit", src, label, ev.amount)
  if ev.unknown then t[(t.first + t.n - 2) % TRAIL + 1].anon = true end
  t.active = now
end

function recap.heal(F, now, victim, src, ev)
  local t = buffer(F, victim)
  push(t, now, "heal", src, ev.ability or (ev.hot and "HoT" or "Heal"), ev.amount)
  t.active = now
end

function recap.hp(F, now, name, value)
  if not value or value < 0 or value > 100 then return end
  local t = buffer(F, name)
  local pct = math.floor(value + 0.5)
  if t.hp == pct and now - t.hp_at < 2000 then return end
  t.hp, t.hp_at = pct, now
  push(t, now, "hp", nil, nil, nil, pct)
end

function recap.buff(F, now, name, kind, label)
  push(buffer(F, name), now, kind, nil, label)
end

local function retain(f, d)
  local list = f.recaps
  if not list then list = {} f.recaps = list end
  local size = (f.recap_size or 0) + #d.events
  while #list >= DEATHS or size > EVENTS do
    size = size - #table.remove(list, 1).events
  end
  list[#list + 1], f.recap_size = d, size
end

function recap.death(F, f, now, victim, killer)
  local seconds = F.recap_seconds or 15
  local d = { victim = victim, killer = killer, fight = f.id, seconds = seconds, age = (now - f.start) / 1000,
    damage = 0, healing = 0, events = {} }
  local t = F.trails and F.trails[victim]
  if t then
    local cutoff = now - seconds * 1000
    d.truncated = t.dropped and t.dropped >= cutoff or false
    for i = 0, t.n - 1 do
      local e = t[(t.first + i - 1) % TRAIL + 1]
      if e.at >= cutoff then
        local ago = (now - e.at) / 1000
        d.events[#d.events + 1] = { ago = ago, kind = e.kind, src = e.src, amount = e.amount,
          hp = e.hp, ability = e.ability }
        if e.kind == "hit" then d.damage = d.damage + e.amount end
        if e.kind == "heal" then d.healing, d.last_heal = d.healing + e.amount, ago end
      end
    end
    F.trails[victim], F.trail_count = nil, F.trail_count - 1
  end
  retain(f, d)
end

function recap.reset(F)
  F.trails, F.trail_count, F.observer = nil, 0, nil
end

function recap.list(f)
  local out, list = {}, f and f.recaps or {}
  for i = #list, 1, -1 do out[#out + 1] = list[i] end
  return out
end

function recap.tanks(f)
  local out = {}
  for name, t in pairs(f.tanks or {}) do
    local swings = t.melee_hits + t.misses
    out[#out + 1] = { name = name, taken = t.taken, hits = t.hits, melee_hits = t.melee_hits,
      max = t.max, spike = t.spike, misses = t.misses, avoided = swings > 0 and 100 * t.misses / swings or nil }
  end
  table.sort(out, function(a, b)
    if a.taken == b.taken then return a.name < b.name end
    return a.taken > b.taken
  end)
  return out
end

local function copy(t)
  local out = {}
  for k, v in pairs(t or {}) do out[k] = v end
  return out
end

function recap.rollup(s, f, live, merging)
  if live then
    s.recaps, s.tanks = copy(s.recaps), copy(s.tanks)
  end
  for _, d in ipairs(f.recaps or {}) do
    if merging then
      d = copy(d)
      d.fight, d.age = s.id, d.age + (f.start - s.start) / 1000
    end
    retain(s, d)
  end
  for name, a in pairs(f.tanks or {}) do
    if live and s.tanks[name] then s.tanks[name] = copy(s.tanks[name]) end
    local b = tank(s, name)
    b.taken, b.hits, b.melee_hits = b.taken + a.taken, b.hits + a.hits, b.melee_hits + a.melee_hits
    b.misses, b.max, b.spike = b.misses + a.misses, math.max(b.max, a.max), math.max(b.spike, a.spike)
  end
end

local function num(n, max)
  return type(n) == "number" and n >= 0 and n <= (max or 9007199254740991)
end
local function whole(n)
  return num(n) and n % 1 == 0
end
local function label(s)
  return type(s) == "string" and #s <= 2048
end

function recap.valid(f)
  if f.tanks ~= nil and type(f.tanks) ~= "table" then return false end
  for name, t in pairs(f.tanks or {}) do
    if not label(name) or type(t) ~= "table" or not whole(t.taken) or not whole(t.hits)
        or not whole(t.melee_hits) or not whole(t.misses) or not whole(t.max) or not whole(t.spike) then return false end
  end
  f.recap_size = nil
  if f.recaps == nil then return true end
  if type(f.recaps) ~= "table" or #f.recaps > DEATHS then return false end
  local size = 0
  for i = 1, #f.recaps do
    local d = f.recaps[i]
    if type(d) ~= "table" or not label(d.victim) or (d.killer ~= nil and not label(d.killer)) or
        not whole(d.fight) or not num(d.age) or not whole(d.seconds) or d.seconds > 60 or d.seconds < 10 or
        not whole(d.damage) or not whole(d.healing) or (d.last_heal ~= nil and not num(d.last_heal, d.seconds))
        or type(d.events) ~= "table" or #d.events > TRAIL then return false end
    size = size + #d.events
    if size > EVENTS then return false end
    for j = 1, #d.events do
      local e = d.events[j]
      if type(e) ~= "table" or not num(e.ago, d.seconds) or (e.hp ~= nil and not num(e.hp, 100)) then return false end
      if e.kind == "hit" or e.kind == "heal" then
        if not label(e.src) or not label(e.ability) or not whole(e.amount) then return false end
      elseif e.kind == "fade" or e.kind == "gain" then
        if not label(e.ability) then return false end
      elseif e.kind ~= "hp" or not whole(e.hp) then return false end
    end
  end
  f.recap_size = size
  return true
end

return recap
