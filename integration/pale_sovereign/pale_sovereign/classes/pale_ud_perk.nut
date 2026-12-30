// Shared base class for permanent undead exclusive perks (retained across tier promotions).
this.pale_ud_perk <- ::inherit("scripts/skills/skill", {
    m = {
        PaleKey = "",
        PaleRetainOnPromote = true,
        IsSpent = false,
        IsUsed = false,
        PhaseBuffTurns = 0,
        PhaseUsedRound = -1,
        VeilStacks = 0,
        HitSinceLastTurn = false,
        SoulSiphonRound = -1
    },

    function create()
    {
        if (this.m.DamageType == null)
        {
            this.m.DamageType = ::MSU.Class.DamageType();
            this.m.DamageType.setSkill(this);
            this.m.DamageType.doInit();
        }
        local def = ::PaleSovereign.UndeadPerks[this.m.PaleKey];
        this.m.ID = "perk.pale_ud_" + this.m.PaleKey;
        this.m.Name = def.Name;
        this.m.Description = def.Description;
        this.m.Icon = def.Icon + ".png";
        this.m.IconDisabled = def.Icon + "_sw.png";
        this.m.Type = ::Const.SkillType.Perk | ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.Perk;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsHidden = false;
        if (this.m.PaleKey == "plague")
        {
            this.m.SoundOnUse = [
                "sounds/combat/poison_applied_01.wav",
                "sounds/combat/poison_applied_02.wav"
            ];
        }
    }

    function isHidden()
    {
        switch (this.m.PaleKey)
        {
            case "healthy":
            case "undying_flesh":
            case "necro_pact":
            case "soul_rend":
            case "ghastly_edge":
            case "regenerative":
            case "soften_blows":
            case "unlife":
            case "ghost_reform":
                return false;
            case "phase_shift":
                return this.m.PhaseBuffTurns <= 0;
            case "ethereal_veil":
                return this.m.VeilStacks <= 0;
            case "soul_fear":
                local actor = null;
                try { actor = this.getContainer().getActor(); } catch (e) { actor = null; }
                return this.countShakenNearby(actor) <= 0;
            default:
                return true;
        }
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        local actor = null;
        try { actor = this.getContainer().getActor(); } catch (e) { actor = null; }
        local isRealActor = actor != null && !::MSU.isNull(actor) && !::MSU.isEqual(actor, ::MSU.getDummyPlayer());
        switch (this.m.PaleKey)
        {
            case "healthy":
                ret.push({ id = 10, type = "text", icon = "ui/icons/health.png",
                    text = "生命值上限 " + ::MSU.Text.colorPositive("+25") });
                break;
            case "undying_flesh":
                ret.push({ id = 10, type = "text", icon = "ui/icons/special.png",
                    text = "受到的所有伤害 " + ::MSU.Text.colorPositive("−10%") });
                break;
            case "necro_pact":
                local lvl = isRealActor ? actor.getLevel() : 1;
                local minB = ::Math.floor((lvl + 1) * 0.5);
                local maxB = lvl;
                ret.push({ id = 10, type = "text", icon = "ui/icons/regular_damage.png",
                    text = "当前最小伤害 " + ::MSU.Text.colorPositive("+" + minB) + "、最大伤害 " + ::MSU.Text.colorPositive("+" + maxB) });
                break;
            case "regenerative":
                if (isRealActor)
                {
                    local heal = ::Math.max(1, ::Math.floor(actor.getHitpointsMax() * 0.05));
                    ret.push({ id = 10, type = "text", icon = "ui/icons/health.png",
                        text = "每回合开始回复 " + ::MSU.Text.colorPositive("" + heal) + " 点生命值（5% 最大生命值）" });
                }
                break;
            case "soften_blows":
                if (this.m.IsUsed)
                    ret.push({ id = 10, type = "text", icon = "ui/icons/warning.png", text = ::MSU.Text.colorNegative("本回合已触发") });
                else
                    ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = "本回合首次受击伤害 " + ::MSU.Text.colorPositive("−25%") });
                break;
            case "unlife":
            case "ghost_reform":
                if (this.m.IsSpent)
                    ret.push({ id = 10, type = "text", icon = "ui/icons/warning.png", text = ::MSU.Text.colorNegative("本场已经用过") });
                else
                    ret.push({ id = 10, type = "text", icon = "ui/icons/health.png", text = ::MSU.Text.colorPositive("本场免死就绪") + "：致命伤回到 " + (this.m.PaleKey=="ghost_reform"?"15%":"20%") + " 生命值并清除持续伤害" });
                break;
            case "ghastly_edge":
                if (isRealActor)
                {
                    local bonus = ::Elemental.packetFloor(actor.getBravery() * 0.05);
                    ret.push({ id = 10, type = "text", icon = "ui/icons/direct_damage.png",
                        text = "当前近战武器命中附加 " + ::MSU.Text.colorPositive("" + bonus) + " 点无视护甲魂伤（⌊决心 × 5%⌋）" });
                }
                break;
            case "phase_shift":
                if (this.m.PhaseBuffTurns > 0)
                    ret.push({ id = 10, type = "text", icon = "ui/icons/melee_skill.png",
                        text = ::MSU.Text.colorPositive("虚影偏折已就绪") + "：下次近战攻击命中 +10、伤害 +15%" });
                break;
            case "ethereal_veil":
                if (this.m.VeilStacks > 0)
                    ret.push({ id = 10, type = "text", icon = "ui/icons/melee_defense.png",
                        text = "当前灵雾层数：" + ::MSU.Text.colorPositive("" + this.m.VeilStacks) + " / 3（近战防御 +" + (this.m.VeilStacks * 3) + "）" });
                break;
            case "soul_fear":
                if (isRealActor && ::Tactical.isActive())
                {
                    local c = this.countShakenNearby(actor);
                    ret.push({ id = 10, type = "text", icon = "ui/icons/regular_damage.png",
                        text = "3 格内动摇以下敌人 " + c + " 名：伤害 +" + (c * 4) + "%、近战防御 +" + (c * 2) });
                }
                break;
            case "soul_rend":
                local lvlR = isRealActor ? ::Math.min(11,actor.getLevel()) : 1;
                ret.push({ id = 10, type = "text", icon = "ui/icons/regular_damage.png",
                    text = "当前最小伤害 " + ::MSU.Text.colorPositive("+" + (lvlR / 3)) + "、最大伤害 " + ::MSU.Text.colorPositive("+" + (lvlR / 2)) + "；对动摇以下目标穿甲伤害比例 +8%" });
                break;
        }
        return ret;
    }

    function countShakenNearby( _actor )
    {
        if (_actor == null || ::MSU.isNull(_actor) || !::Tactical.isActive() || !_actor.isPlacedOnMap())
            return 0;
        local myTile = _actor.getTile();
        local count = 0;
        foreach (faction in ::Tactical.Entities.getAllInstances())
        {
            foreach (e in faction)
            {
                if (e == null || !e.isAlive() || e.isDying() || !e.isPlacedOnMap() || e.isAlliedWith(_actor))
                    continue;
                local m = e.getMoraleState();
                if (m != ::Const.MoraleState.Ignore && m < ::Const.MoraleState.Steady && myTile.getDistanceTo(e.getTile()) <= 3)
                    ++count;
            }
        }
        return ::Math.min(4, count);
    }

    function ensureGrantedActive()
    {
        if (this.getContainer() == null)
            return;
        if (this.m.PaleKey == "ghastly_edge" && !this.getContainer().hasSkill("actives.pale_ghost_touch"))
            this.getContainer().add(::new("scripts/skills/actives/pale_ghost_touch"));
        else if (this.m.PaleKey == "horrific_wail" && !this.getContainer().hasSkill("actives.pale_horrific_wail"))
            this.getContainer().add(::new("scripts/skills/actives/pale_horrific_wail"));
    }

    function onAdded()
    {
        this.m.IsSpent = false;
        this.m.IsUsed = false;
        this.m.PhaseBuffTurns = 0;
        this.m.PhaseUsedRound = -1;
        this.m.VeilStacks = 0;
        this.m.HitSinceLastTurn = false;
        this.m.SoulSiphonRound = -1;
        this.ensureGrantedActive();
    }

    function onRemoved()
    {
        if (this.getContainer() == null)
            return;
        if (this.m.PaleKey == "ghastly_edge")
            this.getContainer().removeByID("actives.pale_ghost_touch");
        else if (this.m.PaleKey == "horrific_wail")
            this.getContainer().removeByID("actives.pale_horrific_wail");
    }

    function onCombatStarted()
    {
        this.m.IsSpent = false;
        this.m.IsUsed = false;
        this.m.PhaseBuffTurns = 0;
        this.m.PhaseUsedRound = -1;
        this.m.VeilStacks = 0;
        this.m.HitSinceLastTurn = false;
        this.m.SoulSiphonRound = -1;
        this.ensureGrantedActive();
    }

    function onCombatFinished()
    {
        this.skill.onCombatFinished();
        this.m.IsSpent = false;
        this.m.IsUsed = false;
        this.m.PhaseBuffTurns = 0;
        this.m.PhaseUsedRound = -1;
        this.m.VeilStacks = 0;
        this.m.HitSinceLastTurn = false;
        this.m.SoulSiphonRound = -1;
    }

    function onUpdate( _properties )
    {
        local actor = this.getContainer().getActor();
        switch (this.m.PaleKey)
        {
            case "healthy":
                _properties.Hitpoints += 25;
                break;
            case "undying_flesh":
                _properties.DamageReceivedTotalMult *= 0.9;
                break;
            case "necro_pact":
                local pactLevel=actor!=null && !::MSU.isNull(actor)?actor.getLevel():1;
                _properties.DamageRegularMin += ::Math.floor((pactLevel + 1) * 0.5);
                _properties.DamageRegularMax += pactLevel;
                break;
            case "soul_rend":
                local lvl = actor != null && !::MSU.isNull(actor) ? ::Math.min(11,actor.getLevel()) : 1;
                _properties.DamageRegularMin += lvl / 3;
                _properties.DamageRegularMax += lvl / 2;
                break;
            case "ethereal_veil":
                if (this.m.VeilStacks > 0)
                    _properties.MeleeDefense += this.m.VeilStacks * 3;
                break;
            case "soul_fear":
                local shaken = this.countShakenNearby(actor);
                if (shaken > 0)
                {
                    _properties.DamageTotalMult *= 1.0 + shaken * 0.04;
                    _properties.MeleeDefense += shaken * 2;
                }
                break;
        }
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill == null || !_skill.isAttack())
            return;
        if (this.m.PaleKey == "phase_shift" && this.m.PhaseBuffTurns > 0 && !_skill.isRanged())
        {
            _properties.MeleeSkill += 10;
            _properties.DamageTotalMult *= 1.15;
        }
        else if (this.m.PaleKey == "soul_rend" && _targetEntity != null && !::MSU.isNull(_targetEntity))
        {
            local m = _targetEntity.getMoraleState();
            if (m != ::Const.MoraleState.Ignore && m < ::Const.MoraleState.Steady)
                _properties.DamageDirectAdd += 0.08;
        }
    }

    function onTargetMissed( _skill, _targetEntity )
    {
        if (this.m.PaleKey == "phase_shift" && this.m.PhaseBuffTurns > 0 && _skill != null && _skill.isAttack() && !_skill.isRanged())
            this.m.PhaseBuffTurns = 0;
    }

    function onMissed( _attacker, _skill )
    {
        if (this.m.PaleKey == "phase_shift" && _skill != null && !_skill.isRanged() && this.m.PhaseUsedRound != ::Time.getRound())
        {
            this.m.PhaseUsedRound = ::Time.getRound();
            this.m.PhaseBuffTurns = 2;
            local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
            if (actor != null && !actor.isHiddenToPlayer())
                ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + " 触发【虚影偏折】：下次近战攻击命中 +10、伤害 +15%");
        }
    }

    function onDamageReceived( _attacker, _damageHitpoints, _damageArmor )
    {
        if (this.m.PaleKey != "ethereal_veil")
            return;
        if (_damageHitpoints > 0 || _damageArmor > 0)
        {
            this.m.VeilStacks = 0;
            this.m.HitSinceLastTurn = true;
        }
        if (_damageHitpoints > 0 && _attacker != null && !::MSU.isNull(_attacker) && _attacker.isAlive()
            && !_attacker.isDying() && !_attacker.getFlags().has("undead") && _attacker.isPlacedOnMap())
        {
            local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
            if (actor != null && actor.isPlacedOnMap() && actor.getTile().getDistanceTo(_attacker.getTile()) <= 1)
            {
                try { _attacker.getSkills().add(::new("scripts/skills/effects/rf_numbness_effect")); } catch (e) {}
            }
        }
    }

    function onTurnEnd()
    {
        if (this.m.PaleKey == "phase_shift" && this.m.PhaseBuffTurns > 0)
            --this.m.PhaseBuffTurns;
    }

    function onTurnStart()
    {
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor))
            return;
        switch (this.m.PaleKey)
        {
            case "soften_blows":
                this.m.IsUsed = false;
                break;
            case "ethereal_veil":
                if (!this.m.HitSinceLastTurn && ::Time.getRound() > 1 && this.m.VeilStacks < 3)
                    ++this.m.VeilStacks;
                this.m.HitSinceLastTurn = false;
                break;
            case "rot_stench":
                if (!actor.isPlacedOnMap())
                    return;
                local tile = actor.getTile();
                for (local i = 0; i < 6; ++i)
                {
                    if (!tile.hasNextTile(i))
                        continue;
                    local next = tile.getNextTile(i);
                    if (!next.IsOccupiedByActor)
                        continue;
                    local e = next.getEntity();
                    if (e == null || !e.isAlive() || e.isDying() || e.isAlliedWith(actor))
                        continue;
                    try
                    {
                        e.setFatigue(::Math.min(e.getFatigueMax(), e.getFatigue() + 5));
                        e.setDirty(true);
                    }
                    catch (err) {}
                }
                break;
            case "regenerative":
                if (!actor.isPlacedOnMap() || !actor.isAlive() || actor.isDying())
                    return;
                local missing = actor.getHitpointsMax() - actor.getHitpoints();
                if (missing <= 0)
                    return;
                local heal = ::Math.min(missing, ::Math.max(1, ::Math.floor(actor.getHitpointsMax() * 0.05)));
                actor.setHitpoints(actor.getHitpoints() + heal);
                actor.setDirty(true);
                if (!actor.isHiddenToPlayer())
                {
                    try { this.spawnIcon("status_effect_79", actor.getTile()); } catch (e) {}
                    ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + " 恢复了 " + heal + " 点生命值（骨髓再生）");
                }
                break;
        }
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        if (this.m.PaleKey != "soften_blows" || this.m.IsUsed)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || actor.getCurrentProperties().IsStunned
            || actor.getMoraleState() == ::Const.MoraleState.Fleeing)
            return;
        if (_hitInfo==null || "FHNoGuard" in _hitInfo || ("FHHit" in _hitInfo && _hitInfo.FHHit.Block)
            || ::PaleSovereign.Flight.InLiveDamageReceivedDepth<=0 || _hitInfo.DamageRegular+_hitInfo.DamageArmor<=0) return;
        if ("FHHit" in _hitInfo) _hitInfo.FHHit.Mitigation*=0.75;
        this.m.IsUsed = true;
        _properties.DamageReceivedTotalMult *= 0.75;
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_skill == null || !_skill.isAttack() || this.getContainer() == null)
            return;
        if (this.m.PaleKey == "phase_shift" && this.m.PhaseBuffTurns > 0 && !_skill.isRanged())
        {
            this.m.PhaseBuffTurns = 0;
            return;
        }
        if (this.m.PaleKey == "ghastly_edge" && !_skill.isRanged())
        {
            local isWpn = false;
            try { isWpn = _skill.m.IsWeaponSkill == true; } catch (e) { isWpn = false; }
            if (isWpn && _targetEntity != null && !::MSU.isNull(_targetEntity) && _targetEntity.isAlive() && !_targetEntity.isDying())
            {
                local actor = this.getContainer().getActor();
                if (actor != null && !::MSU.isNull(actor) && !_targetEntity.isAlliedWith(actor))
                {
                    local bonus = ::Elemental.packetFloor(actor.getBravery() * 0.05);
                    if (bonus > 0)
                        { if (::Elemental.enabled()) ::Elemental.deal(_targetEntity,actor,this,7,bonus,"direct",0,true); else ::PaleSovereign.directDamage(actor, this, _targetEntity, bonus); }
                }
            }
            return;
        }
        if (this.m.PaleKey != "plague")
            return;
        if (_targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive() || _targetEntity.isDying() || _targetEntity.getHitpoints() <= 0)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || _targetEntity.isAlliedWith(actor) || _targetEntity.getCurrentProperties().IsImmuneToPoison)
            return;
        if (_targetEntity.getSkills().hasSkill("effects.bgp_undead_poison"))
            return;
        _targetEntity.getSkills().add(::new("scripts/skills/effects/bgp_undead_poison_effect"));
        if (!_targetEntity.isHiddenToPlayer())
        {
            if (this.m.SoundOnUse.len() > 0)
                ::Sound.play(this.m.SoundOnUse[::Math.rand(0, this.m.SoundOnUse.len() - 1)], ::Const.Sound.Volume.RacialEffect * 1.5, _targetEntity.getPos());
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_targetEntity) + " 中了尸毒");
        }
        try { this.spawnIcon("status_effect_54", _targetEntity.getTile()); } catch (e) {}
    }

    function onTargetKilled( _targetEntity, _skill )
    {
        if (this.m.PaleKey != "soul_siphon")
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || _targetEntity == null || ::MSU.isNull(_targetEntity) || !::BGP.wasEnemyKill(actor, _targetEntity))
            return;
        local curRound = -1;
        try { curRound = ::Time.getRound(); } catch (e) { curRound = -1; }
        if (curRound >= 0 && this.m.SoulSiphonRound == curRound)
            return;
        local parts = [];
        local heal = ::Math.min(20, actor.getHitpointsMax() - actor.getHitpoints());
        if (heal > 0)
        {
            ::BGP.heal(actor, heal);
            parts.push(heal + " 点生命值");
        }
        try
        {
            local fat = ::Math.min(10, actor.getFatigue());
            if (fat > 0)
            {
                actor.setFatigue(actor.getFatigue() - fat);
                actor.setDirty(true);
                parts.push(fat + " 点疲劳");
            }
        }
        catch (e) {}
        if (parts.len() == 0)
            return;
        if (curRound >= 0)
            this.m.SoulSiphonRound = curRound;
        local text = "回复了 ";
        foreach (i, p in parts)
            text += (i == 0 ? "" : "、") + p;
        ::BGP.log(actor, text + "（灵魂虹吸）");
    }

    function tryCheatDeath()
    {
        if ((this.m.PaleKey != "unlife" && this.m.PaleKey != "ghost_reform") || this.m.IsSpent)
            return false;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor))
            return false;
        this.m.IsSpent = true;
        actor.setHitpoints(::Math.max(1, ::Math.floor(actor.getHitpointsMax() * (this.m.PaleKey=="ghost_reform"?0.15:0.20))));
        try { actor.getSkills().removeByType(::Const.SkillType.DamageOverTime); } catch (e) {}
        if (this.m.PaleKey == "ghost_reform")
        {
            local ward = actor.getSkills().getSkillByID("effects.pale_ghost_ward");
            if (ward != null)
                ward.refreshWard(false);
            actor.setDirty(true);
            ::BGP.log(actor, "灵雾散而复聚，重新凝出了物理护盾（魂散重聚）");
            return true;
        }
        actor.setDirty(true);
        ::BGP.log(actor, "从死亡中又爬了起来（死而复生）");
        return true;
    }
});
