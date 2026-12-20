-- Exercise the actual Modern window with a small mock of the HUD and script bridge.
-- To print script-only warmed callback costs as well, run lua tests/run.lua --bench-ui.
local root = arg[0]:match("^(.*)/tests/run%.lua$") or "."

local function fixture()
  local clock, click, hover, item, x, y, render = 0
  local seen, color = {}, { 1, 1, 1, 1 }
  local function noop() end
  local function hit(id, x0, y0, x1, y1)
    assert(x1 > x0 and y1 > y0, "invalid hit area " .. id)
    seen[id], item = true, id
    if click == id then click = nil return true end
  end
  local function measure(text) return #text * 6, 14 end
  local theme = {
    color = setmetatable({}, { __index = function() return color end }), font = {},
    TextSize = measure, Thousands = tostring, Hit = hit,
    Text = function(_, _, text) seen[text] = true return measure(text) end,
    Fit = function(text, width) assert(width > 0, "negative space for " .. text) return text end,
    Button = function(id, x0, y0, x1, y1, _, label, opts)
      seen[label] = true
      return hit(id, x0, y0, x1, y1) and (not opts or opts.enabled ~= false)
    end,
  }
  local hud = {
    T = theme,
    Window = function(_, title, opts, body)
      if opts.shown() then
        seen[title] = true
        local w, h = opts.size(1)
        body(0, 0, w, h, 1)
      end
    end,
    Dialog = function(_, title, opts, body)
      if opts.shown then
        seen[title] = true
        body(0, 0, opts.resizable[1] - 20, opts.resizable[2] - 48, 1)
      end
    end,
  }
  local ui = {
    window = function(_, fn) render = fn end,
    GetTime = function() return clock end, GetWindowPos = function() return 0, 0 end,
    GetCursorScreenPos = function() return x, y end, SetCursorScreenPos = function(a, b) x, y = a, b end,
    IsItemHovered = function() return item == hover end, IsMouseHoveringRect = noop, IsItemActive = noop,
    SetTooltip = function(text) seen.tip = text end, WindowFlags = {},
    BeginChild = function(id, w, h) assert(w > 0 and h > 0, "invalid child size " .. id) end, EndChild = noop,
    DrawRect = noop, DrawRectFilled = noop, DrawRectGradient = noop, DrawCircle = noop, DrawLine = noop,
    DrawCircleFilled = noop, PushClipRect = noop, PopClipRect = noop, Dummy = noop, SetNextItemWidth = noop,
    PushTextWrapPos = noop, PopTextWrapPos = noop, TextColored = noop, Checkbox = noop, SliderInt = noop,
  }
  local row = { name = "Mage", class = 13, damage = 100, value = 100, pct = 100, dps = 1, max = 100,
    hits = 1, melee_hits = 0, spell_hits = 1, active_dps = 100, participation_dps = 2, crits = 1, spell_crits = 1,
    crit_damage = 100, crit_able_damage = 100 }
  local function head(id, login)
    return { id = id, login = login, name = "Monster", scope = "group", total = 100, dps = 1, duration = 100,
      when = "12:34", ago = "just now", zone = "Arena", taken = 180, my_damage = 100, my_dps = 1, offset = 60,
      healing = 240, my_healing = 240, my_received = 0, my_taken = 0, deaths = 2 }
  end
  local list = { head(3, true), head(2, true), head(1, false) }
  local data = {
    open = false, details_open = false, settings_request = 0, list_rev = 1, epoch = "one", me = "Mage",
    rows = { row }, fight = list[1], scope = "group", target = "", saved = 3,
    settings = { who = "group", view = "fight", rows = 6, history = 40, idle = 8, merge_pets = true,
      metric = "damage", recap_seconds = 15, charm_timer = false },
    rates = { since = "12:00", seconds = 1, plat = 0, loots = 0, aa = 0 },
  }
  local timeline, series = {}, {}
  for i = 1, 900 do timeline[i] = i end
  for i = 1, 5 do series[i] = { name = "Actor" .. i, timeline = timeline } end
  local calls = { state = 0, fight = 0, diagnostics = 0, spells = 0, targets = 0, recaps = 0, charm = 0 }
  local function heal(name)
    return { name = name, value = 240, pct = 100, hps = 2.4, active_hps = 24, hits = 3, avg = 80, max = 110,
      max_ability = "Test heal", crits = 1, hot_ticks = 2, other_amount = 160, hot_amount = 80, crit_amount = 120 }
  end
  data.healing, data.received = { heal("Healer") }, { heal("Tank") }
  data.taken = { { name = "Tank", class = 1, taken = 180, value = 180, dps = 0, pct = 100 } }
  data.deaths = {
    { victim = "Mage", killer = "Goblin", age = 41, fight = 3, seconds = 15, damage = 180, healing = 120, last_heal = 2.5,
      events = {
        { ago = 5, kind = "hp", hp = 70 }, { ago = 4.8, kind = "gain", ability = "Barrier" },
        { ago = 3, kind = "hp", hp = 30 }, { ago = 2.5, kind = "heal", src = "Healer", ability = "Mend", amount = 120 },
        { ago = 1, kind = "fade", ability = "Guard" },
        { ago = 0.2, kind = "hit", src = "Goblin", ability = "Slash", amount = 180 },
      } },
    { victim = "Tank", age = 10, fight = 3, seconds = 15, damage = 10, healing = 0, truncated = true, events = {} },
  }
  data.charmSummary = { count = 1, breaks = 1, average = 20, shortest = 20, longest = 20, uptime = 20, downtime = 5,
    damage = 100, taken = 25, dps = 5,
    history = { { name = "Wolf", spell = "Charm", zone = "Arena", damage = 100, taken = 25, dps = 5,
      downtime = 5, duration = 20, reason = "break" } },
    groups = { { name = "Wolf", spell = "Charm", count = 1, breaks = 1, average = 20, shortest = 20, longest = 20,
      damage = 100, taken = 25, dps = 5, downtime = 5 } } }
  local plugin = {
    visible = function() return data.open or data.details_open or (data.settings.charm_timer and data.charm ~= nil) end,
    state = function() calls.state = calls.state + 1 return data end,
    list = function() return { table.unpack(list) } end, -- the real bridge returns a snapshot
    fight = function(id, metric)
      calls.id, calls.fight, calls.metric = id, calls.fight + 1, metric
      local hd = head(id, true)
      hd.graph_omitted = list[1].graph_omitted
      if id == 1 then hd.healing = nil end
      if id == 0 then hd.healing_partial = true end
      return { head = hd, damage = { row }, taken = data.taken, healing = data.healing, received = data.received,
        tanks = { { name = "Tank", taken = 180, hits = 2, melee_hits = 2, misses = 1, max = 100, spike = 180,
          avoided = 100 / 3 }, { name = "Pet", taken = 0, hits = 0, melee_hits = 0, misses = 2, max = 0,
          spike = 0, avoided = 100 } },
        effects = { { name = "Grasp", kind = "Root", target = "Goblin", seconds = 10, observed = 40, pct = 25 } },
        mobs = { { name = "Goblin", taken = 100, dealt = 180 } }, timeline = hd.graph_omitted and {} or timeline,
        series = series }
    end,
    heal_spells = function(id, name, by)
      calls.spells, calls.by, calls.name, calls.healId = calls.spells + 1, by, name, id
      return { heal("Test heal") }
    end,
    mob_attacks = function(id, name)
      calls.attacksId, calls.attacksMob = id, name
      return { rows = {
        { name = "Hit", kind = "melee", damage = 150, hits = 3, max = 60, avoided = 5, pct = 150 / 180 * 100,
          avg = 50, avoid_pct = 62.5 },
        { name = "Venom", kind = "dot", damage = 30, hits = 2, max = 15, avoided = 0, pct = 30 / 180 * 100, avg = 15 },
      }, results = { { name = "miss", count = 3 }, { name = "rune", count = 2 } } }
    end,
    heal_targets = function(id, name, by)
      calls.targets, calls.by, calls.name, calls.healId = calls.targets + 1, by, name, id
      return by == "received" and data.healing or data.received
    end,
    recaps = function(id)
      calls.recaps = calls.recaps + 1
      return id == 1 and {} or data.deaths
    end,
    charm = function()
      calls.charm = calls.charm + 1
      data.charmSummary.current = data.charm
      return data.charmSummary
    end,
    support = function(id)
      calls.supportId = id
      return { cures = 2, rez_regains = 1, rez_values = 0, rez_xp = 0, dispel_starts = 3, rez_starts = 1,
        mana_drop = 20, damage_per_mana = id and 5, healing_per_mana = id and 12,
        attempts = { { name = "Dispel", kind = "dispel", count = 3 } } }
    end,
    abilities = function()
      return { { name = "Spells", kind = "spell", damage = 100, dps = 1, hits = 1, avg = 100, max = 100, pct = 100,
        crit_damage = 100, crit_pct = 100, resists = 2 }, { name = "Pyre", kind = "dot", damage = 50, dps = 1, hits = 1, avg = 50,
        max = 50, pct = 50 } }
    end,
    set = function(k, v) data.settings[k] = v end,
    command = function(action, id, index, victim, fight, age)
      calls.action, calls.arg = action, id
      calls.index, calls.victim, calls.fightId, calls.age = index, victim, fight, age
      if action == "details" then data.details_open = not data.details_open end
      if action == "settings" then data.details_open = true end
      return true
    end,
    diagnostics = function()
      calls.diagnostics = calls.diagnostics + 1
      return { { name = "Outside scope", count = 1, damage = 45 } }
    end,
  }
  local env = setmetatable({
    ui = ui, dofile = function() return hud end,
    hs = { Plugin = function() return plugin end, InGame = function() return true end },
  }, { __index = _G })
  assert(loadfile(root .. "/dpsmeter/ui/modern/dpsmeter.lua", "t", env))()
  local function draw(id, over, dt)
    clock, click, hover, seen = clock + (dt or 0.3), id, over, {}
    render()
    assert(not click, "control unavailable " .. tostring(click))
    return seen
  end
  return data, calls, draw, render, list, head
end

case("Modern settings are reachable directly, through Details and by command", function()
  local st, calls, draw = fixture()
  draw()
  eq(calls.state, 0, "hidden windows skip state")
  st.open = true
  draw("##dpssettings")
  local page = draw()
  check(page.Settings and page["Who counts"] and page["Focus target"] and page["Fights kept"])
  draw("##dpswhoraid")
  eq(st.settings.who, "raid")
  check(draw()["No raid roster available. Counting your group."], "show effective fallback")
  draw("##dpsfocus")
  eq(calls.action, "focus")
  st.target = "Monster"
  draw("##dpsunfocus")
  eq(calls.action, "unfocus")
  draw("##dpsmodelogin")
  eq(st.settings.view, "login")
  draw("##dpsback")
  check(draw("##dpsopts")["Who counts"])
  draw("##dpsback")
  st.open, st.settings_request = false, 1
  check(draw()["Who counts"], "settings request works with meter closed")
  draw("##dpsback")
  check(not draw()["Who counts"], "command is consumed once")
  check(draw("##dpsdiag")["Outside scope"], "diagnostics are visible")
  eq(calls.diagnostics, 1)
  st.details_open = false
  draw()
  st.details_open, st.settings_request = true, 2
  check(draw()["Who counts"], "settings command reopens hidden details")
end)

case("Modern compact selection follows a new pull before the next list refresh", function()
  local st, calls, draw, _, list, head = fixture()
  st.open, st.details_open = true, true
  draw()
  eq(calls.id, 3)
  table.insert(list, 1, head(4, true))
  st.fight, st.list_rev = list[1], st.list_rev + 1
  draw("##dpsrow1", nil, 0.12)
  eq(calls.id, 4)
  draw()
  eq(calls.id, 4)
end)

case("Modern meter and Details use the selected range, actor and fight", function()
  local st, calls, draw, render = fixture()
  st.open, st.details_open = true, true
  local page = draw(nil, "##dpsdoner1")
  check(page["Unknown direct / proc"] and page["DPS FROM 1:00"], "unknown spell and graph offset")
  check(page.tip and page.tip:find("1 spell crit") and not page.tip:find("100.0%%"), "no false melee accuracy")
  check(page["CRIT DAMAGE"] and page["CRIT RATE"] and page["AVG CRIT"], "crit tiles for the chosen player")
  check(page["100.0% of damage"] and page["1 of 1 hits"] and page["Critical 100"], "crit share, rate and split")
  check(page["CRIT %"] and page["100%"] and page["-"], "crit column, and a dash for a DoT")
  render()
  eq(calls.fight, 1, "unchanged fight stays cached")
  eq(calls.state, 1, "no repeated full state read on a warm draw")
  draw("##dpsmerge")
  check(calls.action ~= "merge", "merge needs confirmation")
  draw("##dpsmerge")
  eq(calls.action, "merge")
  eq(calls.arg, 3)
  local login = draw("##dpsfight-1")
  eq(calls.id, -1)
  check(login["##dpssg2"] and not login["##dpssg1"], "login excludes earlier fights")
  draw("##dpsexport")
  eq(calls.action, "export")
  eq(calls.arg, -1)
  check(draw("##dpsfight0")["##dpssg1"], "history includes earlier fights")
  draw("##dpsreport")
  eq(calls.action, "report")
  eq(calls.arg, 0)
  draw("##dpstabtaken")
  draw("##dpstabmobs")
  draw("##dpsviewlogin")
  eq(st.settings.view, "login")
  draw("##dpsviewsession")
  eq(st.settings.view, "session")
  draw("##dpsrow1")
  eq(calls.id, 3)
  local count = calls.fight
  st.epoch = "two"
  draw()
  eq(calls.fight, count + 1, "same-id fight is reloaded when script changes")
  st.fight.graph_omitted = true
  st.list_rev = st.list_rev + 1
  check(draw()["Graph omitted to fit saved history"], "explain missing graph data")
  draw("##dpstabdone") -- the abilities sit on the Damage done tab
  check(draw(nil, "##dpsabr1").tip:find("100%% of this damage was critical"), "ability tooltip")
  check(draw(nil, "##dpsabr2").tip:find("no crits for this kind"), "DoT tooltip")
end)

local function contains(page, part)
  for text in pairs(page) do
    if type(text) == "string" and text:find(part, 1, true) then return true end
  end
end

case("Modern meter switches datasets, links healing details and keeps received heals distinct", function()
  local st, calls, draw, render = fixture()
  st.open = true
  draw("##dpsmetrichealing")
  eq(st.settings.metric, "healing")
  st.rows = st.healing
  local page = draw("##dpsrow1", "##dpsrow1")
  check(page.HPS and page.tip:find("2 HoT ticks"), "compact heal tooltip")
  check(page.tip:find("Direct or unspecified 160") and page.tip:find("HoT 80") and page.tip:find("Critical healing 120"))
  page = draw()
  check(page["Combat Meter"] and page["HPS FROM 1:00"] and page["Test heal"], "healing graph and spell")
  eq(calls.metric, "healing")
  eq(calls.by, "healing")
  eq(calls.name, "Healer")
  eq(calls.healId, 3)
  render()
  eq(calls.spells, 1, "cache spell breakdown")
  page = draw("##dpshealbytargets")
  check(page.Tank and page.RECIPIENT, "heal recipient")
  page = draw("##dpstabreceived")
  eq(calls.metric, "received")
  eq(calls.name, "Tank")
  eq(calls.by, "received")
  check(page.Healer and page.HEALER and page["YOUR HPS"], "healers of selected player")
  draw("##dpsmetricreceived")
  st.rows = st.received
  draw("##dpsrow1")
  eq(st.settings.metric, "received")
  page = draw("##dpsfight0")
  check(contains(page, "Partial healing data") and page["HPS PER FIGHT"], "mixed history warning and graph")
  page = draw("##dpsfight1")
  check(contains(page, "Healing was not recorded") and not page["TOTAL HPS"], "unrecorded heals are unknown")
  draw("##dpsmetrictaken")
  st.rows = st.taken
  page = draw("##dpsrow1", "##dpsrow1")
  check(page.DTPS and page.tip:find("1.8 DTPS"), "incoming rate uses damage taken")
  eq(calls.metric, "taken")
  check(page["ALL ATTACKERS"] and page["DTPS FROM 1:00"], "incoming graph and attackers")
  page = draw("##dpstankviewdefense", "##dpsdefenser1")
  check(page["3S PEAK"] and page["33%"] and page.Pet and page["100%"], "separate tank and missed-only pet")
  check(page.tip:find("Largest hit  100"), "defensive statistics for actual victim")
  page = draw("##dpstankviewmobs", "##dpsattacksr1")
  eq(calls.attacksMob, "Goblin", "the first attacker is chosen")
  check(page.ATTACKER and page["AVOID %"] and page.Hit and page.Venom, "attacks by type")
  check(page.Melee and page.DoT and page["62%"] and page["Miss 3"] and page["Rune 2"], "kinds, avoid share and results")
  check(contains(page, "5 avoided (62% of melee)"), "avoided melee in the header")
  check(page.tip:find("150 damage in 3 hits") and page.tip:find("Avoided  5"), "attack tooltip")
  check(not contains(page, "Prevented") and not contains(page, "mitigated"), "counts only, no estimate")
  draw("##dpsmetricdamage")
  eq(st.settings.metric, "damage")
end)

case("Modern death recap selection, timeline and local summary stay aligned as deaths arrive", function()
  local st, calls, draw, render = fixture()
  st.details_open = true
  st.metric_serial, st.metric_request = 1, "deaths"
  local page = draw()
  eq(calls.id, 0, "death command opens all retained fights")
  check(page["Death Recap"] and page["OBSERVED HP"] and page["Last sample 30%"])
  check(page["-2.5 s"] and page.Heal and page.Hit and page.Faded and page.Gained, "timestamped event types")
  check(page.Goblin and page.Guard and page.Mend and page.Slash and contains(page, "Last heal 2.5 s"))
  render()
  eq(calls.recaps, 1, "no repeat read of an unchanged timeline")
  page = draw("##dpsdeathsr2")
  check(not page["OBSERVED HP"] and contains(page, "Killer unknown") and contains(page, "No heal in this window"))
  check(contains(page, "omitted") and page["No combat events observed"], "limited capture")
  table.insert(st.deaths, 1, st.deaths[1])
  st.list_rev = st.list_rev + 1
  draw("##dpsrecap")
  eq(calls.action, "recap")
  eq(calls.arg, 0)
  eq(calls.index, 3)
  eq(calls.victim, "Tank")
  eq(calls.fightId, 3)
  eq(calls.age, 10)
  check(contains(draw("##dpsfight1"), "No death recaps recorded"), "empty old fight")
  draw("##dpstabdone")
  check(draw()["CRIT DAMAGE"], "slash command is consumed once")
  st.metric_serial = 2
  check(draw()["OBSERVED HP"], "repeating the command reselects latest death")
end)

case("Modern support, effects and resist details distinguish counts from estimates", function()
  local st, calls, draw = fixture()
  st.details_open = true
  check(draw(nil, "##dpsabr1").tip:find("Observed resists  2"))
  local page = draw("##dpstabeffects")
  check(page.Grasp and page.Root and page.Goblin and page["25%"], "effect uptime")
  page = draw("##dpstabsupport")
  eq(calls.supportId, 3)
  check(page["OBSERVED MANA DROP"] and page["12.00"] and page["CAST STARTS"] and page.Dispel)
  check(contains(page, "XP unknown"), "unknown resurrection XP amount")
  page = draw("##dpssupportall")
  eq(calls.supportId, nil)
  check(not page["12.00"], "no unsupported per-mana ratio")
  check(draw("##dpsdiag").AMOUNT, "capture includes damage and healing")
end)

case("Modern charm tracker keeps observed durations separate from an optional remaining timer", function()
  local st, calls, draw, render = fixture()
  st.details_open = true
  local page = draw("##dpscharm")
  check(page["No active charm observed"] and page.Wolf and page.Broke and page.DOWNTIME)
  render()
  eq(calls.charm, 1)
  check(draw("##dpscharmbygroups").BREAKS)
  st.charm = { name = "Young bear", spell = "Charm", duration = 25, damage = 120, dps = 4.8, taken = 35 }
  page = draw("##dpstimer")
  check(st.settings.charm_timer and contains(page, "Time left unknown"), "never guess charm time")
  st.details_open = false
  st.charm.remaining = 30
  page = draw()
  check(page["Charm timer"] and page["Young bear"] and contains(page, "0:30 left"), "independent timer")
  st.charm = nil
  check(not draw()["Charm timer"], "inactive timer hides")
end)

if arg[1] == "--bench-ui" then
  local st, _, draw, render = fixture()
  local function bench(name)
    draw()
    for _ = 1, 30 do render() end
    collectgarbage("collect")
    collectgarbage("stop")
    local kb, start = collectgarbage("count"), os.clock()
    for _ = 1, 500 do render() end
    local us = (os.clock() - start) * 2000
    local alloc = (collectgarbage("count") - kb) / 500
    collectgarbage("restart")
    print(string.format("Modern %s (mocked host, static snapshot): %.2f KiB/draw, %.1f us/draw", name, alloc, us))
  end
  bench("hidden")
  st.open = true
  bench("compact")
  st.open, st.details_open = false, true
  bench("details, 900 s and 5 series")
end
