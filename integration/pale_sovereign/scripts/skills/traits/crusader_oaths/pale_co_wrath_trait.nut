// Enemy-safe Oath of Wrath for two-handed / double-gripping Crusader Oathbringers.
this.pale_co_wrath_trait <- ::inherit("scripts/skills/traits/character_trait", {
    m = {},
    function create()
    {
        this.character_trait.create();
        this.m.ID = "trait.pale_co_wrath";
        this.m.Name = "愤怒誓言";
        this.m.Description = "弃绝怯懦防守，以狂暴雷霆之势将异端与枯骨一刀斩首。";
        this.m.Icon = "ui/traits/trait_icon_81.png";
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/melee_skill.png", text = "近战防御 −5、远程防御 −10；持双手或双握近战武器时，近战技能 +15、致死/斩首率 ×3" }
        ];
    }

    function onUpdate( _properties )
    {
        _properties.MeleeDefense -= 5;
        _properties.RangedDefense -= 10;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor))
            return;
        local mh = actor.getMainhandItem();
        local oh = actor.getOffhandItem();
        if (mh != null && mh.isItemType(::Const.Items.ItemType.MeleeWeapon)
            && (mh.isItemType(::Const.Items.ItemType.TwoHanded) || oh == null))
        {
            _properties.MeleeSkill += 15;
            _properties.FatalityChanceMult *= 3.0;
        }
    }
});
