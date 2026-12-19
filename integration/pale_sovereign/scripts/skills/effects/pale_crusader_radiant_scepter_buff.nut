// Non-stacking ally receiver buff for Legendary Radiant Scepter (+6 Resolve within 4 tiles).
this.pale_crusader_radiant_scepter_buff <- ::inherit("scripts/skills/skill", {
    m = {
        IsActiveAura = false
    },

    function create()
    {
        this.m.ID = "effects.pale_crusader_radiant_scepter_buff";
        this.m.Name = "辉耀微光";
        this.m.Description = "受圣廷辉耀大权杖 4 格内的不熄圣焰鼓舞，决心 +6。";
        this.m.Icon = "skills/pale_crusader_aura_t4.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.VeryLast;
        this.m.IsActive = false;
        this.m.IsHidden = true;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function isHidden()
    {
        return !this.m.IsActiveAura;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/bravery.png", text = "决心 [color=" + ::Const.UI.Color.PositiveValue + "]+6[/color]" }
        ];
    }

    function onUpdate( _properties )
    {
        this.m.IsActiveAura = false;
        if (!("State" in ::Tactical) || ::Tactical.State == null || !("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || !actor.isPlacedOnMap())
            return;
        // Skip self-duplicate display if actor itself carries the Radiant Scepter source skill, but still grant +6 Resolve.
        local myTile = actor.getTile();
        local inRange = false;
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap())
                continue;
            if (!a.isAlliedWith(actor))
                continue;
            if (a.getSkills().hasSkill("effects.pale_crusader_radiant_scepter") && a.getTile().getDistanceTo(myTile) <= 4)
            {
                inRange = true;
                break;
            }
        }
        if (inRange)
        {
            _properties.Bravery += 6;
            this.m.IsActiveAura = !actor.getSkills().hasSkill("effects.pale_crusader_radiant_scepter");
        }
    }
});
