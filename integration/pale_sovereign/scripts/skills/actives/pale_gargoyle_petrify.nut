// Gargoyle Grounded Defensive Skill: (3 AP, 12 Fatigue, 2T CD, ground-only self buff: 1T -25% dmg received + stun/knockback immune)
this.pale_gargoyle_petrify <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0
    },

    function create()
    {
        this.m.ID = "actives.pale_gargoyle_petrify";
        this.m.Name = "石化";
        this.m.Description = "落地收翼将躯体凝固为黑曜岩雕像 1 回合，受到的所有伤害降低 25%，且免疫击晕与击退。";
        this.m.Icon = "skills/pale_gargoyle_petrify.png";
        this.m.IconDisabled = "skills/pale_gargoyle_petrify_sw.png";
        this.m.Overlay = "pale_gargoyle_petrify";
        this.m.SoundOnUse = [
            "sounds/combat/armor_halfplate_impact_01.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.NonTargeted;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = false;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.ActionPointCost = 3;
        this.m.FatigueCost = 12;
        this.m.MinRange = 0;
        this.m.MaxRange = 0;

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "registerSkillLayerRule" in ::PaleSovereign.Flight)
        {
            ::PaleSovereign.Flight.registerSkillLayerRule(this.m.ID, "ground_only");
        }
    }

    function addResources()
    {
        this.skill.addResources();
        if ("PaleSovereign" in ::getroottable() && "addFlightSkillFXResources" in ::PaleSovereign)
            ::PaleSovereign.addFlightSkillFXResources();
    }

    function onCombatStarted()
    {
        this.m.CooldownLeft = 0;
    }

    function onTurnStart()
    {
        if (this.m.CooldownLeft > 0)
            this.m.CooldownLeft -= 1;
    }

    function isUsable()
    {
        if (this.m.CooldownLeft > 0)
            return false;
        local actor = this.getContainer().getActor();
        if (actor == null)
            return false;
        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(actor))
            return false;
        if (actor.getSkills().hasSkill("effects.pale_gargoyle_petrified"))
            return false;
        return this.skill.isUsable();
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        ret.push({
            id = 6,
            type = "text",
            icon = "ui/icons/special.png",
            text = "直至下回合开始，受到的所有伤害降低 " + ::MSU.Text.colorPositive("25%") + "，免疫击晕与击退（仅限地面使用）"
        });
        if (this.m.CooldownLeft > 0)
            ret.push({ id = 9, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("还需冷却 " + this.m.CooldownLeft + " 回合") });
        return ret;
    }

    function onUse( _user, _targetTile )
    {
        this.m.CooldownLeft = 2;
        if ("PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
            ::PaleSovereign.playFlightSkillFX("gargoyle_petrify", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);
        _user.getSkills().add(::new("scripts/skills/effects/pale_gargoyle_petrified_effect"));
        return true;
    }
});
