// Spider family active skill: Web (吐网).
// 4 AP, 20 Fatigue, range 1-3, 1 use/battle (T1) or 2 uses/battle (T2), cooldown >= 2 rounds.
// Validates M.getNetBlock(target) (rejects ethereal/ghost/spectral riders and root-immune targets)
// and the size limit Reforged gives every net: base Reach >= NetImmune is too big.
// Applies vanilla web_effect + break_free_skill; venomfang_spider also applies spider_poison_effect.
this.pale_mount_web <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.pale_mount_web";
        this.m.Name = "吐网";
        this.m.Description = "驱使蛛魔喷吐黏网困住远处的敌人。";
        this.m.Icon = "skills/pale_mount_web.png";
        this.m.IconDisabled = "skills/pale_mount_web_sw.png";
        this.m.Overlay = "pale_mount_web";
        this.m.SoundOnUse = [
            "sounds/combat/throw_net_01.wav",
            "sounds/combat/throw_net_02.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/combat/break_free_net_01.wav",
            "sounds/combat/break_free_net_02.wav",
            "sounds/combat/break_free_net_03.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 14;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsTargetingActor = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsRanged = false;
        this.m.IsWeaponSkill = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsUsingHitchance = false;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 0;
        this.m.MinRange = 1;
        this.m.MaxRange = 3;
        this.m.MaxLevelDifference = 4;
    }

    function addResources()
    {
        this.skill.addResources();
        if ("PaleSovereign" in ::getroottable() && "addFlightSkillFXResources" in ::PaleSovereign)
            ::PaleSovereign.addFlightSkillFXResources();
    }

    function getRider()
    {
        local container = this.getContainer();
        if (container == null || ::MSU.isNull(container))
            return null;
        local actor = container.getActor();
        if (actor == null || ::MSU.isNull(actor))
            return null;
        return actor instanceof ::WeakTableRef ? actor.get() : actor;
    }

    function getState()
    {
        local actor = this.getRider();
        return actor == null ? null : ::PaleSovereign.Mounts.getState(actor);
    }

    function getMaxUses()
    {
        local state = this.getState();
        return ::PaleSovereign.Mounts.webLimit(state, this.getRider());
    }

    function getUsesUsed()
    {
        local state = this.getState();
        if (state == null)
            return 0;
        return ("WebUses" in state) ? state.WebUses : 0;
    }

    function getCooldownLeft()
    {
        local state = this.getState();
        if (state == null || !("LastWebRound" in state) || state.LastWebRound == null || !::Tactical.isActive())
            return 0;
        return ::Math.max(0, 2 - (::Time.getRound() - state.LastWebRound));
    }

    function isHidden()
    {
        local state = this.getState();
        return state == null || !state.Riding || state.Family.ID != "spider";
    }

    function getFatigueCost()
    {
        return 0;
    }

    function getMountFatigueCost()
    {
        return ::PaleSovereign.Mounts.MountFatWeb + ::PaleSovereign.Mounts.Traits.costDelta(this.getRider(),"Net");
    }

    function getBlockReason()
    {
        local actor = this.getRider();
        if (actor == null)
            return "无法使用";
        if (actor.getCurrentProperties().IsStunned)
            return "被击晕";
        if (this.getUsesUsed() >= this.getMaxUses())
            return "本场吐网次数已用尽";
        local cd = this.getCooldownLeft();
        if (cd > 0)
            return "还需冷却 " + cd + " 回合";
        local mFat = this.getMountFatigueCost();
        if (::PaleSovereign.Mounts.getMountFatigueAvailable(actor) < mFat)
            return ::PaleSovereign.Mounts.mountTiredText(actor, mFat);
        return null;
    }

    function isUsable()
    {
        if (this.isHidden() || this.getBlockReason() != null)
            return false;
        return this.skill.isUsable();
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        local state = this.getState();
        local maxUses = this.getMaxUses();
        local left = ::Math.max(0, maxUses - this.getUsesUsed());
        ret.push({
            id = 9,
            type = "text",
            icon = "ui/icons/fatigue.png",
            text = "消耗坐骑疲劳 " + ::MSU.Text.colorNegative("" + this.getMountFatigueCost()) + " 点（骑手 0 疲劳）"
        });
        ret.push({
            id = 10,
            type = "text",
            icon = "ui/icons/special.png",
            text = "射程 1–3 格，定身目标并削减其防御与主动值（对灵体、免疫定身者及巨型怪物无效）"
        });
        ret.push({
            id = 11,
            type = "text",
            icon = "ui/icons/special.png",
            text = "每场限 " + maxUses + " 次（剩余 " + left + " 次），冷却 2 回合"
        });
        if (state != null && ::PaleSovereign.Mounts.poisonWeb(state))
            ret.push({ id = 12, type = "text", icon = "ui/icons/special.png", text = "毒牙：同时使目标感染蛛毒" });
        local block = this.isHidden() ? null : this.getBlockReason();
        if (block != null)
            ret.push({ id = 13, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("不能使用：" + block) });
        return ret;
    }

    function getTargetBlock( _target )
    {
        if (_target == null || ::MSU.isNull(_target) || !_target.isAlive() || _target.isDying())
            return "无效目标";
        if (_target.getCurrentProperties().IsRooted)
            return "目标已被定身";
        local netBlock = ::PaleSovereign.Mounts.getNetBlock(_target);
        if (netBlock != null)
            return netBlock;
        if (_target.getBaseProperties().Reach >= ::Reforged.Reach.Default.NetImmune)
            return "体型过大，不会被网住";
        return null;
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (!this.skill.onVerifyTarget(_originTile, _targetTile))
            return false;
        local target = _targetTile.getEntity();
        return this.getTargetBlock(target) == null;
    }

    function getHitFactors( _targetTile )
    {
        local ret = [];
        if (_targetTile == null || !_targetTile.IsOccupiedByActor)
            return ret;
        local target = _targetTile.getEntity();
        local block = this.getTargetBlock(target);
        if (block != null)
            ret.push({ icon = "ui/tooltips/negative.png", text = block });
        else
            ret.push({ icon = "ui/tooltips/positive.png", text = "必定命中的蛛网定身" });
        return ret;
    }

    function applyWebVisual( _target )
    {
        try
        {
            local frontBrush = ::doesBrushExist("bust_web2") ? "bust_web2" : "bust_net_02";
            local backBrush = ::doesBrushExist("bust_web2_back") ? "bust_web2_back" : "bust_net_back_02";
            local rooted = _target.getSprite("status_rooted");
            if (rooted != null)
            {
                rooted.setBrush(frontBrush);
                rooted.Visible = true;
            }
            local rootedBack = _target.getSprite("status_rooted_back");
            if (rootedBack != null)
            {
                rootedBack.setBrush(backBrush);
                rootedBack.Visible = true;
            }
        }
        catch (e) {}
    }

    // 每次出手都记次数、冷却并扣坐骑疲劳；对空未命中同样照扣（flight_hooks.nut 调用）。
    function payUse( _user, _state )
    {
        _state.WebUses <- this.getUsesUsed() + 1;
        _state.LastWebRound <- ::Time.getRound();
        ::PaleSovereign.Mounts.addMountFatigue(_user, this.getMountFatigueCost());
    }

    function onUse( _user, _targetTile )
    {
        local state = this.getState();
        if (state == null || !state.Riding || !_targetTile.IsOccupiedByActor)
            return false;

        local target = _targetTile.getEntity();
        if (this.getTargetBlock(target) != null)
            return false;

        this.payUse(_user, state);
        if ("FH" in ::PaleSovereign && "effect" in ::PaleSovereign.FH && (this.getID()=="actives.pale_giant_spider_web" || "ID" in state.Mount && (state.Mount.ID=="giant_spider" || state.Mount.ID=="undead_giant_spider"))) ::PaleSovereign.FH.effect("net",_targetTile,_user);

        if (this.m.SoundOnHit.len() > 0)
            ::Sound.play(this.m.SoundOnHit[::Math.rand(0, this.m.SoundOnHit.len() - 1)], ::Const.Sound.Volume.Skill, target.getPos());

        local skills = target.getSkills();
        skills.add(::new("scripts/skills/effects/web_effect"));

        local breakFree = ::new("scripts/skills/actives/break_free_skill");
        if (::PaleSovereign.Mounts.Traits.of(_user,"spider_sticky_silk")) breakFree.m.FatigueCost+=5;
        breakFree.m.Icon = "skills/active_113.png";
        breakFree.m.IconDisabled = "skills/active_113_sw.png";
        breakFree.m.Overlay = "active_113";
        breakFree.m.SoundOnUse = this.m.SoundOnHit;
        if (::doesBrushExist("web_destroyed"))
            breakFree.setDecal("web_destroyed");
        else
            breakFree.setDecal("net_destroyed");
        breakFree.setChanceBonus(0);
        skills.add(breakFree);

        this.applyWebVisual(target);

        local poisonNote = "";
        local poisoned = false;
        if (::PaleSovereign.Mounts.poisonWeb(state) && ::PaleSovereign.giveSpiderPoison(target, false))
        {
            poisonNote = "并使其感染蛛毒";
            poisoned = true;
        }

        if ("PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
        {
            ::PaleSovereign.playFlightSkillFX("mount_web", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile, { Poisoned = poisoned });
        }

        skills.update();
        target.setDirty(true);

        if (!_user.isHiddenToPlayer() || !target.isHiddenToPlayer())
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + (this.getID() == "actives.pale_giant_spider_web" ? "" : " 的" + state.Mount.Name) + "吐出黏网困住了 " + ::Const.UI.getColorizedEntityName(target) + poisonNote);

        return true;
    }
});
