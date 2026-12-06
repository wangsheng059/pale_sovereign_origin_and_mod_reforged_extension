// Dynamic combat status effect applying reworked Pale Sovereign retinue follower buffs to permanent undead & Soulbound.
this.pale_follower_buffs_effect <- ::inherit("scripts/skills/skill", {
    m = {
        EmbalmerTempArmor = 0
    },

    function create()
    {
        this.m.ID = "effects.pale_follower_buffs";
        this.m.Name = "随从加持";
        this.m.Description = "营地随从的筹备与秘法正在战场上为这名亡灵提供强化。";
        this.m.Icon = "skills/pale_follower_buffs_status.png";
        this.m.IconMini = "";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.VeryLast;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = true;
    }

    function getActiveLines( _actor )
    {
        local lines = [];
        local S = ::PaleSovereign;
        if (_actor == null || ::MSU.isNull(_actor) || !S.isActive())
            return lines;

        local emb = S.followerRank("embalmer");
        local wight = S.followerRank("wight_captain");
        local ban = S.followerRank("banshee");
        local blood = S.followerRank("blood_steward");

        if (emb > 0 && S.isZombieFamily(_actor))
        {
            lines.push(["ui/icons/health.png", "防腐师（1 阶）：生命上限 +15%，受击重伤阈值 +25%"]);
            if (emb >= 2)
                lines.push(["ui/icons/fatigue.png", "防腐师（2 阶）：每回合开始回复 6% 最大生命，疲劳值上限 +10，受到伤害 −8%"]);
            if (emb >= 3)
                lines.push(["ui/icons/armor_body.png", "防腐师（3 阶）：开局头身各 +30 临时护甲，近战伤害 +15%，近战受击令相邻非亡灵敌人疲劳 +6"]);
        }

        if (wight > 0 && S.isSkeletonFamily(_actor))
        {
            lines.push(["ui/icons/melee_skill.png", "尸妖王侍卫长（1 阶）：近战技能 +5，远程技能 +5，近战防御 +5"]);
            if (wight >= 2)
            {
                local adj = this.countAdjacentUndead(_actor);
                lines.push(["ui/icons/melee_defense.png", "尸妖王侍卫长（2 阶）：相邻友方亡灵每名近/远防 +2（当前 +" + (adj * 2) + "/+6 上限），攻防触及忽略各 +1"]);
            }
            if (wight >= 3)
                lines.push(["ui/icons/regular_damage.png", "尸妖王侍卫长（3 阶）：武器技能疲劳消耗 −2，造成的伤害 +10%" + (S.isRangedSkeleton(_actor) ? "，夜战惩罚全免" : "")]);
        }

        if (ban > 0 && S.isGhostFamily(_actor))
        {
            lines.push(["ui/icons/melee_defense.png", "女妖（1 阶）：生命上限 +5，近战防御 +5，决心 +5"]);
            if (ban >= 2)
                lines.push(["ui/icons/direct_damage.png", "女妖（2 阶）：近战穿甲比例 +10 个百分点，移动无视控制区，攻击动摇以下敌人伤害 +15%"]);
            if (ban >= 3)
                lines.push(["ui/icons/special.png", "女妖（3 阶）：开局「物理抗性」受击免疫层数 +1"]);
        }

        if (blood >= 2 && (S.isUndead(_actor) || S.isSoulbound(_actor)))
        {
            lines.push(["ui/icons/health.png", "血宴管家（2 阶）：击杀敌人恢复 10 生命与 8 疲劳"]);
            if (S.isBloodSoulbound(_actor))
                lines.push(["ui/icons/regular_damage.png", "血宴管家（血族共鸣）：造成的伤害 +10%，近战防御 +5"]);
        }
        return lines;
    }

    function isHidden()
    {
        if (this.getContainer() == null)
            return true;
        return this.getActiveLines(this.getContainer().getActor()).len() == 0;
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        local lines = this.getActiveLines(actor);
        foreach (i, row in lines)
            ret.push({ id = 10 + i, type = "text", icon = row[0], text = row[1] });
        return ret;
    }

    function countAdjacentUndead( _actor )
    {
        if (_actor == null || ::MSU.isNull(_actor) || !::Tactical.isActive() || !_actor.isPlacedOnMap())
            return 0;
        local tile = _actor.getTile();
        local count = 0;
        for (local d = 0; d < 6; ++d)
        {
            if (!tile.hasNextTile(d))
                continue;
            local next = tile.getNextTile(d);
            if (!next.IsOccupiedByActor)
                continue;
            local other = next.getEntity();
            if (other != null && other.isAlive() && !other.isDying() && other.isAlliedWith(_actor) && other.getFlags().has("undead"))
                ++count;
        }
        return ::Math.min(3, count);
    }

    function applyTempArmor( _actor )
    {
        if (this.m.EmbalmerTempArmor > 0 || _actor == null || ::MSU.isNull(_actor))
            return;
        local S = ::PaleSovereign;
        if (!S.isActive() || S.followerRank("embalmer") < 3 || !S.isZombieFamily(_actor))
            return;
        try
        {
            local b = _actor.getBaseProperties();
            b.Armor[0] += 30;
            b.Armor[1] += 30;
            b.ArmorMax[0] += 30;
            b.ArmorMax[1] += 30;
            this.m.EmbalmerTempArmor = 30;
        }
        catch (e)
        {
            ::logError("[PaleSovereign] Embalmer temp armor apply: " + e);
        }
    }

    function clearTempArmor( _actor )
    {
        if (this.m.EmbalmerTempArmor <= 0 || _actor == null || ::MSU.isNull(_actor))
        {
            this.m.EmbalmerTempArmor = 0;
            return;
        }
        try
        {
            local bonus = this.m.EmbalmerTempArmor;
            local b = _actor.getBaseProperties();
            for (local i = 0; i < 2; ++i)
            {
                b.ArmorMax[i] = ::Math.max(0, b.ArmorMax[i] - bonus);
                b.Armor[i] = ::Math.min(b.ArmorMax[i], b.Armor[i]);
            }
        }
        catch (e) {}
        this.m.EmbalmerTempArmor = 0;
    }

    function onCombatStarted()
    {
        if (this.getContainer() != null)
            this.applyTempArmor(this.getContainer().getActor());
    }

    function onCombatFinished()
    {
        if (this.getContainer() != null)
            this.clearTempArmor(this.getContainer().getActor());
        this.skill.onCombatFinished();
    }

    function onRemoved()
    {
        if (this.getContainer() != null)
            this.clearTempArmor(this.getContainer().getActor());
    }

    function onUpdate( _properties )
    {
        local S = ::PaleSovereign;
        if (!S.isActive() || this.getContainer() == null)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor))
            return;

        local emb = S.followerRank("embalmer");
        if (emb > 0 && S.isZombieFamily(actor))
        {
            _properties.HitpointsMult *= 1.15;
            _properties.ThresholdToReceiveInjuryMult *= 1.25;
            if (emb >= 2)
            {
                _properties.Stamina += 10;
                _properties.DamageReceivedTotalMult *= 0.92;
            }
            if (emb >= 3)
                _properties.MeleeDamageMult *= 1.15;
        }

        local wight = S.followerRank("wight_captain");
        if (wight > 0 && S.isSkeletonFamily(actor))
        {
            _properties.MeleeSkill += 5;
            _properties.RangedSkill += 5;
            _properties.MeleeDefense += 5;
            if (wight >= 2)
            {
                local adj = this.countAdjacentUndead(actor);
                _properties.MeleeDefense += adj * 2;
                _properties.RangedDefense += adj * 2;
                try
                {
                    _properties.OffensiveReachIgnore += 1;
                    _properties.DefensiveReachIgnore += 1;
                }
                catch (e) {}
            }
            if (wight >= 3)
                _properties.DamageTotalMult *= 1.10;
        }

        local ban = S.followerRank("banshee");
        if (ban > 0 && S.isGhostFamily(actor))
        {
            _properties.Hitpoints += 5;
            _properties.MeleeDefense += 5;
            _properties.Bravery += 5;
            if (ban >= 2)
                _properties.IsImmuneToZoneOfControl = true;
        }

        if (S.followerRank("blood_steward") >= 2 && S.isBloodSoulbound(actor))
        {
            _properties.DamageTotalMult *= 1.10;
            _properties.MeleeDefense += 5;
        }
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill == null || !_skill.isAttack() || this.getContainer() == null)
            return;
        local S = ::PaleSovereign;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !S.isActive())
            return;

        if (S.followerRank("banshee") >= 2 && S.isGhostFamily(actor))
        {
            if (!_skill.isRanged())
                _properties.DamageDirectAdd += 0.10;
            if (_targetEntity != null && !::MSU.isNull(_targetEntity))
            {
                local m = _targetEntity.getMoraleState();
                if (m != ::Const.MoraleState.Ignore && m < ::Const.MoraleState.Steady)
                    _properties.DamageTotalMult *= 1.15;
            }
        }
    }

    function onTurnStart()
    {
        local S = ::PaleSovereign;
        if (!S.isActive() || this.getContainer() == null || !::Tactical.isActive())
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || actor.isDying() || !actor.isPlacedOnMap())
            return;

        if (S.followerRank("embalmer") >= 2 && S.isZombieFamily(actor))
        {
            local missing = actor.getHitpointsMax() - actor.getHitpoints();
            if (missing > 0)
            {
                local heal = ::Math.min(missing, ::Math.max(1, ::Math.floor(actor.getHitpointsMax() * 0.06)));
                actor.setHitpoints(actor.getHitpoints() + heal);
                actor.setDirty(true);
                if (!actor.isHiddenToPlayer())
                    ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + " 恢复了 " + heal + " 点生命（防腐师秘法）");
            }
        }
    }

    function onDamageReceived( _attacker, _damageHitpoints, _damageArmor )
    {
        local S = ::PaleSovereign;
        if (!S.isActive() || this.getContainer() == null || !::Tactical.isActive())
            return;
        if (_damageHitpoints <= 0 && _damageArmor <= 0)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isPlacedOnMap())
            return;
        if (S.followerRank("embalmer") < 3 || !S.isZombieFamily(actor))
            return;
        if (_attacker == null || ::MSU.isNull(_attacker) || !_attacker.isPlacedOnMap())
            return;
        if (actor.getTile().getDistanceTo(_attacker.getTile()) > 1)
            return;

        // Melee hit on Embalmer R3 zombie exhausts all adjacent non-undead enemies by +6 fatigue.
        local tile = actor.getTile();
        for (local d = 0; d < 6; ++d)
        {
            if (!tile.hasNextTile(d))
                continue;
            local next = tile.getNextTile(d);
            if (!next.IsOccupiedByActor)
                continue;
            local e = next.getEntity();
            if (e == null || !e.isAlive() || e.isDying() || e.isAlliedWith(actor) || e.getFlags().has("undead"))
                continue;
            try
            {
                e.setFatigue(::Math.min(e.getFatigueMax(), e.getFatigue() + 6));
                e.setDirty(true);
            }
            catch (err) {}
        }
    }

    function onTargetKilled( _targetEntity, _skill )
    {
        local S = ::PaleSovereign;
        if (!S.isActive() || this.getContainer() == null)
            return;
        if (S.followerRank("blood_steward") < 2)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || actor.isDying())
            return;
        if (_targetEntity == null || ::MSU.isNull(_targetEntity) || _targetEntity.isAlliedWith(actor))
            return;
        if (!S.isUndead(actor) && !S.isSoulbound(actor))
            return;

        actor.setHitpoints(::Math.min(actor.getHitpointsMax(), actor.getHitpoints() + 10));
        actor.setFatigue(::Math.max(0, actor.getFatigue() - 8));
        actor.setDirty(true);
    }
});
