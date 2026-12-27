// Accessories & Companions tactical entity wrapper for 95+ flying pet: rf_draugr_frost_raven.
// Inherits the canonical tactical enemy script so all flight stance visuals, sounds, AI, and innate skills work 1:1,
// and applies V4.2 100% template HP + dynamic stat restraint (ac_tamed_restraint or bgp_bound_restraint).
this.companions_pale_rf_draugr_frost_raven <- ::inherit("scripts/entity/tactical/enemies/rf_draugr_frost_raven", {
    m = {
        Item = null,
        Name = "霜翼渡鸦",
        Variant = 1
    },

    function create()
    {
        this.rf_draugr_frost_raven.create();
        this.m.Name = "霜翼渡鸦";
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
        this.rf_draugr_frost_raven.onFactionChanged();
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
        if (this.m.Item != null && !::MSU.isNull(this.m.Item))
        {
            local item = (this.m.Item instanceof ::WeakTableRef) ? this.m.Item.get() : this.m.Item;
            if (item != null)
            {
                try { item.setEntity(null); } catch (e0) {}
                local c = null;
                try { c = item.getContainer(); } catch (e1) {}
                if (c != null && !::MSU.isNull(c))
                {
                    try
                    {
                        if (item.getCurrentSlotType() == ::Const.ItemSlot.Bag)
                            c.removeFromBag(item);
                        else
                            c.unequip(item);
                    }
                    catch (e2)
                    {
                        try { c.remove(item); } catch (e3) {}
                    }
                }
            }
            this.m.Item = null;
        }
        this.rf_draugr_frost_raven.onDeath(_killer, _skill, _tile, _fatalityType);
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

        local d = ("RFDraugrFrostRaven" in ::Const.Tactical.Actor) ? ::Const.Tactical.Actor.RFDraugrFrostRaven : null;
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
            FatigueRecoveryRate = 20
        });
        b.Reach = 3;
        this.m.CurrentProperties = clone b;
        this.m.Hitpoints = ::Math.max(1, ::Math.floor(b.Hitpoints * (1.0 - item.m.Wounds / 100.0)));

        // Strip enemy perks inherited from enemy onInit, then apply learned pet quirks & V4.2 stat restraint!
        this.m.Skills.removeByType(::Const.SkillType.Perk);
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
    }
});
