// Mourning Banshee Tier-3 skill ("哀伤尖嚎" + passive "呜咽微帷"):
// Active: 6 AP, 22 Fat, 4-tile AoE terror (closer enemies suffer steeper resolve penalty; shaken targets get Grieving Malaise).
// Passive (1/round): melee attackers below Steady morale must pass a morale check or their attack deals 0 damage.
this.pale_banshee_wail <- ::inherit("scripts/skills/skill", {
    m = {
        PaleTierSkill = true,
        TierTalent = "banshee_wail",
        UsedInBattle = false,
        VeilUsedRound = -1,
        VeilBlocking = false
    },

    function create()
    {
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.ID = "actives.pale_banshee_wail";
        this.m.Name = "哀伤尖嚎";
        this.m.Description = "致敬重铸哀伤女妖的绝望悲嚎。主动（每场战斗限 1 次）：震撼 4 格内所有敌人（越近决心惩罚越高），士气跌落者陷入「悲痛萎靡」。被动【呜咽微帷】：每回合限 1 次，士气低于「稳定」的近战者攻击前须过一次士气检定，失败则此次攻击无效。";
        this.m.Icon = "skills/pale_banshee_wail.png";
        this.m.IconDisabled = "skills/pale_banshee_wail_sw.png";
        this.m.Overlay = "";
        this.m.SoundOnUse = [
            "sounds/enemies/rf_wail_skill_01.wav",
            "sounds/enemies/rf_wail_skill_02.wav",
            "sounds/enemies/rf_wail_skill_03.wav",
            "sounds/enemies/rf_wail_skill_04.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted;
        this.m.IsActive = true;
        this.m.IsTargeted = false;
        this.m.IsAttack = false;
        this.m.IsWeaponSkill = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsSerialized = false;
        this.m.ActionPointCost = 6;
        this.m.FatigueCost = 22;
        this.m.MinRange = 0;
        this.m.MaxRange = 0;
    }

    function configure( _key )
    {
        this.m.TierTalent = _key;
    }

    function isUsable()
    {
        return this.skill.isUsable() && !this.m.UsedInBattle;
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/bravery.png", text = "主动（每场战斗限 1 次）：令 4 格内所有敌人进行精神士气检定（1/2/3/4 格基础惩罚 −20/−15/−10/−5，另计自身决心/恐惧与怨嚎刺骨），士气跌落者陷入【悲痛萎靡】。" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/special.png", text = "被动【呜咽微帷】（每回合限 1 次）：士气低于「稳定」的近战攻击者须先通过一次士气检定，失败则攻击无效。" });
        if (this.m.UsedInBattle && ::Tactical.isActive())
            ret.push({ id = 12, type = "text", icon = "ui/icons/warning.png", text = ::MSU.Text.colorNegative("本场战斗已使用过哀伤尖嚎。") });
        return ret;
    }

    function onCombatStarted()
    {
        this.m.UsedInBattle = false;
        this.m.VeilUsedRound = -1;
        this.m.VeilBlocking = false;
    }

    function onCombatFinished()
    {
        this.skill.onCombatFinished();
        this.m.UsedInBattle = false;
        this.m.VeilUsedRound = -1;
        this.m.VeilBlocking = false;
    }

    function onUse( _user, _targetTile )
    {
        this.m.UsedInBattle = true;
        local myTile = _user.getTile();
        local bravery = _user.getBravery();
        local extra = 0;
        if (_user.getSkills().hasSkill("perk.fearsome"))
            extra += ::Math.max(0, ::Math.floor((bravery - 15) * 0.15));
        if (_user.getSkills().hasSkill("trait.pale_ghost_wailing"))
            extra += 5;

        local grief = _user.getSkills().getSkillByID("effects.pale_grief_echo");
        local targets = [];
        foreach (faction in ::Tactical.Entities.getAllInstances())
        {
            foreach (e in faction)
            {
                if (e != null && e.isAlive() && !e.isDying() && e.isPlacedOnMap() && !e.isAlliedWith(_user)
                    && myTile.getDistanceTo(e.getTile()) <= 4)
                    targets.push(e);
            }
        }
        foreach (e in targets)
        {
            if (!e.isAlive() || e.isDying())
                continue;
            local dist = myTile.getDistanceTo(e.getTile());
            local distPen = ::Math.max(5, 25 - dist * 5);
            local dropped = e.checkMorale(-1, -(distPen + extra), ::Const.MoraleCheckType.MentalAttack);
            if (dropped)
            {
                if (!e.getSkills().hasSkill("effects.rf_grieving_malaise"))
                {
                    try { e.getSkills().add(::new("scripts/skills/effects/rf_grieving_malaise_effect")); } catch (err) {}
                }
                if (grief != null)
                    grief.onGhostMoraleCheckFailed(e);
            }
        }
        if (grief != null)
            grief.spreadGriefMalaise(_user);
        return true;
    }

    // Passive "呜咽微帷": once per round, melee attackers below Steady must pass a morale check or deal 0 damage.
    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        local atkInfo = null;
        try { atkInfo = ::Tactical.State.MV_getCurrentAttackInfo(); } catch (e) { atkInfo = null; }
        if (atkInfo == null || _attacker == null || ::MSU.isNull(_attacker) || _skill == null || !_skill.isAttack() || _skill.isRanged())
            return;
        if (this.m.VeilUsedRound == ::Time.getRound())
            return;
        local m = _attacker.getMoraleState();
        if (m == ::Const.MoraleState.Ignore || m >= ::Const.MoraleState.Steady)
            return;
        // Do not consume veil if Physical Immunity is already negating this hit.
        local ward = this.getContainer() != null ? this.getContainer().getSkillByID("effects.pale_ghost_ward") : null;
        if (ward != null && ward.m.Charges > 0)
            return;

        this.m.VeilUsedRound = ::Time.getRound();
        local diff = ::Const.Morale.RallyBaseDifficulty;
        if (this.getContainer() != null && this.getContainer().hasSkill("trait.pale_ghost_wailing"))
            diff -= 5;
        if (!_attacker.checkMorale(0, diff))
        {
            _properties.DamageReceivedTotalMult = 0.0;
            this.m.VeilBlocking = true;
        }
    }

    function onDamageReceived( _attacker, _damageHitpoints, _damageArmor )
    {
        if (!this.m.VeilBlocking)
            return;
        this.m.VeilBlocking = false;
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor != null && !actor.isHiddenToPlayer() && _attacker != null)
        {
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_attacker) + " 在【呜咽微帷】的悲泣中手软失措，攻击未能造成伤害！");
            local veilSounds = [
                "sounds/enemies/rf_whimpering_veil_01.wav",
                "sounds/enemies/rf_whimpering_veil_02.wav",
                "sounds/enemies/rf_whimpering_veil_03.wav"
            ];
            ::Sound.play(veilSounds[::Math.rand(0, veilSounds.len() - 1)], ::Const.Sound.Volume.Skill, actor.getPos());
        }
    }
});
