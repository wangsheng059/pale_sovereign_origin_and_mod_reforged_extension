// Non-invasive Modern Hooks enhancement for Davkul Rising's 3 high-tier priest units:
// Herald (先驱), Prophet (先知), and High Priest (大祭司).
// Keeps all vanilla base stats & lower/mid-tier units (including Enlightened Fanatics & Defilers) completely untouched.
local S = ::PaleSovereign;
local mod = S.Mod;

if (::Hooks.hasMod("mod_davkul_rising"))
{
    // 1. Davkul Herald (达库尔先驱): Ascetic Discipline + Crowd Favorite
    mod.hook("scripts/entity/tactical/cultist/mod_cultist_herald", function(q)
    {
        q.onInit = @(__original) function()
        {
            __original();
            if (!S.getCrusaderSetting("PaleCrusaders_EnhanceDavkul", true))
                return;
            if (!this.m.Skills.hasSkill("perk.bgp_ascetic_discipline"))
                this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_ascetic_discipline"));
            if (!this.m.Skills.hasSkill("perk.bgp_crowd_favorite"))
                this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_crowd_favorite"));
        };
    });

    // 2. Davkul Prophet (达库尔先知): Blood Sacrifice + Ascetic Discipline + 4-tile Enemy-Safe Abyssal Resonance (65% Bravery / 50% MDef)
    mod.hook("scripts/entity/tactical/cultist/mod_cultist_prophet", function(q)
    {
        q.onInit = @(__original) function()
        {
            __original();
            if (!S.getCrusaderSetting("PaleCrusaders_EnhanceDavkul", true))
                return;
            if (!this.m.Skills.hasSkill("perk.bgp_blood_sacrifice"))
                this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_blood_sacrifice"));
            if (!this.m.Skills.hasSkill("perk.bgp_ascetic_discipline"))
                this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_ascetic_discipline"));
            if (!this.m.Skills.hasSkill("perk.pale_davkul_abyssal_resonance"))
            {
                local res = ::new("scripts/skills/perks/perk_pale_davkul_abyssal_resonance");
                res.m.Radius = 4;
                res.m.BraveryRatio = 0.65;
                res.m.MDefRatio = 0.50;
                this.m.Skills.add(res);
            }
        };
    });

    // 3. Davkul High Priest (达库尔大祭司): Gods' Gaze + Blood Sacrifice + 6-tile Enemy-Safe Abyssal Resonance (70% Bravery / 50% MDef)
    mod.hook("scripts/entity/tactical/cultist/mod_cultist_high_priest", function(q)
    {
        q.onInit = @(__original) function()
        {
            __original();
            if (!S.getCrusaderSetting("PaleCrusaders_EnhanceDavkul", true))
                return;
            if (!this.m.Skills.hasSkill("perk.bgp_gods_gaze"))
                this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_gods_gaze"));
            if (!this.m.Skills.hasSkill("perk.bgp_blood_sacrifice"))
                this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_blood_sacrifice"));
            if (!this.m.Skills.hasSkill("perk.pale_davkul_abyssal_resonance"))
            {
                local res = ::new("scripts/skills/perks/perk_pale_davkul_abyssal_resonance");
                res.m.Radius = 6;
                res.m.BraveryRatio = 0.70;
                res.m.MDefRatio = 0.50;
                this.m.Skills.add(res);
            }
        };
    });
}
