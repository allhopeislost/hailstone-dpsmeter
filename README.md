# Combat Meter for Hailstone

Track damage, healing, deaths and charmed pets in the [Hailstone](https://github.com/projecthailstone)
EverQuest client. Combat Meter is an update to DPS Meter. It keeps the same `dpsmeter` script,
`/dps` commands, saved window position and fight history.

## Set up the meter

Click **Settings** on the meter or in the details sidebar, or type `/dps settings`. All options are on one page,
available even before your first fight.

- **Capture** selects **Group** (the default), **Raid** or **Everyone**, the target filter, pet credit and idle
  timeout. Raid uses the client's raid roster. When no roster is available the meter shows that it is counting
  Group instead. Everyone includes nearby players outside your raid.
- **Meter** selects **Fight**, **Login** or **History**, the bar limit (3–12, initially 6) and the hourly rates strip.
  The buttons on the compact meter switch between damage, healing, healing received and damage taken.
- Set the **Death recap** window to 10–60 seconds. The default is 15 seconds. Changes apply to future deaths.
  Enable the optional floating **Charm** timer here or in the Charm tracker.
- **History** sets how many finished fights to keep (5–60, initially 40). Lowering it drops the oldest fights.
  **Reset hourly rates** restarts the platinum and AA counters. **Clear history** asks for confirmation and
  removes the active fight, fight and charm histories and current support observations.

For a single boss, choose the roster before the pull, target the NPC and press **Focus target**. Changing your
in-game target leaves the filter in place. **All targets** or zoning releases it. Focus matches the NPC's
display name, so two enemies with the same name can overlap. It skips damage with no identifiable opponent.
Changing scope, focus or pet credit starts a new segment. It cannot reclassify earlier damage.

## Read the numbers

**The meter** opens when the script starts. It shows the selected rate, elapsed combat time, total, a 40-second
graph for a fight and class-coloured bars with each player's rate, amount and share. Your own bar is outlined. The
window grows and shrinks with the number of rows. Drag an empty area to move it or the bottom-right corner
to scale it. Click a player to inspect their abilities.

| View | Included fights and time |
|---|---|
| Fight | Current fight or most recent one. Time runs from first to last counted damage, at least one second. |
| Login | Retained fights since the script started for this character, including the current fight. Restarting the script starts a new login view. |
| History | All retained fights across logins, including the current fight. This is the original Session view. |

Both combined views divide by the sum of fight durations. A late joiner can have low overall DPS because earlier
fights are included. Hover a player to compare **participation DPS** (only fights where they dealt damage) and
**active DPS** (their first to last damage in each such fight, at least a second each). Active time includes gaps
between hits. Ability DPS uses the full selected duration. A combined view can include different roster scopes.

**Details** opens from the list button or `/dps details`. Select a fight, Login or History on the left.
Each fight shows its number beside the scope. Use this number for the optional command ID.

- Inspect damage done and taken, individual abilities, pets, mobs, deaths and kills. Melee accuracy uses melee
  hits and misses alone. A riposte report moves your latest matching weapon counterattack to Riposte.
  Each ability’s largest hit counts only hits still in its row. Direct hits, DoT ticks, shields, spell and melee crits and your resist notices are separate.
  A missing swing count leaves the percentage blank. A resist notice alone cannot establish total casts.
- A chosen player shows their **crit damage** and its share of their damage, their **crit rate** over melee and
  direct hits, the **average crit** against a normal hit, and a bar of normal against critical damage. The ability
  table's **Crit %** column is the share of that ability's damage that was critical. Only hits paired with a crit
  notice count, so DoT ticks and damage shields show `-`. Triune shows DoT ticks as named spell hits and
  announces their crits, and puts the spell name after a critical blast; both pair, so those ticks get a
  Crit %. Fights saved by older versions with crits show `-` too:
  they kept the count, not the amount.
- Hover the graph to see the five-second average for the group and top five players. Long fights keep up to
  900 recent seconds, moving forward in chunks. Totals still cover the whole fight. In a combined view,
  click a bar to inspect that fight.
- **End fight** closes a fight. **Delete** removes a finished fight. **Merge** joins a finished fight to its
  next older neighbour, including the gap in elapsed time. Both must be from this script run, with the same
  zone, scope, focus and pet setting. Merged graphs use whole seconds.
- **Report** prints the selection in your own chat. **Export** replaces the character's local
  `scripts/config/dpsmeter/dpsmeter/<server>_<character>_report.csv` on clients with a config writer.
  It contains player names, totals, timing, scope, abilities, heals by recipient, death summaries and effect
  coverage. Sum only the actor rows for the grand total.
  No raw chat is exported. Neither action sends a message to another player.

## Healing and damage taken

**Healing** ranks casters. Select one to see the spells and recipients. **Received** ranks recipients and
shows which spells and healers reached them. Both views show HPS, periodic ticks, exceptional heals, averages
and largest heals. Hover a row to compare explicit HoT ticks with direct or unspecified healing. Generic
messages can describe either kind of heal. Critical healing is a share
of the same total and can include both types. The graph uses the same fight clock as damage. **Taken** lists the attackers
that hit your side. Select one to see its damage by attack type (the melee verb as the chat names it, or the spell
or DoT), with hits, average, largest hit and how many of its melee attacks were avoided, and its avoided attacks
by result (miss, rune, block, parry, dodge, riposte, invulnerable and others). Opening misses count if the attacker joins
the fight within the idle timeout. A miss alone does not start a fight or add an attacker. When a spell report
identifies a previously unknown source, the remaining hits determine the largest unnamed hit.
These are counts only. Armor mitigation is not in the chat,
and the meter does not estimate damage that did not land. The compact meter ranks damage taken per player.

- Heals count only while a fight is open, including its idle grace period. They do not start or extend fights.
  Focus requires the recipient to have participated in the fight. The roster filter applies to both ends of
  a heal when the caster is known.
- The meter records the amounts the server reports. Range, filters and messages visible only to a caster or
  recipient can leave gaps. Unnamed heals keep an unknown source or spell. An exceptional heal notice needs
  a matching heal from the same caster for the same amount within one second.
- Overhealing cannot be calculated from the restored HP alone. Older fights without healing data are marked
  as unavailable. A combined view including them shows partial healing over the full selected time.

## Death recap, effects and support

Use **Death Recap** to select a death, see the killer, review damage and healing in order and find the last
heal. The HP graph uses actual samples. Buff gains and fades require consecutive visible snapshots. A local
summary is available from the selection or with `/dps recap`. The meter keeps up to 256 recent events per
victim and marks shortened recaps. A fight or combined selection keeps up to 96 recaps and 4,096 events.

**Effects** tracks visible DoTs, HoTs, defensive effects, mez, root and charm on you and your current
target. Each percentage uses the time that character's buff slots were observable. Switching targets or
losing the buff list interrupts sampling. The script never changes your target to gather data.

**Support** shows your cure notices, dispel and resurrection cast starts, and resurrection experience
regained. Cast starts cannot confirm success. Damage and healing per mana use your observed mana decreases.
Recovery between samples, drains, non-healing spells and pet credit can all affect those ratios.

## Charm tracker

Open `/dps charm` to see your current charmed pet, spell, elapsed time and remaining duration when the client
reports it. The optional floating timer works with the main meter hidden. Tracking begins when the client
confirms both ownership and a charm effect. A charm can break before the timer expires.

The tracker follows a charm across fights. It records damage dealt and taken from the same scoped events as
the meter, even with pet credit enabled. Review completed charms by NPC and spell, duration, breaks, DPS and
the gap from a break or death to the next charm. A surviving NPC losing its owner counts as a break.
If death chat arrives before the pet window updates, the stale pet cannot restart the timer or count twice.
Despawn or ambiguous loss stays unknown. Zoning ends the observation. Only completed records survive a restart.

## What counts

The first damaging exchange between your side and an NPC starts a fight. Incoming-only encounters are kept.
The default idle timeout is six seconds. At settings of six seconds or more, periodic damage gets at least
eight seconds after the last tick. Others hitting the same enemy can extend the wait by up to six seconds
without adding their damage or idle time to your DPS. When the last active enemy dies, the wait shortens
to 2.5 seconds. An unrelated death does not end the fight. Repeated same-name kills can be ambiguous.

**Capture** in the details sidebar shows counts and amounts since the script started on this character, across
scope changes. Check outside-scope hits, other targets, unknown sources or targets, unresolved pet owners,
unpaired crit notices and unreadable damage lines here. These counters only see messages reaching your client.

- Server message range and filters can hide other players' hits, spells, pet damage or DoTs. Hailstone supplies
  full combat sentences to the script before shortening them for display. For a missing spell, compare the same
  target, amount and time in the caster's own log and the observer's log.
- Direct non-melee hits without a spell name appear as **Unknown direct / proc**. Named spells and DoT ticks
  retain their labels. Casting and crit notices add no damage. Each crit notice matches at most one hit from
  the same source with the same type and amount within one second. For your own melee attacks, including Slay
  Undead, the meter checks the most recent matching hit first. Other notices match a following hit.
  If the matching hit belongs to a fight you ended or cleared, the late notice stays unpaired and gives
  no credit to the next fight.
- By default pets count toward their owners. The meter uses explicit ownership, roster and spawn IDs and
  recognisable pet, swarm pet and warder names with a known owner. A temporary pet the server names for a known
  player with a backtick (``Soandso`s Animated Corpse`` from Wake the Dead or Army of the Dead, a doppelganger, a
  swarm named for its spell) counts for that player too. Triune's `(Owner: <name>)` and trailing
  `(spell name)` are supported. On Triune, Spellhold can block pet procs. `#petcmd spellhold off all` allows them.
- A numeric shield message can belong to you or your pet. The meter credits your row when the message does
  not distinguish them. Anonymous incoming spells appear under an unknown source. A named and an anonymous
  incoming spell of the same amount within 200 ms are paired once. Two independent hits can coincide in that window.
- NPC names with a leading `#`, spawn numbers or missing spaces are matched where the name resolves unambiguously.

## Platinum and AA per hour

These count from when the script starts (or `/dps reset`), over the whole time, in and out of fights. Each needs
a minute of time behind it before it shows a rate per hour. Until then the meter shows what you have so far.

- **Platinum** counts loot from the "You receive ... from the corpse." and "... as your split." lines. Coin
  from merchants, trades or the bank does not count.
- On a server with **NMSloot**, the coin it gets you for the items it sells counts too (the
  "[NMS] <item> sold for ..." lines). The meter's tooltip and the Platinum tile show loot and sales apart.
- **AA** includes each point gained and the progress toward the next. Spending points does not
  lower it. Your AA experience slider decides how much of your experience goes there.

## Installing

1. On Hailstone's login screen, click **Add-ons**, paste `https://github.com/projecthailstone/hailstone-dpsmeter`,
   press Look, then Install. The card lists what it asks to do, and it gets no more than that. (To install by hand,
   copy the `dpsmeter` folder into the `scripts/lua` folder of your Hailstone folder, so that you have
   `scripts/lua/dpsmeter/init.lua`. Hailstone 0.7.4 and older use `scripts/dpsmeter/init.lua`.)
2. In the game, type `/lua run dpsmeter`. To start it at every login, tick Autorun in the Lua Scripts window, or add
   it to `hailstone.ini` with `scripts.autoload = dpsmeter`.
3. Hide or show the meter with `/dps`, or choose **Plugins > Combat Meter** from the EQ menu.

The windows are drawn for the Modern UI.

Settings, fights and completed charms are kept per server and character under `scripts/config/dpsmeter/`. Previous settings
and fights load automatically. Old fights have no recorded scope and their unpaired crit notices stay separate.
**Back up your history before upgrading if you may downgrade.** Older versions cannot read the new compact
fight records. Finished fights share a five-million-point graph budget. The oldest graphs go first, with
totals and recaps retained. Merging with a fight whose graph was omitted keeps the combined totals and leaves
the graph blank. The 8 MiB file limit can omit additional graphs on disk before any summaries. The details window
shows the saved count and warns if space runs out. End a fight before stopping the script and let the save finish.

## Commands

| Command | Action |
|---|---|
| `/dps`, `/dps show` | Toggle the meter |
| `/dps details`, `/dps history` | Toggle details |
| `/dps settings` | Open Settings |
| `/dps damage`, `/dps taken` | Select damage dealt or taken and open its details |
| `/dps healing`, `/dps received` | Select healing by caster or recipient and open its details |
| `/dps deaths`, `/dps recap [id]` | Browse deaths or print the newest recorded death in the chosen view locally |
| `/dps charm` | Inspect your live timer and completed charms |
| `/dps effects`, `/dps support`, `/dps mobs` | Inspect effect coverage, personal support or enemies |
| `/dps group`, `/dps raid`, `/dps everyone` | Choose who counts |
| `/dps focus`, `/dps unfocus` | Track the targeted NPC or all targets |
| `/dps fight`, `/dps login`, `/dps session` | Show Fight, Login or History on the meter |
| `/dps end` | Finish the current fight |
| `/dps merge [id]` | Immediately merge this finished fight (default newest) with the next older one |
| `/dps report [id]`, `/dps export [id]` | Report locally or save CSV. Defaults to the meter view. Use 0 for History or -1 for Login |
| `/dps clear` | Immediately clear fights, charm history and support observations |
| `/dps rates` | Print platinum and AA totals and hourly rates locally |
| `/dps reset` | Restart platinum and AA rates only |

## For server owners

Combat Meter is an ordinary player script, so your `hailstone.cfg` decides whether it runs at all
(`[scripts] player = on` and the capabilities in `player_caps`). It needs `read`, `commands` (for its `/dps`
command), `events` and `ui`. It never targets, casts, moves or sends chat.

The release does not ask for `packets`. A copy that has it (a hand install where `player_caps` allows it) also
reads the zone's OP_Damage and OP_Death packets, only to name the player's kicks and strikes, killing blows
included. An EQEmu server sends one damage type for every kick and one for Eagle Strike and Tiger Claw, so those
show as "Kick (any)" and "Eagle Strike / Tiger Claw"; Dragon Punch has its own. It never drops, changes or sends a
packet. Without it those hits show as Kick and Strike, as the chat names them.

## Releasing

```sh
tools/release.sh 1.0.0             # runs the tests, packs and signs into release/v1.0.0/
tools/release.sh 1.0.0 --publish   # the same, then a GitHub release of this repository
```

The script needs a client checkout with `hailstone_sign` built and the add-on key. See its header for details.
Keep signing with the same key. A player's client pins the first key and refuses an update signed with another.

## Licence

MIT (see `LICENSE`).

## Development

Run the offline parser, roster, fight, healing, recap, charm, support, persistence, report, rates, script
and Modern UI tests with Lua 5.5 or 5.4.

```sh
lua5.5 tests/run.lua
lua5.5 tests/run.lua --bench-ui
```

The offline tests use mock host functions and synthetic combat. The optional benchmark measures Lua work
with drawing calls stubbed out. Check layout, frame time and chat delivery separately in the client.
