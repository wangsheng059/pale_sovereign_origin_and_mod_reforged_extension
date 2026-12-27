// Undead-bound flying coffin pet tactical entity wrapper (indices 104..109): wild_wyvern_young
// Spawns as a true undead flying beast with undead racial immunities, bgp_bound_restraint, FatigueEffectMult = 1.0, and cold undead tint.
this.companions_bgp_pale_wild_wyvern_young <- ::inherit("scripts/companions/types/companions_pale_wild_wyvern_young", {
    m = {},

    function applyUndeadFlyerTint()
    {
        if (this.hasSprite("body"))
        {
            local sp = this.getSprite("body");
            sp.Saturation = 0.35;
            sp.Color = ::createColor("#b4ccd8");
        }
    }

    function applyFlyerVariant( _v )
    {
        this.companions_pale_wild_wyvern_young.applyFlyerVariant(_v);
        this.applyUndeadFlyerTint();
    }

    function create()
    {
        this.companions_pale_wild_wyvern_young.create();
        this.m.Name = "亡灵双足飞龙幼龙";
        this.m.BloodType = ::Const.BloodType.Dark;
        if (!this.getFlags().has("undead"))
            this.getFlags().add("undead");
        if (!this.getFlags().has("bgp_necro_minion"))
            this.getFlags().add("bgp_necro_minion");
    }

    function onInit()
    {
        this.companions_pale_wild_wyvern_young.onInit();
        local b = this.m.BaseProperties;
        b.IsImmuneToBleeding = true;
        b.IsImmuneToPoison = true;
        b.IsAffectedByNight = false;
        b.Bravery = 999;
        b.FatigueEffectMult = 1.0;
        b.Reach = 7;
        this.m.CurrentProperties = clone b;
        this.m.MoraleState = ::Const.MoraleState.Ignore;
        this.m.XP = 0;
        this.applyUndeadFlyerTint();
    }

    function applyCompanionScaling()
    {
        this.companions_pale_wild_wyvern_young.applyCompanionScaling();
        local b = this.m.BaseProperties;
        b.IsImmuneToBleeding = true;
        b.IsImmuneToPoison = true;
        b.IsAffectedByNight = false;
        b.Bravery = 999;
        b.FatigueEffectMult = 1.0;
        b.Reach = 7;
        this.m.CurrentProperties = clone b;
        this.m.MoraleState = ::Const.MoraleState.Ignore;

        local skills = this.getSkills();
        if (skills.hasSkill("effects.ac_tamed_restraint"))
            skills.removeByID("effects.ac_tamed_restraint");

        if ("BGP" in ::getroottable() && ::BGP != null)
        {
            if ("NecroPet" in ::BGP && "ensureInjurySupport" in ::BGP.NecroPet)
            {
                try { ::BGP.NecroPet.ensureInjurySupport(this); } catch (eInj) {}
            }
            if ("Champion" in ::BGP && "getPetOwner" in ::BGP.Champion)
            {
                local owner = ::BGP.Champion.getPetOwner(this);
                if (owner != null)
                {
                    try
                    {
                        if (owner.getSkills().hasSkill("background.bgp_necromancer"))
                        {
                            ::BGP.Champion.promotePet(this, owner);
                            ::BGP.Necro.copySocket(owner, this);
                            ::BGP.Necro.markMinion(owner, this);
                        }
                    }
                    catch (eOwn) {}
                }
            }
        }

        if (!skills.hasSkill("effects.bgp_bound_restraint"))
        {
            try { skills.add(::new("scripts/skills/effects/bgp_bound_restraint_effect")); } catch (eBR) {}
        }
        skills.update();
        this.m.BaseProperties.FatigueEffectMult = 1.0;
        this.m.CurrentProperties.FatigueEffectMult = 1.0;
        this.applyUndeadFlyerTint();
    }

    function getLootForTile( _killer, _loot )
    {
        return [];
    }

    function onBeforeCombatResult()
    {
    }
});
