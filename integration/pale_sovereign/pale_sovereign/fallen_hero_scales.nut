// Restricted drop pools for the 3 Fallen Hero Named scale armors:
// ONLY Fallen Hero champions (rf_zombie_hero / zombie_knight) and regular undead lair NamedArmorsList.
// Never mutates global ::Const.Items.NamedArmors, Black Monolith rewards, or Necropolis rewards.
local S = ::PaleSovereign;

S.FallenHeroNamedScales <- [
    "armor/named/named_pale_fh_scale_buried_king",
    "armor/named/named_pale_fh_scale_black_thread",
    "armor/named/named_pale_fh_scale_fallen_realm"
];

S.FallenHeroScaleChance <- 34;

local function hookFallenHeroChampion( _scriptPath )
{
    S.Mod.hook(_scriptPath, function(q)
    {
        q.makeMiniboss = @(__original) function()
        {
            if (!__original())
                return false;
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body) && ::Math.rand(1, 100) <= S.FallenHeroScaleChance)
            {
                local pool = S.FallenHeroNamedScales;
                local armor = ::new("scripts/items/" + pool[::Math.rand(0, pool.len() - 1)]);
                this.m.Items.equip(armor);
            }
            return true;
        };
    });
}

hookFallenHeroChampion("scripts/entity/tactical/enemies/rf_zombie_hero");
hookFallenHeroChampion("scripts/entity/tactical/enemies/zombie_knight");

local undeadLairScripts = [
    "scripts/entity/world/locations/undead_buried_castle_location",
    "scripts/entity/world/locations/undead_crypt_location",
    "scripts/entity/world/locations/undead_graveyard_location",
    "scripts/entity/world/locations/undead_hideout_location",
    "scripts/entity/world/locations/undead_mass_grave_location",
    "scripts/entity/world/locations/undead_monolith_location",
    "scripts/entity/world/locations/undead_necromancers_lair_location",
    "scripts/entity/world/locations/undead_necropolis_location",
    "scripts/entity/world/locations/undead_ruins_location",
    "scripts/entity/world/locations/undead_vampire_coven_location"
];

foreach (locScript in undeadLairScripts)
{
    S.Mod.hook(locScript, function(q)
    {
        q.create = @(__original) function()
        {
            __original();
            // Clone before extending so global ::Const.Items.NamedArmors is never polluted.
            local list = (this.m.NamedArmorsList == null) ? [] : clone this.m.NamedArmorsList;
            foreach (path in S.FallenHeroNamedScales)
                if (list.find(path) == null)
                    list.push(path);
            this.m.NamedArmorsList = list;
        };
    });
}
