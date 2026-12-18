local support = require('lib.support')

local function spell(id)
  if id == 1 then return { name = "Dispel", effects = { { effect = 27 }, { effect = 27 } } } end
  if id == 2 then return { name = "Resurrection", effects = { { effect = 81 } } } end
  if id == 3 then return { name = "Different effect", effects = { { effect = 155 } } } end
  if id == 4 then return { name = "Purify", effects = { { effect = 291 } } } end
  if id == 5 then return { name = "Remove", effects = { { effect = 154 }, { effect = 209 } } } end
end

local function fixture()
  local h = { c = support.new(), reads = 0, p = {
    name = "Cleric", spawn_id = 4, zone_id = 3, cur_mana = 900, max_mana = 1000, cur_hp = 200, casting_spell_id = 0xffffffff,
  } }
  h.f = { me = "Cleric", actors = { Cleric = { damage = 600, healing = 960 }, Other = { damage = 3000 } } }
  h.hs = { spell = function(id) h.reads = h.reads + 1 return spell(id) end }
  function h.tick(now, mana, id)
    h.p.cur_mana, h.p.casting_spell_id = mana, id or 0xffffffff
    return support.tick(h.c, now, h.p, h.hs, h.f)
  end
  return h
end

case("support: one notice per cured effect, independent of cast observations", function()
  local h = fixture()
  eq(support.line(h.c, "You have cured your target of Toxin!", h.f), true)
  eq(support.line(h.c, "[11:54:08] You have cured your target of Plague II!", h.f), true)
  eq(support.line(h.c, "You have cured your target of Deadly Curse!"), true)
  eq(support.line(h.c, "You have cured your target of !", h.f), false)
  eq(support.line(h.c, "Others say, 'You have cured your target of Toxin!'", h.f), false)
  eq(support.line(h.c, "You have cured your target of Toxin! '", h.f), false)
  eq(support.summary(h.c).cures, 3)
  eq(support.summary(h.c, h.f).cures, 2)
  eq(support.summary(h.c, {}).cures, 0, "legacy fight does not inherit today's notices")
  eq(support.summary(h.c, h.f).dispel_starts, 0)
end)

case("support: shown, hidden and AA-only resurrection XP belong to the receiving player", function()
  local h = fixture()
  eq(support.line(h.c, "You regain some experience from resurrection.", h.f), true)
  eq(support.line(h.c, "You regain (200) experience from resurrection. ", h.f), true)
  eq(support.line(h.c, "You regain (400) experience from resurrection. (0.120%)", h.f), true)
  eq(support.line(h.c, "You regain (350) (20) experience from resurrection. (0.125%, 1.000%AA)", h.f), true)
  eq(support.line(h.c, "You regain (20) AA experience from resurrection. (1.000%AA)", h.f), true)
  eq(support.line(h.c, "You regain a lot experience from resurrection.", h.f), false)
  eq(support.line(h.c, "You regain (22) experience from resurrection. extra", h.f), false)
  eq(support.line(h.c, "You regain your concentration and continue your casting.", h.f), false)
  local s = support.summary(h.c)
  eq(s.rez_regains, 5)
  eq(s.rez_values, 3)
  eq(s.rez_xp, 950)
  eq(s.rez_starts, 0, "no inference of a cast from XP")
end)

case("support: starts are sampled once per transition, never counted from a spell name", function()
  local h = fixture()
  eq(h.tick(0, 900, 1), false, "no inferred start when loading mid-cast")
  eq(h.tick(100, 900), false)
  eq(h.tick(200, 900, 1), true)
  eq(h.tick(300, 900, 1), false)
  eq(h.reads, 1, "one spell lookup per observed start")
  h.tick(400, 900)
  h.tick(500, 900, 1)
  h.tick(600, 900, 2)
  h.tick(700, 900, 3)
  h.tick(800, 900, 4)
  h.tick(900, 900, 5)
  h.tick(1000, 900, 6)
  local s = support.summary(h.c, h.f)
  eq(s.rez_starts, 1)
  eq(s.rez_regains, 0)
  eq(s.dispel_starts, 4, "several dispel slots still count as one cast")
  eq(#s.attempts, 4)
  eq(s.attempts[1].kind, "dispel")
  eq(s.attempts[1].name, "Dispel")
  eq(s.attempts[1].count, 2)
  h.f, h.hs.spell = nil, nil
  eq(h.tick(1100, 900, 2), false, "missing client spell data")
  h.hs.spell = spell
  h.tick(1200, 900)
  h.tick(1300, 900, 2)
  eq(support.summary(h.c).rez_starts, 2, "out-of-combat casts count for login only")
end)

case("support: only observed mana declines within the fight, with local credited output", function()
  local h = fixture()
  h.tick(0, 900)
  eq(support.summary(h.c, h.f).damage_per_mana, nil)
  h.tick(50, 800)
  h.tick(100, 840)
  h.tick(150, 820)
  local s = support.summary(h.c, h.f)
  eq(s.mana_drop, 120)
  eq(s.damage_per_mana, 5)
  eq(s.healing_per_mana, 8)
  eq(support.summary(h.c).healing_per_mana, nil, "unscoped login measurements have no output numerator")
  h.p.max_mana = 950
  h.tick(200, 700)
  h.p.cur_hp = 0
  h.tick(250, 0)
  h.p.cur_hp = 100
  h.tick(300, 600)
  h.tick(350, nil)
  h.tick(400, 400)
  h.p.zone_id = 8
  h.tick(450, 300)
  h.p.spawn_id = 9
  h.tick(500, 250)
  support.reset(h.c)
  h.tick(550, 200)
  eq(support.summary(h.c).mana_drop, 120, "no discontinuities billed to character")
  h.f = {}
  h.tick(600, 150)
  eq(support.summary(h.c, h.f).mana_drop, 0)
  eq(support.summary(h.c).mana_drop, 170)
end)

case("support: rollups copy live branches, exclude older fights with no mana observations", function()
  local h = fixture()
  h.tick(0, 900)
  h.tick(10, 800, 1)
  local base = {}
  support.rollup(base, {}, false)
  support.rollup(base, h.f, false)
  local newer = fixture()
  newer.f.actors.Cleric.damage = 300
  newer.tick(0, 900)
  newer.tick(10, 700, 1)
  local combined = { support = base.support }
  support.rollup(combined, newer.f, true)
  local s = support.summary(h.c, combined)
  eq(s.damage_per_mana, 3)
  eq(s.healing_per_mana, 6.4)
  eq(s.mana_drop, 300)
  eq(s.attempts[1].count, 2)
  eq(support.summary(h.c, base).mana_drop, 100)
  eq(support.summary(h.c, base).attempts[1].count, 1)
  eq(support.valid(base), true)
  eq(support.valid(combined), true)
end)

case("support: bounded spell detail and saved data validation", function()
  local h = fixture()
  h.hs.spell = function(id) return { name = "Spell " .. id, effects = { { effect = 81 } } } end
  h.tick(0, 900)
  for i = 1, 70 do h.tick(50 * i, 900, i) end
  eq(#h.f.support.attempts, 64)
  eq(h.f.support.rez_starts, 70)
  eq(support.valid(h.f), true)
  eq(support.valid({}), true)
  eq(support.valid({ support = 2 }), false)
  h.f.support.mana_drop = math.huge
  eq(support.valid(h.f), false)
  h.f.support.mana_drop, h.f.support.attempts[1].count = 0, 100
  eq(support.valid(h.f), false)
end)

case("support: fight sessions, merge and saved history retain the same observations", function()
  local fights, history = require('lib.fights'), require('lib.history')
  local h, F = fixture(), fights.new()
  local ctx = { me = "Cleric", wall = 2000, zone = "Test", classify = function(name)
    return { name = name, side = name == "Cleric" and "me" or "enemy" }
  end }
  local ev = { kind = "spell", amount = 200, src = "Cleric", dst = "a wisp", ability = "Smite" }
  for i = 1, 2 do
    local now = i * 2000
    fights.event(F, ev, now, ctx)
    h.f = F.current
    h.tick(now, 900)
    h.tick(now + 200, 850, 1)
    support.line(h.c, "You have cured your target of Miasma!", h.f)
    local live = support.summary(h.c, fights.session(F, true))
    eq(live.cures, i)
    eq(live.damage_per_mana, 4)
    eq(live.attempts[1].count, i)
    fights.finish(F)
  end
  check(fights.merge(F, F.history[1].id))
  local saved
  eq(history.save(F, function(data) saved = data end), 1)
  local restored = fights.new()
  history.restore(restored, saved)
  eq(#restored.history, 1)
  local r = support.summary(h.c, fights.session(restored))
  eq(r.damage_per_mana, 4)
  eq(r.dispel_starts, 2)
  eq(r.attempts[1].count, 2)
  eq(r.cures, 2)
  eq(r.mana_drop, 100)
end)
