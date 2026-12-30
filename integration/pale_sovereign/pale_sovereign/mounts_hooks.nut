// 亡灵主宰骑兵系统 P1：战斗钩子。
// 伤害分流、坠马、钩拉与投网、反骑加成、位移锁、轻骑返还与追猎、名册同步。
// 后续模块不要改这里：用 M.on(事件)、M.SkillRules、M.NonPhysicalSkills、M.PullSkillScripts 等表扩展。
local S = ::PaleSovereign, M = S.Mounts, mod = S.Mod;

// ───────────────────────── 可扩展的规则表 ─────────────────────────
// 技能 ID → 限制。Mounted 骑乘时禁用；Locked 冲锋锁期间禁用；
// Disengage 属于主动脱离（与回马互斥，用过后本回合不能冲锋）；MountedText 为灰显原因
M.SkillRules <- {};
foreach (id in ["actives.rf_passing_step", "actives.spearwall", "actives.lunge", "actives.rf_swordmaster_charge", "actives.rf_sprint", "actives.darkflight", "actives.pale_rending_pounce", "actives.pale_nether_step"])
    M.SkillRules[id] <- { Mounted = true, Locked = true, Disengage = false };
foreach (id in ["actives.rotation", "actives.footwork", "actives.sb_backstab_skill", "actives.sb_shadowwalk_skill", "actives.sb_swap_skill", "actives.rf_dynamic_duo_shuffle"])
    M.SkillRules[id] <- { Mounted = false, Locked = true, Disengage = true };
foreach (id in ["actives.rf_line_breaker", "actives.rf_line_breaker_onslaught", "actives.line_breaker", "actives.rf_move_under_cover",
    "actives.rf_swordmaster_push_through", "actives.rf_swordmaster_tackle", "actives.rf_gain_ground", "actives.rf_pummel", "actives.charge", "actives.unstoppable_charge",
    "actives.gore", "actives.barbarian_fury", "actives.sb_bkcharge_skill", "actives.sb_march_skill", "actives.sb_zeroshot_skill", "actives.sb_linebreaker_skill",
    "actives.xxitem_heavylancebb_skill", "actives.xxitem_horseaa_skill"])
    M.SkillRules[id] <- { Mounted = false, Locked = true, Disengage = false };

// 魂伤类攻击走命中流程，但不是物理打击：不分流、不磨鞍甲
M.NonPhysicalSkills <- {};
foreach (id in ["actives.ghastly_touch", "actives.pale_ghost_touch", "actives.pale_soul_strike"])
    M.NonPhysicalSkills[id] <- true;

// 有效命中时会拖动或推开目标、且会先查位移免疫的技能。骑兵的固有抗位移不免专门反骑损耗。
M.PullSkillScripts <- ["hook", "repel", "knock_back", "serpent_hook_skill", "rf_swordmaster_kick_skill", "bp_aug_monk_kick_skill"];

// 贴身 −15 命中的两格武器技能 → 免除该惩罚的专精标记
M.CloseRangeSkillScripts <- {
    batter_skill = ["IsSpecializedInHammers"], demolish_armor_skill = ["IsSpecializedInHammers"],
    crumble_skill = ["IsSpecializedInMaces"], knock_over_skill = ["IsSpecializedInMaces"],
    impale = ["IsSpecializedInPolearms"], reap_skill = ["IsSpecializedInPolearms"], repel = ["IsSpecializedInPolearms"], rupture = ["IsSpecializedInPolearms"],
    prong_skill = ["IsSpecializedInSpears"], split_shield = ["IsSpecializedInAxes"], strike_skill = ["IsSpecializedInAxes", "IsSpecializedInPolearms"],
    rf_flail_pole_skill = ["IsSpecializedInFlails"], rf_lash_pole_skill = ["IsSpecializedInFlails"],
    rf_gouge_skill = ["IsSpecializedInCleavers"], rf_voulge_cleave_skill = ["IsSpecializedInCleavers"], rf_hook_shield_skill = ["IsSpecializedInAxes"],
    pale_soul_strike = ["IsSpecializedInPolearms"]
};

// 能把友军换走的技能：冲锋锁期间不能选该骑兵
M.SwapSkillScripts <- ["rotation", "barbarian_fury_skill", "rf_dynamic_duo_shuffle_skill", "sb_swap_skill"];

// 轻弩移动后可以装填；其余弩和火枪一律按重弩处理
M.LightCrossbows <- { ["weapon.light_crossbow"] = true, ["weapon.crossbow"] = true };

// ───────────────────────── 工具 ─────────────────────────
// 加 n 个百分点命中（上下限裁剪之前），抵消攻击方的乘区
M.addHitChance <- function( _properties, _amount, _ranged = false )
{
    local mult = (_ranged ? _properties.RangedSkillMult : _properties.MeleeSkillMult) * _properties.TotalAttackToHitMult;
    if (mult <= 0)
        return;
    if (_ranged)
        _properties.RangedSkill += _amount / mult;
    else
        _properties.MeleeSkill += _amount / mult;
};

M.log <- function( _actor, _text )
{
    if (::Tactical.isActive() && !_actor.isHiddenToPlayer())
        ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_actor) + _text);
};

// 骑手登记与陷阵刷新：相邻敌人数变化时才重算属性
M.registerRider <- function( _actor )
{
    local state = this.getState(_actor), id = _actor.getID();
    this.Battle.HasRiders = true;
    if (state.Family.StartlesHorses)
        this.Battle.HasStartler = true;
    this.trackMount(_actor, state);
    this.Traits.refreshAura(_actor,state);
    foreach (rider in this.Battle.Riders)
        if (!::MSU.isNull(rider) && rider.getID() == id)
            return;
    this.Battle.Riders.push(::MSU.asWeakTableRef(_actor));
};

M.refreshRiders <- function()
{
    foreach (rider in this.Battle.Riders)
    {
        if (::MSU.isNull(rider) || !rider.isAlive() || rider.isDying() || !rider.isPlacedOnMap())
            continue;
        local state = this.getState(rider);
        if (state==null || !state.Riding) continue;
        this.Traits.refreshAura(rider,state);
        local traits=this.Traits.index(state.Record).Has;
        if (state.Enemies!=this.countAdjacentEnemies(rider) || "wolf_pack_bond" in traits ||
            "hyena_blood_laugh" in traits || (state.Family.IsHorse && this.Battle.HasStartler))
            rider.getSkills().update();
    }
};

// ───────────────────────── 技能限制 ─────────────────────────
// 返回不可用原因；null 表示骑兵系统不拦
M.getSkillBlock <- function( _skill )
{
    local container = _skill.getContainer();
    if (container == null || ::MSU.isNull(container))
        return null;
    if (_skill.getID()=="actives.rf_passing_step" && this.isVanillaWolfrider(container.getActor())) return "骑乘时不能使用";
    local state = this.getState(container.getActor());
    if (state == null)
        return null;
    local id = _skill.getID();
    if (id in this.SkillRules)
    {
        local rule = this.SkillRules[id];
        if (rule.Mounted && state.Riding)
            return "骑乘时不能使用";
        if (rule.Locked && state.Locked)
            return "冲锋后本回合不能再移动";
        if (rule.Disengage && state.Turn.Wheeled)
            return "本回合已用过回马";
    }
    else if (state.Riding && state.Turn.Moved && (id == "actives.reload_bolt" || id == "actives.reload_handgonne"))
    {
        local item = _skill.getItem();
        if (item != null && !::MSU.isNull(item) && !(item.getID() in this.LightCrossbows))
            return "骑乘移动后不能装填重弩和火枪";
    }
    return null;
};

// 长武器贴身免罚：所有骑兵的长柄，以及最大射程恰为 2 的近战武器技能
M.IsAskedOnFoot <- false;   // Plan B 正在探测该技能步行时的贴身惩罚
M.ignoresCloseRange <- function( _skill, _actor )
{
    if (this.IsAskedOnFoot || !this.isCavalry(_actor))
        return false;
    local attack = this.describeAttack(_skill, _actor);
    return attack.Melee && (attack.Polearm || _skill.getMaxRange() == 2);
};

mod.hook("scripts/skills/actives/rf_passing_step_skill", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original(), reason = M.getSkillBlock(this);
        if (reason != null) ret.push({ id = 902, type = "text", icon = "ui/icons/warning.png", text = "[color=#8c2415]" + reason + "[/color]" });
        return ret;
    };
    q.onVerifyTarget = @(__original) function(origin, target)
    {
        return M.getSkillBlock(this) == null && __original(origin, target);
    };
    q.onUse = @(__original) function(user, target)
    {
        return M.getSkillBlock(this) == null && __original(user, target);
    };
});

mod.hook("scripts/skills/skill", function(q)
{
    q.isUsable = @(__original) function()
    {
        return __original() && M.getSkillBlock(this) == null;
    };

    q.getHitFactors = @(__original) function( _targetTile )
    {
        local ret = __original(_targetTile);
        if (_targetTile.IsOccupiedByActor)
            M.extendHitFactors(this, _targetTile, ret);
        return ret;
    };

    q.MV_onAttackRolled = @(__original) function( _attackInfo )
    {
        __original(_attackInfo);
        M.onAttackRolled(this, _attackInfo);
    };
});

mod.hook("scripts/skills/actives/rf_swordmaster_charge_skill", function(q)
{
    q.isHidden = @(__original) function()
    {
        return M.isMounted(this.getContainer().getActor()) || __original();
    };
});

// 骑乘时不能架矛墙：技能由 SkillRules 禁用；「作战指挥官」「太极武器形态」这类直接加效果的，加上即作废
mod.hook("scripts/skills/actives/spearwall", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        if (M.isMounted(this.getContainer().getActor()))
            ret.push({ id = 90, type = "text", icon = "ui/icons/warning.png", text = ::MSU.Text.colorNegative("骑乘时不能架矛墙") });
        else if (M.hasMountedOnField())
            ret.push({ id = 91, type = "text", icon = "ui/icons/special.png", text = "对骑兵：拦击免除矛墙的伤害减半，且对坐骑分流伤害提高至 " + ::MSU.Text.colorPositive("+70%") + "（挡矛鞍甲 ×0.75）" });
        return ret;
    };
    // 记下连续架了几回合都没挡到人，AI 据此决定还等不等
    q.onUse = @(__original) function( _user, _targetTile )
    {
        local ret = __original(_user, _targetTile);
        if (ret && M.Battle.HasRiders)
        {
            local id = _user.getID(), round = ::Time.getRound(), last = id in M.Battle.IdleWalls ? M.Battle.IdleWalls[id] : null;
            if (last == null || last.Round != round)
                M.Battle.IdleWalls[id] <- { Round = round, Count = last != null && last.Round == round - 1 ? last.Count + 1 : 1 };
        }
        return ret;
    };
});
foreach (name in ["spearwall_effect", "ai_spearwall_effect"])
    mod.hook("scripts/skills/effects/" + name, function(q)
    {
        q.onAdded = @(__original) function()
        {
            __original();
            if (M.isMounted(this.getContainer().getActor()))
                this.removeSelf();
        };
    });
mod.hook("scripts/skills/effects/spearwall_effect", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        if (M.hasMountedOnField())
            ret.push({ id = 91, type = "text", icon = "ui/icons/special.png", text = "对骑兵：拦击免除矛墙的伤害减半，且对坐骑分流伤害提高至 " + ::MSU.Text.colorPositive("+70%") + "（挡矛鞍甲 ×0.75）" });
        return ret;
    };
});

foreach (name in M.SwapSkillScripts)
    mod.hook("scripts/skills/actives/" + name, function(q)
    {
        q.onVerifyTarget = @(__original) function( _originTile, _targetTile )
        {
            if (_targetTile.IsOccupiedByActor)
            {
            local target = _targetTile.getEntity();
            if (target.getSkills().hasSkill("effects.pale_shackle") && S.isUndead(target)
                && _originTile != null && _originTile.IsOccupiedByActor && !target.isAlliedWith(_originTile.getEntity())) return false;
                local state = M.getState(_targetTile.getEntity());
                if (state != null && state.Locked)
                    return false;
            }
            return __original(_originTile, _targetTile);
        };
    });

foreach (name, flags in M.CloseRangeSkillScripts)
{
    local specializations = flags;
    mod.hook("scripts/skills/actives/" + name, function(q)
    {
        q.onAnySkillUsed = @(__original) function( _skill, _targetEntity, _properties )
        {
            if (_skill != this || _targetEntity == null || !M.ignoresCloseRange(this, this.getContainer().getActor()))
                return __original(_skill, _targetEntity, _properties);
            // 只在本技能自己的命中修正里视作已专精，立即还原
            local current = this.getContainer().getActor().getCurrentProperties(), saved = [];
            foreach (flag in specializations)
            {
                saved.push([current[flag], _properties[flag]]);
                current[flag] = true;
                _properties[flag] = true;
            }
            __original(_skill, _targetEntity, _properties);
            foreach (i, flag in specializations)
            {
                current[flag] = saved[i][0];
                _properties[flag] = saved[i][1];
            }
        };
    });
}

mod.hook("scripts/skills/special/rf_polearm_adjacency", function(q)
{
    q.getModifierForSkill = @(__original) function( _skill )
    {
        local ret = __original(_skill);
        return ret < 0 && M.ignoresCloseRange(_skill, this.getContainer().getActor()) ? 0 : ret;
    };
});

// 原版地精狼骑的种族触及同样受拒马与持矛对骑限制
mod.hook("scripts/skills/racial/rf_goblin_wolfrider_racial", function(q)
{
    q.onAnySkillUsed = @(__original) function( _skill, _targetEntity, _properties )
    {
        __original(_skill, _targetEntity, _properties);
        if (_targetEntity != null && M.ignoresMountReach(_skill, this.getContainer().getActor(), _targetEntity))
            _properties.Reach -= 1;
    };

    q.onBeingAttacked = @(__original) function( _attacker, _skill, _properties )
    {
        __original(_attacker, _skill, _properties);
        if (M.isBracing(_attacker))
            _properties.Reach -= 1;
    };
});

// 本次进攻不计攻击方骑乘触及：对方拒马，或持矛骑兵攻击骑兵
M.ignoresMountReach <- function( _skill, _attacker, _target )
{
    if (this.isBracing(_target))
        return true;
    return this.describeAttack(_skill, _attacker).Spear && this.isCavalry(_target);
};

// 装备合规武器时挂上「斩马」。骑乘中技能会自己隐藏，坠马后立即可用
mod.hookTree("scripts/items/weapons/weapon", function(q)
{
    q.onEquip = @(__original) function()
    {
        __original();
        local actor = this.getContainer() == null || ::MSU.isNull(this.getContainer()) ? null : this.getContainer().getActor();
        if (actor == null || this.getCurrentSlotType() != ::Const.ItemSlot.Mainhand || actor.getSkills().hasSkill(M.SlayID))
            return;
        local template = M.getSlayTemplate(this);
        if (template == null)
            return;
        local skill = ::new("scripts/skills/actives/pale_slay_mount");
        skill.copyTemplate(template, this);
        this.addSkill(skill);
    };
});

// ───────────────────────── 攻击属性 ─────────────────────────
// 在全部技能算完之后追加，避免被其他乘区改写。每名目标单独核算。
M.spearReactionMult <- function( _armor, _dive )
{
    if (_armor == null || ("DiveOnlySpearResist" in _armor && _armor.DiveOnlySpearResist && !_dive))
        return 1.0;
    if (_armor.BlocksSpears) return 0.75;
    return "SpearDamageMult" in _armor && _armor.SpearDamageMult != null ? _armor.SpearDamageMult : 1.0;
};

M.applyAttackModifiers <- function( _attacker, _skill, _target, _properties )
{
    if (_skill == null || _target == null || !_skill.isAttack())
        return;
    local riderState = this.getState(_attacker), riding = riderState != null && riderState.Riding;
    local targetCavalry = this.isCavalry(_target);
    if (!riding && !targetCavalry)
        return;
    local attack = this.describeAttack(_skill, _attacker);

    if (targetCavalry)
    {
        local antiMult = this.getAntiCavalryMultForSkill(_skill, attack);
        if (antiMult != 1.0)
            _properties.DamageTotalMult *= antiMult;
        if (attack.Melee)
        {
            if (attack.Spear && attack.Piercing)
                this.addHitChance(_properties, 5);
            local targetState = this.getState(_target);
            // 截杀
            if (targetState != null && targetState.Exposed && attack.Polearm && !riding && !this.isVanillaWolfrider(_attacker))
                this.addHitChance(_properties, 10);
            // 挡矛只作用于矛墙与迎刺的直接武器伤害；迎刺与矛墙拦击全部骑兵（含原版狼骑兵）均取消矛墙回合外减半
            local reaction = this.Battle != null ? this.Battle.Reaction : null;
            if (reaction != null && ::MSU.isEqual(reaction.Defender, _attacker) && ::MSU.isEqual(reaction.Target, _target))
            {
                local armor = targetState != null ? this.getActiveArmor(targetState) : null;
                local charge = this.Battle.Charge;
                local dive = this.isDiveCharge(charge) && ::MSU.isEqual(charge.Rider, _target);
                _properties.DamageTotalMult *= this.spearReactionMult(armor, dive);
                if ((reaction.Type == "brace" || reaction.Type == "spearwall") && _attacker.getSkills().hasSkill("effects.spearwall"))
                    _properties.DamageTotalMult *= 2.0;
            }
        }
    }

    if (_skill.getID() == this.SlayID)
    {
        _properties.HitChance[::Const.BodyPart.Head] = 0.0;
        _properties.HitChance[::Const.BodyPart.Body] = 100.0;
    }

    if (!riding)
        return;
    this.Traits.attack(_attacker,riderState,_skill,_target,attack,_properties);
    local turn = riderState.Turn, archery = this.hasPerk(_attacker, "Archery");
    if (attack.Ranged)
    {
        this.addHitChance(_properties, this.getShotJolt(riderState,_attacker), true);
        if (archery)
            this.addHitChance(_properties, this.ArcheryHit, true);
        if (archery && !turn.ShotUsed && attack.Weapon != null && this.isRunningShotWeapon(attack.Weapon) && this.isRunningShot(_attacker, riderState))
            _properties.DamageTotalMult *= 1.0 + this.RunningShotDamage * 0.01;
    }
    // 追猎首击
    if (!turn.HuntUsed && _target.getMoraleState() == ::Const.MoraleState.Fleeing)
        this.addHitChance(_properties, 5, attack.Ranged);
    // 夹击 / 背冲（120° 侧背 +5 命中 / 破盾 25%；180° 正背 +10 命中 / 破盾 50%）
    local charge = this.Battle.Charge;
    if (charge != null && charge.Phase == "weapon" && ::MSU.isEqual(charge.Rider, _attacker) && ::MSU.isEqual(charge.Target, _target))
    {
        local pTier = ("PincerTier" in charge) ? charge.PincerTier : (charge.Pincer ? 1 : 0);
        if (pTier > 0)
        {
            local pInfo = this.getPincerBonus(pTier, _target, _skill);
            this.addHitChance(_properties, pInfo.Hit + pInfo.ShieldBypass);
        }
        _properties.DamageArmorMult *= charge.State.Family.Charge.ArmorDamageMult;
        if (this.isDiveCharge(charge))
        {
            local mid = charge.State.Mount.ID;
            if (mid == "bone_dragon")
                _properties.DamageArmorMult *= 1.20;
            else if (mid == "nether_bone_wyvern" || charge.State.Family.ID == "gryphon")
                _properties.DamageArmorMult *= 1.15;
            if (mid == "sanctum_pegasus" && this.Content.isUndeadEntity(_target))
                _properties.DamageTotalMult *= 1.10;
        }
    }
};

// 驰射认弓、弩和投掷武器，火枪不算
M.isRunningShotWeapon <- function( _weapon )
{
    local types = ::Const.Items.WeaponType;
    return _weapon.isWeaponType(types.Bow) || _weapon.isWeaponType(types.Crossbow) || _weapon.isWeaponType(types.Throwing);
};

// 驰射：本回合靠自己移动或回马离开起点至少 2 格
M.isRunningShot <- function( _actor, _state )
{
    local turn = _state.Turn;
    return turn.StartTile != null && turn.OwnTile != null
        && turn.StartTile.getDistanceTo(turn.OwnTile) >= 2 && turn.StartTile.getDistanceTo(_actor.getTile()) >= 2;
};

// 实际掷骰时才占用次数，未命中也算
M.onAttackRolled <- function( _skill, _attackInfo )
{
    local state = this.getState(_attackInfo.User);
    if (state != null && state.Riding)
    {
        if (_skill.isRanged())
            state.Turn.ShotUsed = true;
        if (_attackInfo.Target.getMoraleState() == ::Const.MoraleState.Fleeing)
            state.Turn.HuntUsed = true;
        local charge = this.Battle.Charge;
        if (charge != null && (charge.Phase == "weapon" || charge.Phase == "spectral_weapon") && ::MSU.isEqual(charge.Rider, _attackInfo.User) && ::MSU.isEqual(charge.Target, _attackInfo.Target))
        {
            charge.WeaponRolled = true;
            if ("PaleDeathCharge" in _attackInfo)
                charge.DeathCharge = true;
            if (charge.Pincer)
                this.Battle.PincerRounds[_attackInfo.Target.getID()] <- ::Time.getRound();
        }
    }
    local reaction = this.Battle.Reaction;
    if (reaction != null && reaction.Type == "brace" && ::MSU.isEqual(reaction.Defender, _attackInfo.User))
        this.Battle.BraceRounds[_attackInfo.User.getID()] <- ::Time.getRound();
    if (this.Battle.HasRiders)
        this.emit("attack.rolled", { Skill = _skill, Info = _attackInfo });
};

M.extendHitFactors <- function( _skill, _targetTile, _factors )
{
    // Charge skills render their complete breakdown in the left .pale-charge-hud; skip right-side duplicate lines.
    local sid = _skill.getID();
    if (sid == this.ChargeID || sid == "actives.pale_spectral_charge")
        return;
    local actor = _skill.getContainer().getActor(), target = _targetTile.getEntity();
    if (!_skill.isAttack() || target.isAlliedWith(actor))
        return;
    local state = this.getState(actor), riding = state != null && state.Riding, cavalry = this.isCavalry(target);
    if (!riding && !cavalry)
        return;
    local positive = "ui/tooltips/positive.png", negative = "ui/tooltips/negative.png";
    local add = function( _icon, _text ) { _factors.push({ icon = _icon, text = _text }); };
    local attack = this.describeAttack(_skill, actor);
    if (cavalry)
    {
        local mult = this.getAntiCavalryMultForSkill(_skill, attack);
        if (mult > 1.0)
            add(positive, ::MSU.Text.colorPositive("+" + ::Math.round((mult - 1.0) * 100).tointeger() + "%") + " 对骑兵伤害");
        if (attack.Melee)
        {
            if (attack.Spear && attack.Piercing)
                add(positive, ::MSU.Text.colorPositive("+5%") + " 矛刺骑兵");
            local other = this.getState(target);
            if (other != null && other.Exposed && attack.Polearm && !riding)
                add(positive, ::MSU.Text.colorPositive("+10%") + " 截杀");
        }
    }
    if (this.isMounted(target))
    {
        local other = this.getState(target);
        add("ui/icons/health.png", "坐骑耐久 " + other.Record.Dur + " / " + other.Record.DurMax + (other.Record.ArmorVal > 0 ? "，鞍甲 " + other.Record.ArmorVal : ""));
    }
    if (!riding)
        return;
    if (attack.Ranged)
        add(negative, ::MSU.Text.colorNegative(this.getShotJolt(state,actor) + "%") + (state.Turn.Moved ? " 颠簸" : " 骑乘射击"));
    if (attack.Ranged && this.hasPerk(actor, "Archery"))
        add(positive, ::MSU.Text.colorPositive("+" + this.ArcheryHit + "%") + " 骑射");
    if (!state.Turn.HuntUsed && target.getMoraleState() == ::Const.MoraleState.Fleeing)
        add(positive, ::MSU.Text.colorPositive("+5%") + " 追猎");
    if (attack.Slot == "main" && attack.Melee && this.isBracing(target))
        add(negative, "对方拒马，骑乘触及距离无效");
};

mod.hook("scripts/skills/skill_container", function(q)
{
    q.buildPropertiesForUse = @(__original) function( _caller, _targetEntity )
    {
        local properties = __original(_caller, _targetEntity);
        if (_targetEntity != null)
            M.applyAttackModifiers(this.getActor(), _caller, _targetEntity, properties);
        return properties;
    };
});

// ───────────────────────── 伤害分流 ─────────────────────────
// 只有直接命中躯干的物理打击才分流。命中流程的攻击带 MV_PropertiesForUse；
// 流血、毒、火、坠落、独立附伤都是直接调用 onDamageReceived，没有该字段。
// 冲撞、践踏等自建伤害用 PaleMountPhysical 显式声明。
M.isPhysicalHit <- function( _skill, _hitInfo )
{
    if ("PaleMountPhysical" in _hitInfo)
        return _hitInfo.PaleMountPhysical;
    if ("FHHit" in _hitInfo) return _hitInfo.FHHit.Physical;
    if (_skill == null || !("MV_PropertiesForUse" in _hitInfo) || _hitInfo.MV_PropertiesForUse == null || _skill.getID() in this.NonPhysicalSkills)
        return false;
    local types = _skill.getDamageType(), all = types.toArray();
    if (all.len() == 0)
        return true;
    foreach (type in all)
        if (type != ::Const.Damage.DamageType.Burning)
            return true;
    return false;
};

// 重铸每次命中都会掷出本击的伤害类型，火铳可能掷到穿刺也可能掷到燃烧；没有类型的附伤再看技能与伤势
M.isFireHit <- function( _skill, _hitInfo )
{
    if ("FHHit" in _hitInfo) return false;
    if ("DamageType" in _hitInfo && _hitInfo.DamageType != null)
        return _hitInfo.DamageType == ::Const.Damage.DamageType.Burning;
    return this.Content.isFireDamageHit(_skill, _hitInfo);
};

// 纯火焰（地面火、燃烧弹、火枪矛）烧到坐骑：不看骑手的护甲与抗火，按承伤比例取原始火伤
M.getRawFire <- function( _skill, _hitInfo )
{
    local p = _hitInfo.MV_PropertiesForBeingHit, mult = 1.0;
    if (p != null)
    {
        mult = p.DamageReceivedRegularMult * p.DamageReceivedTotalMult;
        if (_skill != null)
            mult *= _skill.isRanged() ? p.DamageReceivedRangedMult : p.DamageReceivedMeleeMult;
    }
    return mult <= 0.0 ? 0 : ::Math.round(_hitInfo.DamageRegular / mult);
};

// Mirrors Reforged skeleton_racial.nut: piercing hits on skeletal mounts take 50% (melee) or 33% (ranged).
M.getSkeletalPiercingMult <- function( _mount, _skill, _hitInfo )
{
    if (_mount == null || !("SkeletalPiercingResist" in _mount) || !_mount.SkeletalPiercingResist)
        return 1.0;
    local dmgType = (_hitInfo != null && "DamageType" in _hitInfo) ? _hitInfo.DamageType : null;
    if (dmgType != ::Const.Damage.DamageType.Piercing)
        return 1.0;
    return (_skill != null && _skill.isRanged()) ? 0.33 : 0.50;
};

M.getHitKind <- function( _skill, _target = null )
{
    if (_skill == null)
        return "normal";
    if (_skill.getID() == this.SlayID)
        return "slay";
    local container = _skill.getContainer();
    if (container == null || ::MSU.isNull(container))
        return "normal";
    local attacker = container.getActor();
    if (!this.isBracing(attacker))
        return "normal";
    local attack = this.describeAttack(_skill, attacker);
    if (attack.Slot != "main" || !attack.Melee || (!attack.Spear && !attack.Polearm))
        return "normal";
    local reaction = this.Battle != null ? this.Battle.Reaction : null;
    if (reaction != null && reaction.Type == "spearwall" && ::MSU.isEqual(reaction.Defender, attacker)
        && (_target == null || ::MSU.isEqual(reaction.Target, _target)))
        return "spearwall";
    return "brace";
};

// 原版用整数版 max 计算穿透护甲后的溢出，无甲目标会少算 1 点。
// 冲撞与践踏是固定值，按同一公式的浮点版重算；其余攻击保持原版取整。
M.restoreFraction <- function( _hitInfo )
{
    local p = _hitInfo.MV_PropertiesForBeingHit, direct = _hitInfo.DamageDirect * p.DamageReceivedDirectMult;
    if (_hitInfo.MV_ArmorRemaining > 0 || direct >= 1.0)
        return;
    local damage = _hitInfo.DamageRegular * direct + ::Math.maxf(0.0, _hitInfo.DamageRegular * (1.0 - direct) - _hitInfo.DamageInflictedArmor);
    _hitInfo.DamageInflictedHitpoints = ::Math.max(_hitInfo.DamageInflictedHitpoints, this.floor(damage * _hitInfo.BodyDamageMult));
};

// 骑手的护甲类特技（战斗锻造、轻灵、稳健等）只护骑手自己，不给坐骑和鞍甲减伤。
// 属性里另记这些特技一共减了多少，getUnperkedHit 据此还原坐骑和鞍甲该受的损失。新增同类特技时补进下面两张表。
::Const.CharacterProperties.PaleMountPerkArmor <- 1.0;
::Const.CharacterProperties.PaleMountPerkHP <- 1.0;
::Const.CharacterProperties.PaleMountPerkDirect <- 1.0;

M.notePerkRelief <- function( _properties, _armor, _hitpoints, _direct )
{
    if (!("PaleMountPerkArmor" in _properties))
        return;
    local p = _properties;
    if (_armor > 0)
        p.PaleMountPerkArmor *= p.DamageReceivedArmorMult * p.DamageReceivedTotalMult / _armor;
    if (_hitpoints > 0)
        p.PaleMountPerkHP *= p.DamageReceivedRegularMult * p.DamageReceivedTotalMult / _hitpoints;
    if (_direct > 0)
        p.PaleMountPerkDirect *= p.DamageReceivedDirectMult / _direct;
};

foreach (name in ["perk_battle_forged", "perk_nimble", "perk_rf_poise", "perk_rf_man_of_steel", "perk_pale_crusader_undying_saint", "perk_bgp_undying_saint", "perk_bgp_shared_hatred"])
    mod.hook("scripts/skills/perks/" + name, function(q)
    {
        q.onBeforeDamageReceived = @(__original) function( _attacker, _skill, _hitInfo, _properties )
        {
            local p = _properties, armor = p.DamageReceivedArmorMult * p.DamageReceivedTotalMult, hitpoints = p.DamageReceivedRegularMult * p.DamageReceivedTotalMult, direct = p.DamageReceivedDirectMult;
            __original(_attacker, _skill, _hitInfo, _properties);
            M.notePerkRelief(p, armor, hitpoints, direct);
        };
    });

// Scripted, impact and environmental kills may have no attack skill. Reforged
// dereferences it unconditionally here. An unknown source is not a melee hit.
mod.hook("scripts/skills/perks/perk_rf_feral_rage", function(q)
{
    q.onTargetKilled = @(__original) function( _targetEntity, _skill )
    {
        if (_skill == null || ::MSU.isNull(_skill)) return;
        return __original(_targetEntity, _skill);
    };
});

foreach (name in ["perk_bp_aug_doctrine_endurance", "perk_rf_feral_rage", "perk_rf_soul_link"])
    mod.hook("scripts/skills/perks/" + name, function(q)
    {
        q.onUpdate = @(__original) function( _properties )
        {
            local p = _properties, armor = p.DamageReceivedArmorMult * p.DamageReceivedTotalMult, hitpoints = p.DamageReceivedRegularMult * p.DamageReceivedTotalMult, direct = p.DamageReceivedDirectMult;
            __original(_properties);
            M.notePerkRelief(p, armor, hitpoints, direct);
        };
    });

// 同一击在骑手没有上述特技时的生命损失与身甲磨损，公式与模块化原版一致
M.getUnperkedHit <- function( _hitInfo, _hitpoints, _wear )
{
    local out = { HP = _hitpoints, Wear = _wear }, p = _hitInfo.MV_PropertiesForBeingHit;
    if (p == null || !("PaleMountPerkArmor" in p) || p.PaleMountPerkArmor >= 1.0 && p.PaleMountPerkHP >= 1.0 && p.PaleMountPerkDirect >= 1.0)
        return out;
    local remaining = _hitInfo.MV_ArmorRemaining, direct = _hitInfo.DamageDirect;
    if (direct < 1.0)
    {
        local armor = remaining + _wear;
        out.Wear = ::Math.max(_wear, ::Math.min(armor, this.floor(_hitInfo.DamageArmor / ::Math.maxf(0.01, p.PaleMountPerkArmor))));
        remaining = armor - out.Wear;
    }
    local regular = _hitInfo.DamageRegular / ::Math.maxf(0.01, p.PaleMountPerkHP);
    local pierce = direct * p.DamageReceivedDirectMult / ::Math.maxf(0.01, p.PaleMountPerkDirect);
    local damage = ::Math.maxf(0.0, regular * pierce - remaining * ::Const.Combat.ArmorDirectDamageMitigationMult);
    if (remaining <= 0 || direct >= 1.0)
        damage += ::Math.maxf(0.0, regular * ::Math.maxf(0.0, 1.0 - pierce) - out.Wear);
    damage *= _hitInfo.BodyDamageMult;
    // 与 restoreFraction 同一条件：只有护甲打穿后的固定伤害才向下取整，护甲还在时原版是四舍五入
    out.HP = ::Math.max(_hitpoints, "PaleMountFixed" in _hitInfo && remaining <= 0 && pierce < 1.0 ? this.floor(damage) : ::Math.round(damage));
    return out;
};

// 在模块化原版的生命伤害函数返回后改写。骑手份额写回 DamageInflictedHitpoints，
// 身甲分担同时写 DamageArmor 与 DamageInflictedArmor，避免溢出把省下的甲再扣掉。
M.applySplit <- function( _actor, _skill, _hitInfo )
{
    local state = this.getState(_actor);
    if (state == null || !state.Riding || state.Record.Dur <= 0 || _hitInfo.BodyPart != ::Const.BodyPart.Body)
        return;
    local flight = S.Flight.getState(_actor);
    if (flight != null && flight.SuppressDismountFall) return;
    local shell = this.giantShellIntact(state);
    local fire = (this.Traits.sumStat(state.Record,"Fire")!=0 || state.Mount.FireLossMult > 1.0 || state.Mount.ID == "giant_spider" || state.Mount.ID == "undead_giant_spider")
        && this.isFireHit(_skill, _hitInfo), physical = this.isPhysicalHit(_skill, _hitInfo);
    if (!physical && !fire) return;
    local hitpoints = "RawPostArmorHP" in _hitInfo ? _hitInfo.RawPostArmorHP : _hitInfo.DamageInflictedHitpoints.tointeger();
    local wear = _hitInfo.DamageInflictedArmor.tointeger();
    local record = state.Record, raw = this.getUnperkedHit(_hitInfo, hitpoints, wear);
    local ranged = physical && _skill != null && _skill.isRanged();
    local projectile = null;
    if (ranged && flight != null && S.Flight.isAirborne(_actor))
        projectile = "PaleProjBaseDmg" in _hitInfo ? _hitInfo.PaleProjBaseDmg : _hitInfo.DamageRegular;
    local absorbed = raw.HP <= 0 && raw.Wear <= 0;
    if (absorbed && projectile == null) return;
    if (!physical)
        raw = { HP = this.getRawFire(_skill, _hitInfo), Wear = 0 };
    local kind=physical?this.getHitKind(_skill,_actor):"normal";
    local tideMult = (ranged && _skill != null && _skill.getItem() != null && !::MSU.isNull(_skill.getItem())
        && _skill.getItem().getID() == "weapon.pale_fh_tide_crossbow" && flight != null) ? 1.15 : 1.0;
    local soul33Mult = _actor.getSkills().hasSkill("trait.pale_soul_33") ? 0.90 : 1.0;
    local fireMult = fire ? (shell ? 0.75 : state.Mount.FireLossMult) : 1.0;
    local result = this.split({
        HP = hitpoints, Wear = wear, RawHP = raw.HP, RawWear = raw.Wear, Share = this.shareOf(state.Family.ID, state.Rider, record.Mount,record),
        AirborneProjectile = projectile,
        Durability = record.Dur, Saddle = record.ArmorVal, Direct = _hitInfo.DamageDirect,
        Kind = kind,
        LossMult = (ranged ? state.Mount.RangedLossMult : 1.0) * this.Traits.damageMult(record,physical,fire,_hitInfo,kind)
            * (physical ? this.getSkeletalPiercingMult(state.Mount, _skill, _hitInfo) * this.getHolyMountMult(_actor, state, _skill, _hitInfo) : 1.0)
            * fireMult * tideMult * soul33Mult,
        SaddleLossMult = soul33Mult
    });
    this.Traits.afterSplit(record,fire,result);
    if (absorbed && result.DurabilityLoss <= 0 && result.SaddleBlock <= 0) return;
    if (!physical)
    {
        result.RiderHP = hitpoints;
        result.RiderWear = wear;
        result.Share = 0;
    }
    _hitInfo.DamageInflictedHitpoints = result.RiderHP;
    if (result.SaddleShare > 0 || result.RiderWear < wear)
    {
        _hitInfo.DamageArmor = result.RiderWear;
        _hitInfo.DamageInflictedArmor = result.RiderWear;
    }
    record.ArmorVal -= result.SaddleShare + result.SaddleBlock;
    record.Dur -= result.DurabilityLoss;
    _hitInfo.PaleMount <- result;
    state.LastHit = result;
    if (record.Dur <= 0)
    {
        record.Dur = 0;
        state.Destroyed = true;
        state.PendingDismount = "destroyed";
    }
    else if (flight != null && result.DurabilityLoss > 0)
        S.Flight.refreshWingInjury(_actor);
};

M.reportDamage <- function( _actor, _state, _durability, _armor )
{
    if (_durability <= 0 && _armor <= 0)
        return;
    local record = _state.Record, text = "的" + _state.Mount.Name;
    if (_durability > 0)
        text += "受到 [b]" + _durability + "[/b] 点伤害（" + record.Dur + " / " + record.DurMax + "）";
    if (_armor > 0)
        text += (_durability > 0 ? "，" : "的") + "鞍甲磨损 [b]" + _armor + "[/b] 点（" + record.ArmorVal + " / " + this.Armors[record.Armor].Armor + "）";
    this.log(_actor, text);
    this.emit("mount.damaged", { Actor = _actor, State = _state, Durability = _durability, Armor = _armor });
};

M.afterDamage <- function( _actor, _state )
{
    local hit = _state.LastHit;
    _state.LastHit = null;
    if (hit != null)
        this.reportDamage(_actor, _state, hit.DurabilityLoss, hit.SaddleShare + hit.SaddleBlock);
    if (_state.PendingDismount != null && _actor.isAlive() && !_actor.isDying())
        this.dismount(_actor, _state.PendingDismount);
};

// ───────────────────────── 坠马 ─────────────────────────
// _reason："destroyed" 耐久归零；"pulled" 被钩落；"scripted" 其他模块主动下马
M.dismount <- function( _actor, _reason )
{
    local state = this.getState(_actor);
    if (state == null || !state.Riding || _reason=="pulled" && "ImmuneToPull" in state.Family && state.Family.ImmuneToPull)
        return false;
    state.PendingDismount = null;
    local context = { Actor = _actor, State = state, Reason = _reason, Cancel = false };
    this.emit("rider.dismounting", context);   // 缚灵骑士等可在此接管
    if (context.Cancel)
        return false;
    state.Riding = false;
    this.Traits.refreshAura(_actor,state);
    state.Dismounted = true;
    state.DismountReason = _reason;
    this.restoreMovement(_actor, state);
    this.log(_actor, _reason == "destroyed" ? "的" + state.Mount.Name + "倒下了，骑手跌落马下" : "被拽下了" + state.Mount.Name);
    if (!state.Mount.KeepAP)
        _actor.setActionPoints(0);
    local skills = _actor.getSkills();
    skills.add(::new("scripts/skills/effects/pale_mounted_dismounted_effect"));
    if (!state.Mount.NoDaze && !this.hasPerk(_actor, "Hooves"))
    {
        local existing = skills.getSkillByID("effects.dazed");
        if (existing != null)
        {
            if (existing.m.TurnsLeft < 2)
                existing.m.TurnsLeft = 2;
        }
        else
        {
            local daze = ::new("scripts/skills/effects/dazed_effect");
            skills.add(daze);
            if (!daze.isGarbage())
                daze.m.TurnsLeft = 2;
        }
    }
    skills.update();
    // 坐骑给的疲劳上限没了，已积的疲劳不能超出新上限
    if (_actor.getFatigue() > _actor.getFatigueMax())
        _actor.setFatigue(_actor.getFatigueMax());
    _actor.setDirty(true);
    this.refreshRiders();
    this.emit("rider.dismounted", context);
    return true;
};

// ───────────────────────── 钩拉与击退 ─────────────────────────
// 有效位移命中骑兵：人马都留在原格，扣 10 耐久或直接坠马
M.resolvePull <- function( _actor )
{
    if (_actor.getSkills().hasSkill("effects.pale_shackle") && S.isUndead(_actor)) return "resist";
    if (_actor.getFlags().has("FH_AscendedEmperor") || this.getState(_actor)!=null && "ImmuneToPull" in this.getState(_actor).Family && this.getState(_actor).Family.ImmuneToPull) return "resist";
    local state = this.getState(_actor), record = state.Record, rule = this.pullRule(state);
    if (record.Dur * 100 < rule.Threshold * record.DurMax)
    {
        this.dismount(_actor, "pulled");
        return "dismount";
    }
    local loss = ::Math.min(record.Dur, rule.Loss);
    record.Dur -= loss;
    this.log(_actor, "稳住了坐骑，没有被拖动");
    this.reportDamage(_actor, state, loss, 0);
    if (record.Dur > 0)
        return "resist";
    state.Destroyed = true;
    this.dismount(_actor, "destroyed");
    return "dismount";
};

// 强制位移在导航层统一拦截。自己回合内的移动、以及我方主动执行的退回（Battle.FreeMove）不算。
M.interceptTeleport <- function( _entity )
{
    if (!this.Battle.HasRiders || _entity == null || !("m" in _entity))
        return false;
    if (_entity.m.CurrentMovementType != ::Const.Tactical.MovementType.Involuntary || this.Battle.FreeMove == _entity.getID())
        return false;
    if (!this.hasPhysicalMount(_entity) || ::Tactical.TurnSequenceBar.isActiveEntity(_entity))
        return false;
    _entity.setCurrentMovementType(::Const.Tactical.MovementType.Default);
    this.resolvePull(_entity);
    return true;
};

// 在 AfterHooks 调用：必须包在重铸的位移计数包装之外，拦下时它才不会等一个永远不来的回调
M.installNavigatorHooks <- function()
{
    local teleport5 = ::TacticalNavigator["__sqrat_ol_ teleport_5"];
    ::TacticalNavigator["__sqrat_ol_ teleport_5"] <- function( _user, _targetTile, _func, _data, _bool )
    {
        if (!M.interceptTeleport(_user))
            teleport5(_user, _targetTile, _func, _data, _bool);
    };
    local teleport6 = ::TacticalNavigator["__sqrat_ol_ teleport_6"];
    ::TacticalNavigator["__sqrat_ol_ teleport_6"] <- function( _user, _targetTile, _func, _data, _bool, _float )
    {
        if (!M.interceptTeleport(_user))
            teleport6(_user, _targetTile, _func, _data, _bool, _float);
    };

    // Mount fatigue pool: redirect TacticalNavigator's available-fatigue budget for all mounted actors (player + AI).
    // Compensate Reforged's rider ZoC evasion fatigue deduction inside buildVisualisation/getCostForPath so mount budget stays exact.
    // 单位的函数挂在父类上，用 in 判断恒为 false，只能直接调用
    local zocFatigue = function( _entity )
    {
        try { return _entity.RF_getZOCEvasionFatigue(); }
        catch (e) { return 0; }
    };
    if ("buildVisualisation" in ::TacticalNavigator)
    {
        local origBuildVis = ::TacticalNavigator.buildVisualisation;
        ::TacticalNavigator.buildVisualisation <- function( _entity, _settings, _actionPoints, _fatigue )
        {
            if (M.isMounted(_entity))
                _fatigue = M.getMountFatigueAvailable(_entity) + zocFatigue(_entity);
            return origBuildVis(_entity, _settings, _actionPoints, _fatigue);
        };
    }
    if ("getCostForPath" in ::TacticalNavigator)
    {
        local origGetCost = ::TacticalNavigator.getCostForPath;
        ::TacticalNavigator.getCostForPath <- function( _entity, _settings, _actionPoints, _fatigue )
        {
            if (M.isMounted(_entity))
                _fatigue = M.getMountFatigueAvailable(_entity) + zocFatigue(_entity);
            return origGetCost(_entity, _settings, _actionPoints, _fatigue);
        };
    }
    if ("travel" in ::TacticalNavigator)
    {
        local origTravel = ::TacticalNavigator.travel;
        ::TacticalNavigator.travel <- function( _entity, _actionPoints, _fatigue )
        {
            if (M.isMounted(_entity))
                _fatigue = M.getMountFatigueAvailable(_entity);
            return origTravel(_entity, _actionPoints, _fatigue);
        };
    }
};

// Recover (深呼吸): when mounted, halve both rider fatigue and mount fatigue.
mod.hook("scripts/skills/actives/recover_skill", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        local c = this.getContainer();
        if (c != null && !::MSU.isNull(c) && M.isMounted(c.getActor()))
            ret.push({ id = 22, type = "text", icon = "ui/icons/fatigue.png", text = "骑乘时坐骑累积疲劳一并减半" });
        return ret;
    };

    q.onUse = @(__original) function( _user, _targetTile )
    {
        local ret = __original(_user, _targetTile);
        if (ret && M.isMounted(_user))
            M.halveMountFatigue(_user);
        return ret;
    };
});

// 预估走位后，坐骑剩的疲劳不够的技能图标也要变暗
foreach (name in ["pale_mounted_charge", "pale_mount_bite", "pale_mount_serpent_bite", "pale_mount_web", "pale_wheel_about"])
{
    mod.hook("scripts/skills/actives/" + name, function(q)
    {
        q.isAffordablePreview = @(__original) function()
        {
            return __original() && M.getPreviewMountFatigueAvailable(this.getContainer().getActor()) >= this.getMountFatigueCost();
        };
    });
}

// 左下角：骑手走路不耗自己的疲劳，这笔花费改记到坐骑状态条（ui/mods/pale_mount_bar.js）
mod.hook("scripts/ui/screens/tactical/modules/turn_sequence_bar/turn_sequence_bar", function(q)
{
    q.setActiveEntityCostsPreview = @(__original) function( _costsPreview )
    {
        local active = this.getActiveEntity();
        if (_costsPreview == null || active == null || !M.isMounted(active))
            return __original(_costsPreview);
        if (this.m.ActiveEntityCostsPreview == null)
            this.m.ActiveEntityCostsPreview = {};
        this.m.ActiveEntityCostsPreview.paleMountFatigue <- M.previewMountFatigue(active, _costsPreview);
        if ("SkillID" in _costsPreview || !("Fatigue" in _costsPreview))
            return __original(_costsPreview);
        local walk = clone _costsPreview;
        walk.Fatigue = 0;
        return __original(walk);
    };

    q.convertEntityToUIData = @(__original) function( _entity, isLastEntity = false )
    {
        local ret = __original(_entity, isLastEntity);
        if (_entity != null && _entity.isPlayerControlled())
            ret.paleMount <- M.mountBarData(_entity);
        return ret;
    };

    // 走不动是因为坐骑累了：提示坐骑，不闪骑手的疲劳条
    q.flashProgressbars = @(__original) function( _flashActionPoints, _flashFatigue )
    {
        local active = this.getActiveEntity();
        if (!_flashFatigue || active == null || !M.isMounted(active))
            return __original(_flashActionPoints, _flashFatigue);
        ::Tactical.EventLog.log(::MSU.Text.colorNegative("坐骑太累，走不动了！"));
        this.m.JSHandle.asyncCall("flashPaleMountBar", null);
        if (_flashActionPoints)
            __original(true, false);
    };
});

M.suspendGrabImmunity <- function( _tile )
{
    if (_tile == null || !_tile.IsOccupiedByActor || !this.hasPhysicalMount(_tile.getEntity()))
        return null;
    if (_tile.getEntity().getSkills().hasSkill("effects.pale_shackle") && S.isUndead(_tile.getEntity())) return null;
    local properties = _tile.getEntity().getCurrentProperties();
    if (!properties.IsImmuneToKnockBackAndGrab)
        return null;
    properties.IsImmuneToKnockBackAndGrab = false;
    return properties;
};

// Check whether at least one live mounted rider is currently placed on the tactical map.
M.hasMountedOnField <- function()
{
    if (!::Tactical.isActive() || !this.Battle.HasRiders)
        return false;
    foreach (rider in this.Battle.Riders)
        if (!::MSU.isNull(rider) && rider.isAlive() && !rider.isDying() && rider.isPlacedOnMap() && this.isMounted(rider))
            return true;
    return false;
};

foreach (name in M.PullSkillScripts)
    mod.hook("scripts/skills/actives/" + name, function(q)
    {
        q.getTooltip = @(__original) function()
        {
            local ret = __original();
            if (M.hasMountedOnField())
                ret.push({ id = 91, type = "text", icon = "ui/icons/special.png", text = "对骑兵：无视常规位移免疫，不推动位置；坐骑耐久 ≥ " + ::MSU.Text.colorPositive(M.PullThreshold + "%") + " 损 " + ::MSU.Text.colorPositive("" + M.PullLoss) + " 点耐久，否则直接拽落马下（防抓鞍甲 25% / 损 5 点）" });
            return ret;
        };

        q.onVerifyTarget = @(__original) function( _originTile, _targetTile )
        {
            local suspended = M.suspendGrabImmunity(_targetTile);
            local ret = __original(_originTile, _targetTile);
            if (suspended != null)
                suspended.IsImmuneToKnockBackAndGrab = true;
            return ret;
        };

        q.onUse = @(__original) function( _user, _targetTile )
        {
            local suspended = M.suspendGrabImmunity(_targetTile);
            local ret = __original(_user, _targetTile);
            if (suspended != null)
                suspended.IsImmuneToKnockBackAndGrab = true;
            return ret;
        };
    });

// ───────────────────────── 投网与拖网（§3.9）─────────────────────────
// 灵体骑手的 IsImmuneToRoot 由无根灵体自己维护，这里只读不改。
M.getNetBlock <- function( _target )
{
    if (!_target.getCurrentProperties().IsImmuneToRoot)
        return null;
    return this.isMounted(_target) && this.getState(_target).Rider != "normal" || this.isGhostRider(_target) ? "灵体，不会被网住" : "免疫定身";
};

mod.hook("scripts/skills/actives/rf_net_pull_skill", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        if (M.hasMountedOnField())
            ret.push({ id = 91, type = "text", icon = "ui/icons/special.png", text = "对骑兵：无需后方空格且无视常规位移免疫，不拖动位置；破除防姿并触发钩拉判定（耐久 ≥ " + ::MSU.Text.colorPositive(M.PullThreshold + "%") + " 损 " + ::MSU.Text.colorPositive("" + M.PullLoss) + " 点，否则直接拽落马下；防抓鞍甲 25% / 损 5 点），同时套网定身并附加踉跄" });
        return ret;
    };

    q.onVerifyTarget = @(__original) function( _originTile, _targetTile )
    {
        if (!_targetTile.IsOccupiedByActor || !M.hasPhysicalMount(_targetTile.getEntity()))
            return __original(_originTile, _targetTile);
        // 打骑兵不拖动，所以不要求有可拖入的空格，也不看位移免疫
        if (!this.skill.onVerifyTarget(_originTile, _targetTile))
            return false;
        local properties = _targetTile.getEntity().getCurrentProperties();
        return !properties.IsRooted && !properties.IsImmuneToRoot;
    };

    q.onUse = @(__original) function( _user, _targetTile )
    {
        local target = _targetTile.getEntity();
        if (!M.hasPhysicalMount(target))
            return __original(_user, _targetTile);
        local net = this.getContainer().getSkillByID("actives.throw_net");
        if (net == null)
            return false;
        local skills = target.getSkills();
        foreach (id in ["effects.shieldwall", "effects.spearwall", "effects.riposte"])
            skills.removeByID(id);
        if (this.m.SoundOnHit.len() != 0)
            ::Sound.play(this.m.SoundOnHit[::Math.rand(0, this.m.SoundOnHit.len() - 1)], ::Const.Sound.Volume.Skill, _user.getPos());
        M.resolvePull(target);
        net.useForFree(_targetTile);
        if (target.isAlive() && !target.isDying())
            skills.add(::new("scripts/skills/effects/staggered_effect"));
        return true;
    };
});

// 燃烧箭（火箭）：场上有骑兵时补充对易燃亡灵坐骑与蛛魔坐骑的火焰灼伤说明
mod.hook("scripts/skills/actives/rf_flaming_arrows_skill", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        if (M.hasMountedOnField())
        {
            local firePct = ("UndeadFireMult" in M) ? ::Math.round((M.UndeadFireMult - 1.0) * 100).tointeger() : 50;
            ret.push({ id = 91, type = "text", icon = "ui/icons/special.png", text = "对骑兵：易燃亡灵坐骑火焰抗性 " + ::MSU.Text.colorPositive("−" + firePct + "%") + "（地火不替骑手分担，坐骑按承伤比例另吃一份，鞍甲先挡）；蛛魔每次有效火伤额外损失 " + ::MSU.Text.colorPositive("5") + " 点坐骑耐久" });
        }
        return ret;
    };
});

// Throwing javelins and throwing spears: +25% damage vs cavalry (+25% shield damage on shielded cavalry for throw_spear).
mod.hook("scripts/skills/actives/throw_javelin", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        if (M.hasMountedOnField())
            ret.push({ id = 91, type = "text", icon = "ui/icons/special.png", text = "对骑兵：造成的伤害 " + ::MSU.Text.colorPositive("+25%") });
        return ret;
    };
});

mod.hook("scripts/skills/actives/throw_spear_skill", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        if (M.hasMountedOnField())
            ret.push({ id = 91, type = "text", icon = "ui/icons/special.png", text = "对骑兵：造成的伤害与盾牌伤害 " + ::MSU.Text.colorPositive("+25%") });
        return ret;
    };

    q.onApplyShieldDamage = @(__original) function( _tag )
    {
        if (_tag != null && ("TargetTile" in _tag) && _tag.TargetTile != null && _tag.TargetTile.IsOccupiedByActor
            && ("Damage" in _tag) && M.isCavalry(_tag.TargetTile.getEntity()))
        {
            local tag = clone _tag;
            tag.Damage = ::Math.round(_tag.Damage * M.ThrowingAntiCavMult).tointeger();
            return __original(tag);
        }
        return __original(_tag);
    };
});

// ───────────────────────── 角色 ─────────────────────────
mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.m.PaleMountState <- null;
    q.setCurrentProperties = @(__original) function(p)
    {
        if (p!=null && M.Battle!=null && "TraitAura" in M.Battle) M.Traits.presence(this,p);
        return __original(p);
    };

    q.MV_calcHitpointsDamageReceived = @(__original) function( _skill, _hitInfo )
    {
        local typed = "FHHit" in _hitInfo;
        local rawHP = typed || _hitInfo.DamageRegular > 0 ? ::Elemental.nativeRaw(_skill, _hitInfo) : 0.0;
        if (typed) _hitInfo.RawPostArmorHP <- rawHP;
        __original(_skill, _hitInfo);
        if ("PaleMountFixed" in _hitInfo)
            M.restoreFraction(_hitInfo);
        if (!typed && !("FHWard" in _hitInfo) && !("FHBone" in _hitInfo))
            _hitInfo.DamageInflictedHitpoints = ::Elemental.keepPositive(rawHP, _hitInfo.DamageInflictedHitpoints);
        if (this.m.PaleMountState != null && (!typed || _hitInfo.FHHit.Physical && !_hitInfo.FHHit.Block))
            M.applySplit(this, _skill, _hitInfo);
        if (typed) ::Elemental.finishCalc(this,_skill,_hitInfo);
        return _hitInfo.DamageInflictedHitpoints;
    };

    q.onDamageReceived = @(__original) function( _attacker, _skill, _hitInfo )
    {
        local state = this.m.PaleMountState;
        if (::Elemental.enabled())
        {
            local origin=::Elemental.identifySource(this,_attacker,_skill,_hitInfo);
            _attacker=origin.Attacker; _skill=origin.Skill;
        }
        local hitRecord = ::Elemental.record(this,_attacker,_skill,_hitInfo);
        local ret = __original(_attacker, _skill, _hitInfo);
        ::Elemental.after(this,_attacker,_skill,_hitInfo,hitRecord);
        if (this.getFlags().has("FH_AscendedEmperor") && (state==null || !state.Riding)) S.FH.checkEmperor(this);
        if (state == null || !state.Riding) return ret;
        if (_attacker!=null && !::MSU.isNull(_attacker) && _attacker.getID()!=this.getID() && _skill!=null &&
            _skill.isAttack() && !_skill.isRanged() && _hitInfo.BodyPart==::Const.BodyPart.Body && M.Traits.hasTrait(state.Record,"undead_miasma"))
            M.Traits.fatigue(_attacker,2);
        M.afterDamage(this, state);
        return ret;
    };

    // 敌我骑兵的悬停说明各加一行坐骑近况，排在最后一根状态条后面
    q.getTooltip = @(__original) function( _targetedWithSkill = null )
    {
        local ret = __original(_targetedWithSkill);
        if (typeof ret != "array" || !this.isPlacedOnMap() || !this.isDiscovered() || this.isHiddenToPlayer())
            return ret;
        foreach (entry in ret)
            if (typeof entry == "table" && ("id" in entry) && entry.id == 90)
                return ret;
        local line = M.riderLine(this);
        if (line == null)
            return ret;
        local at = ret.len();
        foreach (i, entry in ret)
            if (typeof entry == "table" && ("type" in entry) && entry.type == "progressbar")
                at = i + 1;
        ret.insert(at, { id = 90, type = "text", icon = "ui/icons/special.png", text = line });
        return ret;
    };

    // 寻路、预览和 AI 读的每格疲劳，与 calcStepMountFatigue 同口径
    q.getFatigueCosts = @(__original) function()
    {
        local state = this.m.PaleMountState;
        if (state == null || !state.Riding)
        {
            local costs=__original();
            if (!this.getSkills().hasSkill("trait.pale_skel_dune_marrow")) return costs;
            local tt=::Const.Tactical.TerrainType, props=this.m.CurrentProperties;
            foreach (terrain in [tt.Sand,tt.RoughGround])
                costs[terrain]=::Math.round((this.m.FatigueCosts[terrain]+props.MovementFatigueCostAdditional)*props.MovementFatigueCostMult*0.80);
            return costs;
        }
        local costs = [];
        foreach (type,cost in this.m.FatigueCosts)
            costs.push(M.Traits.step(this,state,{Type=type,Subtype=0},M.calcTerrainMountFatigue(this, cost,type)));
        return costs;
    };

    q.onMovementStep = @(__original) function( _tile, _levelDifference )
    {
        local state = this.m.PaleMountState;
        if (state == null || !state.Riding)
            return M.footStep(this,_tile,_levelDifference,__original);
        local frac={}, stepFat = M.calcStepMountFatigue(this, _tile, _levelDifference,frac);
        if (state.MountFat + stepFat > state.MountFatMax)
            return false;
        local actionPoints = this.m.ActionPoints;
        local props = this.m.CurrentProperties;
        local savedMult = props != null ? props.FatigueEffectMult : 1.0;
        local savedFat = this.m.Fatigue, clamped = false;
        // Zero rider movement fatigue inside vanilla onMovementStep while preserving MSU/Reforged/formation_ai hooks.
        if (props != null)
            props.FatigueEffectMult = 0.0;
        if (savedFat > this.getFatigueMax())
        {
            this.m.Fatigue = this.getFatigueMax();
            clamped = true;
        }
        local ret = false;
        try
        {
            ret = M.moveWithTerrain(this,_tile,_levelDifference,__original);
        }
        catch (e)
        {
            if (props != null)
                props.FatigueEffectMult = savedMult;
            if (clamped)
                this.m.Fatigue = savedFat;
            throw e;
        }
        if (props != null)
            props.FatigueEffectMult = savedMult;
        if (clamped)
            this.m.Fatigue = savedFat;
        if (ret)
        {
            state.MountFat = ::Math.min(state.MountFatMax, state.MountFat + stepFat);
            M.onStep(this, state, _tile, actionPoints - this.m.ActionPoints, stepFat);
            if ("Next" in frac)
            {
                state.StepRemainder <- frac.Next;
                state.Turn.Steps.top().PriorRemainder <- frac.Prev;
            }
        }
        return ret;
    };

    q.onMovementUndo = @(__original) function( _tile, _levelDifference )
    {
        local state = this.m.PaleMountState;
        if (state == null || !state.Riding)
            return M.footStep(this,_tile,_levelDifference,__original);
        local props = this.m.CurrentProperties;
        local savedMult = props != null ? props.FatigueEffectMult : 1.0;
        if (props != null)
            props.FatigueEffectMult = 0.0;
        try
        {
            M.moveWithTerrain(this,_tile,_levelDifference,__original);
        }
        catch (e)
        {
            if (props != null)
                props.FatigueEffectMult = savedMult;
            throw e;
        }
        if (props != null)
            props.FatigueEffectMult = savedMult;
        M.onStepUndone(this, state);
    };

    q.onMovementStart = @(__original) function( _tile, _numTiles )
    {
        local state = this.m.PaleMountState;
        if (state != null)
            state.StepTile = _tile;
        __original(_tile, _numTiles);
    };

    q.onMovementFinish = @(__original) function( _tile )
    {
        __original(_tile);
        if (!M.Battle.HasRiders)
            return;
        if (this.m.PaleMountState != null)
            M.onMoved(this, this.m.PaleMountState, _tile);
        M.refreshRiders();
    };

    q.setFaction = @(__original) function( _faction )
    {
        __original(_faction);
        if (M.Battle.HasRiders)
            M.refreshRiders();
    };

    q.onAttackOfOpportunity = @(__original) function( _entity, _isOnEnter )
    {
        local st=this.m.PaleMountState;
        if (!_isOnEnter && _entity!=null)
        {
            local phase=_entity.getSkills().getSkillByID("trait.pale_ghost_phase_ride");
            local coil=st!=null && st.Riding && M.Traits.hasTrait(st.Record,"serpent_coiled");
            if (phase!=null || coil)
            {
                local previous=phase!=null?phase.m.Opportunity:-1;
                if (phase!=null) phase.m.Opportunity=this.getID();
                if (coil) st.TraitOpportunity <- _entity.getID();
                local reset=function(){
                    if (phase!=null) phase.m.Opportunity=previous;
                    if (coil) delete st.TraitOpportunity;
                };
                local result=null;
                try { result=__original(_entity,_isOnEnter); }
                catch (e) { reset(); throw e; }
                reset();
                return result;
            }
        }
        if (!_isOnEnter || M.Battle == null || !M.isCavalry(_entity) || !this.m.Skills.hasSkill("effects.spearwall"))
            return __original(_entity, _isOnEnter);
        local previous = M.Battle.Reaction;
        M.Battle.Reaction = { Type = "spearwall", Defender = this, Target = _entity };
        if (this.getID() in M.Battle.IdleWalls)
            delete M.Battle.IdleWalls[this.getID()];
        local ret = __original(_entity, _isOnEnter);
        M.Battle.Reaction = previous;
        return ret;
    };

    q.kill = @(__original) function( _killer = null, _skill = null, _fatalityType = ::Const.FatalityType.None, _silent = false )
    {
        local state = this.m.PaleMountState;
        if (state != null)
            M.emit("rider.killed", { Actor = this, State = state, Mounted = state.Riding, Killer = _killer, Fatality = _fatalityType });
        __original(_killer, _skill, _fatalityType, _silent);
        if (state!=null) M.Traits.refreshAura(this,state);
        if (M.Battle.HasRiders)
            M.refreshRiders();
    };
});

// ───────────────────────── 移动收益：轻骑返还与坐骑步进疲劳记录（§3.6）─────────────────────────
// 每走成一格登记实扣行动点与坐骑疲劳；停下时一次返还，被打回的格子已从列表删去并退回坐骑疲劳
M.onStep <- function( _actor, _state, _tile, _paidAP, _paidMountFatigue )
{
    _state.StepTile = _tile;
    _state.Turn.Steps.push({ AP = _paidAP, MountFat = _paidMountFatigue });
};

M.onStepUndone <- function( _actor, _state )
{
    local steps = _state.Turn.Steps;
    if (steps.len() == 0)
        return;
    local step = steps.pop();
    if ("PriorRemainder" in step) _state.StepRemainder <- step.PriorRemainder;
    if ("MountFat" in step && step.MountFat > 0)
        _state.MountFat = ::Math.max(0, _state.MountFat - step.MountFat);
    if (_state.Turn.Refunded > steps.len())
        _state.Turn.Refunded = steps.len();
};

M.onMoved <- function( _actor, _state, _tile )
{
    local turn = _state.Turn, own = turn.Steps.len() > turn.Counted;
    turn.Counted = turn.Steps.len();
    if (own)
    {
        turn.Moved = true;
        turn.OwnTile = _tile;
        if (_state.Riding && this.isLight(_actor))
        {
            local refund = 0, limit = ::Math.min(2, turn.Steps.len());
            for (local i = turn.Refunded; i < limit; ++i)
                refund += this.lightRefund(turn.Steps[i].AP);
            turn.Refunded = limit;
            if (refund > 0)
                _actor.setActionPoints(::Math.min(_actor.getActionPointsMax(), _actor.getActionPoints() + refund));
        }
    }
    else if (_state.OwnTeleport)
        turn.Moved = true;
    else if (turn.OwnTile == null)
        turn.StartTile = _tile;   // 被换位或强制位移：起点跟着重置，不给驰射白送距离
    _actor.setDirty(true);
};

// ───────────────────────── 名册 ─────────────────────────
// 战斗开始、结算与返回世界的挂接在 mounts_settlement.nut
mod.hook("scripts/entity/tactical/player", function(q)
{
    q.onDeserialize = @(__original) function( _in )
    {
        __original(_in);
        M.syncRider(this);
    };

    // Keep the tall blank canvas on mounted brothers so roster, header and turn-bar portraits
    // render the full mounted figure without clipping the rider's head; omit it when unmounted.
    q.getImagePath = @(__original) function( _ignoreLayers = [] )
    {
        if (!this.hasSprite(M.Visuals.CanvasID))
            return __original(_ignoreLayers);
        local vis = M.Visuals.getVis(this);
        if (M.Visuals.OpenCanvas || (vis != null && vis.Active && M.isMounted(this)))
            return __original(_ignoreLayers);
        local layers = clone _ignoreLayers;
        if (layers.find(M.Visuals.CanvasID) == null)
            layers.push(M.Visuals.CanvasID);
        return __original(layers);
    };
});

// ───────────────────────── 骑枪与重铸矛精通联动 ─────────────────────────
// 骑枪不触发重铸矛精通的原地 0 AP 免费补刺，保留 -25% 疲劳消耗并改为：骑枪冲锋额外耐久损耗减半（12 -> 6）。
mod.hook("scripts/skills/perks/perk_mastery_spear", function(q)
{
    q.isSkillValid = @(__original) function( _skill )
    {
        if (_skill != null && M.isLance(_skill.getItem()))
            return false;
        return __original(_skill);
    };

    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        if (typeof ret == "array")
        {
            ret.push({
                id = 25,
                type = "text",
                icon = "ui/icons/special.png",
                text = "骑枪：不触发原地免费补刺，改为骑枪冲锋的额外武器耐久损耗减半（" + M.LanceChargeWear + " → " + M.LanceChargeWearMastery + " 点）"
            });
        }
        return ret;
    };
});
