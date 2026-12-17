-- Local support observations. The caster sees one cure notice per effect removed. A resurrection
-- XP notice is private to the recipient. Neither identifies who was healed or who cast the rez.
local support = {}
local fields = { "cures", "rez_regains", "rez_xp", "rez_values", "dispel_starts", "rez_starts", "mana_drop" }
local MAX_SPELLS, MAX_NUMBER = 64, 9007199254740991

local function empty()
  return { cures = 0, rez_regains = 0, rez_xp = 0, rez_values = 0, dispel_starts = 0, rez_starts = 0,
    mana_drop = 0, attempts = {} }
end

function support.new()
  return { login = empty(), rev = 0 }
end

function support.reset(c)
  c.mana, c.capacity, c.cast, c.zone, c.spawn, c.fight = nil, nil, nil, nil, nil, nil
end

local function record(f)
  if not f.support then f.support = empty() end
  return f.support
end

local function notice(r, cured, xp)
  if cured then
    r.cures = r.cures + 1
  else
    r.rez_regains = r.rez_regains + 1
    if xp then r.rez_xp, r.rez_values = r.rez_xp + xp, r.rez_values + 1 end
  end
end

-- EQEmu's ShowExpValues can include the raw gain, the AA gain and a trailing percentage.
-- With values disabled the line is eqstr 289. No amount is inferred from that notice.
local function regain(line)
  if line == "You regain some experience from resurrection." then return true end
  local gain, tail = line:match("^You regain (.-) experience from resurrection%.%s*(.-)%s*$")
  if not gain then return false end
  if tail ~= "" and not tail:match("^%(%d+%.%d+%%%)$") and not tail:match("^%(%d+%.%d+%%AA%)$") and
      not tail:match("^%(%d+%.%d+%%, %d+%.%d+%%AA%)$") then return false end
  if gain:match("^%(%d+%) AA$") then return true end
  local amount = tonumber(gain:match("^%((%d+)%)$") or gain:match("^%((%d+)%) %(%d+%)$") or "")
  if amount and amount <= MAX_NUMBER then return true, amount end
  return false
end

function support.line(c, line, f)
  if type(line) ~= "string" then return false end
  if line:sub(1, 1) == "[" then line = line:gsub("^%[%d%d:%d%d:%d%d%] ", "") end
  if line:sub(1, 4) ~= "You " then return false end
  local cured = line:match("^You have cured your target of [^%c]+!$")
  local rez, xp
  if not cured then rez, xp = regain(line) end
  if not cured and not rez then return false end
  notice(c.login, cured, xp)
  if f then notice(record(f), cured, xp) end
  c.rev = c.rev + 1
  return true
end

local function spell_count(r, kind, name, n)
  for _, a in ipairs(r.attempts) do
    if a.name == name and a.kind == kind then a.count = a.count + n return end
  end
  if #r.attempts < MAX_SPELLS then
    r.attempts[#r.attempts + 1] = { name = name, kind = kind, count = n }
  end
end

local function started(r, kind, name)
  local key = kind .. "_starts"
  r[key] = r[key] + 1
  spell_count(r, kind, name, 1)
end

-- Cancel Magic, Dispel Detrimental, Dispel Beneficial, Purify. Multiple dispel slots in
-- one spell represent a single cast. SPA 81 is Revive. Neither start establishes success.
local dispels = { [27] = true, [154] = true, [209] = true, [291] = true }
local function cast(c, hs, id, f)
  local spell = hs.spell and hs.spell(id)
  if not spell or not spell.effects then return false end
  local dispel, rez = false, false
  for _, e in ipairs(spell.effects) do
    if dispels[e.effect] then dispel = true end
    if e.effect == 81 then rez = true end
  end
  local name = spell.name
  if not name or name == "" then name = "Spell " .. id end
  if dispel then
    started(c.login, "dispel", name)
    if f then started(record(f), "dispel", name) end
  end
  if rez then
    started(c.login, "rez", name)
    if f then started(record(f), "rez", name) end
  end
  return dispel or rez
end

function support.tick(c, now, p, hs, f)
  if not p or p.in_zone == false or (p.cur_hp and p.cur_hp <= 0) then
    support.reset(c)
    return false
  end
  if c.zone ~= p.zone_id or c.spawn ~= p.spawn_id then support.reset(c) end
  local changed = false
  local id = p.casting_spell_id
  if id and id > 0 and id < 0xffffffff and c.cast and c.cast ~= id then changed = cast(c, hs, id, f) end
  -- Positive deltas are recovery. Discard a sample interval spanning a max-mana change,
  -- a fight boundary or missing data instead of assigning its decline to the next fight.
  local mana = p.cur_mana
  if not mana or mana < 0 or (p.max_mana and mana > p.max_mana) then mana = nil end
  if mana and c.mana and c.capacity == p.max_mana and c.mana > mana then
    local drop = c.mana - mana
    c.login.mana_drop = c.login.mana_drop + drop
    if f and c.fight == f then
      local r = record(f)
      r.mana_drop = r.mana_drop + drop
    end
    changed = true
  end
  c.mana, c.capacity, c.cast, c.zone, c.spawn, c.fight = mana, p.max_mana, id, p.zone_id, p.spawn_id, f
  if changed then c.rev = c.rev + 1 end
  return changed
end

-- Only include numerators from fights with an observed denominator. Older saved fights
-- carry no samples, and a login-wide notice can fall outside any fight.
local function output(f, r)
  if r.damage ~= nil then return r.damage, r.healing end
  local actor = f.actors and f.actors[f.me]
  return actor and actor.damage or 0, actor and actor.healing or 0
end

local function sum(dst, src)
  for _, key in ipairs(fields) do dst[key] = dst[key] + src[key] end
  for _, a in ipairs(src.attempts) do spell_count(dst, a.kind, a.name, a.count) end
end

function support.rollup(dst, src, live)
  local r = src.support
  if not r then return end
  if live and dst.support then
    local base = dst.support
    dst.support = empty()
    sum(dst.support, base)
    dst.support.damage, dst.support.healing = base.damage, base.healing
  end
  local total = record(dst)
  sum(total, r)
  if r.mana_drop > 0 then
    local damage, healing = output(src, r)
    total.damage = (total.damage or 0) + damage
    total.healing = (total.healing or 0) + healing
  end
end

function support.summary(c, f)
  local r = f and f.support or (not f and c.login)
  local out = empty()
  if not r then return out end
  sum(out, r)
  table.sort(out.attempts, function(a, b)
    if a.count ~= b.count then return a.count > b.count end
    if a.kind ~= b.kind then return a.kind < b.kind end
    return a.name < b.name
  end)
  if f and r.mana_drop > 0 then
    local damage, healing = output(f, r)
    out.damage_per_mana, out.healing_per_mana = damage / r.mana_drop, healing / r.mana_drop
  end
  return out
end

local function valid(n)
  return type(n) == "number" and n >= 0 and n <= MAX_NUMBER and n % 1 == 0
end

function support.valid(f)
  local r = f.support
  if r == nil then return true end
  if type(r) ~= "table" or type(r.attempts) ~= "table" or #r.attempts > MAX_SPELLS then return false end
  for _, key in ipairs(fields) do if not valid(r[key]) then return false end end
  if r.rez_values > r.rez_regains then return false end
  if (r.damage ~= nil or r.healing ~= nil) and (not valid(r.damage) or not valid(r.healing)) then return false end
  local left = { rez = r.rez_starts, dispel = r.dispel_starts }
  for i = 1, #r.attempts do
    local a = r.attempts[i]
    if type(a) ~= "table" or not left[a.kind] or type(a.name) ~= "string" or #a.name > 2048 or
        not valid(a.count) or a.count < 1 or a.count > left[a.kind] then return false end
    left[a.kind] = left[a.kind] - a.count
  end
  return true
end

return support
