-- Follow the local player's observed charm independently of the meter's fight boundaries.
-- Pet.Charmed is Hailstone's charm-effect (SPA 22) check on the pet/target buffs. Pet ownership
-- alone is never sufficient to start a timer: summoned pets also have a master.
local parse = require('lib.parse')
local charm = {}
local reasons = { ["break"] = true, death = true, unknown = true, zone = true, logout = true, refresh = true }

local function limit(n) return math.max(1, math.min(math.floor(tonumber(n) or 40), 60)) end

local function trim(c)
  while #c.history > c.limit do table.remove(c.history) end
end

function charm.configure(c, n)
  c.limit = limit(n)
  if #c.history > c.limit then
    trim(c)
    c.dirty, c.rev = true, c.rev + 1
  end
end

local function number(n)
  return type(n) == "number" and n >= 0 and n < math.huge and n or 0
end

-- Never restore a live spawn ID or a monotonic timestamp. Only closed observations cross logins.
local function finished(r)
  if type(r) ~= "table" or not reasons[r.reason] or type(r.name) ~= "string" or r.name == "" or
      type(r.spell) ~= "string" or r.spell == "" then return end
  local duration, damage = number(r.duration), number(r.damage)
  return {
    name = r.name, spell = r.spell, spell_id = number(r.spell_id), reason = r.reason,
    zone = type(r.zone) == "string" and r.zone or "", wall = number(r.wall),
    duration = duration, downtime = number(r.downtime), damage = damage, taken = number(r.taken),
    dps = damage / math.max(1, duration),
  }
end

function charm.new(mq, hs, saved, n)
  local c = { mq = mq, hs = hs, history = {}, limit = limit(n), rev = 0, dirty = false }
  if type(saved) == "table" and type(saved.history) == "table" then
    for i = 1, math.min(c.limit, #saved.history) do
      c.history[#c.history + 1] = finished(saved.history[i])
    end
  end
  return c
end

function charm.save(c)
  local rows = {}
  for i, row in ipairs(c.history) do rows[i] = finished(row) end
  return { history = rows }
end

function charm.clear(c)
  c.history, c.active, c.gap, c.last, c.sample = {}, nil, nil, nil, nil
  c.closing, c.dead = nil, nil
  c.dirty, c.rev = true, c.rev + 1
end

local function seconds(now, start) return start and math.max(0, now - start) / 1000 or 0 end

function charm.current(c, now)
  local a = c.active
  if not a then return end
  local duration = seconds(now, a.start)
  return {
    name = a.name, spell = a.spell, spell_id = a.spell_id, zone = a.zone, wall = a.wall, reason = "active",
    duration = duration, remaining = a.remaining, downtime = a.downtime,
    damage = a.damage, taken = a.taken, dps = a.damage / math.max(1, duration),
  }
end

function charm.finish(c, now, reason)
  if not reasons[reason] then reason = "unknown" end
  c.last, c.closing = nil, nil
  if reason == "zone" or reason == "logout" then c.gap, c.sample, c.dead = nil, nil, nil end
  local row = charm.current(c, now)
  if not row then return end
  row.reason, row.remaining = reason, nil
  table.insert(c.history, 1, row)
  trim(c)
  c.active, c.gap = nil, nil
  if reason == "break" or reason == "death" then c.gap = now end
  -- The pet may disappear just before its death notification reaches the chat queue.
  if reason == "unknown" or reason == "break" then c.last = now end
  c.dirty, c.rev = true, c.rev + 1
  return row
end

local function same(a, s)
  return s and s.id == a.id and (not a.incarnation or s.incarnation == a.incarnation)
end

local function lost(a, s)
  if not same(a, s) then return "unknown" end
  if s.corpse then return "death" end
  -- A break clears MasterID but leaves the same live NPC. Losing focus on a multi-pet
  -- server, a despawn or an ID reused for another spawn does not establish a break.
  if s.npc and s.owner == 0 and parse.display_name(s.name) == a.name then return "break" end
  return "unknown"
end

local function read_pet(mq, id)
  local pet = mq.TLO.Pet
  if not pet or pet.ID() ~= id then return end
  local buff = pet.Charmed
  if not buff then return end
  local spell = buff.Spell.ID()
  if not spell or spell <= 0 then return end
  local left = buff.Duration()
  return spell, buff.Spell.Name(), left and math.max(0, left) / 1000
end

function charm.tick(c, now, p, ctx)
  c.closing = nil
  if not p or p.in_zone == false then
    if c.active or c.gap or c.last then charm.finish(c, now, p and "zone" or "logout") end
    return
  end
  local id, owner = p.pet_id or 0, p.spawn_id or 0
  if id == 0 and not c.active then return end
  -- Check identity changes on every pulse, but sample unchanged pets at most four times a second.
  if c.focus == id and c.sample and now - c.sample < 250 then return end
  c.focus, c.sample = id, now
  local s = id > 0 and c.hs.spawn and c.hs.spawn(id)
  -- Death chat can arrive before the pet window or spawn updates. Ignore that
  -- incarnation until the stale live pet disappears, even across several samples.
  if c.dead then
    if same(c.dead, s) and not s.corpse and s.owner == owner then return end
    c.dead = nil
  end
  local a = c.active
  if a and (not same(a, s) or s.corpse or owner == 0 or s.owner ~= owner) then
    local prior = s
    if id ~= a.id then prior = c.hs.spawn(a.id) end
    local row = charm.finish(c, now, lost(a, prior))
    -- The roster can show a corpse or a despawn before the pending chat batch is
    -- drained. Allow its final hits until the death line or the next tick only.
    if row.reason == "death" or not prior then c.closing = row end
    a = nil
  end
  if not s or not s.npc or s.corpse or s.mercenary or owner == 0 or s.owner ~= owner then return end
  local spell, title, remaining = read_pet(c.mq, id)
  if a and spell and a.spell_id ~= spell then
    charm.finish(c, now, "refresh")
    a = nil
  end
  if a then
    -- A missing buff report is not a break. Never extrapolate past the server's last timer.
    a.remaining = remaining
  elseif spell and title and title ~= "" then
    local name = parse.display_name(s.name)
    if name == "" then return end
    c.active = {
      id = id, incarnation = s.incarnation, name = name, spell = title, spell_id = spell, zone = ctx.zone,
      start = now, wall = ctx.wall, remaining = remaining, downtime = seconds(now, c.gap), damage = 0, taken = 0,
    }
    c.gap, c.last, c.rev = nil, nil, c.rev + 1
  end
end

-- Chat identifies names, not spawn IDs. Use the meter's resolved pet owner too, even when
-- the damage meter merges pets into their owner. Ambiguous names get no extra credit.
local function matches(row, name, owner, ctx)
  if not name or name == parse.ME then return false end
  if owner then
    return (owner == parse.ME or owner == ctx.me) and parse.display_name(name):lower() == row.name:lower()
  end
  local actor = ctx.classify(name)
  return actor.owner == ctx.me and actor.name == row.name and (not actor.id or not row.id or actor.id == row.id)
end

function charm.event(c, ev, now, ctx, ok, direction)
  local a = c.active
  if ev.kind == "death" then
    if c.closing and matches(c.closing, ev.victim, nil, ctx) then c.closing = nil end
    if a and matches(a, ev.victim, nil, ctx) then
      c.dead = { id = a.id, incarnation = a.incarnation }
      charm.finish(c, now, "death")
    elseif c.last and now - c.last <= 1000 and matches(c.history[1], ev.victim, nil, ctx) then
      c.history[1].reason = "death"
      c.gap, c.last = c.last, nil
      c.dirty, c.rev = true, c.rev + 1
    end
  elseif ok and ev.amount and ev.amount > 0 then
    a = a or c.closing
    if not a then return end
    if direction == "outgoing" and matches(a, ev.src, ev.owner, ctx) then
      a.damage = a.damage + ev.amount
      if a == c.closing then a.dps = a.damage / math.max(1, a.duration) end
    elseif direction == "incoming" and matches(a, ev.dst, nil, ctx) then
      a.taken = a.taken + ev.amount
    end
  end
end

local function aggregate()
  return { count = 0, breaks = 0, uptime = 0, downtime = 0, damage = 0, taken = 0,
    average = 0, shortest = 0, longest = 0, dps = 0 }
end

local function add(total, r)
  total.count = total.count + 1
  if r.reason == "break" then total.breaks = total.breaks + 1 end
  if total.count == 1 or r.duration < total.shortest then total.shortest = r.duration end
  total.longest = math.max(total.longest, r.duration)
  total.uptime, total.downtime = total.uptime + r.duration, total.downtime + r.downtime
  total.average = total.uptime / total.count
  total.damage, total.taken = total.damage + r.damage, total.taken + r.taken
  total.dps = total.damage / math.max(1, total.uptime)
end

function charm.summary(c, now)
  local out, by_name = aggregate(), {}
  out.current, out.history, out.groups = charm.current(c, now), c.history, {}
  out.gap = c.gap and seconds(now, c.gap)
  for _, r in ipairs(c.history) do
    add(out, r)
    local spells = by_name[r.name] or {}
    by_name[r.name] = spells
    local key = r.spell_id > 0 and r.spell_id or r.spell
    local group = spells[key]
    if not group then
      group = aggregate()
      group.name, group.spell, group.spell_id = r.name, r.spell, r.spell_id
      spells[key], out.groups[#out.groups + 1] = group, group
    end
    add(group, r)
  end
  return out
end

return charm
