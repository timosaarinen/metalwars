local _, MW = ...

-- A short WSG toolkit. The client's spellbook decides what is actually learned.
-- Rank IDs are ordered highest first; never assume Classic cooldown durations.
MW.Classes = {
    WARRIOR = {
        spells = {
            { ids = { 100 }, label = "Charge" },
            { ids = { 1715 }, label = "Hamstring" },
            { ids = { 72 }, label = "Shield Bash" },
            { ids = { 676 }, label = "Disarm" },
            { ids = { 2687 }, label = "Bloodrage" },
            { ids = { 2565 }, label = "Shield Block" },
        },
    },
    PALADIN = {
        spells = {
            { ids = { 1044 }, label = "Freedom" },
            { ids = { 853 }, label = "Justice" },
            { ids = { 1152 }, label = "Purify" },
            { ids = { 633 }, label = "Lay on Hands" },
            { ids = { 1022 }, label = "Protection" },
            { ids = { 5573, 498 }, label = "Divine Prot." },
        },
    },
}

-- Hostile-target candidates, in clockwise order from the top of the ring.
-- IDs identify spell families. The live spellbook supplies the learned rank.
MW.RingSpells = {
    MAGE = { 133, 2136, 116 },                 -- Fireball, Fire Blast, Frostbolt
    WARRIOR = { 100, 1715, 772, 72, 676 },     -- Charge, Hamstring, Rend, Shield Bash, Disarm
    DRUID = { 5176, 8921, 339, 1082, 1822 },   -- Wrath, Moonfire, Entangling Roots, Claw, Rake
    PALADIN = { 20271, 679, 853, 24275 },      -- Judgement, Holy Strike, Hammer of Justice, Hammer of Wrath
    HUNTER = { 3044, 1978, 5116, 2643, 75 },   -- Arcane Shot, Serpent Sting, Concussive Shot, Multi-Shot, Auto Shot
}

function MW:KnownSpell(entry)
    local known = C_SpellBook and C_SpellBook.IsSpellKnown
    if not known then return nil end
    for _, id in ipairs(entry.ids) do
        if self:Read(known, id) == true then return id end
    end
end
