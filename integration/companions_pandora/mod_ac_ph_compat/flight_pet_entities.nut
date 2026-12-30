// Common companion behavior. Each script still inherits its own species
// and receives a fresh class body, including a separate mutable m table.
// Register before Modern Hooks evaluates the individual entity scripts.

::AC_PH_Compat.makeFlightPetBody <- function( _parent, _name, _template, _recovery, _reach )
{
    return {
        m = {
            Item = null,
            Name = _name,
            Variant = 1
        },

        function create()
        {
            this[_parent].create();
            this.m.Name = _name;
        }

        function setItem( _i )
        {
            if (_i == null)
                this.m.Item = null;
            else if (typeof _i == "instance")
                this.m.Item = _i;
            else
                this.m.Item = ::WeakTableRef(_i);
        }

        function setName( _n )
        {
            this.m.Name = _n;
        }

        function getName()
        {
            return this.m.Name;
        }

        function setVariant( _v )
        {
            this.m.Variant = _v;
            local v0 = ::Math.max(0, ::Math.min(3, (typeof _v == "integer" ? _v : 1) - 1));
            if ("applyFlyerVariant" in this)
            {
                try { this.applyFlyerVariant(v0); } catch (eV) {}
            }
            this.setDirty(true);
        }

        function onFactionChanged()
        {
            this[_parent].onFactionChanged();
            try
            {
                if (!::Tactical.State.isScenarioMode())
                {
                    local f = ::World.FactionManager.getFaction(this.getFaction());
                    if (f != null)
                        this.getSprite("socket").setBrush(f.getTacticalBase());
                }
                else
                {
                    this.getSprite("socket").setBrush(::Const.FactionBase[this.getFaction()]);
                }
            }
            catch (eSock) {}
        }

        function onDeath( _killer, _skill, _tile, _fatalityType )
        {
            // Soulbound pets may be eternal guards. Only their own death handler
            // can decide whether to retain the accessory for the next turn.
            if (this.getFlags().has("bgp_necro_minion") && "BGP" in ::getroottable() && "NecroPet" in ::BGP)
                ::BGP.NecroPet.releaseItem(this);
            else
                ::AC_PH_Compat.safeCleanupCompanionItem(this);
            this[_parent].onDeath(_killer, _skill, _tile, _fatalityType);
        }

        function onActorKilled( _actor, _tile, _skill )
        {
            this.actor.onActorKilled(_actor, _tile, _skill);
            if (this.getFaction() == ::Const.Faction.Player || this.getFaction() == ::Const.Faction.PlayerAnimals)
            {
                local XPgroup = _actor.getXPValue();
                local brothers = ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player);
                if (brothers.len() > 0)
                {
                    local share = ::Math.max(1, ::Math.floor(XPgroup / brothers.len()));
                    foreach (bro in brothers)
                    {
                        bro.addXP(share);
                        local acc = bro.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
                        if (acc != null && ("setType" in acc) && acc.getType() != null)
                            acc.addXP(share);
                    }
                }
            }
        }

        function applyCompanionScaling()
        {
            if (this.m.Item == null || ::MSU.isNull(this.m.Item))
                return;
            local item = (this.m.Item instanceof ::WeakTableRef) ? this.m.Item.get() : this.m.Item;
            if (item == null)
                return;

            local d = (_template in ::Const.Tactical.Actor) ? ::Const.Tactical.Actor[_template] : null;
            local a = item.m.Attributes;
            local b = this.m.BaseProperties;
            b.setValues({
                ActionPoints = d != null ? d.ActionPoints : b.ActionPoints,
                Hitpoints = a.Hitpoints,
                Stamina = a.Stamina,
                Bravery = a.Bravery,
                Initiative = a.Initiative,
                MeleeSkill = a.MeleeSkill,
                RangedSkill = a.RangedSkill,
                MeleeDefense = a.MeleeDefense,
                RangedDefense = a.RangedDefense,
                Armor = d != null ? [d.Armor[0], d.Armor[1]] : [b.Armor[0], b.Armor[1]],
                FatigueEffectMult = 1.0,
                MoraleEffectMult = d != null ? d.MoraleEffectMult : 1.0,
                FatigueRecoveryRate = _recovery
            });
            b.Reach = _reach;
            this.m.CurrentProperties = clone b;
            this.m.Hitpoints = b.Hitpoints;

            // Strip enemy perks inherited from enemy onInit, then apply learned pet quirks & V4.2 stat restraint!
            ::AC_PH_Compat.stripEnemySkills(this);
            ::AC_PH_Compat.stripBoundChampion(item);
            foreach (quirk in item.m.Quirks)
            {
                try { this.m.Skills.add(::new(quirk)); } catch (eQ) {}
            }
            if ("AC_PH_Compat" in ::getroottable())
            {
                try { ::AC_PH_Compat.addQuirkBehaviors(this); } catch (eB) {}
                ::AC_PH_Compat.applyTamedRestraint(this);
                ::AC_PH_Compat.applyFlightBoundRestraint(this);
            }
            this.m.Skills.update();
            // companions_unleash applies the wound percentage once, after scaling.
            this.m.Hitpoints = this.getHitpointsMax();
        }
    };
};

::AC_PH_Compat.makeBoundFlightPetBody <- function( _parent, _name, _reach )
{
    return {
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
            this[_parent].applyFlyerVariant(_v);
            this.applyUndeadFlyerTint();
        }

        function create()
        {
            this[_parent].create();
            this.m.Name = _name;
            this.m.BloodType = ::Const.BloodType.Dark;
            if (!this.getFlags().has("undead"))
                this.getFlags().add("undead");
            if (!this.getFlags().has("bgp_necro_minion"))
                this.getFlags().add("bgp_necro_minion");
        }

        function onInit()
        {
            this[_parent].onInit();
            local b = this.m.BaseProperties;
            b.IsImmuneToBleeding = true;
            b.IsImmuneToPoison = true;
            b.IsAffectedByNight = false;
            b.Bravery = 999;
            b.FatigueEffectMult = 1.0;
            b.Reach = _reach;
            this.m.CurrentProperties = clone b;
            this.m.MoraleState = ::Const.MoraleState.Ignore;
            this.m.XP = 0;
            this.applyUndeadFlyerTint();
        }

        function applyCompanionScaling()
        {
            this[_parent].applyCompanionScaling();
            local b = this.m.BaseProperties;
            b.IsImmuneToBleeding = true;
            b.IsImmuneToPoison = true;
            b.IsAffectedByNight = false;
            b.Bravery = 999;
            b.FatigueEffectMult = 1.0;
            b.Reach = _reach;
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
            this.m.Hitpoints = this.getHitpointsMax();
            this.applyUndeadFlyerTint();
        }

        function getLootForTile( _killer, _loot )
        {
            return [];
        }

        function onBeforeCombatResult()
        {
        }
    };
};
