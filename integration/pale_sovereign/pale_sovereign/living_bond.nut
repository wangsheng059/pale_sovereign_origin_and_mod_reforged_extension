local S = ::PaleSovereign;

// 1.7.0 活人与亡灵的双向联动：生死转化、心理适应、战场互补、后勤门面

// ---------------- 背景分类 ----------------
S.ProDeathBackgrounds <- ["background.graverobber", "background.gravedigger", "background.cultist", "background.converted_cultist",
    "background.anatomist", "background.bgp_necromancer", "background.killer_on_the_run", "background.executioner", "background.executioner_southern"];
S.PiousBackgrounds <- ["background.monk", "background.flagellant", "background.monk_turned_flagellant", "background.pacified_flagellant",
    "background.witchhunter", "background.pilgrim"];

S.backgroundID <- function( _bro )
{
    try { return _bro.getBackground().getID(); } catch (e) { return ""; }
};

S.isLivingBro <- function( _bro )
{
    return _bro != null && !::MSU.isNull(_bro) && !_bro.getFlags().has("undead") && !this.isChief(_bro);
};

S.isProDeath <- function( _bro )
{
    return this.isLivingBro(_bro) && this.ProDeathBackgrounds.find(this.backgroundID(_bro)) != null;
};

S.isPious <- function( _bro )
{
    return this.isLivingBro(_bro) && this.PiousBackgrounds.find(this.backgroundID(_bro)) != null;
};

// 免疫亡灵相关的掉心情：亲死背景，或拥有见怪不怪 / 生前死契 / 堕落圣徒
S.AcclimatedTraits <- ["trait.pale_acclimated", "trait.pale_death_indenture", "trait.pale_fallen_saint"];
S.isAcclimated <- function( _bro )
{
    if (this.isProDeath(_bro))
        return true;
    foreach (id in this.AcclimatedTraits)
        if (_bro.getSkills().hasSkill(id))
            return true;
    return false;
};

// 亡灵相关的坏心情一律走这里
S.undeadMood <- function( _bro, _value, _reason )
{
    if (!this.isLivingBro(_bro) || this.isAcclimated(_bro))
        return false;
    _bro.worsenMood(_value, _reason);
    return true;
};

S.hasLivingNeighbour <- function( _actor )
{
    if (_actor == null || !::Tactical.isActive() || !_actor.isPlacedOnMap())
        return false;
    foreach (tile in this.area(_actor.getTile()).slice(1))
        if (tile.IsOccupiedByActor)
        {
            local other = tile.getEntity();
            if (other != null && other.isAlive() && other.isAlliedWith(_actor) && !other.getFlags().has("undead")
                && other.getFaction() == ::Const.Faction.Player)
                return true;
        }
    return false;
};

S.neighbours <- function( _actor )
{
    local ret = [];
    if (_actor == null || !::Tactical.isActive() || !_actor.isPlacedOnMap())
        return ret;
    foreach (tile in this.area(_actor.getTile()).slice(1))
        if (tile.IsOccupiedByActor)
        {
            local other = tile.getEntity();
            if (other != null && other.isAlive() && !other.isDying() && other.isAlliedWith(_actor))
                ret.push(other);
        }
    return ret;
};

// ---------------- 后勤门面与生前旧艺继承 ----------------
S.LivingCraftDefs <- [
    {
        Key = "graverobber", Name = "盗墓贼 / 掘墓人", Cap = 2,
        Backgrounds = ["background.graverobber", "background.gravedigger"],
        EffectFn = @(n) "战后防腐尸骸采集 +" + n + " 点（上限 +2）"
    },
    {
        Key = "anatomist", Name = "解剖师 / 炼金术士", Cap = 1,
        Backgrounds = ["background.anatomist", "background.alchemist"],
        EffectFn = @(n) "工坊肢体替换/拼装 −1 尸骸；熬制骨髓膏每次 +1 份；天灾每场首次尸弹免费"
    },
    {
        Key = "smith", Name = "铁匠 / 学徒", Cap = 1,
        Backgrounds = ["background.apprentice", "background.blacksmith", "background.rf_blacksmith"],
        EffectFn = @(n) "古堡缚魂锻台铸链冷却 −2 天（10 天 → 8 天）"
    },
    {
        Key = "cultist", Name = "邪教徒", Cap = 3,
        Backgrounds = ["background.cultist", "background.converted_cultist"],
        EffectFn = @(n) "导师开局决心 +" + (2 * n) + "（每名 +2，上限 +6）"
    },
    {
        Key = "butcher", Name = "屠夫", Cap = 1,
        Backgrounds = ["background.butcher"],
        EffectFn = @(n) "尸骸工坊宰杀俘虏（1→2）与古堡献祭坑（2→3）防腐尸骸额外 +1"
    },
    {
        Key = "tailor", Name = "裁缝", Cap = 1,
        Backgrounds = ["background.tailor"],
        EffectFn = @(n) "常驻亡灵每日自动修补 30% 概率免扣尸骸；战地急修消费 −1（最低 1）"
    },
    {
        Key = "historian", Name = "历史学家", Cap = 1,
        Backgrounds = ["background.historian"],
        EffectFn = @(n) "古代遗址「遗址古藏」额外 +1 枚古代金币且魂玉掉率 +5%；古堡魂炉耗时 5 天 → 4 天"
    },
    {
        Key = "miner", Name = "矿工", Cap = 1,
        Backgrounds = ["background.miner"],
        EffectFn = @(n) "古堡盐窖产矿盐周期缩短为 4 天（原 5 天）"
    },
    {
        Key = "mason", Name = "石匠", Cap = 1,
        Backgrounds = ["background.mason"],
        EffectFn = @(n) "修建/升级古堡设施费用 −15%；古堡地窖产魂玉周期缩短为 9 天（原 10 天）"
    },
    {
        Key = "peddler", Name = "行商", Cap = 1,
        Backgrounds = ["background.peddler"],
        EffectFn = @(n) "城镇买价 −5%、卖价 +5%，且削弱圣教军恶名与低关系造成的买价溢价"
    },
    {
        Key = "noble", Name = "贵族 / 侍从", Cap = 1,
        Backgrounds = ["background.disowned_noble", "background.adventurous_noble", "background.squire", "background.bastard", "background.regent_in_absentia"],
        EffectFn = @(n) "统治模式繁荣度改为隔周 −1；贵族合同报酬 +10% 且议价更宽容"
    },
    {
        Key = "executioner", Name = "刽子手", Cap = 1,
        Backgrounds = ["background.executioner", "background.executioner_southern"],
        EffectFn = @(n) "俘虏双击转化为常驻行尸时起始等级 +1"
    },
    {
        Key = "manhunter", Name = "捕奴人", Cap = 1,
        Backgrounds = ["background.manhunter"],
        EffectFn = @(n) "战中俘虏捕获几率 +5%；免除仓库俘虏暴动与破枷逃跑负面事件"
    },
    {
        Key = "groom", Name = "马夫 / 商队护卫 / 游牧民", Cap = 1,
        Backgrounds = ["background.caravan_hand", "background.nomad", "background.nomad_ranged", "background.messenger"],
        EffectFn = @(n) "亡灵坐骑与骨修鞍甲每日修补 30% 概率免扣尸骸；常规坐骑鞍甲修理速度 +25%"
    }
];

S.LivingCraftByKey <- {};
foreach (cd in S.LivingCraftDefs)
    S.LivingCraftByKey[cd.Key] <- cd;

S.normalizeBgID <- function( _raw )
{
    if (typeof _raw != "string" || _raw == "")
        return "";
    if (_raw.find("background.") == 0)
        return _raw;
    local s = _raw;
    if (s.len() > 11 && s.slice(s.len() - 11) == "_background")
        s = s.slice(0, s.len() - 11);
    return "background." + s;
};

S.craftKeyForBgID <- function( _bgId )
{
    local norm = this.normalizeBgID(_bgId);
    if (norm == "")
        return null;
    foreach (cd in this.LivingCraftDefs)
        if (cd.Backgrounds.find(norm) != null)
            return cd.Key;
    return null;
};

S.countBackgrounds <- function( _ids )
{
    local n = 0;
    foreach (bro in this.humans())
        if (this.isLivingBro(bro) && _ids.find(this.backgroundID(bro)) != null)
            ++n;
    return n;
};

// Count active holders for a LivingCraft key, including permanent undead who inherited their craft via PaleFormerCraft / PaleFormerLiving.
S.countCraft <- function( _key )
{
    if (!(_key in this.LivingCraftByKey))
        return 0;
    local def = this.LivingCraftByKey[_key];
    local n = this.countBackgrounds(def.Backgrounds);
    foreach (bro in this.undead())
    {
        if (bro == null || ::MSU.isNull(bro) || !bro.isAlive())
            continue;
        local flags = bro.getFlags();
        local matched = false;
        if (flags.has("PaleFormerCraft") && flags.get("PaleFormerCraft") == _key)
            matched = true;
        else if (_key == "graverobber" && flags.has("PaleFormerGraverobber"))
            matched = true;
        else if (flags.has("PaleFormerLiving"))
        {
            local prevId = this.normalizeBgID(flags.get("PaleFormerLiving"));
            if (def.Backgrounds.find(prevId) != null)
                matched = true;
        }
        if (matched)
            ++n;
    }
    return ::Math.min(def.Cap, n);
};

S.hasCraft <- function( _key )
{
    return this.countCraft(_key) > 0;
};

// Structured breakdown of all living & inherited craft synergies for the Camp Codex UI.
S.livingCraftSummary <- function()
{
    local out = [];
    foreach (cd in this.LivingCraftDefs)
    {
        local livingHolders = [];
        local inheritedHolders = [];
        foreach (bro in this.humans())
        {
            if (this.isLivingBro(bro) && cd.Backgrounds.find(this.backgroundID(bro)) != null)
                livingHolders.push(bro.getName());
        }
        foreach (bro in this.undead())
        {
            if (bro == null || ::MSU.isNull(bro) || !bro.isAlive())
                continue;
            local flags = bro.getFlags();
            local matched = (flags.has("PaleFormerCraft") && flags.get("PaleFormerCraft") == cd.Key)
                || (cd.Key == "graverobber" && flags.has("PaleFormerGraverobber"))
                || (flags.has("PaleFormerLiving") && cd.Backgrounds.find(this.normalizeBgID(flags.get("PaleFormerLiving"))) != null);
            if (matched)
                inheritedHolders.push(bro.getName() + "（旧艺）");
        }
        local rawCount = livingHolders.len() + inheritedHolders.len();
        local activeCount = ::Math.min(cd.Cap, rawCount);
        local names = [];
        foreach (nm in livingHolders) names.push(nm);
        foreach (nm in inheritedHolders) names.push(nm);
        out.push({
            key = cd.Key,
            name = cd.Name,
            cap = cd.Cap,
            count = activeCount,
            rawCount = rawCount,
            active = activeCount > 0,
            inheritedCount = inheritedHolders.len(),
            holders = names,
            effect = cd.EffectFn(activeCount > 0 ? activeCount : 1)
        });
    }
    return out;
};

// 盗墓贼 / 掘墓人（含生前旧艺转化亡灵）：每名战后采集 +1 点，最多 +2
S.graverobberHarvestBonus = function()
{
    return this.countCraft("graverobber");
};

// 解剖师 / 炼金术士：肢体替换与优质拼装 −1 点（最低 2 点）；熬制骨髓膏 +1 份；天灾首次尸弹免耗
S.anatomistDiscount = function()
{
    return this.hasCraft("anatomist") ? 1 : 0;
};
S.anatomistPasteBonus <- function()
{
    return this.hasCraft("anatomist") ? 1 : 0;
};
S.hasFreeAnatomistCorpseShot <- function()
{
    return this.isActive() && this.oath() == this.Oath.Scourge && this.Battle != null
        && this.hasCraft("anatomist") && !("AnatomistFreeShotUsed" in this.Battle && this.Battle.AnatomistFreeShotUsed);
};

// 铁匠 / 学徒：打造锁链的冷却 −2 天
S.smithCooldownHours <- function()
{
    return 240 - (this.hasCraft("smith") ? 48 : 0);
};

// 邪教徒：每名使导师开局决心 +2，最多 +6
S.cultistResolve <- function()
{
    return 2 * this.countCraft("cultist");
};

// 屠夫：尸骸工坊宰杀俘虏与古堡献祭坑额外 +1 点防腐尸骸
S.butcherSlaughterBonus <- function()
{
    return this.hasCraft("butcher") ? 1 : 0;
};

// 裁缝：每日自动修补常驻亡灵 30% 免扣尸骸；战地急修消耗 −1（最低 1）
S.tailorFreeRepairChance <- function()
{
    return this.hasCraft("tailor") ? 30 : 0;
};
S.tailorMendDiscount <- function()
{
    return this.hasCraft("tailor") ? 1 : 0;
};

// 历史学家：古代遗址「遗址古藏」+1 古代金币且魂玉掉率 +5%；古堡魂炉 5 天 → 4 天
S.historianRuinJadeBonus <- function()
{
    return this.hasCraft("historian") ? 5 : 0;
};
S.historianForgeHoursDiscount <- function()
{
    return this.hasCraft("historian") ? 24 : 0;
};

// 矿工：古堡盐窖矿盐周期 5 天 → 4 天
S.saltCellarPeriodDays <- function()
{
    local baseDays = ("SaltCellarPeriodDays" in this) ? this.SaltCellarPeriodDays : 5;
    return ::Math.max(1, baseDays - (this.hasCraft("miner") ? 1 : 0));
};

// 石匠：修建/升级古堡设施费用 −15%；古堡地窖产魂玉周期 10 天 → 9 天
S.masonBuildCostMult <- function()
{
    return this.hasCraft("mason") ? 0.85 : 1.0;
};
S.castleJadePeriodDays <- function()
{
    return this.hasCraft("mason") ? 9 : 10;
};

// 行商：城镇交易买价 −5%、卖价 +5%，且削弱高溢价/低关系造成的买价惩罚
S.hasPeddlerTradeBonus <- function()
{
    return this.isActive() && this.hasCraft("peddler");
};

// 贵族 / 侍从：统治模式繁荣度衰减减半；贵族合同报酬 +10% 且谈判更宽容
S.hasNobleDiplomacy <- function()
{
    return this.isActive() && this.hasCraft("noble");
};

// 刽子手：俘虏双击转常驻行尸起始等级 +1
S.executionerCaptiveLevelBonus <- function()
{
    return this.hasCraft("executioner") ? 1 : 0;
};

// 捕奴人：捕获几率 +5%，免除仓库俘虏暴动/逃跑负面事件
S.manhunterCaptureBonus <- function()
{
    return this.hasCraft("manhunter") ? 5 : 0;
};

// 马夫 / 商队护卫 / 游牧民：亡灵坐骑每日修补 30% 免扣尸骸；常规鞍甲修理速度 +25%
S.groomFreeMountRepairChance <- function()
{
    return this.hasCraft("groom") ? 30 : 0;
};
S.groomArmorRepairMult <- function()
{
    return this.hasCraft("groom") ? 1.25 : 1.0;
};

// Peddler settlement trade price bonus & Crusader-infamy/low-relation surcharge mitigation.
S.Mod.hook("scripts/entity/world/settlement", function(q)
{
    q.getBuyPriceMult = @(__original) function()
    {
        local mult = __original();
        if (S.hasPeddlerTradeBonus())
        {
            if (mult > 1.0)
                mult = 1.0 + (mult - 1.0) * 0.75;
            mult *= 0.95;
        }
        return mult;
    };

    q.getSellPriceMult = @(__original) function()
    {
        local mult = __original();
        if (S.hasPeddlerTradeBonus())
            mult *= 1.05;
        return mult;
    };
});

// Noble contract payment +10% & softer negotiation annoyance for Noble House contracts.
S.Mod.hook("scripts/contracts/contract", function(q)
{
    q.getPaymentMult = @(__original) function()
    {
        local mult = __original();
        if (S.hasNobleDiplomacy())
        {
            local isNoble = false;
            try
            {
                local fac = ::World.FactionManager.getFaction(this.getFaction());
                if (fac != null && fac.getType() == ::Const.FactionType.NobleHouse)
                    isNoble = true;
            }
            catch (e) {}
            if (isNoble)
                mult *= 1.10;
        }
        return mult;
    };
});

// Noble diplomacy reduces negotiation annoyance while active (compatible with Blood Steward Lv 6).
S.Mod.hook("scripts/states/world/asset_manager", function(q)
{
    q.resetToDefaults = @(__original) function()
    {
        __original();
        if (S.hasNobleDiplomacy())
            this.m.NegotiationAnnoyanceMult *= 0.80;
    };
});

// ---------------- 战斗：心理与战术协同 ----------------
S.Mod.hook("scripts/skills/skill_container", function(q)
{
    q.onCombatStarted = @(__original) function()
    {
        local actor = this.getActor();
        if (S.Battle != null && actor.getFaction() == ::Const.Faction.Player && !this.hasSkill("effects.pale_living_bond"))
            this.add(::new(S.SkillDir + "effects/pale_living_bond_effect"));
        // 圣教军要在开战时记下：打赢以后他们已经不在场上，那时再找就晚了
        if (S.Battle != null && !S.Battle.CrusaderEnemySeen && S.isCrusaderEnemy(actor))
            S.Battle.CrusaderEnemySeen = true;
        __original();
    };
});

// 见怪不怪 / 亲死 / 堕落圣徒：友方常驻亡灵与仆从阵亡不再触发士气检定
S.Mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.onOtherActorDeath = @(__original) function( ... )
    {
        local victim = vargv.len() > 1 ? vargv[1] : null;
        if (S.Battle != null && victim != null && !::MSU.isNull(victim) && S.isLivingBro(this) && S.isAcclimated(this)
            && victim.isAlliedWith(this) && victim.getFlags().has("undead"))
            return;
        local args = [this];
        args.extend(vargv);
        return __original.acall(args);
    };
});

// 胜仗计数：凡人背景的活人与常驻亡灵并肩打满 8 场胜仗后适应（大地图小事件授予【见怪不怪】）
S.AcclimationWins <- 8;
S.VictoryHooks.push(function()
{
    if (this.Battle.UndeadDeployed <= 0)
        return;
    foreach (bro in this.humans())
    {
        if (!this.isLivingBro(bro) || !bro.isPlacedOnMap() || this.isAcclimated(bro))
            continue;
        local flags = bro.getFlags();
        flags.set("PaleUndeadWins", (flags.has("PaleUndeadWins") ? flags.getAsInt("PaleUndeadWins") : 0) + 1);
    }
});

S.acclimationCandidates <- function()
{
    return this.humans().filter(@(_, bro) S.isLivingBro(bro) && !S.isAcclimated(bro)
        && bro.getFlags().has("PaleUndeadWins") && bro.getFlags().getAsInt("PaleUndeadWins") >= S.AcclimationWins);
};

// ---------------- 生死转化 ----------------
S.ConvertLevel <- 8;
S.ConvertCost <- { Reserve = 5, Indenture = 2, Ritual = 3 };

S.statOf <- function( _rec, _key )
{
    local values = this.splitList(_rec.Stats);
    local index = this.RecallStatKeys.find(_key);
    return index == null || index >= values.len() ? 0 : values[index].tointeger();
};

S.convertKind <- function( _rec )
{
    if (this.statOf(_rec, "RangedSkill") > this.statOf(_rec, "MeleeSkill"))
        return "archer";
    return this.statOf(_rec, "Initiative") >= 110 ? "skeleton" : "zombie";
};

S.convertBranch <- function( _kind, _rec )
{
    if (_kind == "archer")
        return this.RangedTierChoices.archer[0];
    if (_kind == "zombie")
        return "fallen_hero";
    return this.statOf(_rec, "Initiative") >= 120 ? "bone_blade" : "grave_guard";
};

// 生前可继承的特质：亡灵特质池里出现过的原版特质
S.signatureTrait <- function( _rec, _kind )
{
    local pool = this.traitPoolForKind(_kind);
    foreach (script in this.splitList(_rec.Traits, ";"))
    {
        local name = this.scriptBase(script);
        if (pool.find(name) == null)
            continue;
        try
        {
            local trait = ::new(script);
            if (!this.isNegativeUndeadTrait(trait.getID()))
                return trait;
        }
        catch (e)
        {
        }
    }
    return null;
};

S.moodWave <- function( _name )
{
    foreach (bro in this.humans())
    {
        if (!this.isLivingBro(bro))
            continue;
        if (this.isProDeath(bro))
            bro.improveMood(1.0, "看着" + _name + "重新站进了亡者的队列");
        else
            this.undeadMood(bro, 1.0, "看着" + _name + "变成了亡灵");
    }
};

// _rec 为 snapshotBro 的快照；_tier2 为 true 时转为中阶常驻亡灵
S.convertToUndead <- function( _rec, _tier2 )
{
    local kind = this.convertKind(_rec);
    local bro = this.createUndead(kind, null, true);
    local skills = bro.getSkills();
    // Clear pure Trait skills only so background/special skills are never stripped.
    foreach (trait in this.pureTraits(bro, true))
        if (trait.getID() != "trait.player_character")
            skills.removeByID(trait.getID());
    skills.collectGarbage();
    local signature = this.signatureTrait(_rec, kind);
    if (signature != null)
        skills.add(signature);
    skills.add(::new("scripts/skills/traits/pale_undead_former_comrade_trait"));
    // Preserve Tarnished Champion (undead variant: no Resolve penalty) when converting a captured living champion.
    local hadCaptiveFlag = typeof _rec.Flags == "string" && _rec.Flags.find("PaleCaptiveChampion") != null;
    local hadTarnished = typeof _rec.Traits == "string" && _rec.Traits.find("hsc_tarnished_champion_trait") != null;
    if (hadCaptiveFlag || hadTarnished)
    {
        bro.getFlags().set("PaleCaptiveChampion", true);
        if ("ensureCaptiveChampion" in this)
            this.ensureCaptiveChampion(bro);
    }
    local talents = this.splitList(_rec.Talents);
    local own = bro.getTalents();
    foreach (i, value in talents)
        if (i < own.len() && value.tointeger() >= 2)
            own[i] = value.tointeger();
    // Re-roll attribute level-up queues using the updated inherited talents.
    bro.m.Attributes = [];
    bro.fillAttributeLevelUpValues(::Const.XP.MaxLevelWithPerkpoints - 1);
    local level = 1;
    try { level = typeof _rec.Level == "integer" ? _rec.Level : _rec.Level.tointeger(); } catch (e) { level = 1; }
    local target = ::Math.max(3, ::Math.floor(level * 0.7));
    if (_tier2 && this.canUseTierSystem())
    {
        local branch = this.convertBranch(kind, _rec);
        if (kind != "archer")
            this.castleTrain(bro, target - 1 + this.tierLevelsSpent());
        this.FreeTier = true;
        try { this.tierPromote(bro, branch); } catch (e) { ::logError("[PaleSovereign] convert promotion: " + e); }
        this.FreeTier = false;
        if (kind == "archer")
            this.castleTrain(bro, target - 1);
    }
    else
        this.castleTrain(bro, target - 1);
    bro.setName(_rec.Name);
    if (typeof _rec.Title == "string" && _rec.Title != "")
        bro.setTitle(_rec.Title);
    try { bro.getLifetimeStats().Kills = typeof _rec.Kills == "integer" ? _rec.Kills : _rec.Kills.tointeger(); } catch (e) {}
    if (_rec.Background == "graverobber_background" || _rec.Background == "gravedigger_background")
        bro.getFlags().set("PaleFormerGraverobber", true);
    bro.getFlags().set("PaleFormerLiving", _rec.Background);
    local craftKey = this.craftKeyForBgID(_rec.Background);
    if (craftKey != null)
        bro.getFlags().set("PaleFormerCraft", craftKey);
    this.rebuildUndeadDescription(bro.getBackground());
    this.applyUndeadLook(bro);
    skills.update();
    bro.setHitpointsPct(1.0);
    ::World.Assets.updateFormation(true);
    this.moodWave(_rec.Name);
    return bro;
};

// 阵亡回收：8 级以上活人战死（未被爆头或砸烂），战后可以转化
S.onLivingDeath = function( _bro, _fatality )
{
    if (!this.isLivingBro(_bro) || _fatality == ::Const.FatalityType.Decapitated || _fatality == ::Const.FatalityType.Smashed)
        return;
    local indenture = _bro.getSkills().hasSkill("trait.pale_death_indenture");
    if (_bro.getLevel() < this.ConvertLevel && !indenture)
        return;
    if (!("FallenLiving" in this.Battle))
        this.Battle.FallenLiving <- [];
    local rec = this.snapshotBro(_bro);
    if (indenture)
        rec.Flags = (typeof rec.Flags == "string" && rec.Flags != "" ? rec.Flags + "," : "") + "Indenture=1";
    this.Battle.FallenLiving.push(rec);
};

S.VictoryHooks.push(function()
{
    if (!("FallenLiving" in this.Battle) || this.Battle.FallenLiving.len() == 0)
        return;
    local list = this.pendingList("Convert");
    list.extend(this.Battle.FallenLiving);
    this.savePendingList("Convert", list);
    this.set("ConvertNotice", 1);
});

S.convertPanel <- function( _event, _screen )
{
    local tier2 = this.canUseTierSystem();
    local list = this.pendingList("Convert");
    _screen.Text = "战死的老兵还没有凉透。只要导师点头，他们可以带着生前的名字和本事，换一副不会疼的身体回到队列里。\n\n"
        + "（转为" + (tier2 ? "中阶" : "") + "常驻亡灵：清除全部永久伤，等级约为生前的 70%，继承 1 个生前特质，获得【旧日同袍】。"
        + "每名花费 " + this.ConvertCost.Reserve + " 点防腐尸骸 + 1 枚魂玉或 1 条锁链；签过【生前死契】的只需 " + this.ConvertCost.Indenture + " 点防腐尸骸）\n" + this.resourceLine();
    foreach (i, rec in list)
    {
        local index = i;
        local entry = rec;
        local indenture = typeof entry.Flags == "string" && entry.Flags.find("Indenture") != null;
        local label = entry.Name + "（" + entry.Level + " 级）";
        if (indenture)
            this.option(_screen, "转化 " + label + " · " + this.ConvertCost.Indenture + " 点尸骸（生前死契）", @() S.convertPending(index, "indenture"));
        else
        {
            if (this.countItems("misc.pale_jade") > 0)
                this.option(_screen, "转化 " + label + " · 5 点尸骸 + 1 枚魂玉", @() S.convertPending(index, "jade"));
            if (this.countItems("misc.pale_chain") > 0)
                this.option(_screen, "转化 " + label + " · 5 点尸骸 + 1 条锁链", @() S.convertPending(index, "chain"));
        }
    }
    if (list.len() > 0)
        this.option(_screen, "让他们入土为安", function() { S.savePendingList("Convert", []); return "你合上了他们的眼睛。这一回，死人就留在土里。"; });
};

S.convertPending <- function( _index, _pay )
{
    local list = this.pendingList("Convert");
    if (_index >= list.len() || ::World.getPlayerRoster().getSize() >= ::World.Assets.getBrothersMax())
        return "名册已满，或这名老兵已不在名单上。";
    local reserve = _pay == "indenture" ? this.ConvertCost.Indenture : this.ConvertCost.Reserve;
    if (this.get("Reserve") < reserve || (_pay == "jade" && this.countItems("misc.pale_jade") < 1) || (_pay == "chain" && this.countItems("misc.pale_chain") < 1))
        return "材料不够。";
    this.changeReserve(-reserve);
    if (_pay == "jade")
        this.removeMaterial("jade");
    else if (_pay == "chain")
        this.removeMaterial("chain");
    local rec = list.remove(_index);
    this.savePendingList("Convert", list);
    local bro = this.convertToUndead(rec, this.canUseTierSystem());
    return "黑气灌进冷透的躯体，断掉的筋骨一节节接回原处。" + bro.getName() + " 睁开眼，眼窝里亮起了魂火，第一件事是去摸自己用惯的兵器。\n\n（"
        + bro.getName() + " 转为【" + bro.getBackground().getNameOnly() + "】，" + bro.getLevel() + " 级，获得【旧日同袍】。其余活人兄弟的心情随之起伏）";
};

// 新一场战斗开始时，上一场没转化的遗体下葬
local beginBattleBond = S.beginBattle;
S.beginBattle = function( _night )
{
    beginBattleBond.call(this, _night);
    if (::World.Flags.getAsInt("Pale.Convert.Count") > 0)
        this.savePendingList("Convert", []);
    this.set("ConvertNotice", 0);
};

// Living contract ritual: permanently injured living brothers with > 5 kills may enter the shroud as Tier-1 permanent undead.
S.RitualMinKills <- 5; // Strictly greater than 5 kills (> 5, i.e., >= 6)

S.broKills <- function( _bro )
{
    try
    {
        local stats = _bro.getLifetimeStats();
        if (stats == null)
            return 0;
        local k = stats.Kills;
        return typeof k == "integer" ? k : k.tointeger();
    }
    catch (e)
    {
        return 0;
    }
};

S.injuredLiving <- function()
{
    return this.humans().filter(@(_, bro) S.isLivingBro(bro)
        && bro.getSkills().query(::Const.SkillType.PermanentInjury).len() > 0
        && S.broKills(bro) > S.RitualMinKills);
};

S.ritualPanel <- function( _event, _screen )
{
    _screen.Text = "有些伤一辈子也好不了。导师可以替愿意的人了结这副残躯，让他换一副不会疼的身体，继续跟着老弟兄们走。\n\n"
        + "（仅限带永久伤且击杀数大于 " + this.RitualMinKills + " 的活人兄弟。转为低阶常驻亡灵：清除全部永久伤，等级约为生前的 70%，继承 1 个生前特质，获得【旧日同袍】。"
        + "每名花费 " + this.ConvertCost.Ritual + " 点防腐尸骸，装备放回仓库）\n" + this.resourceLine();
    if (this.get("Reserve") < this.ConvertCost.Ritual)
        return;
    this.pagedUnits(_screen, this.injuredLiving(), this.EmbalmPage,
        @(bro) bro.getName() + "（" + bro.getLevel() + " 级，击杀 " + S.broKills(bro) + "，永久伤 " + bro.getSkills().query(::Const.SkillType.PermanentInjury).len() + " 处）",
        function( bro )
        {
            if (bro == null || ::MSU.isNull(bro) || ::World.getPlayerRoster().getAll().find(bro) == null)
                return "此人已不在队列之中。";
            if (S.broKills(bro) <= S.RitualMinKills)
                return "击杀数需超过 " + S.RitualMinKills + "。";
            local stash = ::World.Assets.getStash();
            local need = bro.getItems().getAllItems().len();
            if (stash.getNumberOfEmptySlots() < need)
                return "仓库需空出 " + need + " 格。";
            if (!S.changeReserve(-S.ConvertCost.Ritual))
                return null;
            local rec = S.snapshotBro(bro);
            bro.getItems().transferToStash(stash);
            ::World.getPlayerRoster().remove(bro);
            local undead = S.convertToUndead(rec, false);
            return "他躺上油布时没有出声。黑气退去以后，" + undead.getName() + " 坐了起来，不再瘸，也不再咳。\n\n（" + undead.getName() + " 转为常驻亡灵，" + undead.getLevel() + " 级，获得【旧日同袍】）";
        });
};

S.addPage("x_convert", "阵亡回收", "soul_muster", @(_event, _screen) S.convertPanel(_event, _screen));
S.addPage("x_ritual", "生前契约仪式", "living_ritual", @(_event, _screen) S.ritualPanel(_event, _screen));

local campPanelBond = S.campPanel;
S.campPanel = function( _event, _screen )
{
    local pending = ::World.Flags.getAsInt("Pale.Convert.Count");
    if (pending > 0)
        this.option(_screen, "阵亡回收（" + pending + "）", @() "@x_convert");
    if (this.oath() != this.Oath.None && this.injuredLiving().len() > 0)
        this.option(_screen, "生前契约仪式", function() { S.EmbalmPage = 0; return "@x_ritual"; });
    return campPanelBond.call(this, _event, _screen);
};

local worldEventBond = S.worldEvent;
S.worldEvent = function()
{
    if (this.get("ConvertNotice") != 0 && this.chief() != null && ::World.State.m.LastEnteredTown == null)
    {
        if (::World.Flags.getAsInt("Pale.Convert.Count") == 0)
            this.set("ConvertNotice", 0);
        else if (this.openEvent("x_convert"))
        {
            this.set("ConvertNotice", 0);
            return;
        }
    }
    return worldEventBond.call(this);
};
