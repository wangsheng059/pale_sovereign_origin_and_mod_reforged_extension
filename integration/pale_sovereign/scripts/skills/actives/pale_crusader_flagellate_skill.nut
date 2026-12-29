// T2 Penitent Monk active: Penitent Flagellation (苦行鞭挞).
// 2 AP / 0 Fat / Cooldown 2 rounds / Self: -6 HP (requires HP > 15), restores 20 Fat, cleanses 1 bleed/poison, grants 2-turn Fervor.
this.pale_crusader_flagellate_skill <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0
    },
    function create()
    {
        this.m.ID = "actives.pale_crusader_flagellate";
        this.m.Name = "苦行鞭挞";
        this.m.Description = "以苦修荆棘铁鞭抽打自身（损耗 6 点生命值），立即恢复 20 点疲劳、清除 1 层流血与中毒，并进入 2 回合【苦修狂热】。";
        this.m.Icon = "skills/pale_crusader_flagellate.png";
        this.m.IconDisabled = "skills/pale_crusader_flagellate_sw.png";
        this.m.Overlay = "pale_crusader_flagellate";
        this.m.SoundOnUse = [
            "sounds/combat/flail_hit_01.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.NonTargeted + 5;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = false;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.ActionPointCost = 2;
        this.m.FatigueCost = 0;
    }

    function addResources()
    {
        this.skill.addResources();
        ::Tactical.addResource("gfx/pale_crusader_fx.png");
    }

    function onCombatStarted() { this.m.CooldownLeft = 0; }
    function onTurnStart()
    {
        if (this.m.CooldownLeft > 0)
            --this.m.CooldownLeft;
    }

    function isUsable()
    {
        if (this.m.CooldownLeft > 0 || !this.skill.isUsable())
            return false;
        local actor = this.getContainer().getActor();
        return actor != null && !::MSU.isNull(actor) && actor.getHitpoints() > 15;
    }

    function onUse( _user, _targetTile )
    {
        if (_user.getHitpoints() <= 15)
            return false;
        this.m.CooldownLeft = 3; // 2-round cooldown
        _user.setHitpoints(_user.getHitpoints() - 6);
        _user.setFatigue(::Math.max(0, _user.getFatigue() - 20));

        local sk = _user.getSkills();
        local bleed = sk.getSkillByID("effects.bleeding");
        if (bleed != null)
            bleed.removeSelf();
        foreach (pid in ["effects.spider_poison", "effects.goblin_poison", "effects.poison"])
        {
            if (sk.hasSkill(pid))
            {
                sk.removeByID(pid);
                break;
            }
        }

        local eff = sk.getSkillByID("effects.pale_crusader_flagellate_fervor");
        if (eff != null)
            eff.m.TurnsLeft = 2;
        else
            sk.add(::new("scripts/skills/effects/pale_crusader_flagellate_fervor_effect"));
        _user.setDirty(true);
        ::PaleSovereign.playCrusaderSkillFX("flagellate", _user.isPlacedOnMap() ? _user.getTile() : null);
        local bonus=_user.getSkills().getSkillByID("effects.pale_crusader_flagellate_fervor");
        if (bonus!=null) bonus.m.FHSpent <- false;
        return true;
    }
});
