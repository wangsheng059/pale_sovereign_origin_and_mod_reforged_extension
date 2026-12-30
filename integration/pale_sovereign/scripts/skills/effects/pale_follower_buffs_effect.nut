// Dynamic combat status effect applying reworked Pale Sovereign retinue follower buffs to permanent undead & Soulbound.
this.pale_follower_buffs_effect <- ::inherit("scripts/skills/skill", {
    m = {
        EmbalmerTempArmor = 0,
        SuppressHPBonus = false
    },

    function create()
    {
        this.m.ID = "effects.pale_follower_buffs";
        this.m.Name = "随从加持";
        this.m.Description = "营地随从提供的战斗加成。";
        this.m.Icon = "skills/pale_follower_buffs_status.png";
        this.m.IconMini = "";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.VeryLast;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = false;
    }

    function getActiveLines( _actor )
    {
        local lines = [];
        local S = ::PaleSovereign;
        if (_actor == null || ::MSU.isNull(_actor) || !S.isActive())
            return lines;

        local emb = S.followerLevel("embalmer");
        local wight = S.followerLevel("wight_captain");
        local ban = S.followerLevel("banshee");
        local blood = S.followerLevel("blood_steward");

        local elemOn = ("Elemental" in ::getroottable()) && ::Elemental != null && ::Elemental.enabled();

        if (emb >= 1 && S.isZombieFamily(_actor))
        {
            lines.push(["ui/icons/health.png", "防腐师（1 级）：最大生命值 +10%" + (elemOn ? "，火焰抗性 +15%" : "")]);
            if (emb >= 2)
                lines.push(["ui/icons/special.png", "防腐师（2 级）：受击重伤阈值 +10%"]);
            if (emb >= 3)
                lines.push(["ui/icons/fatigue.png", "防腐师（3 级）：疲劳值上限 +10"]);
            if (emb >= 4)
                lines.push(["ui/icons/health.png", "防腐师（4 级）：每回合开始回复 4% 最大生命值"]);
            if (emb >= 6)
                lines.push(["ui/icons/armor_body.png", "防腐师（5–6 级）：" + (elemOn ? "物理抗性 +10%，" : "") + "开局头身各 +30 临时护甲，近战伤害 +5%"]);
            else if (emb >= 5)
                lines.push(["ui/icons/armor_body.png", "防腐师（5 级）：" + (elemOn ? "物理抗性 +10%，" : "") + "开局头身各 +15 临时护甲"]);
        }

        if (wight >= 1 && S.isSkeletonFamily(_actor))
        {
            lines.push(["ui/icons/melee_skill.png", "尸妖王侍卫长（1 级）：近战技能 +5，远程技能 +5，近战防御 +5"]);
            if (wight >= 3)
            {
                local adj = this.countAdjacentUndead(_actor);
                lines.push(["ui/icons/melee_defense.png", "尸妖王侍卫长（3 级）：相邻友方亡灵每名使近战与远程防御 +2（当前 +" + (adj * 2) + "/+6 上限）"]);
            }
            if (wight >= 4)
                lines.push(["ui/icons/special.png", "尸妖王侍卫长（4 级）：攻击与防御时的触及忽略各 +1"]);
            if (wight >= 5)
                lines.push(["ui/icons/fatigue.png", "尸妖王侍卫长（5 级）：武器技能疲劳消耗 −2"]);
            if (wight >= 6)
                lines.push(["ui/icons/regular_damage.png", "尸妖王侍卫长（6 级）：造成的伤害 +5%"]);
        }

        if (ban >= 1 && S.isGhostFamily(_actor))
        {
            lines.push(["ui/icons/melee_defense.png", "女妖（1 级）：最大生命值 +5，近战防御 +5，决心 +5" + (elemOn ? "，魔法抗性 +10%" : "")]);
            if (ban >= 2)
                lines.push(["ui/icons/direct_damage.png", "女妖（2 级）：近战穿甲伤害比例 +5%"]);
            if (ban >= 3)
                lines.push(["ui/icons/special.png", "女妖（3 级）：移动无视控制区（ZoC）"]);
            if (ban >= 4)
                lines.push(["ui/icons/regular_damage.png", "女妖（4 级）：攻击士气低于「稳定」的敌人时伤害 +5%"]);
            if (ban >= 6)
                lines.push(["ui/icons/special.png", "女妖（6 级）：开局「物理护盾」受击免疫层数 +2"]);
        }

        if (blood >= 2 && (S.isUndead(_actor) || S.isSoulbound(_actor)))
        {
            if (elemOn)
                lines.push(["ui/icons/special.png", "血宴管家（2 级）：圣光抗性 +10%"]);
            if (blood >= 3)
                lines.push(["ui/icons/health.png", "血宴管家（3 级）：击杀敌人恢复 10 点生命值"]);
            if (blood >= 4 && S.isBloodSoulbound(_actor))
                lines.push(["ui/icons/regular_damage.png", "血宴管家（4 级·血族共鸣）：造成的伤害 +5%"]);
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
        local emb = S.isActive() ? S.followerLevel("embalmer") : 0;
        local bonus = emb >= 6 ? 30 : (emb >= 5 ? 15 : 0);
        if (bonus <= 0 || !S.isZombieFamily(_actor))
            return;
        try
        {
            local b = _actor.getBaseProperties();
            b.Armor[0] += bonus;
            b.Armor[1] += bonus;
            b.ArmorMax[0] += bonus;
            b.ArmorMax[1] += bonus;
            this.m.EmbalmerTempArmor = bonus;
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

        local emb = S.followerLevel("embalmer");
        if (emb >= 1 && S.isZombieFamily(actor))
        {
            if (!this.m.SuppressHPBonus)
                _properties.HitpointsMult *= 1.10;
            if (emb >= 2)
                _properties.ThresholdToReceiveInjuryMult *= 1.10;
            if (emb >= 3)
                _properties.Stamina += 10;
            if (emb >= 6)
                _properties.MeleeDamageMult *= 1.05;
        }

        local wight = S.followerLevel("wight_captain");
        if (wight >= 1 && S.isSkeletonFamily(actor))
        {
            _properties.MeleeSkill += 5;
            _properties.RangedSkill += 5;
            _properties.MeleeDefense += 5;
            if (wight >= 3)
            {
                local adj = this.countAdjacentUndead(actor);
                _properties.MeleeDefense += adj * 2;
                _properties.RangedDefense += adj * 2;
            }
            if (wight >= 4)
            {
                try
                {
                    _properties.OffensiveReachIgnore += 1;
                    _properties.DefensiveReachIgnore += 1;
                }
                catch (e) {}
            }
            if (wight >= 6)
                _properties.DamageTotalMult *= 1.05;
        }

        local ban = S.followerLevel("banshee");
        if (ban >= 1 && S.isGhostFamily(actor))
        {
            if (!this.m.SuppressHPBonus)
                _properties.Hitpoints += 5;
            _properties.MeleeDefense += 5;
            _properties.Bravery += 5;
            if (ban >= 3)
                _properties.IsImmuneToZoneOfControl = true;
        }

        if (S.followerLevel("blood_steward") >= 4 && S.isBloodSoulbound(actor))
        {
            _properties.DamageTotalMult *= 1.05;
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

        local ban = S.followerLevel("banshee");
        if (ban >= 2 && S.isGhostFamily(actor))
        {
            if (!_skill.isRanged())
                _properties.DamageDirectAdd += 0.05;
            if (ban >= 4 && _targetEntity != null && !::MSU.isNull(_targetEntity))
            {
                local m = _targetEntity.getMoraleState();
                if (m != ::Const.MoraleState.Ignore && m < ::Const.MoraleState.Steady)
                    _properties.DamageTotalMult *= 1.05;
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

        if (S.followerLevel("embalmer") >= 4 && S.isZombieFamily(actor))
        {
            local missing = actor.getHitpointsMax() - actor.getHitpoints();
            if (missing > 0)
            {
                local heal = ::Math.min(missing, ::Math.max(1, ::Math.floor(actor.getHitpointsMax() * 0.04)));
                actor.setHitpoints(actor.getHitpoints() + heal);
                actor.setDirty(true);
                if (!actor.isHiddenToPlayer())
                    ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + " 恢复了 " + heal + " 点生命值（防腐师秘法）");
            }
        }
    }

    function onTargetKilled( _targetEntity, _skill )
    {
        local S = ::PaleSovereign;
        if (!S.isActive() || this.getContainer() == null)
            return;
        if (S.followerLevel("blood_steward") < 3)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || actor.isDying())
            return;
        if (_targetEntity == null || ::MSU.isNull(_targetEntity) || !::BGP.wasEnemyKill(actor, _targetEntity))
            return;
        if (!S.isUndead(actor) && !S.isSoulbound(actor))
            return;

        actor.setHitpoints(::Math.min(actor.getHitpointsMax(), actor.getHitpoints() + 10));
        actor.setDirty(true);
    }
});
