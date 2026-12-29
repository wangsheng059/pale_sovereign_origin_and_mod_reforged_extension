// Unified Ghost Physical Ward (#119 Rule C):
// Physical damage is always halved multiplicatively. Existing ward charges
// additionally negate the first N eligible hits across all origins.
// - Multi-hit physical attacks (e.g. 3-headed flail cascade, 3-shot repeater) only have their 1st hit negated.
// - Hover tooltip / hitchance preview queries NEVER consume charges.
// - Spells, mental/soul/holy/divine/necromancy skills, Orc Shaman skull_crack/totem_gaze,
//   Corpse Explosion, Holy Water, Acid Flask, and periodic DoTs pass straight through without consuming charges.
this.pale_ghost_ward_effect <- ::inherit("scripts/skills/skill", {
    m = {
        Charges = 1,
        MaxCharges = 1,
        BlockingHit = false,
        LastBlockedUseSeq = -1
    },

    function create()
    {
        this.m.ID = "effects.pale_ghost_ward";
        this.m.Name = "物理护盾";
        this.m.Description = "护盾只抵挡合格的物理攻击。法术、元素附伤和持续伤害不消耗护盾。护盾耗尽后，角色自身的物理抗性仍然生效。";
        this.m.Icon = "skills/pale_ghost_ward_status.png";
        this.m.IconDisabled = "skills/pale_ghost_ward_status_sw.png";
        this.m.IconMini = "pale_ghost_ward_mini";
        this.m.Overlay = "pale_ghost_ward_mini";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.First;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = false;
        this.m.SoundOnUse = [
            "sounds/enemies/ghost_death_01.wav",
            "sounds/enemies/ghost_death_02.wav"
        ];
    }

    function getCharges()
    {
        return this.m.Charges;
    }

    function computeStartingCharges()
    {
        local charges = 1;
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor != null && !::MSU.isNull(actor))
        {
            local isPlayer = false;
            try { isPlayer = actor.isPlayerControlled() || ::isKindOf(actor, "player"); } catch (e0) { isPlayer = false; }
            if (isPlayer)
            {
                if (actor.getSkills().hasSkill("effects.pale_void_duality"))
                    charges += 1;
                if (("PaleSovereign" in ::getroottable()) && ::PaleSovereign.isActive() && ::PaleSovereign.followerLevel("banshee") >= 6)
                    charges += 2;
            }
        }
        return charges;
    }

    function getIcon()
    {
        return this.m.Icon;
    }

    function getIconMini()
    {
        return this.m.Charges > 0 ? "pale_ghost_ward_mini" : "";
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        local cur = ::Tactical.isActive() ? this.m.Charges : this.computeStartingCharges();
        local actor=this.getContainer()!=null?this.getContainer().getActor():null;
        if (::Elemental.enabled() && ::Elemental.valid(actor))
        {
            local res=::Elemental.sheet(actor);
            ret.push({id=11,type="text",icon="ui/fh/resist/physical.png",text="当前物理抗性 "+res.Values[0]+"%，上限 "+res.Cap+"%。"});
        }
        if (cur > 0)
            ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = "剩余 " + ::MSU.Text.colorPositive("" + cur) + " 层物理护盾。每层抵挡一次物理攻击，多段攻击仅抵挡首段。法术和元素附伤不消耗层数。" });
        else
            ret.push({ id = 10, type = "text", icon = "ui/icons/warning.png", text = "本场物理护盾已耗尽。" });
        return ret;
    }

    function refreshWard( _nonStacking = true )
    {
        if (_nonStacking && this.m.Charges > 0)
            return false;
        this.m.Charges = _nonStacking ? 1 : (this.m.Charges + 1);
        if (this.m.Charges > this.m.MaxCharges)
            this.m.MaxCharges = this.m.Charges;
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor != null && !::MSU.isNull(actor) && actor.isPlacedOnMap())
        {
            if (actor.getSkills().hasSkill("trait.pale_ghost_mist_shield")) actor.getSkills().update();
            actor.setDirty(true);
            if (!actor.isHiddenToPlayer())
                ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + " 凝结了 1 层【物理护盾】（当前 " + this.m.Charges + " 层）");
        }
        return true;
    }

    function onCombatStarted()
    {
        local start = this.computeStartingCharges();
        this.m.Charges = start;
        this.m.MaxCharges = start;
        this.m.BlockingHit = false;
        this.m.LastBlockedUseSeq = -1;
    }

    function onCombatFinished()
    {
        this.skill.onCombatFinished();
        this.m.Charges = 1;
        this.m.MaxCharges = 1;
        this.m.BlockingHit = false;
        this.m.LastBlockedUseSeq = -1;
    }

    function isPhysicalBlockCandidate( _attacker, _skill, _hitInfo )
    {
        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "isGhostWardPhysicalHit" in ::PaleSovereign.Flight)
            return ::PaleSovereign.Flight.isGhostWardPhysicalHit(_attacker, _skill, _hitInfo);
        if (_skill == null)
            return false;
        local isAtk = false;
        try { isAtk = _skill.isAttack() == true; } catch (e) { isAtk = false; }
        return isAtk;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.m.BlockingHit = false;
        if (_hitInfo != null && ("FHNoGuard" in _hitInfo || ("FHHit" in _hitInfo && _hitInfo.FHHit.Block))) return;
        if (_hitInfo == null || !this.isPhysicalBlockCandidate(_attacker, _skill, _hitInfo)) return;
        // This transient property table is also used by damage previews.
        // A real charge may still negate this segment below.
        if (!::Elemental.enabled()) _properties.DamageReceivedTotalMult *= 0.50;
        if (this.m.Charges <= 0) return;

        // Strict hover-preview guard: only engage while inside a real actor.onDamageReceived call!
        local liveDepth = 0;
        local useSeq = 0;
        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign)
        {
            liveDepth = ::PaleSovereign.Flight.InLiveDamageReceivedDepth;
            useSeq = ::PaleSovereign.Flight.SkillUseSeq;
        }
        else
        {
            local curHit = null;
            try { curHit = ::Tactical.State.MV_getCurrentHitInfo(); } catch (e0) { curHit = null; }
            if (curHit != null)
                liveDepth = 1;
        }
        if (liveDepth <= 0)
            return;

        // Multi-hit physical skill guard: only block the 1st segment of any single skill.use() invocation.
        if (_skill != null)
        {
            if (_skill.getID() == "actives.cascade")
            {
                local seg = 0;
                try { seg = _skill.m.PaleWardSegment; } catch (eSeg) { seg = 0; }
                if (seg > 0)
                    return;
            }
            if (useSeq > 0 && this.m.LastBlockedUseSeq == useSeq)
                return;
        }

        if (_hitInfo.DamageRegular <= 0 && _hitInfo.DamageArmor <= 0)
            return;

        _properties.DamageReceivedTotalMult = 0.0;
        _hitInfo.FHWard <- true;
        this.m.BlockingHit = true;
    }

    function onDamageReceived( _attacker, _damageHitpoints, _damageArmor )
    {
        if (!this.m.BlockingHit)
            return;
        this.m.BlockingHit = false;
        this.m.Charges = ::Math.max(0, this.m.Charges - 1);

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.SkillUseSeq > 0)
            this.m.LastBlockedUseSeq = ::PaleSovereign.Flight.SkillUseSeq;

        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor == null || ::MSU.isNull(actor))
            return;
        if (this.m.Charges==0 && actor.getSkills().hasSkill("trait.pale_ghost_mist_shield")) actor.getSkills().update();
        actor.setDirty(true);
        if (!actor.isHiddenToPlayer())
        {
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + " 的【物理护盾】化去了此次物理攻击（剩余 " + this.m.Charges + " 层）");
            if (this.m.SoundOnUse.len() > 0)
                ::Sound.play(this.m.SoundOnUse[::Math.rand(0, this.m.SoundOnUse.len() - 1)], ::Const.Sound.Volume.Skill * 0.85, actor.getPos());
            if (actor.isPlacedOnMap())
            {
                try
                {
                    local effect = {
                        Delay = 0,
                        Quantity = 10,
                        LifeTimeQuantity = 10,
                        SpawnRate = 100,
                        Brushes = ["bust_ghost_fog_02"],
                        Stages = [
                            { LifeTimeMin = 0.5, LifeTimeMax = 0.8, ColorMin = ::createColor("ffffff80"), ColorMax = ::createColor("a8d8ff80"), ScaleMin = 0.45, ScaleMax = 0.75, RotationMin = 0, RotationMax = 359, VelocityMin = 25, VelocityMax = 65, DirectionMin = ::createVec(-1.0, -0.5), DirectionMax = ::createVec(1.0, 1.0), SpawnOffsetMin = ::createVec(-15, -15), SpawnOffsetMax = ::createVec(15, 15), ForceMin = ::createVec(0, 0), ForceMax = ::createVec(0, 0) },
                            { LifeTimeMin = 0.3, LifeTimeMax = 0.5, ColorMin = ::createColor("ffffff00"), ColorMax = ::createColor("a8d8ff00"), ScaleMin = 0.8, ScaleMax = 1.1, RotationMin = 0, RotationMax = 359, VelocityMin = 10, VelocityMax = 30, DirectionMin = ::createVec(-1.0, -0.5), DirectionMax = ::createVec(1.0, 1.0), ForceMin = ::createVec(0, 0), ForceMax = ::createVec(0, 0) }
                        ]
                    };
                    ::Tactical.spawnParticleEffect(false, effect.Brushes, actor.getTile(), effect.Delay, effect.Quantity, effect.LifeTimeQuantity, effect.SpawnRate, effect.Stages);
                }
                catch (e) {}
            }
        }
    }
});
