// Signature skill of Witch Hunter Champion, Boss Malcolm, & Legendary Judgement Crossbow:
// 0 AP / 10 Fatigue / Range 1-7 / -15 defenses (-20 for Malcolm) for 2 turns / Max 2 uses per battle / Max 1 use per round.
this.pale_crusader_indictment_skill <- ::inherit("scripts/skills/skill", {
    m = {
        UsesLeft = 2,
        Penalty = 15,
        MaxUses = 2,
        LastRoundUsed = -1,
        FromJudgementCrossbow = false
    },
    function create()
    {
        this.m.ID = "actives.pale_crusader_indictment";
        this.m.Name = "诉罪";
        this.m.Description = "高声宣读圣廷讨伐罪状，以不可逃避的审判圣印锁定远处的异端或亡灵法师，令其暴露在全军火力之下。";
        this.m.Icon = "skills/pale_crusader_indictment.png";
        this.m.IconDisabled = "skills/pale_crusader_indictment_sw.png";
        this.m.Overlay = "pale_crusader_indictment";
        this.m.SoundOnUse = [
            "sounds/combat/inspire_01.wav",
            "sounds/combat/inspire_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 2;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsRanged = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsShowingProjectile = false;
        this.m.IsUsingHitchance = false;
        this.m.IsDoingForwardMove = false;
        this.m.IsVisibleTileNeeded = true;
        this.m.ActionPointCost = 0;
        this.m.FatigueCost = 10;
        this.m.MinRange = 1;
        this.m.MaxRange = 7;
        this.m.MaxLevelDifference = 4;
    }

    function addResources()
    {
        this.skill.addResources();
        ::Tactical.addResource("gfx/pale_crusader_fx.png");
    }

    function isDesecratedCrossbowCast()
    {
        if (!this.m.FromJudgementCrossbow)
            return false;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor))
            return false;
        local w = actor.getMainhandItem();
        return w != null && ::PaleSovereign.isDesecratedItem(w);
    }

    function onAfterUpdate( _properties )
    {
        this.m.ActionPointCost = 0;
        this.m.FatigueCost = this.isDesecratedCrossbowCast() ? 22 : 10;
    }

    function getTooltip()
    {
        local ret = this.getDefaultTooltip();
        ret.push({
            id = 10,
            type = "text",
            icon = "ui/icons/melee_defense.png",
            text = "令目标陷入 2 回合【罪责缠身】：近战防御 [color=" + ::Const.UI.Color.NegativeValue + "]−" + this.m.Penalty + "[/color]、远程防御 [color=" + ::Const.UI.Color.NegativeValue + "]−" + this.m.Penalty + "[/color]"
        });
        ret.push({
            id = 11,
            type = "text",
            icon = "ui/icons/special.png",
            text = "本场剩余可用次数：[color=" + ::Const.UI.Color.PositiveValue + "]" + this.m.UsesLeft + " / " + this.m.MaxUses + "[/color]（每回合限用 1 次）"
        });
        if (this.isDesecratedCrossbowCast())
        {
            ret.push({
                id = 12,
                type = "text",
                icon = "ui/icons/warning.png",
                text = "[color=" + ::Const.UI.Color.NegativeValue + "]堕圣反噬：施放时额外消耗 12 点疲劳并自损 4 点生命值[/color]"
            });
        }
        return ret;
    }

    function onCombatStarted()
    {
        this.m.UsesLeft = this.m.MaxUses;
        this.m.LastRoundUsed = -1;
    }

    function onCombatFinished()
    {
        this.skill.onCombatFinished();
        this.m.UsesLeft = this.m.MaxUses;
        this.m.LastRoundUsed = -1;
    }

    function isUsable()
    {
        if (!this.skill.isUsable())
            return false;
        if (this.m.UsesLeft <= 0)
            return false;
        if (("State" in ::Tactical) && ::Tactical.State != null && ::Time.getRound() == this.m.LastRoundUsed)
            return false;
        if (this.isDesecratedCrossbowCast())
        {
            local actor = this.getContainer().getActor();
            if (actor != null && actor.getHitpoints() <= 4)
                return false;
        }
        return true;
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (!this.skill.onVerifyTarget(_originTile, _targetTile))
            return false;
        if (!_targetTile.IsOccupiedByActor)
            return false;
        local target = _targetTile.getEntity();
        local user = this.getContainer().getActor();
        if (target == null || ::MSU.isNull(target) || !target.isAlive() || target.isDying() || target.isAlliedWith(user))
            return false;
        return true;
    }

    function onUse( _user, _targetTile )
    {
        if (!_targetTile.IsOccupiedByActor)
            return false;
        local target = _targetTile.getEntity();
        if (target == null || ::MSU.isNull(target) || !target.isAlive())
            return false;

        this.m.UsesLeft = ::Math.max(0, this.m.UsesLeft - 1);
        if (("State" in ::Tactical) && ::Tactical.State != null)
            this.m.LastRoundUsed = ::Time.getRound();

        local eff = target.getSkills().getSkillByID("effects.pale_crusader_indicted");
        local firstMark=eff==null && ::Elemental.enabled() && ::Elemental.holyTarget(target);
        if (eff != null)
            {
                eff.m.Penalty = this.m.Penalty;
                eff.refreshTurns(2);
                target.getSkills().update();
            }
        else
            {
                eff=::new("scripts/skills/effects/pale_crusader_indicted_effect");
                eff.m.Penalty=this.m.Penalty;
                target.getSkills().add(eff);
            }
        target.setDirty(true);

        if (this.isDesecratedCrossbowCast() && _user.getHitpoints() > 4)
        {
            _user.setHitpoints(_user.getHitpoints() - 4);
            _user.setDirty(true);
        }

        if (!_user.isHiddenToPlayer() || !target.isHiddenToPlayer())
        {
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + " 高声宣读罪状，向 "
                + ::Const.UI.getColorizedEntityName(target) + " 降下「诉罪」（近战防御 −" + this.m.Penalty + "、远程防御 −" + this.m.Penalty + "，持续 2 回合）！");
        }
        this.spawnIcon("pale_crusader_indicted", _targetTile);
        ::PaleSovereign.playCrusaderSkillFX("indictment", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile, {
            Desecrated = this.isDesecratedCrossbowCast()
        });
        if (firstMark) ::Elemental.deal(target,_user,this,6,::Math.rand(8,12));
        return true;
    }
});
