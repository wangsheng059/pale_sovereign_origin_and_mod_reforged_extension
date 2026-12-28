// T3 Battle Monk signature passive: Penitent Iron Heart (苦修铁心) + Martyr's Last Stand (殉道死战).
this.pale_crusader_penitent_resolve_trait <- ::inherit("scripts/skills/traits/character_trait", {
    m = {},
    function create()
    {
        this.character_trait.create();
        this.m.ID = "trait.pale_crusader_penitent_resolve";
        this.m.Name = "苦修铁心";
        this.m.Description = "在生死边缘磨砺出的苦修圣心：每一次闪避刀锋或浴血受创都会凝聚苦修印记，贴身闪避更能以圣戒震麻对手；生命值跌破半数后死战不退。";
        this.m.Icon = "ui/traits/pale_crusader_penitent.png";
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/special.png", text = "受难蓄势：每闪避 1 次近战攻击或承受 1 次生命伤害叠 1 层【苦修印记】（上限 4 层：每层受伤 −3%、近战穿甲伤害比例 +3%、近战伤害 +4%）" },
            { id = 11, type = "text", icon = "ui/icons/melee_defense.png", text = "圣戒反震：闪避相邻 1 格敌人的近战攻击时，令攻击者承受 +4 疲劳且下一次攻击前近战技能 −5" },
            { id = 12, type = "text", icon = "ui/icons/bravery.png", text = "殉道死战：生命值低于 50% 时免疫溃逃且近战伤害 +12%" }
        ];
    }

    function addPenitentStack()
    {
        local c = this.getContainer();
        if (c == null || ::MSU.isNull(c))
            return;
        local actor = c.getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || actor.isDying())
            return;
        local eff = c.getSkillByID("effects.pale_crusader_penitent_stack");
        if (eff == null)
        {
            eff = ::new("scripts/skills/effects/pale_crusader_penitent_stack_effect");
            c.add(eff);
        }
        else
        {
            eff.addStack();
        }
    }

    function onUpdate( _properties )
    {
        local actor = this.getContainer().getActor();
        if (actor != null && !::MSU.isNull(actor) && actor.getHitpointsPct() < 0.5)
        {
            _properties.MeleeDamageMult *= 1.12;
            try
            {
                if (_properties.MV_ForbiddenMoraleStates.find(::Const.MoraleState.Fleeing) == null)
                    _properties.MV_ForbiddenMoraleStates.push(::Const.MoraleState.Fleeing);
            }
            catch (e) {}
        }
    }

    function onMissed( _attacker, _skill )
    {
        if (_skill == null || _skill.isRanged())
            return;
        this.addPenitentStack();

        local actor = this.getContainer().getActor();
        if (_attacker == null || ::MSU.isNull(_attacker) || !_attacker.isAlive() || _attacker.isDying())
            return;
        if (actor == null || ::MSU.isNull(actor) || !actor.isPlacedOnMap() || !_attacker.isPlacedOnMap())
            return;
        if (actor.getTile().getDistanceTo(_attacker.getTile()) == 1)
        {
            _attacker.setFatigue(::Math.min(_attacker.getFatigueMax(), _attacker.getFatigue() + 4));
            local daze = _attacker.getSkills().getSkillByID("effects.pale_crusader_recoil_daze");
            if (daze == null)
            {
                daze = ::new("scripts/skills/effects/pale_crusader_recoil_daze_effect");
                _attacker.getSkills().add(daze);
            }
            daze.m.CausedBy = _skill.getID();
            _attacker.setDirty(true);
        }
    }

    function onDamageReceived( _attacker, _damageHitpoints, _damageArmor )
    {
        if (_damageHitpoints > 0)
            this.addPenitentStack();
    }
});
