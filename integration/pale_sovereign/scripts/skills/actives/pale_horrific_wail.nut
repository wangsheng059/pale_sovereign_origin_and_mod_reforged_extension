// Active skill granted by perk.pale_ud_horrific_wail ("凄厉哀嚎"):
// 5 AP, 18 Fat, range 1-3: triggers 2 mental morale checks on target; each failure inflicts -5 MDef for the current round.
this.pale_horrific_wail <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.ID = "actives.pale_horrific_wail";
        this.m.Name = "凄厉哀嚎";
        this.m.Description = "发出刺透骨髓的怨毒哀嚎，对 1–3 格内的目标连续施加 2 次精神士气检定（受自身决心与恐惧加成）。每失败 1 次，目标当回合近战防御 −5。";
        this.m.Icon = "skills/pale_ud_horrific_wail.png";
        this.m.IconDisabled = "skills/pale_ud_horrific_wail_sw.png";
        this.m.Overlay = "";
        this.m.SoundOnUse = [
            "sounds/enemies/horrific_scream_01.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsTargetingActor = true;
        this.m.IsAttack = false;
        this.m.IsWeaponSkill = false;
        this.m.IsVisibleTileNeeded = true;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsSerialized = false;
        this.m.ActionPointCost = 5;
        this.m.FatigueCost = 18;
        this.m.MinRange = 1;
        this.m.MaxRange = 3;
        this.m.MaxLevelDifference = 4;
    }

    function computeMoraleDiff( _user )
    {
        local bravery = _user != null ? _user.getBravery() : 100;
        local penalty = 0;
        if (_user != null && _user.getSkills().hasSkill("perk.fearsome"))
            penalty += ::Math.max(0, ::Math.floor((bravery - 15) * 0.20));
        else if (bravery > 100)
            penalty += ::Math.floor((bravery - 100) * 0.15);
        if (_user != null && _user.getSkills().hasSkill("trait.pale_ghost_wailing"))
            penalty += 5;
        return -penalty;
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        local diff = this.computeMoraleDiff(actor);
        ret.push({ id = 10, type = "text", icon = "ui/icons/bravery.png", text = "距离 1–3 格。对目标连续触发 2 次精神士气检定（当前决心惩罚 " + diff + "）；每失败 1 次使目标当回合近战防御 −5。" });
        return ret;
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        return this.skill.onVerifyTarget(_originTile, _targetTile)
            && ::PaleSovereign.isEnemy(this.getContainer().getActor(), _targetTile);
    }

    function onUse( _user, _targetTile )
    {
        local target = _targetTile.getEntity();
        if (target == null || ::MSU.isNull(target) || !target.isAlive() || target.isDying())
            return false;

        local diff = this.computeMoraleDiff(_user);
        local grief = _user.getSkills().getSkillByID("effects.pale_grief_echo");
        local fails = 0;
        for (local i = 0; i < 2; ++i)
        {
            if (!target.isAlive() || target.isDying())
                break;
            local dropped = target.checkMorale(-1, diff, ::Const.MoraleCheckType.MentalAttack);
            if (dropped)
            {
                ++fails;
                if (grief != null)
                    grief.onGhostMoraleCheckFailed(target);
            }
        }
        if (fails > 0 && target.isAlive() && !target.isDying())
        {
            local fx = target.getSkills().getSkillByID("effects.pale_wail_shaken");
            if (fx == null)
            {
                fx = ::new("scripts/skills/effects/pale_wail_shaken_effect");
                fx.m.Stacks = fails;
                target.getSkills().add(fx);
            }
            else
            {
                fx.m.Stacks += fails;
            }
            target.getSkills().update();
        }
        if (grief != null)
            grief.spreadGriefMalaise(_user);
        return true;
    }
});
