// Nether Reaper Tier-3 active skill ("幽冥穿行"): 4 AP, 18 Fat, 1/round, range 1-2.
// Teleports ignoring ZoC to an empty adjacent tile next to target and strikes with mainhand weapon (+35 pp armor penetration).
// Killing the target refreshes 1 stack of Physical Immunity (non-stacking).
this.pale_nether_step <- ::inherit("scripts/skills/skill", {
    m = {
        PaleTierSkill = true,
        TierTalent = "nether_step",
        UsedRound = -1,
        ActiveStrike = false
    },

    function create()
    {
        this.m.ID = "actives.pale_nether_step";
        this.m.Name = "幽冥穿行";
        this.m.Description = "化作一道寒影无视控制区滑行至 2 格内目标身旁，以主手武器发动穿甲 +35 个百分点的凌厉一击；若击杀目标，立刻刷新 1 层「物理抗性」（不叠加）。";
        this.m.Icon = "skills/pale_nether_step.png";
        this.m.IconDisabled = "skills/pale_nether_step_sw.png";
        this.m.Overlay = "";
        this.m.SoundOnUse = [
            "sounds/enemies/rf_banshee_move_01.wav",
            "sounds/enemies/rf_banshee_move_02.wav",
            "sounds/enemies/rf_banshee_move_03.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsTargetingActor = true;
        this.m.IsAttack = true;
        this.m.IsWeaponSkill = false;
        this.m.IsSerialized = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 18;
        this.m.MinRange = 1;
        this.m.MaxRange = 2;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.add(::Const.Damage.DamageType.Cutting);
    }

    function configure( _key )
    {
        this.m.TierTalent = _key;
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/direct_damage.png", text = "距离 1–2 格，每回合限 1 次。无视控制区滑行至目标相邻空格，立刻以主手近战武器发动一次攻击，穿甲伤害比例额外 +35 个百分点。" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/special.png", text = "若此击击杀目标，立刻刷新 1 层「物理抗性」（不叠加）。" });
        if (this.m.UsedRound == ::Time.getRound() && ::Tactical.isActive())
            ret.push({ id = 12, type = "text", icon = "ui/icons/warning.png", text = ::MSU.Text.colorNegative("本回合已使用。") });
        return ret;
    }

    function onCombatStarted()
    {
        this.m.UsedRound = -1;
        this.m.ActiveStrike = false;
    }

    function isUsable()
    {
        local actor = this.getContainer().getActor();
        local weapon = actor != null ? actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand) : null;
        local hasMelee = weapon != null && weapon.isItemType(::Const.Items.ItemType.MeleeWeapon);
        return hasMelee && this.m.UsedRound != ::Time.getRound() && !actor.getCurrentProperties().IsRooted && this.skill.isUsable();
    }

    function getLanding( _origin, _target )
    {
        if (_origin.getDistanceTo(_target) == 1)
            return _origin;
        local landing = null;
        local best = 4;
        foreach (tile in ::PaleSovereign.area(_target))
        {
            if (tile.ID == _target.ID || !tile.IsEmpty || ::Math.abs(tile.Level - _target.Level) > 3)
                continue;
            local dist = _origin.getDistanceTo(tile);
            if (dist < best)
            {
                best = dist;
                landing = tile;
            }
        }
        return landing;
    }

    function onVerifyTarget( _origin, _tile )
    {
        local dist = _origin.getDistanceTo(_tile);
        return dist >= 1 && dist <= 2 && this.skill.onVerifyTarget(_origin, _tile)
            && ::PaleSovereign.isEnemy(this.getContainer().getActor(), _tile)
            && this.getLanding(_origin, _tile) != null;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (this.m.ActiveStrike && _skill == this)
        {
            local actor = this.getContainer().getActor();
            local weapon = actor != null ? actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand) : null;
            if (weapon != null)
            {
                _properties.DamageRegularMin += weapon.m.RegularDamage;
                _properties.DamageRegularMax += weapon.m.RegularDamageMax;
                _properties.DamageArmorMult *= weapon.m.ArmorDamageMult;
                _properties.DamageDirectMult = weapon.m.DirectDamageMult;
            }
            _properties.DamageDirectAdd += 0.35;
        }
    }

    function onUse( _user, _tile )
    {
        if (!this.isUsable() || !this.onVerifyTarget(_user.getTile(), _tile))
            return false;
        local dest = this.getLanding(_user.getTile(), _tile);
        local target = _tile.getEntity();
        this.m.UsedRound = ::Time.getRound();
        if (dest.ID == _user.getTile().ID)
        {
            this.performStrike(_user, target);
            return true;
        }
        this.getContainer().setBusy(true);
        ::Tactical.getNavigator().teleport(_user, dest, this.onStepLanded.bindenv(this), { Target = target }, false, 3.0);
        return true;
    }

    function onStepLanded( _user, _tag )
    {
        this.getContainer().setBusy(false);
        this.performStrike(_user, _tag.Target);
    }

    function performStrike( _user, _target )
    {
        local S = ::PaleSovereign;
        if (!S.tierActorOnMap(_user) || !S.tierActorOnMap(_target) || _target.isAlliedWith(_user))
            return;
        local wasAlive = _target.isAlive() && !_target.isDying();
        this.m.ActiveStrike = true;
        try { this.attackEntity(_user, _target); }
        catch (e) { this.m.ActiveStrike = false; throw e; }
        this.m.ActiveStrike = false;
        if (wasAlive && (_target == null || ::MSU.isNull(_target) || !_target.isAlive() || _target.isDying()))
        {
            local ward = _user.getSkills().getSkillByID("effects.pale_ghost_ward");
            if (ward != null)
                ward.refreshWard(true);
        }
    }
});
