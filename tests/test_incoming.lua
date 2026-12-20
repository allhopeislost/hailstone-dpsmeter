local parse = require('lib.parse')
local fights = require('lib.fights')

-- Me, a group member Soandso and two gnolls, as test_fights classifies them.
local WHO = {
  Me = { side = "me", class = 3 },
  Soandso = { side = "friend", class = 1 },
  ["a gnoll"] = { side = "enemy" },
  ["a gnoll scout"] = { side = "enemy" },
}
local ctx = { me = "Me", wall = 1000, zone = "qeynos2",
  classify = function(name)
    local w = WHO[name]
    if w then return w end
    local low = name:sub(1, 1):lower() .. name:sub(2)
    if WHO[low] then
      local c = {}
      for k, v in pairs(WHO[low]) do c[k] = v end
      c.name = low
      return c
    end
    return { side = "other" }
  end }

local function feed(F, now, line)
  return fights.event(F, parse.line(line), now, ctx)
end

local function by_name(rows)
  local t = {}
  for _, r in ipairs(rows) do t[r.name] = r end
  return t
end

local function results(list)
  local t = {}
  for _, r in ipairs(list) do t[r.name] = r.count end
  return t
end

case("incoming: an attacker's damage by type and its avoided attacks, counts only", function()
  local F = fights.new()
  feed(F, 0, "You slash a gnoll for 100 points of damage.")
  feed(F, 10, "A gnoll hits YOU for 40 points of damage.")
  feed(F, 20, "A gnoll hits YOU for 60 points of damage.")
  feed(F, 30, "A gnoll kicks Soandso for 25 points of damage.")
  feed(F, 40, "A gnoll tries to hit YOU, but misses!")
  feed(F, 50, "A gnoll tries to hit YOU, but YOU parry!")
  feed(F, 60, "A gnoll tries to kick YOU, but YOUR magical skin absorbs the blow!")
  feed(F, 70, "A gnoll tries to hit YOU, but YOU riposte!")
  feed(F, 80, "A gnoll hit YOU for 200 points of non-melee damage. (Gnoll Fire)")
  feed(F, 90, "You have taken 30 damage from a gnoll by Venom")
  feed(F, 95, "A gnoll scout hits YOU for 5 points of damage.")
  local rows, res = fights.mob_attacks(F.current, "a gnoll")
  local t = by_name(rows)
  eq(rows[1].name, "Gnoll Fire", "most damage first")
  eq(t.Hit.damage, 100) eq(t.Hit.hits, 2) eq(t.Hit.max, 60) eq(t.Hit.avg, 50)
  eq(t.Hit.avoided, 3) eq(t.Hit.avoid_pct, 60)
  eq(t.Kick.damage, 25, "hits on the group count too") eq(t.Kick.avoided, 1) eq(t.Kick.avoid_pct, 50)
  eq(t["Gnoll Fire"].kind, "spell") eq(t["Gnoll Fire"].avoid_pct, nil, "only melee has an avoid share")
  eq(t.Venom.kind, "dot") eq(t.Venom.damage, 30)
  local total = 100 + 25 + 200 + 30
  eq(t.Hit.pct, 100 / total * 100)
  local r = results(res)
  eq(r.miss, 1) eq(r.parry, 1) eq(r.rune, 1) eq(r.riposte, 1)
  eq(res[1].name, "miss", "results in a fixed order") eq(res[2].name, "rune")
  eq(#fights.mob_attacks(F.current, "a gnoll scout"), 1, "each attacker separately")
  for _, row in ipairs(rows) do check(row.prevented == nil and row.mitigated == nil, "no estimate") end
  for _, m in ipairs(fights.mobs(F.current)) do check(m.attacks == nil and m.avoided == nil, "the list stays light") end
  check(F.current.mobs["a gnoll"].attacks ~= nil, "the record keeps its breakdown")
  local none = fights.mob_attacks(F.current, "nobody")
  eq(#none, 0, "an unknown attacker has no rows")
end)

case("incoming: a misses-only attacker that never fought is not added", function()
  local F = fights.new()
  feed(F, 0, "You slash a gnoll for 100 points of damage.")
  feed(F, 10, "A gnoll scout tries to hit YOU, but misses!")
  eq(F.current.mobs["a gnoll scout"], nil)
end)

case("incoming: an unnamed spell report moves to the attacker its named report shows", function()
  local F = fights.new()
  feed(F, 0, "You slash a gnoll for 100 points of damage.")
  feed(F, 10, "You have taken 80 points of damage.")
  feed(F, 15, "You have taken 20 points of damage.")
  feed(F, 20, "A gnoll hit YOU for 80 points of non-melee damage. (Gnoll Fire)")
  local unknown = by_name(fights.mob_attacks(F.current, "Unknown spell source"))
  eq(unknown.Unknown.damage, 20) eq(unknown.Unknown.hits, 1) eq(unknown.Unknown.max, 20, "the max is capped")
  eq(by_name(fights.mob_attacks(F.current, "a gnoll"))["Gnoll Fire"].damage, 80)
end)

case("incoming: combined views add attacks without changing completed fights", function()
  local F = fights.new()
  feed(F, 0, "You slash a gnoll for 100 points of damage.")
  feed(F, 10, "A gnoll hits YOU for 40 points of damage.")
  feed(F, 20, "A gnoll tries to hit YOU, but YOU block!")
  local first = fights.finish(F)
  feed(F, 9000, "You slash a gnoll for 100 points of damage.")
  feed(F, 9010, "A gnoll hits YOU for 70 points of damage.")
  feed(F, 9020, "A gnoll tries to hit YOU, but YOU block!")
  local s = fights.session(F)
  local rows, res = fights.mob_attacks(s, "a gnoll")
  eq(rows[1].damage, 110) eq(rows[1].hits, 2) eq(rows[1].max, 70) eq(rows[1].avoided, 2)
  eq(results(res).block, 2)
  local done = by_name(fights.mob_attacks(first, "a gnoll"))
  eq(done.Hit.damage, 40, "the finished fight is unchanged") eq(done.Hit.avoided, 1)
  eq(results(select(2, fights.mob_attacks(first, "a gnoll"))).block, 1)
  fights.finish(F)
  eq(fights.mob_attacks(fights.session(F), "a gnoll")[1].damage, 110, "the saved rollup")
end)

case("incoming: saved breakdowns restore, and a damaged one is dropped without the fight", function()
  local function saved(attacks, avoided)
    return { id = 1, total = 10, duration = 5, start = 0, last = 5000, actors = {},
      mobs = { ["a gnoll"] = { taken = 10, dealt = 40, kills = 0, attacks = attacks, avoided = avoided } } }
  end
  local good = { ["melee:Hit"] = { name = "Hit", kind = "melee", damage = 40, hits = 1, max = 40, avoided = 2 } }
  local F = fights.new()
  fights.restore(F, { saved(good, { block = 2 }) })
  local rows, res = fights.mob_attacks(F.history[1], "a gnoll")
  eq(rows[1].damage, 40) eq(results(res).block, 2)
  local G = fights.new()
  fights.restore(G, { saved({ ["melee:Hit"] = { name = "Hit", kind = "melee", damage = 40, hits = 1, max = 90,
    avoided = 0 } }, { block = 1.5 }) })
  eq(#G.history, 1, "the fight stays")
  eq(G.history[1].mobs["a gnoll"].attacks, nil) eq(G.history[1].mobs["a gnoll"].avoided, nil)
  eq(#fights.mob_attacks(G.history[1], "a gnoll"), 0)
end)

case("incoming: opening avoids count when a new attacker joins the fight", function()
  local F = fights.new()
  feed(F, 0, "A gnoll tries to hit YOU, but misses!")
  eq(F.current, nil)
  feed(F, 10, "A gnoll hits YOU for 40 points of damage.")
  feed(F, 20, "A gnoll scout tries to hit YOU, but YOU parry!")
  feed(F, 30, "A gnoll scout hits YOU for 5 points of damage.")
  for _, name in ipairs({ "a gnoll", "a gnoll scout" }) do
    local rows, res = fights.mob_attacks(F.current, name)
    eq(rows[1].avoid_pct, 50, name)
    eq(rows[1].avoided, 1)
    eq(results(res)[name == "a gnoll" and "miss" or "parry"], 1)
  end
end)

case("incoming: pending avoids expire and do not carry into the next fight", function()
  local F = fights.new()
  feed(F, 0, "A gnoll tries to hit YOU, but misses!")
  feed(F, F.idle_ms + 1, "A gnoll hits YOU for 40 points of damage.")
  eq(fights.mob_attacks(F.current, "a gnoll")[1].avoided, 0)
  feed(F, F.idle_ms + 2, "A gnoll scout tries to hit YOU, but misses!")
  fights.finish(F)
  feed(F, F.idle_ms + 3, "A gnoll scout hits YOU for 5 points of damage.")
  eq(fights.mob_attacks(F.current, "a gnoll scout")[1].avoided, 0)
end)

case("incoming: moving unnamed hits out of order restores the true remaining maximum", function()
  local F = fights.new()
  for i, n in ipairs({ 80, 20, 30, 70 }) do feed(F, i, "You have taken " .. n .. " points of damage.") end
  feed(F, 10, "A gnoll hit YOU for 80 points of non-melee damage. (Fire)")
  local function largest() return fights.mob_attacks(F.current, "Unknown spell source")[1].max end
  eq(largest(), 70)
  feed(F, 20, "A gnoll hit YOU for 70 points of non-melee damage. (Fire)")
  eq(largest(), 30)
  fights.tick(F, 500)
  feed(F, 510, "You have taken 90 points of damage.")
  feed(F, 520, "A gnoll hit YOU for 90 points of non-melee damage. (Fire)")
  eq(largest(), 30, "the older maximum survives expiry")
end)
