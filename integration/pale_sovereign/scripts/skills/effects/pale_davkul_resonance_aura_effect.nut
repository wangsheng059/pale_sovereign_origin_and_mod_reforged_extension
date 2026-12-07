// Enemy-safe Davkul Abyssal Resonance receiver (strictly non-player allies within Prophet 4 tiles / High Priest 6 tiles).
this.pale_davkul_resonance_aura_effect <- ::inherit("scripts/skills/skill", {
    m = {
        Active = false,
        BonusBravery = 0,
        BonusMDef = 0
    },
    function create()
    {
        this.m.ID = "effects.pale_davkul_resonance_aura";
        this.m.Name = "深渊共鸣";
        this.m.Description = "受达库尔先知或大祭司的黑暗意志共鸣加持，决心与近战防御获得保底抬升。";
        this.m.Icon = "ui/perks/perk_bgp_abyssal_resonance.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.VeryLast;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function isHidden()
    {
        return !this.m.Active;
    }

    function getTooltip()
    {
        local ret = [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() }
        ];
        if (this.m.BonusBravery > 0)
            ret.push({ id = 10, type = "text", icon = "ui/icons/bravery.png", text = "决心保底抬升 [color=" + ::Const.UI.Color.PositiveValue + "]+" + this.m.BonusBravery + "[/color]" });
        if (this.m.BonusMDef > 0)
            ret.push({ id = 11, type = "text", icon = "ui/icons/melee_defense.png", text = "近战防御保底抬升 [color=" + ::Const.UI.Color.PositiveValue + "]+" + this.m.BonusMDef + "[/color]" });
        return ret;
    }

    function onAfterUpdate( _properties )
    {
        this.m.Active = false;
        this.m.BonusBravery = 0;
        this.m.BonusMDef = 0;
        if (!("State" in ::Tactical) || ::Tactical.State == null || !("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || actor.isDying() || !actor.isPlacedOnMap())
            return;
        local af = actor.getFaction();
        if (af == ::Const.Faction.Player || af == ::Const.Faction.PlayerAnimals)
            return;

        local myTile = actor.getTile();
        local targetBravery = 0;
        local targetMDef = 0;

        foreach (c in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (c == null || ::MSU.isNull(c) || !c.isAlive() || c.isDying() || !c.isPlacedOnMap())
                continue;
            if (::MSU.isEqual(c, actor) || !c.isAlliedWith(actor))
                continue;
            local perk = c.getSkills().getSkillByID("perk.pale_davkul_abyssal_resonance");
            if (perk == null)
                continue;
            if (c.getTile().getDistanceTo(myTile) > perk.m.Radius)
                continue;
            local cb = 0;
            local cm = 0;
            try
            {
                cb = ::Math.floor(c.getBaseProperties().Bravery * perk.m.BraveryRatio);
                cm = ::Math.floor(c.getBaseProperties().MeleeDefense * perk.m.MDefRatio);
            }
            catch (e) {}
            if (cb > targetBravery) targetBravery = cb;
            if (cm > targetMDef) targetMDef = cm;
        }

        if (targetBravery > _properties.Bravery)
        {
            this.m.BonusBravery = targetBravery - _properties.Bravery;
            _properties.Bravery = targetBravery;
        }
        if (targetMDef > _properties.MeleeDefense)
        {
            this.m.BonusMDef = targetMDef - _properties.MeleeDefense;
            _properties.MeleeDefense = targetMDef;
        }
        this.m.Active = (this.m.BonusBravery > 0 || this.m.BonusMDef > 0);
    }
});
