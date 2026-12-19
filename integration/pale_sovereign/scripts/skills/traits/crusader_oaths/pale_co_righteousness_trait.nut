// Enemy-safe Oath of Righteousness (no getAllHostilesAsArray inversion).
this.pale_co_righteousness_trait <- ::inherit("scripts/skills/traits/character_trait", {
    m = {},
    function create()
    {
        this.character_trait.create();
        this.m.ID = "trait.pale_co_righteousness";
        this.m.Name = "正义誓言";
        this.m.Description = "立誓涤荡一切违逆生死秩序的枯骨与邪祟；只要战场上存在敌方亡灵造物，便能激发无畏战意。";
        this.m.Icon = "ui/traits/trait_icon_79.png";
    }

    function hasHostileUndead()
    {
        if (!("State" in ::Tactical) || ::Tactical.State == null || !("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return true;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor))
            return false;
        foreach (inst in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (inst != null && !::MSU.isNull(inst) && inst.isAlive() && !inst.isDying()
                && !inst.isAlliedWith(actor) && ::PaleSovereign.isUndeadTarget(inst))
            {
                return true;
            }
        }
        return false;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/special.png", text = "战场上存在敌方亡灵单位时：决心 +15、近战技能 +10、近战防御 +5、远程防御 +5；否则上述四项 −5" }
        ];
    }

    function onUpdate( _properties )
    {
        if (this.hasHostileUndead())
        {
            _properties.Bravery += 15;
            _properties.MeleeSkill += 10;
            _properties.MeleeDefense += 5;
            _properties.RangedDefense += 5;
        }
        else
        {
            _properties.Bravery -= 5;
            _properties.MeleeSkill -= 5;
            _properties.MeleeDefense -= 5;
            _properties.RangedDefense -= 5;
        }
    }
});
