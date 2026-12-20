-- What each NPC did to our side: its damage by attack type, and how many of its attacks were avoided.
-- Kept on the NPC's record (m.attacks by type, m.avoided by result). Counts only: the meter never estimates
-- damage that did not land, and armor mitigation is not in the chat.
local incoming = {}

-- A miss line's last word, as the result it reports ("YOUR magical skin absorbs the blow!" is a rune).
local RESULTS = { miss = "miss", misses = "miss", block = "block", parry = "parry", dodge = "dodge",
  riposte = "riposte", blow = "rune", invulnerable = "invulnerable" }
local OTHER = "other"
-- The type of a hit whose report names no ability (a spell on the player without a source).
local UNKNOWN = "Unknown"
-- The order results are listed in.
incoming.ORDER = { "miss", "rune", "block", "parry", "dodge", "riposte", "invulnerable", OTHER }

local function label(kind, ability)
  if kind == "melee" then return ability:sub(1, 1):upper() .. ability:sub(2) end
  return ability
end

local function attack(m, kind, name)
  m.attacks = m.attacks or {}
  local key = kind .. ":" .. name
  local r = m.attacks[key]
  if not r then
    r = { name = name, kind = kind, damage = 0, hits = 0, max = 0, avoided = 0 }
    m.attacks[key] = r
  end
  return r
end

-- A counted hit on our side by this NPC: a melee verb, a spell or a DoT.
function incoming.hit(m, ev)
  local r = attack(m, ev.kind, label(ev.kind, ev.ability or UNKNOWN))
  r.damage, r.hits, r.max = r.damage + ev.amount, r.hits + 1, math.max(r.max, ev.amount)
end

-- Take back a hit recorded under an unnamed report, once a named report shows whose it was. The largest hit
-- cannot be recomputed; it is capped at what remains.
function incoming.unhit(m, ev)
  local key = ev.kind .. ":" .. label(ev.kind, ev.ability or UNKNOWN)
  local r = m.attacks and m.attacks[key]
  if not r then return end
  r.damage, r.hits = r.damage - ev.amount, r.hits - 1
  r.max = math.min(r.max, r.damage)
  if r.hits == 0 and r.avoided == 0 then m.attacks[key] = nil end
end

-- One of this NPC's melee attacks on our side that did not land.
function incoming.avoid(m, ev)
  local r = attack(m, "melee", label("melee", ev.ability or UNKNOWN))
  r.avoided = r.avoided + 1
  local result = RESULTS[ev.how] or OTHER
  m.avoided = m.avoided or {}
  m.avoided[result] = (m.avoided[result] or 0) + 1
end

-- Add one fight's records to a combined view. A live view starts from shallow copies of the completed
-- records, so copy a table before changing it.
function incoming.rollup(n, m, live, copy)
  if m.attacks then
    n.attacks = n.attacks and live and copy(n.attacks) or n.attacks or {}
    for key, r in pairs(m.attacks) do
      local c = n.attacks[key]
      if not c then
        n.attacks[key] = copy(r)
      else
        if live then c = copy(c) n.attacks[key] = c end
        c.damage, c.hits, c.avoided = c.damage + r.damage, c.hits + r.hits, c.avoided + r.avoided
        c.max = math.max(c.max, r.max)
      end
    end
  end
  if m.avoided then
    n.avoided = n.avoided and live and copy(n.avoided) or n.avoided or {}
    for result, count in pairs(m.avoided) do n.avoided[result] = (n.avoided[result] or 0) + count end
  end
end

-- The largest integer a double holds exactly, as fights.lua checks saved numbers.
local MAX_EXACT = 9007199254740991
local function whole(n) return type(n) == "number" and n >= 0 and n <= MAX_EXACT and n % 1 == 0 end

local function valid_attack(key, r)
  return type(key) == "string" and type(r) == "table" and type(r.name) == "string" and type(r.kind) == "string" and
    whole(r.damage) and whole(r.hits) and whole(r.max) and whole(r.avoided) and r.max <= r.damage
end

-- A saved record: keep what reads, drop a damaged breakdown without rejecting the fight.
function incoming.restore(m)
  if m.attacks ~= nil then
    local ok = type(m.attacks) == "table"
    if ok then
      for key, r in pairs(m.attacks) do
        if not valid_attack(key, r) then ok = false break end
      end
    end
    if not ok then m.attacks = nil end
  end
  if m.avoided ~= nil then
    local ok = type(m.avoided) == "table"
    if ok then
      for result, count in pairs(m.avoided) do
        if type(result) ~= "string" or not whole(count) then ok = false break end
      end
    end
    if not ok then m.avoided = nil end
  end
end

-- The rows for one NPC, most damage first, and its avoided attacks by result in a fixed order.
function incoming.list(m)
  local rows, total = {}, 0
  for _, r in pairs(m and m.attacks or {}) do
    local tries = r.hits + r.avoided
    total = total + r.damage
    rows[#rows + 1] = { name = r.name, kind = r.kind, damage = r.damage, hits = r.hits, max = r.max,
      avoided = r.avoided, avg = r.hits > 0 and r.damage / r.hits or nil,
      avoid_pct = r.kind == "melee" and tries > 0 and r.avoided / tries * 100 or nil }
  end
  for _, row in ipairs(rows) do row.pct = total > 0 and row.damage / total * 100 or 0 end
  table.sort(rows, function(x, y)
    if x.damage ~= y.damage then return x.damage > y.damage end
    if x.avoided ~= y.avoided then return x.avoided > y.avoided end
    return x.kind .. x.name < y.kind .. y.name
  end)
  local results = {}
  for _, result in ipairs(incoming.ORDER) do
    local count = m and m.avoided and m.avoided[result]
    if count and count > 0 then results[#results + 1] = { name = result, count = count } end
  end
  return rows, results
end

return incoming
