// 锁魂者专属特技的共用类。数值与说明见 pale_sovereign/soulbound.nut 的 S.SoulPerks
this.pale_sb_perk <- ::inherit("scripts/skills/skill", {
    m = { PaleKey = "", Used = false, Pending = false, Stacks = 0 },

    function create()
    {
        if (this.m.DamageType == null)
        {
            this.m.DamageType = ::MSU.Class.DamageType();
            this.m.DamageType.setSkill(this);
            this.m.DamageType.doInit();
        }
        local def = ::PaleSovereign.SoulPerks[this.m.PaleKey];
        this.m.ID = "perk.pale_sb_" + this.m.PaleKey;
        this.m.Name = def.Name;
        this.m.Description = def.Description;
        this.m.Icon = def.Icon + ".png";
        this.m.IconDisabled = def.Icon + "_sw.png";
        this.m.Type = ::Const.SkillType.Perk | ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.Perk;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsHidden = false;
    }

    function countAdjacentFriendlyUndead()
    {
        local actor = null;
        try { actor = this.getActor(); } catch (e) { actor = null; }
        if (actor == null || ::MSU.isNull(actor) || !::Tactical.isActive() || !actor.isPlacedOnMap())
            return 0;
        local tile = actor.getTile();
        local count = 0;
        for (local d = 0; d < 6; ++d)
        {
            if (!tile.hasNextTile(d))
                continue;
            local next = tile.getNextTile(d);
            if (!next.IsOccupiedByActor)
                continue;
            local other = next.getEntity();
            if (other != null && other.isAlive() && other.isAlliedWith(actor) && other.getFlags().has("undead"))
                ++count;
        }
        return ::Math.min(4, count);
    }

    function isHidden()
    {
        switch (this.m.PaleKey)
        {
            case "barrow_lord":
            case "blood_thirst":
            case "necro_attune":
                return false;
            case "blood_feast":
                return this.m.Stacks <= 0;
            case "death_ride":
                return this.m.Used;
            case "eternal_legion":
                return this.countAdjacentFriendlyUndead() <= 0;
            case "night_walker":
                return !(::PaleSovereign.Battle != null && ::PaleSovereign.Battle.Night);
            default:
                return true;
        }
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        local actor = null;
        try { actor = this.getActor(); } catch (e) { actor = null; }
        local isRealActor = actor != null && !::MSU.isNull(actor) && !::MSU.isEqual(actor, ::MSU.getDummyPlayer());
        switch (this.m.PaleKey)
        {
            case "blood_feast":
                if (this.m.Stacks > 0)
                    ret.push({ id = 10, type = "text", icon = "ui/icons/regular_damage.png", text = "本场已叠加 " + this.m.Stacks + " 层：伤害 " + ::MSU.Text.colorPositive("+" + (this.m.Stacks * 4) + "%") + "，主动值 " + ::MSU.Text.colorPositive("+" + (this.m.Stacks * 10)) });
                break;
            case "barrow_lord":
                ret.push({ id = 10, type = "text", icon = "ui/icons/health.png", text = "每回合开始恢复 " + ::MSU.Text.colorPositive("+12") + " 点生命值" });
                if (isRealActor)
                {
                    local lost = 1.0 - actor.getHitpoints().tofloat() / ::Math.max(1, actor.getHitpointsMax());
                    local pct = 5 * ::Math.floor(::Math.maxf(0.0, lost) * 10.0);
                    if (pct > 0)
                        ret.push({ id = 11, type = "text", icon = "ui/icons/regular_damage.png", text = "当前生命值缺失：造成的伤害 " + ::MSU.Text.colorPositive("+" + pct + "%") });
                }
                break;
            case "eternal_legion":
                local adj = this.countAdjacentFriendlyUndead();
                if (adj > 0)
                    ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = "相邻友方亡灵 " + adj + " 名：受到的伤害 " + ::MSU.Text.colorPositive("−" + (::Math.min(4,adj) * 5) + "%") });
                break;
            case "death_ride":
                if (!this.m.Used)
                    ret.push({ id = 10, type = "text", icon = "ui/icons/regular_damage.png", text = ::MSU.Text.colorPositive("冲阵就绪") + "：本场第一次攻击伤害 +30%，命中令目标进行难度 −15 的士气检定" });
                break;
            case "night_walker":
                if (::PaleSovereign.Battle != null && ::PaleSovereign.Battle.Night)
                    ret.push({ id = 10, type = "text", icon = "ui/icons/initiative.png", text = "夜战加成：主动值 " + ::MSU.Text.colorPositive("+20") });
                break;
            case "blood_thirst":
                ret.push({ id = 10, type = "text", icon = "ui/icons/health.png", text = "攻击造成生命伤害时恢复 " + ::MSU.Text.colorPositive("20%（最多 15 点）") + " 生命值" });
                break;
            case "necro_attune":
                ret.push({ id = 10, type = "text", icon = "ui/icons/health.png", text = "在场光环：「复活死者」复活的亡灵最大生命值 " + ::MSU.Text.colorPositive("+10") });
                break;
        }
        return ret;
    }

    function reset()
    {
        this.m.Used = false;
        this.m.Pending = false;
        this.m.Stacks = 0;
    }

    function onCombatStarted()
    {
        this.reset();
    }

    function onCombatFinished()
    {
        this.reset();
    }

    function getActor()
    {
        return this.getContainer().getActor();
    }

    function enemiesWithin( _range )
    {
        local actor = this.getActor();
        local ret = [];
        if (!actor.isPlacedOnMap())
            return ret;
        local tile = actor.getTile();
        foreach (faction in ::Tactical.Entities.getAllInstances())
            foreach (other in faction)
                if (other != null && other.isAlive() && !other.isDying() && other.isPlacedOnMap()
                    && !other.isAlliedWith(actor) && other.getTile().getDistanceTo(tile) <= _range)
                    ret.push(other);
        return ret;
    }

    function applyAura( _script, _id )
    {
        foreach (enemy in this.enemiesWithin(2))
        {
            local effect = enemy.getSkills().getSkillByID(_id);
            if (effect == null)
                enemy.getSkills().add(::new(_script));
            else
                effect.m.Turns = 1;
        }
    }

    function onUpdate( _properties )
    {
        local actor = this.getActor();
        switch (this.m.PaleKey)
        {
            case "barrow_lord":
                local lost = 1.0 - actor.getHitpoints().tofloat() / ::Math.max(1, actor.getHitpointsMax());
                _properties.DamageTotalMult *= 1.0 + 0.05 * ::Math.floor(::Math.maxf(0.0, lost) * 10.0);
                break;
            case "blood_feast":
                _properties.DamageTotalMult *= 1.0 + 0.04 * this.m.Stacks;
                _properties.Initiative += 10 * this.m.Stacks;
                break;
            case "night_walker":
                if (::PaleSovereign.Battle != null && ::PaleSovereign.Battle.Night)
                    _properties.Initiative += 20;
                break;
        }
    }

    function onTurnStart()
    {
        switch (this.m.PaleKey)
        {
            case "barrow_lord":
                local actor = this.getActor();
                actor.setHitpoints(::Math.min(actor.getHitpointsMax(), actor.getHitpoints() + 12));
                actor.setDirty(true);
                break;
            case "hex_domain":
                this.applyAura("scripts/skills/effects/pale_hex_domain_effect", "effects.pale_hex_domain");
                break;
            case "barrow_chant":
                this.applyAura("scripts/skills/effects/pale_chant_effect", "effects.pale_chant");
                break;
        }
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        if (this.m.PaleKey != "eternal_legion")
            return;
        local actor = this.getActor();
        if (!actor.isPlacedOnMap())
            return;
        local tile = actor.getTile();
        local count = 0;
        for (local d = 0; d < 6; ++d)
        {
            if (!tile.hasNextTile(d))
                continue;
            local next = tile.getNextTile(d);
            if (!next.IsOccupiedByActor)
                continue;
            local other = next.getEntity();
            if (other != null && other.isAlive() && other.isAlliedWith(actor) && other.getFlags().has("undead"))
                ++count;
        }
        _properties.DamageReceivedTotalMult *= 1.0 - 0.05 * ::Math.min(4, count);
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (this.m.PaleKey == "death_ride" && !this.m.Used && _skill != null && _skill.isAttack())
        {
            _properties.DamageTotalMult *= 1.3;
            this.m.Pending = true;
        }
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_skill == null || !_skill.isAttack() || _targetEntity == null || ::MSU.isNull(_targetEntity))
            return;
        switch (this.m.PaleKey)
        {
            case "death_ride":
                if (!this.m.Pending)
                    return;
                this.m.Pending = false;
                this.m.Used = true;
                if (_targetEntity.isAlive() && !_targetEntity.isDying())
                {
                    local state = _targetEntity.getMoraleState();
                    if (state != ::Const.MoraleState.Ignore && state > ::Const.MoraleState.Fleeing)
                        _targetEntity.checkMorale(-1, -15);
                }
                break;
            case "blinding_hex":
                if ((_damageInflictedHitpoints < 1 && _damageInflictedArmor < 1) || !_targetEntity.isAlive() || _targetEntity.isDying())
                    return;
                local blind = _targetEntity.getSkills().getSkillByID("effects.pale_blind");
                if (blind == null)
                    _targetEntity.getSkills().add(::new("scripts/skills/effects/pale_blind_effect"));
                else
                    blind.m.Turns = 1;
                break;
            case "blood_thirst":
                if (_damageInflictedHitpoints < 1)
                    return;
                local actor = this.getActor();
                actor.setHitpoints(::Math.min(actor.getHitpointsMax(), actor.getHitpoints() + ::Math.min(15, ::Math.max(1, ::Math.floor(_damageInflictedHitpoints * 0.20)))));
                actor.setDirty(true);
                break;
        }
    }

    function onTargetMissed( _skill, _targetEntity )
    {
        if (this.m.PaleKey == "death_ride" && this.m.Pending)
        {
            this.m.Pending = false;
            this.m.Used = true;
        }
    }

    function onTargetKilled( _targetEntity, _skill )
    {
        if (this.m.PaleKey != "blood_feast")
            return;
        this.m.Stacks=::Math.min(4,this.m.Stacks+1);
        this.getActor().getSkills().update();
    }
});
