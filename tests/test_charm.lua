local charm = require('lib.charm')
local parse = require('lib.parse')
local roster = require('lib.roster')
local fights = require('lib.fights')

-- Synthetic pet window. Duration() is the remaining time in milliseconds, or nil.
local function host(saved, limit)
  local h = { spell = 10, title = "Beguile", left = 60000, reads = 0, now = 0 }
  h.p = { name = "Caster", in_zone = true, spawn_id = 1, pet_id = 7 }
  h.s = { id = 7, name = "#a_gnoll03", npc = true, owner = 1, incarnation = 12 }
  h.all = { [1] = { id = 1, name = "Caster" }, [7] = h.s, [8] = { id = 8, name = "A_wisp01", npc = true } }
  h.mq = { gettime = function() return h.now end, TLO = {
    Pet = {
      ID = function() return h.p.pet_id end,
      Charmed = {
        Spell = { ID = function() return h.spell end, Name = function() return h.title end },
        Duration = function() return h.left end,
      },
    },
    Group = { Members = function() return 0 end },
  } }
  h.hs = {
    spawn = function(id) h.reads = h.reads + 1 return h.all[id] end,
    spawns = function() return h.all end,
  }
  h.c = charm.new(h.mq, h.hs, saved, limit)
  local names = roster.new(h.mq, h.hs)
  h.ctx = { zone = "Test", me = "Caster", scope = "group", classify = function(n) return names:classify(n) end }
  function h.tick(now)
    h.now, h.ctx.wall = now, 1700000000 + now // 1000
    names:tick(now, h.p, "group")
    charm.tick(h.c, now, h.p, h.ctx)
  end
  function h.release(now)
    h.s.owner, h.p.pet_id = 0, 0
    h.tick(now)
  end
  function h.start(now)
    h.s.owner, h.p.pet_id = 1, 7
    h.tick(now)
  end
  function h.line(f, now, line)
    local ev = assert(parse.line(line))
    local ok, _, direction = fights.event(f, ev, now, h.ctx)
    charm.event(h.c, ev, now, h.ctx, ok, direction)
  end
  return h
end

case("charm: require a local NPC and a visible charm effect to start", function()
  local h = host()
  h.spell = nil
  h.tick(0)
  eq(charm.current(h.c, 0), nil, "summoned pet")
  h.spell, h.s.owner = 10, 9
  h.tick(300)
  eq(charm.current(h.c, 300), nil, "someone else's pet")
  h.s.owner, h.mq.TLO.Pet = 1, nil
  h.tick(600)
  eq(charm.current(h.c, 600), nil, "unavailable pet TLO")
  eq(h.c.dirty, false)
  h.p.pet_id, h.reads = 0, 0
  h.tick(1000)
  eq(h.reads, 0, "no spawn reads without a pet")
end)

case("charm: sampled duration, intermittent buff visibility, break between pulses", function()
  local h = host()
  h.tick(0)
  local current = charm.current(h.c, 0)
  eq(current.name, "a gnoll")
  eq(current.spell, "Beguile")
  eq(current.remaining, 60)
  h.tick(50)
  eq(h.reads, 1)
  h.left = 54000
  h.tick(6000)
  eq(charm.current(h.c, 6000).remaining, 54)
  h.left, h.spell = nil, nil
  h.tick(8000)
  eq(charm.current(h.c, 8000).remaining, nil)
  eq(charm.current(h.c, 8000).duration, 8)
  eq(#charm.save(h.c).history, 0, "never restore a live timer")
  h.release(8050)
  eq(charm.current(h.c, 8050), nil)
  local s = charm.summary(h.c, 10050)
  eq(s.breaks, 1)
  eq(s.history[1].reason, "break")
  eq(s.history[1].duration, 8.05)
  eq(s.history[1].remaining, nil)
  eq(s.gap, 2)
  eq(h.c.dirty, true)
end)

case("charm: local damage survives fight boundaries, honors capture and ignores crit notices", function()
  local h, f = host(), fights.new()
  h.tick(0)
  h.line(f, 0, "a gnoll scores a critical hit! (50)")
  h.line(f, 100, "a gnoll bites A wisp for 50 points of damage.")
  h.line(f, 500, "A wisp hits a gnoll for 15 points of damage.")
  h.line(f, 600, "You hit A wisp for 40 points of damage.")
  fights.finish(f)
  h.tick(12000)
  h.line(f, 12100, "a gnoll (Owner: Caster) hit A wisp for 100 points of non-melee damage. (Shock)")
  h.ctx.target = "Different enemy"
  h.line(f, 12400, "a gnoll hits A wisp for 5 points of damage.")
  h.ctx.target = nil
  local a = charm.current(h.c, 15000)
  eq(a.damage, 150)
  eq(a.taken, 15)
  eq(a.dps, 10)
  eq(a.duration, 15)
  h.release(15000)
  local summary = charm.summary(h.c, 16000)
  eq(summary.damage, 150)
  eq(summary.taken, 15)
  eq(summary.dps, 10)
end)

case("charm: identical NPC names do not grant pet credit when the roster is ambiguous", function()
  local h, f = host(), fights.new()
  h.all[9] = { id = 9, name = "a_gnoll02", npc = true }
  h.tick(0)
  h.line(f, 0, "a gnoll hits A wisp for 30 points of damage.")
  h.line(f, 100, "a gnoll has been slain by A wisp!")
  eq(charm.current(h.c, 200).damage, 0)
  eq(#h.c.history, 0)
end)

case("charm: distinguish corpse, late death, ID reuse, focus change and zoning", function()
  local h = host()
  h.tick(0)
  h.s.corpse = true
  h.tick(1000)
  eq(h.c.history[1].reason, "death")
  h.s.corpse = false
  h.start(2000)
  h.all[7], h.p.pet_id = nil, 0
  h.tick(2100)
  eq(h.c.history[1].reason, "unknown")
  h.line(fights.new(), 2150, "a gnoll has been slain by A wisp!")
  eq(h.c.history[1].reason, "death", "pet disappeared just before chat")
  h.all[7] = h.s
  h.start(3000)
  h.s.incarnation = 13
  h.release(4000)
  eq(h.c.history[1].reason, "unknown", "same name, different incarnation")
  h.start(5000)
  h.p.pet_id = 0
  h.tick(5500)
  eq(h.c.history[1].reason, "unknown", "owned but no longer focused")
  h.start(6500)
  h.p.in_zone = false
  h.tick(7000)
  eq(h.c.history[1].reason, "zone")
  eq(charm.summary(h.c, 7500).breaks, 0)
  eq(charm.summary(h.c, 7500).gap, nil)
end)

case("charm: death chat before a stale pet update closes the charm only once", function()
  local h, f = host(), fights.new()
  h.tick(0)
  h.line(f, 900, "a gnoll has been slain by A wisp!")
  h.tick(1000)
  h.tick(1500)
  check(not h.c.active, "the stale charm buff must not restart the timer")
  h.s.corpse = true
  h.tick(2000)
  eq(#h.c.history, 1)
  eq(h.c.history[1].reason, "death")
  eq(h.c.history[1].duration, 0.9)
  h.s.corpse = false
  h.s.incarnation = 13
  h.start(3000)
  eq(h.c.active.downtime, 2.1, "the gap starts at the first death")
end)

case("charm: a new incarnation or zone can reuse an ID immediately after death", function()
  for _, zone in ipairs({ false, true }) do
    local h = host()
    h.tick(0)
    h.line(fights.new(), 900, "a gnoll has been slain by A wisp!")
    if zone then charm.finish(h.c, 950, "zone") else h.s.incarnation = 13 end
    h.tick(1000)
    check(h.c.active ~= nil)
    eq(h.c.active.incarnation, h.s.incarnation)
  end
end)

case("charm: include the final combat batch if the pet vanished before its death line", function()
  for _, corpse in ipairs({ false, true }) do
    local h, f = host(), fights.new()
    h.tick(0)
    h.line(f, 10, "a gnoll bites A wisp for 20 points of damage.")
    h.p.pet_id = 0
    if corpse then h.s.corpse = true else h.all[7] = nil end
    h.tick(2000)
    h.line(f, 2000, "a gnoll bites A wisp for 10 points of damage.")
    h.line(f, 2000, "A wisp hits a gnoll for 75 points of damage.")
    h.line(f, 2000, "a gnoll has been slain by A wisp!")
    local row = h.c.history[1]
    eq(row.reason, "death") eq(row.damage, 30) eq(row.dps, 15)
    eq(row.taken, f.current.taken) eq(row.taken, 75)
    h.line(f, 2000, "A wisp hits a gnoll for 10 points of damage.")
    eq(row.taken, 75, "no pet credit after the death line")
    eq(charm.save(h.c).history[1].taken, 75)
  end
end)

case("charm: only the disappearance batch can finish a prior pet's damage", function()
  local h, f = host(), fights.new()
  h.tick(0)
  h.all[7], h.p.pet_id = nil, 0
  h.tick(100)
  h.tick(150)
  h.line(f, 150, "a gnoll (Owner: Caster) hit A wisp for 90 points of non-melee damage. (Shock)")
  eq(h.c.history[1].damage, 0)
end)

case("charm: time statistics per NPC and spell, gaps exclude reloads and zoning", function()
  local h = host()
  h.tick(0)
  h.release(4000)
  h.start(7000)
  h.release(15000)
  h.start(18000)
  h.spell, h.title = 11, "Charm"
  h.tick(21000)
  eq(h.c.history[1].reason, "refresh")
  h.release(26000)
  local s = charm.summary(h.c, 27000)
  eq(s.count, 4)
  eq(s.uptime, 20)
  eq(s.downtime, 6)
  eq(s.breaks, 3)
  eq(s.average, 5)
  eq(s.shortest, 3)
  eq(s.longest, 8)
  eq(#s.groups, 2)
  eq(s.groups[1].spell, "Charm")
  eq(s.groups[2].spell, "Beguile")
  eq(s.groups[2].count, 3)
  eq(s.groups[2].breaks, 2)
  eq(s.groups[2].uptime, 15)
  charm.finish(h.c, 28000, "zone")
  h.start(30000)
  eq(charm.current(h.c, 31000).downtime, 0)
  charm.finish(h.c, 31000, "logout")
  eq(h.c.history[1].reason, "logout")
  local data = charm.save(h.c)
  local restored = host(data, 3)
  eq(#restored.c.history, 3)
  eq(restored.c.history[1].wall, 1700000030)
  eq(restored.c.history[1].id, nil)
  eq(restored.c.dirty, false)
  restored.tick(0)
  eq(charm.current(restored.c, 0).downtime, 0)
  restored.release(2000)
  eq(#restored.c.history, 3)
  charm.configure(restored.c, 1)
  eq(#restored.c.history, 1)
  eq(#data.history, 5, "saved rows independent of live state")
  charm.clear(restored.c)
  eq(#restored.c.history, 0)
  eq(charm.summary(restored.c, 5000).gap, nil)
  eq(charm.summary(restored.c, 5000).dps, 0)
end)

case("charm: invalid history cannot create timers or poison totals", function()
  local h = host({ history = {
    false, {}, { reason = "active", name = "Rat", spell = "Charm" },
    { reason = "unknown", name = "Rat", spell = "Charm", damage = math.huge, duration = -1, taken = "abc" },
  } })
  local s = charm.summary(h.c, 0)
  eq(s.count, 1)
  eq(s.uptime, 0)
  eq(s.damage, 0)
  eq(s.taken, 0)
  eq(s.current, nil)
end)
