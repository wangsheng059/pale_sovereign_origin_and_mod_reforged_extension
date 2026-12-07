// Enemy-safe Oath of Valor: never enters Fleeing morale state.
this.pale_co_valor_trait <- ::inherit("scripts/skills/traits/character_trait", {
    m = {},
    function create()
    {
        this.character_trait.create();
        this.m.ID = "trait.pale_co_valor";
        this.m.Name = "英勇誓言";
        this.m.Description = "立誓战至最后一滴鲜血流尽，绝不临阵溃逃。";
        this.m.Icon = "ui/traits/trait_icon_78.png";
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/bravery.png", text = "死战到底，绝不会进入【溃逃】状态" }
        ];
    }

    function onUpdate( _properties )
    {
        try
        {
            if (_properties.MV_ForbiddenMoraleStates.find(::Const.MoraleState.Fleeing) == null)
                _properties.MV_ForbiddenMoraleStates.push(::Const.MoraleState.Fleeing);
        }
        catch (e) {}
    }
});
