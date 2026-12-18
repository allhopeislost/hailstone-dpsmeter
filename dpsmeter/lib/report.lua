-- Local summaries only. Never send chat commands, copy raw combat lines or accept a filename from a command.
local fights = require('lib.fights')
local recap = require('lib.recap')
local observations = require('lib.observations')
local report = {}

local function text(s)
  return (tostring(s or ""):gsub("%c", " "))
end

-- Quoting commas and quotes alone does not stop a spreadsheet evaluating an untrusted cell.
local function field(v)
  if type(v) == "number" then return tostring(v) end
  local s = text(v)
  if s:find("^%s*[=+@%-]") then s = "'" .. s end
  return '"' .. s:gsub('"', '""') .. '"'
end

local function row(lines, ...)
  local cells = {}
  for i = 1, select("#", ...) do cells[i] = field((select(i, ...))) end
  lines[#lines + 1] = table.concat(cells, ",")
end

local function ordered(f)
  local rows = fights.ranked(f)
  local seen = {}
  for _, r in ipairs(rows) do seen[r.name] = true end
  for _, r in ipairs(fights.ranked(f, "taken")) do
    if not seen[r.name] then rows[#rows + 1], seen[r.name] = r, true end
  end
  -- A healer can contribute without dealing or taking a single point of damage.
  for _, by in ipairs({ "healing", "received" }) do
    for _, r in ipairs(fights.ranked(f, by)) do
      if not seen[r.name] then
        rows[#rows + 1] = { name = r.name, damage = 0, taken = 0, dps = 0, hits = 0 }
        seen[r.name] = true
      end
    end
  end
  return rows
end

function report.recap(d)
  local gap = d.last_heal and ("last heal %.1fs before death"):format(d.last_heal) or "no heal seen"
  return ("%s slain by %s | last %ds%s | %d taken, %d healed | %s"):format(
    text(d.victim), text(d.killer or "unknown"), d.seconds, d.truncated and " (partial)" or "",
    d.damage, d.healing, gap)
end

-- One summary line per actor and separate ability rows. Pet damage is already included in the summary.
function report.csv(f, head)
  local lines = { "row,encounter,start_local,zone,scope,focus,seconds,actor,kind,ability,damage,dps,hits," ..
    "misses,melee_hit_pct,melee_crits,spell_crits,resists,pet_damage,taken,active_dps,participation_dps," ..
    "healing,hps,received,recipient,heal_crits,hot_ticks,largest_heal,death_at_s,killer,last_heal_before_s," ..
    "coverage_s,observed_s,coverage_pct,peak_taken_3s,failed_swings,direct_or_unspecified_healing,hot_healing,critical_healing" }
  local wall = f.wall and os.date("%Y-%m-%d %H:%M:%S", f.wall) or ""
  local function write(kind, name, cols)
    row(lines, kind, head.name, wall, head.zone, head.scope, head.target, head.duration, name,
      cols.kind, cols.ability, cols.damage, cols.dps, cols.hits, cols.misses, cols.accuracy, cols.melee_crits,
      cols.spell_crits, cols.resists, cols.pet, cols.taken, cols.active_dps, cols.participation_dps,
      cols.healing, cols.hps, cols.received, cols.recipient, cols.heal_crits, cols.hot_ticks, cols.largest_heal,
      cols.death_at, cols.killer, cols.last_heal, cols.seconds, cols.observed, cols.pct, cols.spike, cols.failed,
      cols.other_amount, cols.hot_amount, cols.crit_amount)
  end
  local healers = {}
  for _, h in ipairs(fights.ranked(f, "healing")) do healers[h.name] = h end
  for _, a in ipairs(ordered(f)) do
    local actor = f.actors[a.name]
    a.pct = nil
    if f.healing ~= nil and not f.healing_partial then
      a.healing, a.hps, a.received = actor.healing, actor.healing / head.duration, actor.received
      local h = healers[a.name]
      if h then
        a.heal_crits, a.hot_ticks, a.largest_heal = h.crits, h.hot_ticks, h.max
        a.other_amount, a.hot_amount, a.crit_amount = h.other_amount, h.hot_amount, h.crit_amount
      end
    else
      a.healing, a.received = nil, nil
    end
    local t = f.tanks and f.tanks[a.name]
    if t then a.spike, a.failed = t.spike, t.misses end
    write("actor", a.name, a)
    for _, ab in ipairs(fights.abilities(f, a.name)) do
      write("ability", a.name, { kind = ab.kind, ability = ab.name, damage = ab.damage, dps = ab.dps,
        hits = ab.hits, resists = ab.resists })
    end
    for _, target in ipairs(fights.heal_targets(f, a.name, "healing")) do
      local spells = actor.heals[target.name]
      local names = {}
      for k in pairs(spells) do names[#names + 1] = k end
      table.sort(names)
      for _, name in ipairs(names) do
        local h = spells[name]
        write("heal", a.name, { kind = "heal", ability = name, healing = h.amount, hits = h.hits,
          hps = h.amount / head.duration, recipient = target.name, heal_crits = h.crits or 0,
          hot_ticks = h.hot_ticks or 0, largest_heal = h.max, other_amount = h.amount - (h.hot_amount or 0),
          hot_amount = h.hot_amount or 0, crit_amount = h.crit_amount or 0 })
      end
    end
  end
  for _, d in ipairs(recap.list(f)) do
    write("death", d.victim, { kind = d.truncated and "partial" or "recap", death_at = d.age,
      killer = d.killer, last_heal = d.last_heal, taken = d.damage, received = d.healing, observed = d.seconds })
  end
  for _, e in ipairs(observations.list(f)) do
    write("effect", e.target, { kind = e.kind, ability = e.name, seconds = e.seconds, observed = e.observed, pct = e.pct })
  end
  return table.concat(lines, "\r\n") .. "\r\n"
end

function report.export(mq, path, f, head)
  -- The same sandboxed writer used by mq.pickle. A Lua table wrapper would invalidate a CSV.
  if type(mq._write_config) ~= "function" then return false, "This client has no CSV writer." end
  local ok, err = pcall(mq._write_config, path, report.csv(f, head))
  if not ok then return false, "Could not save CSV (" .. tostring(err) .. ")" end
  return true, "Saved " .. path .. " under scripts/config/dpsmeter/."
end

function report.show(hs, f, head)
  local title = ("Combat Meter · %.1fs · %d damage · %.1f DPS"):format(head.duration, head.total, head.dps)
  local lines = { ("%s (%s)  %d deaths"):format(text(head.name), text(head.scope), #(f.deaths or {})) }
  local function flush()
    if not (hs.chat_group and hs.chat_group(title, lines)) then
      hs.chat(title, 15)
      for _, line in ipairs(lines) do hs.chat(line, 15) end
    end
    lines = {}
  end
  for i, a in ipairs(ordered(f)) do
    if #lines >= 32 then flush() end
    local player = f.actors[a.name]
    local heals = f.healing and ("    %d healed    %.1f HPS    %d received%s"):format(
      player.healing, player.healing / head.duration, player.received, f.healing_partial and " (partial)" or "") or ""
    lines[#lines + 1] = ("%d. %s    %.1f DPS    %d done    %d taken%s"):format(
      i, text(a.name), a.dps, a.damage, a.taken, heals)
  end
  flush()
  return true, "Report shown in local chat."
end

return report
