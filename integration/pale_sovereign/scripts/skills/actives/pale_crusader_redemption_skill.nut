// T4 High Priest & Boss Cardinal exclusive heal: Word of Redemption (救赎圣言).
// 5 AP / 25 Fat / Range 1-5 / Cooldown 2 rounds / Max 3 uses per battle.
this.pale_crusader_redemption_skill <- ::inherit("scripts/skills/skill", {
    m = {
        UsesLeft = 2,
        MaxUses = 2,
        CooldownLeft = 0
    },
    function create()
    {
        this.m.ID = "actives.pale_crusader_redemption";
        this.m.Name = "救赎圣言";
        this.m.Description = "以圣廷至高圣言抚平重创盟友的伤口：为生命值低于 65% 的友军恢复 35–48 点生命值、12 点疲劳并清除流血与中毒（大审判官每场 2 次，红衣主教每场 3 次）。";
        this.m.Icon = "skills/pale_crusader_redemption.png";
        this.m.IconDisabled = "skills/pale_crusader_redemption_sw.png";
        this.m.Overlay = "pale_crusader_redemption";
        this.m.SoundOnUse = [
            "sounds/combat/inspire_01.wav",
            "sounds/combat/inspire_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 4;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsVisibleTileNeeded = false;
        this.m.ActionPointCost = 5;
        this.m.FatigueCost = 25;
        this.m.MinRange = 1;
        this.m.MaxRange = 5;
        this.m.MaxLevelDifference = 4;
    }

    function addResources()
    {
        this.skill.addResources();
        ::Tactical.addResource("gfx/pale_crusader_fx.png");
    }

    function onCombatStarted()
    {
        this.m.UsesLeft = this.m.MaxUses;
        this.m.CooldownLeft = 0;
    }

    function onTurnStart()
    {
        if (this.m.CooldownLeft > 0)
            --this.m.CooldownLeft;
    }

    function isUsable()
    {
        return this.m.UsesLeft > 0 && this.m.CooldownLeft <= 0 && this.skill.isUsable();
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (!this.skill.onVerifyTarget(_originTile, _targetTile))
            return false;
        if (!_targetTile.IsOccupiedByActor)
            return false;
        local t = _targetTile.getEntity();
        return t != null && !::MSU.isNull(t) && t.isAlive() && !t.isDying()
            && t.isAlliedWith(this.getContainer().getActor())
            && t.getHitpointsPct() < 0.65;
    }

    function onUse( _user, _targetTile )
    {
        local target = _targetTile.getEntity();
        if (target == null || ::MSU.isNull(target) || !target.isAlive())
            return false;
        this.m.UsesLeft = ::Math.max(0, this.m.UsesLeft - 1);
        this.m.CooldownLeft = 3; // 2 rounds cooldown

        local oldHP=target.getHitpoints();
        local heal = ::Math.min(target.getHitpointsMax() - target.getHitpoints(), ::Math.rand(35, 48));
        if (heal > 0)
            target.setHitpoints(target.getHitpoints() + heal);
        heal=::Math.max(0,target.getHitpoints()-oldHP);
        local echo=::Math.min(12,::Math.floor(heal*0.30).tointeger());
        if (echo) ::Elemental.support(_user,this,[target],2,echo,echo);
        target.setFatigue(::Math.max(0, target.getFatigue() - 12));

        local sk = target.getSkills();
        foreach (id in ["effects.bleeding", "effects.spider_poison", "effects.goblin_poison", "effects.poison"])
        {
            while (sk.hasSkill(id))
                sk.removeByID(id);
        }
        target.setDirty(true);
        ::PaleSovereign.playCrusaderSkillFX("redemption", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);

        if (!_user.isHiddenToPlayer() || !target.isHiddenToPlayer())
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + " 以【救赎圣言】为 " + ::Const.UI.getColorizedEntityName(target) + " 恢复了 " + heal + " 点生命值！");
        return true;
    }
});
