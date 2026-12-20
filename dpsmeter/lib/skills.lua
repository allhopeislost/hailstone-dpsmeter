-- The exact special attack behind the player's "kick" and "strike" lines. The chat gives one verb for several skills
-- (the client's damage_verb); the zone's OP_Damage packet carries the damage type, so a script allowed to read
-- packets can name a hit Flying Kick or Eagle Strike. Without that permission nothing changes.
local skills = {}

skills.OPCODE = 0x6f15 -- OP_Damage on RoF2 (CombatDamage_Struct)

-- Damage type -> the skill's name, and the chat verb the client writes for it.
local SKILLS = {
  [21] = { "Dragon Punch", "strike" }, [23] = { "Eagle Strike", "strike" }, [52] = { "Tiger Claw", "strike" },
  [26] = { "Flying Kick", "kick" }, [30] = { "Kick", "kick" }, [38] = { "Round Kick", "kick" },
  [71] = { "Intimidation", "kick" },
}
-- The packet's head: target and source spawn ids, damage type, spell id, damage.
local HEAD = "<I2I2BI4i4"
local HEAD_SIZE = string.packsize(HEAD)
-- A packet and its chat line arrive together; this allows for a late poll.
local PAIR_MS = 1000
-- The packets kept for lines still to come.
skills.QUEUE_MAX = 64

function skills.new() return { queue = {} } end

-- One OP_Damage packet: keep the player's own named special attack that hit.
function skills.packet(K, data, me, now)
  if type(data) ~= "string" or #data < HEAD_SIZE or not me then return end
  local _, source, kind, _, damage = string.unpack(HEAD, data)
  local skill = SKILLS[kind]
  if source ~= me or not skill or damage <= 0 then return end
  local q = K.queue
  if #q >= skills.QUEUE_MAX then table.remove(q, 1) end
  q[#q + 1] = { name = skill[1], verb = skill[2], amount = damage, expires = now + PAIR_MS }
end

-- The skill's name for the player's hit with this verb and amount, or nil. The oldest match pairs first.
function skills.take(K, verb, amount, now)
  local q = K.queue
  for i = #q, 1, -1 do
    if q[i].expires < now then table.remove(q, i) end
  end
  for i, p in ipairs(q) do
    if p.verb == verb and p.amount == amount then
      table.remove(q, i)
      return p.name
    end
  end
end

return skills
