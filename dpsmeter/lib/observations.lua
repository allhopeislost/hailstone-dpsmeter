-- Only count intervals between consecutive, identified buff snapshots. Targeting another spawn,
-- an unavailable target list or a long pause breaks continuity. Names coalesce like the damage meter.
local parse = require('lib.parse')
local observations = {}
local STEP, GAP = 250, 1250
local kinds = { [22] = "Charm", [31] = "Mez", [99] = "Root", [100] = "HoT",
  [40] = "Defense", [55] = "Defense", [161] = "Defense", [162] = "Defense", [163] = "Defense" }

-- Effect numbers follow the client's game/spa_ids.h. Positive periodic HP can be passive regeneration,
-- so use only the explicit heal-over-time effect for HoT coverage.
local function describe(o, hs, id)
  if o.catalog[id] then return o.catalog[id] end
  local s = hs.spell(id)
  if not s or not s.name then return end
  local item = { name = s.name }
  for _, e in ipairs(s.effects or {}) do
    if kinds[e.effect] then item.kind = kinds[e.effect] break end
    if e.effect == 0 and (e.base or 0) < 0 then item.kind = "DoT" end
  end
  o.catalog[id] = item
  return item
end

local function own(p, hs)
  if not hs.buff or not p.buff_slots or (p.cur_hp and p.cur_hp <= 0) then return end
  local ids = {}
  for i = 1, p.buff_slots do
    local b = hs.buff(i)
    if b and b.spell_id and b.spell_id > 0 then ids[b.spell_id] = true end
  end
  return { name = p.name, id = p.spawn_id, spells = ids, friendly = true }
end

local function selected(f, p, mq, hs, roster)
  local id, target = p.target_id, mq.TLO.Target
  if not id or id <= 0 or id == p.spawn_id or not target or not target.BuffsPopulated() then return end
  local spawn = hs.spawn(id)
  if not spawn or not spawn.name or spawn.corpse then return end
  local name = parse.display_name(spawn.name)
  local info = roster:classify(name)
  if info.side == "other" or (info.side == "enemy" and f.target and f.target ~= name) then return end
  local ids = {}
  for i = 1, target.BuffCount() or 0 do
    local spell = target.Buff(i).Spell.ID()
    if not spell or spell <= 0 then return end
    ids[spell] = true
  end
  return { name = name, id = id, incarnation = spawn.incarnation, spells = ids, friendly = info.side == "friend" }
end

local function span(F, o, hs, now, was, current, dt, recap)
  if not current or not was or dt <= 0 or dt > GAP or was.id ~= current.id or
      was.name ~= current.name or was.incarnation ~= current.incarnation then return end
  local f, name = F.current, current.name
  if not f.effects then f.effects = {} end
  local unit = f.effects[name]
  if not unit then
    unit = { observed = 0, spells = {} }
    f.effects[name] = unit
  end
  unit.observed = unit.observed + dt
  for id in pairs(was.spells) do
    local item = describe(o, hs, id)
    if item and item.kind then
      local row = unit.spells[id]
      if not row then
        row = { name = item.name, kind = item.kind, ms = 0 }
        unit.spells[id] = row
      end
      row.ms = row.ms + dt
    end
    if item and current.friendly and not current.spells[id] then
      recap.buff(F, now, name, "fade", item.name)
    end
  end
  if current.friendly then
    for id in pairs(current.spells) do
      if not was.spells[id] then
        local item = describe(o, hs, id)
        if item then recap.buff(F, now, name, "gain", item.name) end
      end
    end
  end
end

function observations.tick(F, now, p, mq, hs, roster, recap)
  if not F.current or not p or not p.name or p.in_zone == false then return end
  local o = F.observer
  if not o then o = { catalog = {} } F.observer = o end
  local dt = o.at and now - o.at or GAP + 1
  if dt < STEP then return end
  o.at = now
  if p.cur_hp and (p.max_hp or 0) > 0 then recap.hp(F, now, p.name, p.cur_hp * 100 / p.max_hp) end
  -- Read HP only for recently involved, resolvable players. Don't extrapolate from damage amounts.
  if hs.spawn then
    for name, t in pairs(F.trails or {}) do
      if name ~= p.name and t.active and now - t.active < 5000 then
        local info = roster.players[name:lower()]
        local spawn = info and info.id and hs.spawn(info.id)
        if spawn and not spawn.corpse and parse.display_name(spawn.name) == name then
          recap.hp(F, now, name, spawn.hp_percent)
        end
      end
    end
  end
  if not hs.spell then return end
  local me, target = own(p, hs), selected(F.current, p, mq, hs, roster)
  span(F, o, hs, now, o.me, me, dt, recap)
  span(F, o, hs, now, o.target, target, dt, recap)
  o.me, o.target = me, target
  -- Coalesce coverage changes to one refresh per second when no combat lines arrived.
  local second = math.floor(now / 1000)
  if o.second ~= second then o.second, F.rev = second, F.rev + 1 end
end

function observations.list(f)
  local rows = {}
  for target, unit in pairs(f.effects or {}) do
    for _, s in pairs(unit.spells) do
      rows[#rows + 1] = { name = s.name, kind = s.kind, target = target, seconds = s.ms / 1000,
        observed = unit.observed / 1000, pct = 100 * s.ms / unit.observed }
    end
  end
  table.sort(rows, function(a, b)
    if a.seconds ~= b.seconds then return a.seconds > b.seconds end
    if a.target ~= b.target then return a.target < b.target end
    return a.name < b.name
  end)
  return rows
end

function observations.rollup(dst, f, live)
  if not f.effects then return end
  if live then
    local copy = {}
    for key, u in pairs(dst.effects or {}) do copy[key] = u end
    dst.effects = copy
  end
  dst.effects = dst.effects or {}
  for name, from in pairs(f.effects) do
    local u = dst.effects[name] or { observed = 0, spells = {} }
    if live then
      local spells = {}
      for id, s in pairs(u.spells) do spells[id] = s end
      u = { observed = u.observed, spells = spells }
    end
    u.observed = u.observed + from.observed
    for id, r in pairs(from.spells) do
      local old = u.spells[id]
      u.spells[id] = { name = r.name, kind = r.kind, ms = (old and old.ms or 0) + r.ms }
    end
    dst.effects[name] = u
  end
end

function observations.valid(f)
  if f.effects == nil then return true end
  if type(f.effects) ~= "table" then return false end
  for name, u in pairs(f.effects) do
    if type(name) ~= "string" or type(u) ~= "table" or type(u.observed) ~= "number"
        or not (u.observed > 0 and u.observed <= 9007199254740991) or type(u.spells) ~= "table" then return false end
    for id, s in pairs(u.spells) do
      if type(id) ~= "number" or type(s) ~= "table" or type(s.ms) ~= "number" or
          not (s.ms >= 0 and s.ms <= u.observed) or type(s.name) ~= "string" or type(s.kind) ~= "string" then
        return false
      end
    end
  end
  return true
end

return observations
