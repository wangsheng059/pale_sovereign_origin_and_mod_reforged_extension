// T4 Witch Hunter Champion & Boss Malcolm signature passive: Silver Heart-Piercer (圣银穿心).
this.pale_crusader_heretic_bane_trait <- ::inherit("scripts/skills/traits/character_trait", {
    m = {
        LastReloadRound = -1
    },
    function create()
    {
        this.character_trait.create();
        this.m.ID = "trait.pale_crusader_heretic_bane";
        this.m.Name = "圣银穿心";
        this.m.Description = "专司猎杀死灵巫师的圣银刻纹弩矢，能穿透掩体直击罪人要害，并在得手瞬间一气呵成拉弦上膛。";
        this.m.Icon = "ui/traits/pale_crusader_heretic_bane.png";
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/direct_damage.png", text = "射击带有【罪责缠身】或具备亡灵法师身份的目标时，无视 15% 掩体阻挡惩罚且穿甲伤害比例 [color=" + ::Const.UI.Color.PositiveValue + "]+15%[/color]" },
            { id = 11, type = "text", icon = "ui/icons/ranged_skill.png", text = "每回合首次使用弩击杀目标时，立即快速装填，不消耗行动点。敌方射手需消耗 1 支弩矢。" }
        ];
    }

    function isPriorityHeretic( _target )
    {
        if (_target == null || ::MSU.isNull(_target))
            return false;
        local sk = _target.getSkills();
        if (sk != null && sk.hasSkill("effects.pale_crusader_indicted"))
            return true;
        if (::PaleSovereign.isChief(_target))
            return true;
        try
        {
            if (_target.getType() == ::Const.EntityType.Necromancer)
                return true;
        }
        catch (e) {}
        try
        {
            local bg = _target.getBackground();
            if (bg != null && (bg.getID() == "background.pale_necromancer" || bg.getID() == "background.bgp_necromancer"))
                return true;
        }
        catch (e2) {}
        if (sk != null && (sk.hasSkill("actives.bgp_necro_raise") || sk.hasSkill("actives.bgp_necro_raise_dead") || sk.hasSkill("actives.raise_undead")))
            return true;
        return false;
    }

    function onCombatStarted()
    {
        this.m.LastReloadRound = -1;
    }

    function onCombatFinished()
    {
        this.character_trait.onCombatFinished();
        this.m.LastReloadRound = -1;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != null && _skill.isRanged() && _skill.isAttack() && this.isPriorityHeretic(_targetEntity))
        {
            _properties.DamageDirectAdd += 0.15;
            _properties.RangedAttackBlockedChanceMult *= 0.85;
        }
    }

    function onTargetKilled( _targetEntity, _skill )
    {
        if (_skill == null || !_skill.isRanged())
            return;
        local round = ("State" in ::Tactical) && ::Tactical.State != null ? ::Time.getRound() : -1;
        if (round == this.m.LastReloadRound)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive())
            return;
        local w = actor.getMainhandItem();
        if (w != null && w.isWeaponType(::Const.Items.WeaponType.Crossbow) && w.getAmmoID()=="ammo.bolts" && !w.isLoaded())
        {
            if (::PaleSovereign.isHostileAmmoUser(actor))
            {
                local bolts=actor.getItems().getItemAtSlot(::Const.ItemSlot.Ammo);
                if (bolts==null || bolts.getAmmoType()!=::Const.Items.AmmoType.Bolts || bolts.getAmmo()<=0) return;
                bolts.consumeAmmo();
                local reload=actor.getSkills().getSkillByID("actives.reload_bolt");
                if (reload!=null && ::MSU.isEqual(reload.getItem(),w)) actor.getSkills().remove(reload);
            }
            w.setLoaded(true);
            this.m.LastReloadRound = round;
            if (!actor.isHiddenToPlayer())
                ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + " 借猎杀余势瞬间完成了弩矢装填（圣银穿心）！");
        }
    }
});
