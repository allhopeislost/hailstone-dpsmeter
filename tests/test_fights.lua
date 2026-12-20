local parse = require('lib.parse')
local fights = require('lib.fights')

-- Me (Bard), a group member Soandso, her pet, a stranger and two gnolls.
local WHO = {
  Me = { side = "me", class = 8 },
  Soandso = { side = "friend", class = 13 },
  ["Soandso`s warder"] = { side = "friend", owner = "Soandso" },
  Stranger = { side = "other" },
  ["a gnoll"] = { side = "enemy" },
  ["a gnoll scout"] = { side = "enemy" },
}
local ctx = { me = "Me", wall = 1000, zone = "qeynos2",
  classify = function(name)
    -- as the script does: a name at a sentence's start may be capitalised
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

case("fights: a fight starts with our first hit, adds up damage and ends when quiet", function()
  local F = fights.new({ idle_ms = 5000 })
  eq(feed(F, 0, "You try to hit a gnoll, but miss!"), false, "a miss starts nothing")
  eq(F.current, nil)
  eq(feed(F, 1000, "You slash a gnoll for 100 points of damage."), true)
  check(F.current ~= nil, "started")
  feed(F, 1500, "You try to hit a gnoll, but miss!")
  feed(F, 2500, "Soandso hit a gnoll for 300 points of non-melee damage.")
  feed(F, 3000, "Soandso`s warder bites a gnoll scout for 50 points of damage.")
  feed(F, 3200, "A gnoll hits YOU for 40 points of damage.")
  feed(F, 3300, "Stranger slashes a gnoll for 999 points of damage.")
  feed(F, 3400, "Soandso scores a critical hit! (77)")
  local f = F.current
  eq(f.total, 450, "the stranger is not counted")
  eq(f.actors.Soandso.damage, 350, "the pet's damage goes to its owner")
  eq(f.actors.Soandso.pet, 50)
  eq(f.actors.Soandso.crits, 0, "no matching hit for the notice")
  eq(f.actors.Me.misses, 2, "include the opening miss")
  eq(f.actors.Me.taken, 40)
  eq(f.taken, 40)
  eq(f.mobs["a gnoll"].dealt, 40)
  eq(f.timeline[1], 100, "second 1") eq(f.timeline[2], 300, "second 2") eq(f.timeline[3], 50, "second 3")
  eq(fights.duration(f), 2.2, "first to last hit, taken ones too")
  eq(fights.tick(F, 7000), nil, "not yet quiet")
  local done = fights.tick(F, 8300)
  check(done ~= nil, "ended")
  eq(F.current, nil)
  eq(done.name, "a gnoll", "named after the mob that took the most")
  eq(done.extra, 1)
  eq(#F.history, 1)

  local r = fights.ranked(done)
  eq(r[1].name, "Soandso") eq(r[2].name, "Me")
  eq(r[2].accuracy, 1 / 3 * 100, "one melee hit, two misses")
  eq(math.floor(r[1].pct + 0.5), 78)
  local ab = fights.abilities(done, "Soandso")
  eq(ab[1].name, "Spells") eq(ab[2].name, "Pet: Bite")
  local taken = fights.ranked(done, "taken")
  eq(#taken, 1) eq(taken[1].name, "Me")
end)

case("fights: a kill ends the fight sooner; pets kept apart when asked", function()
  local F = fights.new({ idle_ms = 6000, after_kill_ms = 2000, merge_pets = false })
  feed(F, 0, "Soandso`s warder bites a gnoll for 50 points of damage.")
  feed(F, 500, "You have slain a gnoll!")
  eq(F.current.kills, 1)
  check(F.current.mobs["a gnoll"].killed, "killed")
  eq(F.current.actors["Soandso`s warder"].damage, 50, "the pet on its own")
  eq(fights.tick(F, 2000), nil)
  check(fights.tick(F, 2600) ~= nil, "ended after the kill")
end)

case("fights: Triune pet proc and player spells count with their spell names", function()
  -- Pet spawn data may not have arrived yet. The server's owner annotation still identifies our pet.
  local triune = { me = "Tripet", wall = 1000, zone = "gukbottom",
    classify = function(name)
      if name == "Tripet" then return { side = "me", name = name } end
      if name == "a wan ghoul knight" then return { side = "enemy", name = name } end
      return { side = "other" }
    end }
  local proc = "Frost (Owner: Tripet) hit a wan ghoul knight for 108 points of non-melee damage. (Spirit of Inferno Strike)"
  local bolt = "Tripet hit a wan ghoul knight for 59 points of non-melee damage. (Bolt of Flame)"
  local F = fights.new()
  eq(fights.event(F, parse.line(proc), 1000, triune), true)
  eq(fights.event(F, parse.line(bolt), 2000, triune), true)
  local f = F.current
  check(f ~= nil)
  eq(f.total, 167) eq(f.actors.Tripet.damage, 167) eq(f.actors.Tripet.pet, 108)
  eq(f.actors.Tripet.hits, 2)
  eq(f.actors.Tripet.abilities["Pet: Spirit of Inferno Strike"].damage, 108)
  eq(f.actors.Tripet.abilities["Bolt of Flame"].damage, 59)
  eq(fights.event(F, parse.line("Frost begins to cast a spell."), 2500, triune), false)
  eq(f.total, 167, "cast starts do not add estimated damage")

  local G = fights.new({ merge_pets = false })
  eq(fights.event(G, parse.line(proc), 1000, triune), true)
  eq(G.current.actors.Frost.damage, 108)
  eq(G.current.actors.Tripet, nil)
  eq(G.current.actors.Frost.abilities["Spirit of Inferno Strike"].damage, 108)
end)

case("fights: Triune ownership respects group scope", function()
  local F = fights.new()
  eq(feed(F, 0, "Unknown Pet (Owner: Soandso) hit a gnoll for 20 points of non-melee damage. (Test Proc)"), true)
  eq(F.current.actors.Soandso.pet, 20)
  eq(feed(F, 1, "Unknown Pet (Owner: Stranger) hit a gnoll for 99 points of non-melee damage. (Test Proc)"), false)
  eq(F.current.total, 20, "strangers' pets are not part of the group")
  eq(feed(F, 2, "Unknown Pet (Owner: You) hit a gnoll for 10 points of non-melee damage. (Test Proc)"), true)
  eq(F.current.actors.Me.pet, 10)
end)

case("fights: Triune ownership follows everyone scope without changing spawn data", function()
  local pet = { side = "enemy", name = "Unknown Pet" }
  local everyone = { me = ctx.me, wall = ctx.wall, zone = ctx.zone,
    classify = function(name)
      if name == "Unknown Pet" then return pet end
      if name == "Stranger" then return { side = "friend", name = "Stranger" } end
      return ctx.classify(name)
    end }
  local F = fights.new()
  local e = parse.line("Unknown Pet (Owner: Stranger) hit a gnoll for 99 points of non-melee damage. (Test Proc)")
  eq(fights.event(F, e, 0, everyone), true)
  eq(F.current.actors.Stranger.pet, 99)
  eq(pet.side, "enemy", "classification data is not mutated")
  eq(pet.owner, nil)
end)

case("fights: history is capped, sessions add up, restore renumbers", function()
  local F = fights.new({ max_history = 2 })
  for i = 1, 3 do
    feed(F, i * 100000, "You slash a gnoll for " .. (i * 10) .. " points of damage.")
    fights.finish(F)
  end
  eq(#F.history, 2)
  eq(F.history[1].total, 30, "newest first")
  local s = fights.session(F)
  eq(s.total, 50) eq(s.count, 2) eq(s.actors.Me.hits, 2)
  eq(fights.remove(F, F.history[2].id), true)
  eq(#F.history, 1)

  local G = fights.new()
  G.next_id = 1
  fights.restore(G, { { id = 41, total = 5, actors = {}, mobs = {}, start = 0, last = 0 }, "junk" })
  eq(#G.history, 1)
  eq(G.next_id, 42)
  feed(G, 0, "You slash a gnoll for 1 point of damage.")
  eq(G.current.id, 42)
  check(fights.find(G, 41) ~= nil, "found")
end)

case("fights: an incoming-only fight retains its totals and attacker", function()
  local F = fights.new()
  feed(F, 0, "A gnoll hits YOU for 40 points of damage.")
  check(F.current ~= nil, "a hit on us starts one")
  local f = fights.finish(F)
  eq(#F.history, 1) eq(f.total, 0) eq(f.taken, 40) eq(f.name, "a gnoll")
  eq(fights.ranked(f, "taken")[1].value, 40)
  eq(fights.session(F).taken, 40)
end)

case("fights: critical banners pair once with the following hit, including openers", function()
  local F = fights.new()
  local ok, reason = feed(F, 0, "You deliver a critical blast! (111)")
  eq(ok, false) eq(reason, "pending") eq(F.current, nil)
  feed(F, 10, "Soandso hit a gnoll for 111 points of non-melee damage.")
  feed(F, 20, "You slash a gnoll for 111 points of damage.")
  feed(F, 30, "You hit a gnoll for 112 points of non-melee damage.")
  feed(F, 40, "You hit a gnoll for 111 points of non-melee damage.")
  feed(F, 50, "You hit a gnoll for 111 points of non-melee damage.")
  local a = F.current.actors.Me
  eq(a.crits, 1) eq(a.spell_crits, 1) eq(a.melee_crits, 0)
  eq(F.current.actors.Soandso.crits, 0)
  eq(a.damage, 445, "the banner is never damage")
  feed(F, 60, "Soandso scores a critical hit! (5)")
  feed(F, 61, "Soandso`s warder bites a gnoll for 5 points of damage.")
  eq(F.current.actors.Soandso.crits, 0, "a merged pet is still a distinct source")
  feed(F, 62, "Soandso slashes a gnoll for 5 points of damage.")
  eq(F.current.actors.Soandso.melee_crits, 1)
  feed(F, 63, "You deliver a critical blast! (111)")
  fights.tick(F, 1200)
  feed(F, 1201, "You hit a gnoll for 111 points of non-melee damage.")
  eq(a.crits, 1, "unmatched notices expire")
  fights.finish(F)
  feed(F, 1300, "You deliver a critical blast! (111)")
  fights.finish(F)
  feed(F, 1310, "You hit a gnoll for 111 points of non-melee damage.")
  eq(F.current.actors.Me.spell_crits, 0, "zone transitions clear pending messages")
end)

case("fights: a riposte report moves the counterattack just before it to Riposte", function()
  local F = fights.new()
  local function by(f)
    local t = {}
    for _, ab in ipairs(fights.abilities(f, "Me")) do t[ab.name] = ab end
    return t
  end
  -- The server swings back first, then reports the riposte; a crit notice can sit in between.
  feed(F, 0, "You slash a gnoll for 100 points of damage.")
  feed(F, 10, "You slash a gnoll for 300 points of damage.")
  feed(F, 10, "Me scores a critical hit! (300)")
  feed(F, 10, "A gnoll tries to hit YOU, but YOU riposte!")
  local a, t = F.current.actors.Me, by(F.current)
  eq(t.Riposte.damage, 300) eq(t.Riposte.hits, 1) eq(t.Riposte.crit_damage, 300)
  eq(t.Slash.damage, 100) eq(t.Slash.hits, 1) eq(t.Slash.crit_damage, 0)
  eq(t.Slash.max, 100, "the counterattack no longer sets the largest slash")
  eq(a.damage, 400, "moving a hit never changes the total") eq(a.melee_crits, 1)
  eq(a.max_ability, "riposte")
  -- A crit notice after the riposte report still marks the moved hit.
  feed(F, 20, "You crush a gnoll for 50 points of damage.")
  feed(F, 20, "A gnoll tries to hit YOU, but YOU riposte!")
  feed(F, 20, "Me scores a critical hit! (50)")
  t = by(F.current)
  eq(t.Riposte.damage, 350) eq(t.Riposte.crit_damage, 350)
  eq(t.Crush, nil, "an emptied ability is removed")
  -- No counterattack: not facing the NPC, a missed counterattack, or another attack in between.
  feed(F, 30, "You slash a gnoll for 70 points of damage.")
  feed(F, 30, "You cannot see your target.")
  feed(F, 30, "A gnoll tries to hit YOU, but YOU riposte!")
  feed(F, 40, "You slash a gnoll for 80 points of damage.")
  feed(F, 40, "You try to slash a gnoll, but miss!")
  feed(F, 40, "A gnoll tries to hit YOU, but YOU riposte!")
  feed(F, 50, "You slash a gnoll for 90 points of damage.")
  feed(F, 50, "A gnoll hits YOU for 10 points of damage.")
  feed(F, 50, "A gnoll tries to hit YOU, but YOU riposte!")
  -- Another NPC's riposte, and one long after the swing.
  feed(F, 60, "You slash a gnoll for 110 points of damage.")
  feed(F, 60, "A gnoll scout tries to hit YOU, but YOU riposte!")
  feed(F, 70, "You slash a gnoll for 120 points of damage.")
  feed(F, 2000, "A gnoll tries to hit YOU, but YOU riposte!")
  t = by(F.current)
  eq(t.Riposte.damage, 350, "none of these moved") eq(t.Slash.hits, 6)
  -- A report pairs once, and a finished fight is never changed.
  feed(F, 2100, "You slash a gnoll for 130 points of damage.")
  feed(F, 2100, "A gnoll tries to hit YOU, but YOU riposte!")
  feed(F, 2100, "A gnoll tries to hit YOU, but YOU riposte!")
  eq(by(F.current).Riposte.hits, 3)
  feed(F, 2200, "You slash a gnoll for 140 points of damage.")
  local done = fights.finish(F)
  feed(F, 2200, "A gnoll tries to hit YOU, but YOU riposte!")
  eq(by(done).Riposte.hits, 3)
  -- With focus, a swing at another NPC is the latest swing, and an equal earlier hit keeps the max label.
  local G = fights.new()
  local fctx = {}
  for k, v in pairs(ctx) do fctx[k] = v end
  fctx.target = "a gnoll"
  fights.event(G, parse.line("You slash a gnoll for 500 points of damage."), 0, fctx)
  fights.event(G, parse.line("You slash a gnoll for 40 points of damage."), 10, fctx)
  fights.event(G, parse.line("You slash a gnoll scout for 60 points of damage."), 10, fctx)
  fights.event(G, parse.line("A gnoll tries to hit YOU, but YOU riposte!"), 10, fctx)
  eq(by(G.current).Riposte, nil, "a later swing at another NPC ends the window")
  fights.event(G, parse.line("You slash a gnoll for 500 points of damage."), 20, fctx)
  fights.event(G, parse.line("A gnoll tries to hit YOU, but YOU riposte!"), 20, fctx)
  eq(by(G.current).Riposte.damage, 500)
  eq(G.current.actors.Me.max_ability, "slash", "a tie did not set the max")
end)

case("fights: a riposte's return kick and its extra kicks stay Kick; the weapon counterattack moves", function()
  local F = fights.new()
  local function by(f)
    local t = {}
    for _, ab in ipairs(fights.abilities(f, "Me")) do t[ab.name] = ab end
    return t
  end
  -- A log's order: the weapon counterattack, the return kick, extra kicks, then the report.
  feed(F, 0, "You slash a gnoll for 100 points of damage.")
  feed(F, 10, "You slash a gnoll for 513 points of damage.")
  feed(F, 10, "You kick a gnoll for 570 points of damage.")
  feed(F, 10, "You try to kick a gnoll, but miss!")
  feed(F, 10, "You strike a gnoll for 44 points of damage.")
  feed(F, 10, "You kick a gnoll for 416 points of damage.")
  feed(F, 10, "A gnoll tries to bash YOU, but YOU riposte!")
  local t = by(F.current)
  eq(t.Riposte.damage, 513) eq(t.Riposte.hits, 1)
  eq(t.Kick.damage, 986, "the kicks stay Kick") eq(t.Strike.damage, 44, "a monk strike is no weapon swing")
  eq(t.Slash.damage, 100)
  -- A missed counterattack before the kicks moves nothing, not even an earlier hit.
  feed(F, 20, "You slash a gnoll for 200 points of damage.")
  feed(F, 20, "You try to slash a gnoll, but miss!")
  feed(F, 20, "You kick a gnoll for 300 points of damage.")
  feed(F, 20, "A gnoll tries to hit YOU, but YOU riposte!")
  -- Each weapon verb counts; a hand-to-hand punch is a weapon swing too.
  feed(F, 25, "You punch a gnoll for 33 points of damage.")
  feed(F, 25, "You kick a gnoll for 20 points of damage.")
  feed(F, 25, "A gnoll tries to hit YOU, but YOU riposte!")
  eq(by(F.current).Riposte.damage, 546)
  -- Kicks alone, or a chain broken by another attack on the player, move nothing either.
  feed(F, 30, "A gnoll hits YOU for 5 points of damage.")
  feed(F, 30, "You kick a gnoll for 50 points of damage.")
  feed(F, 30, "A gnoll tries to hit YOU, but YOU riposte!")
  feed(F, 40, "You slash a gnoll for 60 points of damage.")
  feed(F, 40, "A gnoll tries to kick YOU, but YOU block!")
  feed(F, 40, "You kick a gnoll for 70 points of damage.")
  feed(F, 40, "A gnoll tries to hit YOU, but YOU riposte!")
  t = by(F.current)
  eq(t.Riposte.damage, 546, "none of these moved") eq(t.Slash.damage, 360) eq(t.Kick.damage, 1426)
  -- The kept chain is bounded.
  for _ = 1, 20 do feed(F, 50, "You kick a gnoll for 1 point of damage.") end
  check(#F.swings < 20, "a bounded chain")
end)

case("fights: the player's own melee crit notice pairs with the hit before it", function()
  local F = fights.new()
  -- The client draws the player's melee from OP_Damage, before the server's notice for it.
  feed(F, 0, "You slash a gnoll for 235 points of damage.")
  local ok, reason = feed(F, 5, "Me scores a critical hit! (235)")
  eq(ok, false) eq(reason, "paired")
  feed(F, 10, "You crush a gnoll for 258 points of damage.")
  feed(F, 20, "You strike a gnoll for 900 points of damage.")
  feed(F, 25, "Me's holy blade cleanses his target!(900)")
  local a = F.current.actors.Me
  eq(a.melee_crits, 2) eq(a.crits, 2) eq(a.crit_damage, 1135) eq(a.damage, 1393, "the notice is never damage")
  local by = {}
  for _, ab in ipairs(fights.abilities(F.current, "Me")) do by[ab.name] = ab end
  eq(by.Slash.crit_damage, 235) eq(by.Crush.crit_damage, 0) eq(by.Strike.crit_damage, 900)
  eq(select(2, feed(F, 30, "Me scores a critical hit! (235)")), "pending")
  eq(a.crits, 2, "a hit pairs with one notice at most")
  fights.tick(F, 40)
  feed(F, 50, "You slash a gnoll for 300 points of damage.")
  local _, late = feed(F, 1100, "Me scores a critical hit! (300)")
  eq(late, "pending", "a hit older than the pairing window is not marked")
  eq(a.crits, 2)
  -- Others and spells announce first: an earlier equal hit by them is never marked.
  feed(F, 1200, "Soandso slashes a gnoll for 50 points of damage.")
  eq(select(2, feed(F, 1210, "Soandso scores a critical hit! (50)")), "pending")
  feed(F, 1220, "You hit a gnoll for 70 points of non-melee damage.")
  eq(select(2, feed(F, 1230, "You deliver a critical blast! (70)")), "pending")
  eq(F.current.actors.Soandso.crits, 0) eq(a.spell_crits, 0)
  -- A hit for another target still consumes its notice, without counting.
  local G = fights.new()
  feed(G, 0, "You slash a gnoll for 10 points of damage.")
  local fctx = {}
  for k, v in pairs(ctx) do fctx[k] = v end
  fctx.target = "a gnoll scout"
  fights.event(G, parse.line("You slash a gnoll for 20 points of damage."), 5, fctx)
  eq(select(2, fights.event(G, parse.line("Me scores a critical hit! (20)"), 6, fctx)), "paired")
  eq(G.current.actors.Me.crits, 0)
  -- A finished fight is never changed afterwards.
  local H = fights.new()
  feed(H, 0, "You slash a gnoll for 40 points of damage.")
  local done = fights.finish(H)
  eq(select(2, feed(H, 5, "Me scores a critical hit! (40)")), "unpaired")
  eq(done.actors.Me.crits, 0)
end)

case("fights: a finished hit only absorbs a matching notice within its original window", function()
  for _, delay in ipairs({ 1000, 1001 }) do
    local F = fights.new()
    feed(F, 0, "You slash a gnoll for 40 points of damage.")
    fights.finish(F)
    feed(F, delay, "Me scores a critical hit! (40)")
    feed(F, delay + 1, "You crush a gnoll for 40 points of damage.")
    eq(F.current.actors.Me.crits, delay == 1000 and 0 or 1)
  end
  local F = fights.new()
  feed(F, 0, "You slash a gnoll for 40 points of damage.")
  fights.finish(F)
  feed(F, 50, "You crush a gnoll for 40 points of damage.")
  feed(F, 55, "Me scores a critical hit! (40)")
  eq(F.current.actors.Me.crits, 1, "the closer live hit wins")
  eq(F.history[1].actors.Me.crits, 0)
end)

case("fights: crit damage per player and ability, unknown for older saved fights", function()
  local F = fights.new()
  feed(F, 0, "You deliver a critical blast! (300)")
  feed(F, 10, "You hit a gnoll for 300 points of non-melee damage. (Ignite)")
  feed(F, 20, "You hit a gnoll for 100 points of non-melee damage. (Ignite)")
  feed(F, 30, "Me scores a critical hit! (40)")
  feed(F, 40, "You slash a gnoll for 40 points of damage.")
  feed(F, 50, "You slash a gnoll for 20 points of damage.")
  feed(F, 60, "a gnoll has taken 50 damage from your Pyre.")
  feed(F, 70, "Soandso`s warder scores a critical hit! (30)")
  feed(F, 80, "Soandso`s warder bites a gnoll for 30 points of damage.")
  local a = F.current.actors.Me
  eq(a.crit_damage, 340) eq(a.damage, 510)
  local row = fights.ranked(F.current)[1]
  eq(row.name, "Me") eq(row.crit_damage, 340) eq(row.crit_able_damage, 460, "the DoT cannot crit")
  local by = {}
  for _, ab in ipairs(fights.abilities(F.current, "Me")) do by[ab.name] = ab end
  eq(by.Ignite.crit_damage, 300) eq(by.Ignite.crit_pct, 75)
  eq(by.Slash.crit_pct, 40 / 60 * 100)
  eq(by.Pyre.crit_pct, nil, "DoT ticks never report a crit")
  eq(F.current.actors.Soandso.crit_damage, 30, "a pet's crit counts for its owner")
  for _, ab in ipairs(fights.abilities(F.current, "Soandso")) do eq(ab.crit_pct, 100, ab.name) end
  fights.finish(F)
  eq(fights.session(F).actors.Me.crit_damage, 340)

  -- A fight saved before crit damage was kept: zero without crits, unknown with them.
  local function old(crits)
    return { id = 1, total = 100, duration = 10, actors = { Old = { damage = 100, crits = crits, hits = 1,
      melee_hits = 1, abilities = { Hit = { kind = "melee", damage = 100, hits = 1, max = 100 } } } }, mobs = {} }
  end
  local G = fights.new()
  fights.restore(G, { old(1) })
  eq(G.history[1].actors.Old.crit_damage, nil)
  eq(fights.abilities(G.history[1], "Old")[1].crit_pct, nil)
  local merged = fights.session(G)
  eq(merged.actors.Old.crit_damage, nil, "a sum with an unknown part stays unknown")
  feed(G, 100, "You slash a gnoll for 20 points of damage.")
  eq(fights.session(G).actors.Me.crit_damage, 0, "the live fight is known on its own")
  local H = fights.new()
  fights.restore(H, { old(0) })
  eq(H.history[1].actors.Old.crit_damage, 0)
  eq(fights.abilities(H.history[1], "Old")[1].crit_pct, 0)
  local bad = old(1)
  bad.actors.Old.crit_damage = 1.5
  local B = fights.new()
  fights.restore(B, { bad })
  eq(#B.history, 0, "a damaged crit amount rejects the record")
  bad = old(1)
  bad.actors.Old.abilities.Hit.crit_damage = 200
  fights.restore(B, { bad })
  eq(#B.history, 0, "crit damage above the damage rejects the record")

  -- Triune / NMS: a named blast and a critical DoT tick pair with their named hits.
  local N = fights.new()
  feed(N, 0, "You deliver a critical blast! (500) (Lava Bolt)")
  feed(N, 10, "Me hit a gnoll for 500 points of non-melee damage. (Lava Bolt)")
  feed(N, 20, "Your arcane affliction tears through a gnoll with critical force! (60) (Asp)")
  feed(N, 30, "Me hit a gnoll for 60 points of non-melee damage. (Asp)")
  feed(N, 40, "Me hit a gnoll for 30 points of non-melee damage. (Asp)")
  local n = N.current.actors.Me
  eq(n.spell_crits, 2) eq(n.crit_damage, 560)
  local asp
  for _, ab in ipairs(fights.abilities(N.current, "Me")) do if ab.name == "Asp" then asp = ab end end
  eq(asp.crit_pct, 60 / 90 * 100)
end)

case("fights: melee-only accuracy and distinct ability types including resisted casts", function()
  local F = fights.new()
  feed(F, 0, "Your target resisted the Cold spell.")
  feed(F, 5, "You try to hit a gnoll scout, but miss!")
  feed(F, 10, "You slash a gnoll for 120 points of damage.")
  feed(F, 20, "You hit a gnoll for 30 points of non-melee damage. (Slash)")
  feed(F, 30, "A gnoll has taken 20 damage from your Slash.")
  feed(F, 40, "A gnoll was hit by non-melee for 12 points of damage.")
  feed(F, 50, "Soandso hit a gnoll for 12 points of non-melee damage.")
  local rev = F.rev
  feed(F, 60, "You try to hit a gnoll, but miss!")
  feed(F, 70, "Your target resisted the Ice spell.")
  eq(F.rev, rev + 2)
  local rows = fights.ranked(F.current)
  local r = rows[1]
  eq(r.hits, 4) eq(r.melee_hits, 1) eq(r.spell_hits, 1) eq(r.dot_ticks, 1) eq(r.shield_hits, 1)
  eq(r.misses, 1) eq(r.accuracy, 50) eq(r.resists, 2) eq(rows[2].accuracy, nil)
  local abilities = fights.abilities(F.current, "Me")
  eq(#abilities, 6) eq(abilities[1].kind, "melee") eq(abilities[2].kind, "spell") eq(abilities[3].kind, "dot")
  eq(abilities[1].dps, 120)
  eq(abilities[5].name, "Cold") eq(abilities[5].resists, 1) eq(abilities[5].hits, 0)
  eq(abilities[6].name, "Ice") eq(abilities[6].resists, 1) eq(abilities[6].damage, 0)
  fights.finish(F)
  feed(F, 80, "You hit a gnoll for 30 points of non-melee damage. (Slash)")
  feed(F, 90, "Your target resisted the Ice spell.")
  feed(F, 100, "You hit a gnoll for 10 points of non-melee damage. (Ice)")
  local all = fights.abilities(fights.session(F), "Me")
  eq(#all, 6) eq(all[2].damage, 60) eq(all[2].kind, "spell")
  eq(all[5].name, "Ice") eq(all[5].resists, 2) eq(all[5].hits, 1) eq(all[5].damage, 10)
  eq(fights.abilities(F.history[1], "Me")[6].resists, 1, "live rollup leaves history alone")
  local merged = fights.merge(F, fights.finish(F).id)
  eq(fights.abilities(merged, "Me")[5].resists, 2)
  local G = fights.new()
  feed(G, 0, "You try to hit a gnoll, but miss!")
  fights.tick(G, 6001)
  feed(G, 6002, "You slash a gnoll for 2 points of damage.")
  eq(G.current.actors.Me.misses, 0, "an expired opener doesn't follow the next fight")
end)

case("fights: a pair of spell reports counts once, equal real hits count twice", function()
  for _, anonymous_first in ipairs({ true, false }) do
    local F = fights.new()
    local anonymous = "Cold chills you.  You have taken 30 points of damage."
    local named = "A gnoll hit YOU for 30 points of non-melee damage."
    local ok, reason, direction = feed(F, 0, anonymous_first and anonymous or named)
    eq(ok, true) eq(reason, "counted") eq(direction, "incoming")
    eq(feed(F, 20, anonymous_first and named or anonymous), false)
    eq(F.current.actors.Me.taken, 30)
    eq(F.current.mobs["a gnoll"].dealt, 30)
    eq(F.current.mobs["Unknown spell source"], nil)
    feed(F, 1000, anonymous)
    feed(F, 1001, anonymous)
    feed(F, 2000, named)
    eq(F.current.mobs["Unknown spell source"].dealt, 60)
    eq(F.current.taken, 120)
    eq(F.current.total, 0)
  end
end)

case("fights: attack continuity is scoped to engaged mobs and bounded in time", function()
  local F = fights.new()
  feed(F, 0, "You slash a gnoll for 100 points of damage.")
  local ok, reason = feed(F, 5500, "Stranger slashes a gnoll for 220 points of damage.")
  eq(ok, false) eq(reason, "outside") eq(fights.tick(F, 9000), nil)
  eq(F.current.total, 100) eq(F.current.last, 0)
  feed(F, 9100, "You slash a gnoll for 100 points of damage.")
  eq(fights.duration(F.current), 9.1)
  feed(F, 15000, "Stranger slashes a gnoll for 220 points of damage.")
  feed(F, 20000, "Stranger slashes a gnoll for 220 points of damage.")
  check(fights.tick(F, 21100) ~= nil, "bystanders cannot hold a fight open indefinitely")
  feed(F, 22000, "You slash a gnoll for 100 points of damage.")
  feed(F, 27000, "Stranger slashes a gnoll scout for 220 points of damage.")
  check(fights.tick(F, 28000) ~= nil, "unrelated damage cannot extend a fight")
end)

case("fights: a poll of DoT jitter does not split a six-second encounter", function()
  local F = fights.new()
  for t = 0, 30000, 50 do
    if t % 6050 == 0 and t < 24000 then feed(F, t, "A gnoll has taken 100 damage from your Ice.") end
    fights.tick(F, t)
  end
  eq(#F.history, 1) eq(F.history[1].duration, 18.15) eq(F.history[1].total, 400)
  local G = fights.new({ idle_ms = 4000 })
  feed(G, 0, "A gnoll has taken 100 damage from your Ice.")
  check(fights.tick(G, 4000) ~= nil, "respect an explicitly short timeout")
end)

case("fights: unrelated, duplicate and same-name mob deaths", function()
  local F = fights.new()
  feed(F, 0, "You slash a gnoll for 10 points of damage.")
  eq(feed(F, 100, "A gnoll scout has been slain by Stranger!"), false)
  eq(F.current.kills, 0) eq(fights.tick(F, 3000), nil)
  feed(F, 3100, "You have slain a gnoll!")
  eq(feed(F, 3200, "A gnoll has been slain by Me!"), false)
  eq(F.current.kills, 1)
  feed(F, 3400, "You slash a gnoll for 5 points of damage.")
  feed(F, 3500, "You slash a gnoll scout for 10 points of damage.")
  feed(F, 3600, "You have slain a gnoll!")
  eq(F.current.kills, 2) eq(F.current.mobs["a gnoll"].kills, 2)
  eq(F.current.mobs["a gnoll"].ambiguous, true)
  eq(fights.tick(F, 6200), nil, "a kill doesn't close over a live mob")
  feed(F, 6400, "You have slain a gnoll scout!")
  eq(fights.tick(F, 8900).kills, 3)
end)

case("fights: target filter excludes unrelated pulls and untargeted notices", function()
  local F = fights.new()
  local focus = { me = "Me", scope = "raid", target = "a gnoll", classify = ctx.classify }
  local function send(text)
    return fights.event(F, parse.line(text), 0, focus)
  end
  local ok, reason = send("You slash a gnoll scout for 20 points of damage.")
  eq(ok, false) eq(reason, "other_target") eq(F.current, nil)
  eq(send("You have taken 20 points of damage."), false)
  eq(send("Your target resisted the Cold spell."), false)
  eq(send("A gnoll hits YOU for 17 points of damage."), true)
  eq(send("A gnoll scout hits YOU for 5 points of damage."), false)
  eq(send("You slash a gnoll for 30 points of damage."), true)
  eq(send("You have slain a gnoll scout!"), false)
  eq(send("You have slain a gnoll!"), true)
  eq(F.current.target, "a gnoll") eq(F.current.scope, "raid")
  eq(F.current.kills, 1) eq(F.current.total, 30) eq(F.current.taken, 17)
end)

case("fights: a known different spawn cannot end or extend an engagement by name", function()
  local F, id = fights.new(), 501
  local scoped = { me = ctx.me, classify = function(n)
    if n == "a gnoll" then return { name = n, side = "enemy", id = id } end
    return ctx.classify(n)
  end }
  fights.event(F, parse.line("You slash a gnoll for 15 points of damage."), 0, scoped)
  id = 502
  eq(fights.event(F, parse.line("You have slain a gnoll!"), 100, scoped), false)
  fights.event(F, parse.line("Stranger slashes a gnoll for 20 points of damage."), 5100, scoped)
  check(fights.tick(F, 6000) ~= nil)
end)

case("fights: audit categories distinguish ambiguity, unknowns, owners and scope", function()
  local F = fights.new()
  local audit = { me = ctx.me, classify = function(n)
    if n == "Fog" then return { side = "other", reason = "ambiguous" } end
    if n == "Ghost" then return { side = "other", reason = "unknown" } end
    if n == "Pet" then return { side = "other", reason = "unresolved_pet" } end
    return ctx.classify(n)
  end }
  for text, reason in pairs({
    ["Fog hits a gnoll for 10 points of damage."] = "unknown_source",
    ["Ghost hits a gnoll for 10 points of damage."] = "unknown_source",
    ["You hit Fog for 10 points of damage."] = "unknown_target",
    ["You hit Ghost for 10 points of damage."] = "unknown_target",
    ["Pet hits a gnoll for 10 points of damage."] = "unresolved_pet",
    ["Stranger hits a gnoll for 10 points of damage."] = "outside",
    ["Ghost hits a gnoll for 0 points of damage."] = "ignored",
  }) do
    local ok, why = fights.event(F, parse.line(text), 0, audit)
    eq(ok, false) eq(why, reason)
  end
  eq(F.current, nil)
end)

case("fights: this login, saved history and time participating are distinct", function()
  local F = fights.new()
  feed(F, 0, "You slash a gnoll for 10 points of damage.")
  feed(F, 10000, "You slash a gnoll for 10 points of damage.")
  local previous = fights.finish(F)
  local G = fights.new()
  fights.restore(G, { previous })
  eq(fights.session(G, true).count, 0) eq(fights.session(G).total, 20)
  feed(G, 20000, "You slash a gnoll for 120 points of damage.")
  feed(G, 22000, "Soandso hit a gnoll for 100 points of non-melee damage.")
  feed(G, 25000, "Soandso hit a gnoll for 20 points of non-melee damage.")
  feed(G, 30000, "You slash a gnoll for 20 points of damage.")
  local f = fights.finish(G)
  eq(f.login, true)
  local closed = fights.session(G)
  eq(closed, fights.session(G), "reuse immutable completed totals")
  eq(closed.total, 280) eq(closed.duration, 20)
  eq(fights.session(G, true).id, -1) eq(fights.session(G, true).count, 1)
  local r = fights.ranked(closed)[2]
  eq(r.name, "Soandso") eq(r.dps, 6) eq(r.participation_dps, 12) eq(r.active_dps, 40)
  feed(G, 35000, "Soandso hit a gnoll for 60 points of non-melee damage.")
  eq(fights.session(G).total, 340) eq(fights.session(G, true).total, 320)
  eq(fights.session(G).actors.Soandso.abilities.Spells.damage, 180)
  eq(closed.actors.Soandso.abilities.Spells.damage, 120, "live overlays leave the baseline untouched")
  eq(fights.session(G).actors.Soandso.active_seconds, 4)
  eq(fights.session(G).actors.Soandso.participation_seconds, 11)
  fights.finish(G)
  eq(fights.remove(G, f.id), true)
  eq(fights.session(G, true).total, 60)
  fights.configure(G, { max_history = 1 })
  eq(fights.session(G).total, 60)
  fights.clear(G)
  eq(fights.session(G).count, 0)
end)

case("fights: manual merge preserves gaps and overlapping second buckets", function()
  local F = fights.new()
  feed(F, 1000, "You slash a gnoll for 12 points of damage.")
  feed(F, 2250, "You slash a gnoll for 9 points of damage.")
  local older = fights.finish(F)
  feed(F, 10250, "You slash a gnoll for 15 points of damage.")
  feed(F, 12500, "A gnoll hits YOU for 7 points of damage.")
  local newer = fights.finish(F)
  eq(fights.merge(F, older.id), nil)
  local f = fights.merge(F, newer.id)
  eq(f.id, newer.id) eq(f.start, 1000) eq(f.last, 12500) eq(f.duration, 11.5)
  eq(f.actors.Me.first, 1000) eq(f.actors.Me.last, 10250)
  eq(f.total, 36) eq(f.taken, 7) eq(f.timeline[1], 12) eq(f.timeline[10], 15)
  eq(f.timeline[7], 0) eq(f.actors.Me.timeline[10], 15)
  eq(#F.history, 1) eq(fights.session(F).duration, 11.5)
  eq(fights.session(F).actors.Me.melee_hits, 3)
  eq(older.total, 21) eq(newer.total, 15)
  for key, value in pairs({ zone = "elsewhere", scope = "raid", merge_pets = false, target = "a gnoll", login = false }) do
    feed(F, 13000, "You slash a gnoll for 3 points of damage.")
    local next_fight = fights.finish(F)
    next_fight[key] = value
    local merged, reason = fights.merge(F, next_fight.id)
    eq(merged, nil) check(reason ~= nil) eq(#F.history, 2)
    fights.remove(F, next_fight.id)
  end
end)

case("fights: graphs keep the newest seconds of long fights, with synchronized offsets", function()
  local F = fights.new()
  feed(F, 0, "You slash a gnoll for 11 points of damage.")
  feed(F, 899000, "You slash a gnoll for 17 points of damage.")
  feed(F, 941000, "Soandso hit a gnoll for 42 points of non-melee damage.")
  local f = F.current
  check(f.offset > 0) check(#f.timeline <= fights.TIMELINE_MAX)
  eq(f.timeline[900 - f.offset], 17) eq(f.actors.Me.timeline[900 - f.offset], 17)
  eq(f.timeline[942 - f.offset], 42) eq(f.actors.Soandso.timeline[942 - f.offset], 42)
  eq(f.total, 70)
  fights.finish(F)
  feed(F, 946000, "You slash a gnoll for 5 points of damage.")
  local merged = fights.merge(F, fights.finish(F).id)
  eq(merged.total, 75) eq(merged.timeline[947 - merged.offset], 5)
  eq(merged.timeline[942 - merged.offset], 42)
  feed(F, 951000, "You slash a gnoll for 6 points of damage.")
  feed(F, 1851000, "You slash a gnoll for 12 points of damage.")
  local latest = fights.finish(F)
  local long = fights.merge(F, latest.id)
  eq(long.total, 93) eq(long.offset, 951 + latest.offset)
  eq(long.timeline[1852 - long.offset], 12)
  feed(F, 1851750, "You slash a gnoll for 6 points of damage.")
  feed(F, 3852500, "You slash a gnoll for 5 points of damage.")
  local fractional = fights.merge(F, fights.finish(F).id)
  eq(#fractional.timeline, fights.TIMELINE_MAX)
end)

case("fights: old counters migrate and malformed nested records are skipped", function()
  local F = fights.new()
  feed(F, 0, "You slash a gnoll for 12 points of damage.")
  feed(F, 1, "You hit a gnoll for 7 points of non-melee damage.")
  local old = fights.finish(F)
  old.actors.Me.melee_hits, old.actors.Me.spell_hits, old.scope = nil, nil, nil
  local G = fights.new()
  fights.restore(G, {
    { id = 42, actors = { Bad = { abilities = { Bad = false } } }, mobs = {}, total = 50, duration = 1 },
    { id = 43, actors = {}, mobs = { bad = {} }, total = 50, duration = 1 },
    old,
  })
  eq(#G.history, 1) eq(G.history[1].scope, "unknown")
  local r = fights.ranked(fights.session(G))[1]
  eq(r.melee_hits, 1) eq(r.spell_hits, 1) eq(r.accuracy, 100)
end)

case("fights: malformed numeric history cannot break integer reports or exhaust ids", function()
  local function restore(change)
    local F = fights.new()
    feed(F, 0, "You slash a gnoll for 12 points of damage.")
    feed(F, 1500, "You slash a gnoll for 3 points of damage.")
    local f = fights.finish(F)
    change(f, f.actors.Me, f.actors.Me.abilities.Slash, f.mobs["a gnoll"])
    local G = fights.new()
    fights.restore(G, { f })
    return G
  end
  local bad = fights.new()
  fights.restore(bad, { { id = 1, total = 1.5, start = 1, last = 2, actors = {}, mobs = {}, wall = 0 } })
  eq(#bad.history, 0)
  for _, value in ipairs({ 0.5, -1, 0/0, math.huge, math.maxinteger, 1e100 }) do
    local invalid = restore(function(f) f.id = value end)
    eq(invalid.next_id, 1)
    eq(#invalid.history, 0)
    eq(#restore(function(f) f.total = value end).history, 0)
    eq(#restore(function(f) f.taken = value end).history, 0)
    eq(#restore(function(_, a) a.melee_hits = value end).history, 0)
    eq(#restore(function(_, a) a.damage = value end).history, 0)
    eq(#restore(function(_, _, ab) ab.hits = value end).history, 0)
    eq(#restore(function(_, _, ab) ab.resists = value end).history, 0)
    eq(#restore(function(_, _, _, m) m.dealt = value end).history, 0)
    local G = restore(function(f)
      f.extra, f.wall, f.offset, f.timeline = value, value, value, { value }
    end)
    local f = G.history[1]
    eq(f.extra, 0) eq(f.wall, nil) eq(f.offset, 0) eq(#f.timeline, 0)
    eq(f.duration, 1.5, "fractional seconds remain valid")
    eq(string.format("%d", fights.session(G).total), "15")
  end
end)
