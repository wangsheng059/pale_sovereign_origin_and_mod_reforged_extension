local S = ::PaleSovereign;

// Permanent undead & Soulbound lineage classifiers shared by retinue buffs and Module 1 ghosts.
S.isGhost <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro))
        return false;
    if (_bro.getFlags().has("PaleGhost"))
        return true;
    local bg = null;
    try { bg = _bro.getBackground(); } catch (e) { bg = null; }
    if (bg != null)
        try { return bg.m.PaleGhost == true; } catch (e) {}
    return false;
};

S.isGhostFamily <- function( _bro )
{
    return this.isGhost(_bro);
};

S.isRangedSkeleton <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro) || this.isGhost(_bro))
        return false;
    local bg = this.getUndeadBackground(_bro);
    if (bg != null && bg.m.PaleRanged)
        return true;
    return _bro.getFlags().has("PaleUndeadKind") && _bro.getFlags().get("PaleUndeadKind") == "archer";
};

S.isSkeletonFamily <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro) || this.isGhost(_bro))
        return false;
    if (this.isSoulbound(_bro))
    {
        local cls = _bro.getFlags().get("PaleSoulbound");
        return cls == "legion" || cls == "hex";
    }
    if (!this.isUndead(_bro))
        return false;
    local bg = this.getUndeadBackground(_bro);
    if (bg != null)
        return bg.m.PaleSkeleton || bg.m.PaleRanged;
    return _bro.getFlags().has("skeleton");
};

S.isZombieFamily <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro) || this.isGhost(_bro))
        return false;
    if (this.isSoulbound(_bro))
    {
        local cls = _bro.getFlags().get("PaleSoulbound");
        return cls == "knight" || cls == "barrow";
    }
    if (!this.isUndead(_bro))
        return false;
    return !this.isSkeletonFamily(_bro);
};

S.isBloodSoulbound <- function( _bro )
{
    return _bro != null && !::MSU.isNull(_bro) && this.isSoulbound(_bro) && _bro.getFlags().get("PaleSoulbound") == "blood";
};

S.countSkeletonUnits <- function()
{
    local n = 0;
    foreach (bro in ::World.getPlayerRoster().getAll())
        if (this.isSkeletonFamily(bro))
            ++n;
    return n;
};

S.countGhostUnits <- function()
{
    local n = 0;
    foreach (bro in ::World.getPlayerRoster().getAll())
        if (this.isGhost(bro))
            ++n;
    return n;
};

S.FollowerData <- {
    embalmer = {
        Name = "防腐师", Archetype = "Steward", Image = "ui/campfire/pale_embalmer",
        BaseCost = 3500, Surcharge = 3500,
        Description = "他身上的盐味和松脂味怎么也洗不掉。再破烂的尸体到了他手里，也能腌得整整齐齐，在车厢里码得严丝合缝。",
        XPHint = "每封存 3 点防腐尸骸 +1 经验；尸骸工坊、防腐秘仪与古堡魂炉操作每次 +2 经验；每日有概率 +1 经验（尸车加固次数越多，概率越高）。",
        Effects = [
            "遗骸封存率提高（天灾 3:2、勇士 2:1）；僵尸系最大生命值 +10%",
            "工具 +50、弹药 +100、医疗 +100；僵尸系受击重伤阈值 +10%",
            "装备修理速度 +50%、常驻亡灵每日修补量 +10%；僵尸系疲劳值上限 +10",
            "僵尸系每回合开始回复 4% 最大生命值",
            "僵尸系受到总伤害 −5%；开局头身各 +15 临时护甲",
            "勇士路线常驻亡灵升阶从 3 级起步（7 级升阶为 3 级）；僵尸系开局头身临时护甲升至 +30、近战伤害 +5%"
        ]
    },
    gravekeeper = {
        Name = "掘墓人首领", Archetype = "Ranger", Image = "ui/campfire/pale_gravekeeper",
        BaseCost = 4500, Surcharge = 4500,
        Description = "他能从野草的颜色和地面的塌陷看出帝国旧墓的位置，也知道哪道墓门还没被人撬开过。",
        XPHint = "发现新地点 +1 经验；攻破普通野外营地 +2 经验；攻破随从标记营地或传奇地点 +4 经验；标出亡灵营地线索 +1 经验；按已发现传奇地点数每日概率 +1 经验。",
        Effects = [
            "白天大地图移速 +15%、夜间 +35%；每 5 天标出 1 处未发现亡灵营地",
            "夜间大地图移速升至 +50%；攻破随从标记的亡灵营地触发「遗址古藏」时古币翻倍",
            "亡灵营地标记冷却缩至 4 天；触发「遗址古藏」时额外必出 1 件高价值古董",
            "清剿任意普通野外营地时，缚魂锁链与古代魂玉掉率各 +10%",
            "清剿古代遗址额外获得 1 件古代武器或古代金币",
            "清剿任意普通野外营地时，缚魂锁链与古代魂玉掉率再各 +10%（合计各 +20%）"
        ]
    },
    blood_steward = {
        Name = "血宴管家", Archetype = "Healer", Image = "ui/campfire/pale_blood_steward",
        BaseCost = 5000, Surcharge = 5000,
        Description = "一个举止得体的吸血鬼，深谙如何让活人的血保持新鲜。战团接受了这个有些滑稽的安排，只是没人愿意和他单独吃饭。",
        XPHint = "击败人类部队 +2 经验；熬制急救骨髓膏 +2 经验；战后触发活人/亡灵伤势修补 +1 经验（每日上限 2）。",
        Effects = [
            "活人回血 +50%，击倒必幸存且无永久伤；战后全系常驻亡灵（僵尸/骷髅/幽魂）恢复 20% 最大生命值",
            "所有临时伤势恢复时间减少 1 天（最低 1 天）；大地图移速 +10%",
            "大地图移速升至 +20%；全系常驻亡灵与锁魂者击杀敌人恢复 10 点生命值",
            "血族锁魂者造成的伤害 +10%；酒馆花钱打听可标出 1 处未发现亡灵营地（冷却 7 天）",
            "击败人类部队额外掠夺 30% 克朗，且 30% 概率额外搜刮 1 件珠宝/古董",
            "合同谈判容忍度大幅提升（预付上限 75%）、友好关系衰减 −15%、敌对关系衰减加速 +50%、正面势力关系增幅 +15%、合同克朗报酬 +15%"
        ]
    },
    wight_captain = {
        Name = "尸妖王侍卫长", Archetype = "Officer", Image = "ui/campfire/pale_wight_captain",
        BaseCost = 5500, Surcharge = 5500,
        Description = "一名从古帝国站岗至今的沉默军官。它早已不记得自己的名字，却还记得怎样操练一名勇士。",
        XPHint = "携骷髅系或勇士取胜 +1 经验；击杀敌方冠军每名 +1 经验；常驻亡灵升阶 +2 经验。",
        Effects = [
            "勇士经验 +50%；骷髅系（近战骷髅/弓手 1–3 阶、古帝军团/禁咒师锁魂者）近战技能 +5、远程技能 +5、近战防御 +5",
            "亡者之城/古堡兵营待选名单扩至 16 名；全战团与宠物常规经验 +25%",
            "缚魂锁链标记生命值门槛 +5%；骷髅系每相邻 1 名友方亡灵，近战与远程防御 +2（上限 +6）",
            "骷髅系攻击与防御时的触及忽略各 +1；骷髅弓手夜战惩罚全免",
            "击杀敌方冠军得 250 克朗；骷髅系武器技能疲劳消耗 −2",
            "骷髅系造成的伤害 +10%"
        ]
    },
    banshee = {
        Name = "女妖", Archetype = "Agent", Image = "ui/campfire/pale_banshee",
        BaseCost = 6000, Surcharge = 6000,
        Description = "只有守夜的人听见过她的歌声。第二天早上，他们谁也不肯复述那首歌。",
        XPHint = "携无根幽魂出战取胜 +1 经验；夜战取胜 +1 经验；战中每令敌人崩溃/溃逃 3 人 +1 经验（单场上限 3）。",
        Effects = [
            "战斗中所有非亡灵敌人决心 −5（夜战 −10）；幽灵系（无根幽魂 1–3 阶）最大生命值 +5、近战防御 +5、决心 +5",
            "夜间大地图视野 +50%；幽灵系近战穿甲伤害比例 +5%",
            "幽灵系移动无视控制区（ZoC）；人类势力大地图警戒距离 −15%",
            "幽灵系攻击士气低于「稳定」的敌人时伤害 +10%",
            "开局随机魅惑 1 名敌人 2 回合，为我方作战（人类、野蛮人、兽人、地精与狼、鬣狗、小食尸鬼等普通野兽；冠军无效）；人类势力大地图警戒距离增至 −30%",
            "幽灵系「物理护盾」每场首次受击免疫层数 +2"
        ]
    }
};

S.getFollowerObj <- function( _key )
{
    if (!this.isActive() || !("Retinue" in ::World) || ::World.Retinue == null || !(_key in this.FollowerData))
        return null;
    local targetID = "follower.pale_" + _key;
    local index = ::PandorasHobby.Follower.Archetype[this.FollowerData[_key].Archetype];
    local follower = ::World.Retinue.PH_getFollowerAtIndex(index);
    if (follower != null && follower.getID() == targetID)
        return follower;
    // Fallback scan across all retinue slots in case a save/mod placed the follower outside its default archetype slot.
    try
    {
        foreach (slot in ::World.Retinue.m.Slots)
            if (slot != null && slot.getID() == targetID)
                return slot;
    }
    catch (e) {}
    return null;
};

S.followerLevel = function( _key )
{
    local follower = this.getFollowerObj(_key);
    return follower != null ? follower.getPaleLevel() : 0;
};

S.followerRank = function( _key )
{
    local follower = this.getFollowerObj(_key);
    return follower != null ? follower.getPaleRank() : 0;
};

S.followerAwardXP = function( _key, _amount )
{
    _amount = ::Math.floor(_amount).tointeger();
    if (_amount <= 0)
        return;
    local follower = this.getFollowerObj(_key);
    if (follower != null)
        follower.addPaleXP(_amount);
};

S.followerHPBonusMask <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro) || !this.isActive())
        return 0;
    local mask = 0;
    if (this.followerLevel("embalmer") >= 1 && this.isZombieFamily(_bro))
        mask = mask | 1;
    if (this.followerLevel("banshee") >= 1 && this.isGhostFamily(_bro))
        mask = mask | 2;
    return mask;
};

S.markFollowerHPApplied <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro))
        return;
    _bro.getFlags().set("PaleFollowerHPApplied", this.followerHPBonusMask(_bro));
};

S.syncFollowerBuffsOnBro <- function( _bro, _isPostLoad = false )
{
    if (_bro == null || ::MSU.isNull(_bro) || !this.isActive())
        return;
    if (!this.isUndead(_bro) && !this.isSoulbound(_bro))
        return;
    local skills = _bro.getSkills();
    if (skills == null || ("IsUpdating" in skills.m && skills.m.IsUpdating))
        return;
    local eff = skills.getSkillByID("effects.pale_follower_buffs");
    if (eff == null)
    {
        eff = ::new(this.SkillDir + "effects/pale_follower_buffs_effect");
        skills.add(eff);
    }
    if (this.Battle == null && !this.BlockWorldHealing)
    {
        eff.m.SuppressHPBonus = true;
        skills.update();
        local rawMax = _bro.getHitpointsMax();
        eff.m.SuppressHPBonus = false;
        skills.update();
        local buffedMax = _bro.getHitpointsMax();
        local newGain = ::Math.max(0, buffedMax - rawMax);

        local flags = _bro.getFlags();
        local prevMask = flags.has("PaleFollowerHPApplied") ? flags.getAsInt("PaleFollowerHPApplied") : 0;
        local newMask = this.followerHPBonusMask(_bro);
        local curHP = _bro.getHitpoints();
        if (_isPostLoad && flags.has("PaleSavedHP"))
            curHP = ::Math.min(buffedMax, ::Math.max(curHP, flags.getAsInt("PaleSavedHP")));
        if ((newMask & ~prevMask) != 0 && newGain > 0)
            curHP = ::Math.min(buffedMax, curHP + newGain);
        else if (curHP > buffedMax)
            curHP = buffedMax;
        flags.set("PaleFollowerHPApplied", newMask);
        if (curHP != _bro.getHitpoints())
            _bro.setHitpoints(curHP);
    }
    else
    {
        skills.update();
    }
};

S.syncAllFollowerBuffs <- function( _isPostLoad = false )
{
    if (!this.isActive() || !("getPlayerRoster" in ::World) || ::World.getPlayerRoster() == null)
        return;
    foreach (bro in ::World.getPlayerRoster().getAll())
        if (bro != null && !::MSU.isNull(bro) && (this.isUndead(bro) || this.isSoulbound(bro)))
            this.syncFollowerBuffsOnBro(bro, _isPostLoad);
};

S.followerEvaluate <- function( _follower )
{
    local key = _follower.m.PaleKey;
    local data = this.FollowerData[key];
    local ok = false;
    local text = "";
    switch (key)
    {
        case "embalmer":
            local harvested = ::Math.max(this.get("TotalReserveHarvested"), this.get("Reserve"));
            ok = harvested >= 100;
            text = "累计封存防腐尸骸 " + ::Math.min(100, harvested) + " / 100 点";
            break;
        case "gravekeeper":
            local cleared = ::Math.max(this.get("CampsCleared"), this.get("AncientRuinWins"));
            try { cleared = ::Math.max(cleared, ::World.Statistics.getFlags().getAsInt("LocationsDestroyed")); } catch (e) {}
            ok = cleared >= 10;
            text = "清剿野外营地或古代遗址 " + ::Math.min(10, cleared) + " / 10 座";
            break;
        case "blood_steward":
            local wins = this.get("HumanBattlesWon");
            ok = wins >= 10;
            text = "击败人类部队 " + ::Math.min(10, wins) + " / 10 支";
            break;
        case "wight_captain":
            local skels = this.countSkeletonUnits();
            local pet = this.mainPet();
            local petLv = pet != null ? pet.m.Level : 0;
            ok = skels >= 4 || petLv >= 9;
            text = "队内常驻骷髅 " + ::Math.min(4, skels) + " / 4 名，或勇士达 9 级（当前 " + petLv + " 级）";
            break;
        case "banshee":
            local nights = this.get("NightWins");
            local ghosts = this.countGhostUnits();
            ok = nights >= 10 || ghosts >= 2;
            text = "赢得夜战 " + ::Math.min(10, nights) + " / 10 场，或队内拥有无根幽魂 " + ::Math.min(2, ghosts) + " / 2 名";
            break;
    }
    _follower.m.Cost = data.BaseCost;
    _follower.m.Requirements[0].IsSatisfied = ok;
    if (!ok)
    {
        _follower.m.Cost += data.Surcharge;
        text += " [+" + data.Surcharge + "]";
    }
    _follower.m.Requirements[0].Text = text;
};

S.followerDailyXP <- function( _key )
{
    switch (_key)
    {
        case "embalmer":
            local gain = 0;
            local cart = this.get("CartUpgrades");
            if (cart > 0 && ::Math.rand(1, 100) <= ::Math.min(80, cart * 25))
                ++gain;
            if (this.reserveLimit() > this.ReserveLimit && ::Math.rand(1, 100) <= 35)
                ++gain;
            return ::Math.min(2, gain);
        case "gravekeeper":
            local gain = 0;
            // Catch up any newly discovered locations recorded in World.Statistics that bypassed onLocationDiscovered.
            try
            {
                local f = this.getFollowerObj("gravekeeper");
                if (f != null)
                {
                    local statLocs = ::World.Statistics.getFlags().getAsInt("LocationsDiscovered");
                    local tracked = f.getFlag("PaleLocsTracked");
                    if (f.getFlag("PaleLocsInit") == 0)
                    {
                        f.setFlag("PaleLocsInit", 1);
                        f.setFlag("PaleLocsTracked", statLocs);
                    }
                    else if (statLocs > tracked)
                    {
                        gain += (statLocs - tracked);
                        f.setFlag("PaleLocsTracked", statLocs);
                    }
                }
            }
            catch (e) {}
            local legs = 0;
            foreach (loc in ::World.EntityManager.getLocations())
                if (loc != null && loc.isAlive() && loc.isDiscovered() && loc.isLocationType(::Const.World.LocationType.Unique))
                    ++legs;
            if (legs > 0 && ::Math.rand(1, 100) <= ::Math.min(80, legs * 15))
                ++gain;
            return gain;
    }
    return 0;
};

S.followerBloodHealXP <- function()
{
    if (this.followerLevel("blood_steward") <= 0)
        return;
    local day = ::World.getTime().Days;
    if (this.get("BloodXPDay") != day)
    {
        this.set("BloodXPDay", day);
        this.set("BloodXPToday", 0);
    }
    local today = this.get("BloodXPToday");
    if (today < 2)
    {
        this.set("BloodXPToday", today + 1);
        this.followerAwardXP("blood_steward", 1);
    }
};

S.followerVictory = function()
{
    // Blood Steward Lv 1: post-battle +20% max HP heal for all permanent undead (zombie/skeleton/ghost).
    local healedAny = false;
    if (this.followerLevel("blood_steward") >= 1)
    {
        foreach (bro in this.undead())
        {
            if (bro.getHitpoints() < bro.getHitpointsMax())
            {
                bro.setHitpoints(::Math.minf(bro.getHitpointsMax(), bro.getHitpoints() + bro.getHitpointsMax() * 0.20));
                healedAny = true;
            }
        }
    }
    if (!healedAny)
    {
        foreach (bro in this.humans())
            if (bro.getHitpoints() < bro.getHitpointsMax())
                healedAny = true;
    }
    if (healedAny)
        this.followerBloodHealXP();

    if (this.Battle == null)
        return;

    // Gravekeeper camp/legend XP is awarded directly in sites.nut (queuePostCampLoot / markLegend / markMinorLegend),
    // because location.onCombatLost() runs after tactical onCombatVictory().

    // Blood Steward thematic XP
    if (this.Battle.HumanKills > 0)
        this.followerAwardXP("blood_steward", 2);

    // Wight Captain thematic XP
    local deployedChamp = this.isDeployed(this.mainPet());
    if (this.Battle.SkeletonDeployed || deployedChamp)
        this.followerAwardXP("wight_captain", 1);
    if (this.Battle.Champions > 0)
        this.followerAwardXP("wight_captain", this.Battle.Champions);

    // Banshee thematic XP
    if (this.Battle.GhostDeployed)
        this.followerAwardXP("banshee", 1);
    if (this.Battle.Night)
        this.followerAwardXP("banshee", 1);
    if (this.Battle.FledEnemies >= 3)
        this.followerAwardXP("banshee", ::Math.min(3, (this.Battle.FledEnemies / 3).tointeger()));
};

S.followerWorldTick = function()
{
    local age = this.worldHours();
    local lv = this.followerLevel("gravekeeper");
    if (lv >= 1 && age >= this.get("NextRangerLead"))
    {
        if (this.revealAncient(false, true, false, true) != null && this.LastRevealedTile != null)
        {
            this.set("RangerLeadX", this.LastRevealedTile.X);
            this.set("RangerLeadY", this.LastRevealedTile.Y);
            this.set("RangerArtStep", (this.get("RangerArtStep") + 1) % 4);
            this.set("RangerNotice", 1);
            this.followerAwardXP("gravekeeper", 1);
        }
        local cdDays = lv >= 3 ? 4 : 5;
        this.set("NextRangerLead", age + cdDays * 24);
    }
};

// 尸妖王侍卫长 5 级：战团击杀敌方冠军得 250 克朗
S.followerChampionKill = function( _killer )
{
    local chief = this.chief();
    if (this.followerLevel("wight_captain") < 5 || _killer == null || ::MSU.isNull(_killer) || chief == null || !_killer.isAlliedWith(chief))
        return;
    ::World.Assets.addMoney(250);
    ::Tactical.EventLog.log("尸妖王侍卫长清点了冠军的遗物，战团获得 250 克朗。");
};

// 随从对大地图资产的加成（随从系统重算资产时调用）
S.followerAssets = function( _key, _level )
{
    if (_key == "embalmer")
    {
        if (_level >= 2)
        {
            ::World.Assets.m.ArmorPartsMaxAdditional += 50;
            ::World.Assets.m.AmmoMaxAdditional += 100;
            ::World.Assets.m.MedicineMaxAdditional += 100;
        }
        if (_level >= 3)
        {
            ::World.Assets.m.RepairSpeedMult *= 1.5;
        }
    }
    else if (_key == "blood_steward" && _level >= 6)
    {
        // Reference vanilla Negotiator: higher negotiation patience & advance cap, slower good relation decay, faster bad relation decay.
        ::World.Assets.m.NegotiationAnnoyanceMult = ::Math.minf(::World.Assets.m.NegotiationAnnoyanceMult, 0.5);
        ::World.Assets.m.AdvancePaymentCap = ::Math.maxf(::World.Assets.m.AdvancePaymentCap, 0.75);
        ::World.Assets.m.RelationDecayGoodMult = ::Math.minf(::World.Assets.m.RelationDecayGoodMult, 0.85);
        ::World.Assets.m.RelationDecayBadMult = ::Math.maxf(::World.Assets.m.RelationDecayBadMult, 1.50);
    }
};

// 掘墓人首领：1 级白天 +15% / 夜间 +35%，2 级夜间 +50%；血宴管家：2 级 +10%，3 级 +20%
S.followerMovementMult = function( _key )
{
    if (!this.isActive())
        return 1.0;
    if (_key == "gravekeeper")
    {
        local lv = this.followerLevel("gravekeeper");
        if (lv <= 0)
            return 1.0;
        return ::World.getTime().IsDaytime ? 1.15 : (lv >= 2 ? 1.50 : 1.35);
    }
    if (_key == "blood_steward")
    {
        local lv = this.followerLevel("blood_steward");
        if (lv >= 3)
            return 1.20;
        if (lv >= 2)
            return 1.10;
    }
    return 1.0;
};

// 血宴管家 5 级：击败人类部队后额外掠夺 30% 克朗，且 30% 概率额外搜刮 1 件珠宝或古董
S.ValuableLoot <- ["loot/gemstones_item", "loot/golden_chalice_item", "loot/jeweled_crown_item", "loot/ancient_gold_coins_item",
    "loot/signet_ring_item", "loot/silver_bowl_item", "loot/silverware_item", "loot/ornate_tome_item"];
S.followerLoot = function( _loot )
{
    if (this.followerLevel("blood_steward") < 5 || this.Battle == null || this.Battle.HumanKills == 0)
        return;
    local coins = 0;
    try
    {
        foreach (item in _loot.getItems())
            if (item != null && item.getID() == "supplies.money")
                coins += item.getAmount();
    }
    catch (e)
    {
        ::logError("[PaleSovereign] 血宴管家清点金币: " + e);
    }
    local bonus = ::Math.floor(coins * 0.30);
    if (bonus > 0)
    {
        ::World.Assets.addMoney(bonus);
        ::Tactical.EventLog.log("血宴管家从死者的钱袋里又刮出了 " + bonus + " 克朗。");
    }
    if (::Math.rand(1, 100) > 30)
        return;
    local pool = clone this.ValuableLoot;
    while (pool.len() > 0)
    {
        local path = pool.remove(::Math.rand(0, pool.len() - 1));
        local item = null;
        try { item = ::new("scripts/items/" + path); } catch (e) { item = null; }
        if (item == null)
            continue;
        local added = false;
        try { _loot.add(item); added = true; } catch (e) { added = false; }
        if (!added)
            ::World.Assets.getStash().add(item);
        ::Tactical.EventLog.log("血宴管家在尸体的贴身衣袋里翻出了一件" + item.getName() + "。");
        return;
    }
};

// 血宴管家 4 级：在酒馆付钱打听消息时，可标出 1 处未发现的亡灵营地线索（7 天冷却，不附带随从必掉标记）
S.Mod.hook("scripts/entity/world/settlements/buildings/tavern_building", function(q)
{
    q.getRumor = @(__original) function( _isPaidFor = false )
    {
        local ret = __original(_isPaidFor);
        if (!_isPaidFor || !S.isActive() || S.followerLevel("blood_steward") < 4 || ::World.State.getPlayer() == null)
            return ret;
        if (S.worldHours() < S.get("BloodRumorAfter"))
            return ret;
        local lead = S.revealAncient(true, true, false, false);
        if (lead != null)
        {
            S.set("BloodRumorAfter", S.worldHours() + 7 * 24);
            ret = (ret == null ? "" : ret + "\n\n") + "血宴管家端着酒杯回到桌边，低声补了一句：“" + lead + "那边，有人还守着没被撬开的墓。”（已在地图上标出位置）";
        }
        return ret;
    };
});

// Banshee R2 forest/swamp ambush immunity removed; keep helper returning false for compatibility.
S.isAmbushSafe = function()
{
    return false;
};

// 女妖 3 级/5 级：这些人类势力的队伍发现战团的距离缩短 15% / 30%
S.WaryFactionTypes <- [::Const.FactionType.NobleHouse, ::Const.FactionType.OrientalCityState, ::Const.FactionType.Settlement];
S.isWaryHumanParty = function( _party )
{
    if (!this.isActive() || this.followerLevel("banshee") < 3 || _party.getFaction() == 0)
        return false;
    local faction = ::World.FactionManager.getFaction(_party.getFaction());
    if (faction == null || this.WaryFactionTypes.find(faction.getType()) == null)
        return false;
    return !faction.isAlliedWithPlayer();
};

// Blood Steward R3 mentor first-kill heal/fatigue removed; keep no-op hook for combat.nut call site compatibility.
S.followerOnKill = function( _killer ) {};

S.followerBattleOpening <- function( _actor )
{
    if (!this.Battle.FollowerOpening && _actor.isPlayerControlled() && _actor.isPlacedOnMap())
    {
        this.Battle.FollowerOpening = true;
        local enemies = [];
        foreach (faction in ::Tactical.Entities.getAllInstances())
            foreach (enemy in faction)
                if (enemy.isAlive() && !enemy.isDying() && enemy.isPlacedOnMap() && !enemy.isAlliedWith(_actor))
                    enemies.push(enemy);
        if (this.followerLevel("banshee") >= 5)
            this.bansheeCharmOpening(enemies);
    }
};

// 女妖 5 级：开局魅惑。只对人类（含野蛮人）、兽人、哥布林和下列普通野兽有效。
// 食尸鬼在原版带 undead 标记，要先于亡灵排除判断；只收体型 1 的小食尸鬼。
S.BansheeCharmBeasts <- {
    wolf = true, warwolf = true, direwolf = true, direwolf_high = true, direwolf_bodyguard = true,
    hyena = true, hyena_high = true, spider = true, spider_bodyguard = true, serpent = true,
    wardog = true, armored_wardog = true, warhound = true, armored_warhound = true
};

S.canBansheeCharm <- function( _enemy )
{
    if (_enemy == null || ::MSU.isNull(_enemy) || !_enemy.isAlive() || _enemy.isDying() || !_enemy.isPlacedOnMap()
        || _enemy.m.IsMiniboss || _enemy.isNonCombatant() || _enemy.getMoraleState() == ::Const.MoraleState.Fleeing)
        return false;
    local skills = _enemy.getSkills(), name = _enemy.ClassName;
    if (skills.hasSkill("racial.champion") || skills.hasSkill("racial.grand_diviner") || skills.hasSkill("effects.charmed")
        || _enemy.getCurrentProperties().MoraleCheckBraveryMult[::Const.MoraleCheckType.MentalAttack] >= 1000.0)
        return false;
    if (name in this.BansheeCharmBeasts)
        return true;
    if (name == "ghoul")
        return _enemy.getSize() == 1;
    if (_enemy.getFlags().has("undead"))
        return false;
    return _enemy.getFlags().has("human") || name.find("goblin_") == 0 || name.find("orc_") == 0;
};

S.bansheeCharmOpening <- function( _enemies )
{
    // 场上只剩这一个敌人时不魅惑，否则战斗会直接结束
    if (_enemies.len() < 2)
        return null;
    local pool = _enemies.filter(@(_, _e) S.canBansheeCharm(_e));
    if (pool.len() == 0)
        return null;
    local target = pool[::Math.rand(0, pool.len() - 1)];
    local hidden = target.isHiddenToPlayer(), name = ::Const.UI.getColorizedEntityName(target);
    local charmed = ::new(this.SkillDir + "effects/pale_banshee_charmed_effect");
    charmed.setMasterFaction(::Const.Faction.PlayerAnimals);
    charmed.setMaster(null);
    target.getSkills().add(charmed);
    if (!target.getSkills().hasSkill("effects.charmed"))
        return null;
    this.Battle.BansheeCharm <- ::MSU.asWeakTableRef(target);
    ::Tactical.EventLog.log(hidden ? "女妖的歌声没入敌阵深处，有人悄然倒戈" : name + " 被女妖的歌声魅惑，掉转兵刃为我方作战");
    return target;
};

// 其余敌人先死光时提前解除魅惑，让这名敌人回到原阵营，避免战斗直接算赢、白送对方脱身
S.Mod.hook("scripts/entity/tactical/tactical_entity_manager", function(q)
{
    q.checkCombatFinished = @(__original) function( _forceFinish = false )
    {
        if (!_forceFinish && S.Battle != null && "BansheeCharm" in S.Battle && !this.m.IsCombatFinished)
        {
            local target = S.Battle.BansheeCharm;
            if (::MSU.isNull(target) || !target.isAlive() || target.isDying() || !target.getSkills().hasSkill("effects.charmed"))
                delete S.Battle.BansheeCharm;
            else if (this.getHostilesNum() == 0)
            {
                delete S.Battle.BansheeCharm;
                target.getSkills().removeByID("effects.charmed");
            }
        }
        return __original(_forceFinish);
    };
});

S.Mod.hook("scripts/retinue/retinue_manager", function(q)
{
    q.hasFollower = @(__original) function( _id )
    {
        // Blood Steward Lv 2+: mirror vanilla Surgeon so all temporary injuries heal 1 day faster (min 1 day).
        if (_id == "follower.surgeon" && S.isActive() && S.followerLevel("blood_steward") >= 2)
            return true;
        return __original(_id);
    };

    q.getFollowersForUI = @(__original) function( _slot = 99 )
    {
        local result = __original(_slot);
        if (!S.isActive())
            return result;
        return result.filter(@(_, f) ["follower.ph_healer_00", "follower.ph_healer_11"].find(f.ID) == null);
    };

    q.PH_getTrainersForUI = @(__original) function( _slot = 99 )
    {
        local follower = this.PH_getFollowerAtIndex(_slot);
        return follower != null && follower.getID().find("follower.pale_") == 0 ? [] : __original(_slot);
    };

    q.setFollower = @(__original) function( _slot, _follower )
    {
        local ret = __original(_slot, _follower);
        if (S.isActive() && "syncAllFollowerBuffs" in S)
            S.syncAllFollowerBuffs(false);
        return ret;
    };
});

// 掘墓人首领：通过原版随从标准回调 onLocationDiscovered 即时加 +1 XP，并同步已发现计数避免每日重复计算
S.followerOnLocationDiscovered <- function( _follower, _location )
{
    if (!this.isActive() || _follower == null || _follower.m.PaleKey != "gravekeeper")
        return;
    local isGen = false;
    try { isGen = ::World.State.m.IsGenerating; } catch (e) { isGen = false; }
    if (isGen)
        return;
    try
    {
        local statLocs = ::World.Statistics.getFlags().getAsInt("LocationsDiscovered");
        local tracked = _follower.getFlag("PaleLocsTracked");
        _follower.setFlag("PaleLocsInit", 1);
        _follower.setFlag("PaleLocsTracked", ::Math.max(statLocs, tracked + 1));
    }
    catch (e) {}
    _follower.addPaleXP(1);
};

// 女妖 3 级/5 级：贵族、南方城邦和民兵的队伍视野 −15% / −30%，更晚发现战团
S.Mod.hook("scripts/entity/world/party", function(q)
{
    q.getVisionRadius = @(__original) function()
    {
        local radius = __original();
        if (!S.isWaryHumanParty(this))
            return radius;
        return radius * (S.followerLevel("banshee") >= 5 ? 0.70 : 0.85);
    };
});

// Blood Steward Lv 6 (Negotiator): +15% contract crown rewards & +15% positive faction relation gains.
S.Mod.hook("scripts/contracts/contract", function(q)
{
    q.getPaymentMult = @(__original) function()
    {
        local mult = __original();
        if (S.isActive() && S.followerLevel("blood_steward") >= 6)
            mult *= 1.15;
        return mult;
    };
});

S.InRelationBonus <- false;
S.Mod.hook("scripts/factions/faction", function(q)
{
    q.addPlayerRelation = @(__original) function( _r, _reason = "" )
    {
        if (S.InRelationBonus || _r <= 0 || !S.isActive() || S.followerLevel("blood_steward") < 6)
            return __original(_r, _reason);
        S.InRelationBonus = true;
        local ret = null;
        try { ret = __original(_r * 1.15, _reason); }
        catch (e)
        {
            S.InRelationBonus = false;
            throw e;
        }
        S.InRelationBonus = false;
        return ret;
    };

    q.addPlayerRelationEx = @(__original) function( _r, _reason = "" )
    {
        if (S.InRelationBonus || _r <= 0 || !S.isActive() || S.followerLevel("blood_steward") < 6)
            return __original(_r, _reason);
        S.InRelationBonus = true;
        local ret = null;
        try { ret = __original(_r * 1.15, _reason); }
        catch (e)
        {
            S.InRelationBonus = false;
            throw e;
        }
        S.InRelationBonus = false;
        return ret;
    };
});

// 血宴管家 1 级：活人被击倒时必定幸存（不论致命方式），且不留下永久伤势
// 尸妖王侍卫长 2 级：全战团常规经验 +25%
S.Mod.hook("scripts/entity/tactical/player", function(q)
{
    q.isReallyKilled = @(__original) function( _fatalityType )
    {
        if (S.Battle == null || S.followerLevel("blood_steward") < 1 || S.isUndead(this) || this.getFlags().has("undead")
            || ::Tactical.State.isScenarioMode())
            return __original(_fatalityType);
        local properties = this.m.CurrentProperties;
        local chance = properties.SurviveWithInjuryChanceMult;
        local before = {};
        foreach (injury in this.getSkills().query(::Const.SkillType.PermanentInjury))
            before[injury.getID()] <- true;
        properties.SurviveWithInjuryChanceMult = 1000.0;
        local result = true;
        try { result = __original(::Const.FatalityType.None); }
        catch (e)
        {
            properties.SurviveWithInjuryChanceMult = chance;
            throw e;
        }
        properties.SurviveWithInjuryChanceMult = chance;
        if (!result)
        {
            foreach (injury in this.getSkills().query(::Const.SkillType.PermanentInjury))
                if (!(injury.getID() in before))
                    this.getSkills().remove(injury);
            ::Tactical.EventLog.log("血宴管家的秘药吊住了 " + ::Const.UI.getColorizedEntityName(this) + " 的最后一口气。");
        }
        return result;
    };

    q.addXP = @(__original) function( _xp, _scale = true )
    {
        if (_scale && _xp > 0 && S.isActive() && S.followerLevel("wight_captain") >= 2)
            _xp = _xp * 1.25;
        return __original(_xp, _scale);
    };
});

// 尸妖王侍卫长 5 级：骷髅系武器技能疲劳消耗 −2
S.Mod.hook("scripts/skills/skill", function(q)
{
    q.getFatigueCost = @(__original) function()
    {
        local cost = __original();
        if (cost <= 0 || !this.m.IsWeaponSkill || this.m.Container == null)
            return cost;
        if (!S.isActive() || S.followerLevel("wight_captain") < 5)
            return cost;
        local actor = this.m.Container.getActor();
        if (actor != null && !::MSU.isNull(actor)
            && (actor.isPlayerControlled() || (!::Tactical.isActive() && (S.isUndead(actor) || S.isSoulbound(actor))))
            && S.isSkeletonFamily(actor))
            return ::Math.max(0, cost - 2);
        return cost;
    };
});

// 随从战斗增益刷新（相邻亡灵加成随移动实时刷新）
S.Mod.hook("scripts/skills/skill_container", function(q)
{
    q.onMovementFinished = @(__original) function()
    {
        __original();
        if (S.Battle == null || S.followerLevel("wight_captain") < 3)
            return;
        local actor = this.getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isPlacedOnMap())
            return;
        if (this.hasSkill("effects.pale_follower_buffs"))
            this.update();
        if (actor.getFlags().has("undead"))
        {
            foreach (tile in S.area(actor.getTile()))
            {
                if (!tile.IsOccupiedByActor)
                    continue;
                local other = tile.getEntity();
                if (other != null && other != actor && other.isAlive() && other.getSkills().hasSkill("effects.pale_follower_buffs"))
                    other.getSkills().update();
            }
        }
    };
});

S.Mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.onRoundStart = @(__original) function()
    {
        __original();
        if (S.Battle == null)
            return;
        local chief = S.chief();
        if (S.followerLevel("banshee") >= 1 && chief != null && this.isAlive() && !this.isAlliedWith(chief)
            && !this.getFlags().has("undead") && !this.getSkills().hasSkill("effects.pale_banshee"))
        {
            local wail = ::new(S.SkillDir + "effects/pale_banshee_effect");
            wail.m.Penalty = S.Battle.Night ? 10 : 5;
            this.getSkills().add(wail);
        }
        if (::Time.getRound() == 1)
            S.followerBattleOpening(this);
    };

    q.setMoraleState = @(__original) function( _m )
    {
        local prev = this.m.MoraleState;
        __original(_m);
        if (S.Battle != null && _m == ::Const.MoraleState.Fleeing && prev != ::Const.MoraleState.Fleeing)
        {
            local chief = S.chief();
            if (chief != null && !this.isAlliedWith(chief))
            {
                if (!("FledEnemyIDs" in S.Battle))
                    S.Battle.FledEnemyIDs <- {};
                local id = this.getID();
                if (!(id in S.Battle.FledEnemyIDs))
                {
                    S.Battle.FledEnemyIDs[id] <- true;
                    ++S.Battle.FledEnemies;
                }
            }
        }
    };
});

S.Mod.rawHookTree("scripts/items/accessory/accessory", function(p)
{
    if (!("addXP" in p))
        return;
    local original = p.addXP;
    p.addXP = function( _xp )
    {
        local lv = S.isActive() ? S.followerLevel("wight_captain") : 0;
        if (lv >= 1 && _xp > 0)
        {
            local mult = lv >= 2 ? 1.25 : 1.0;
            if (S.isCoffin(this) && (::MSU.isEqual(S.mainPet(), this) || this.m.PaleID > 0))
                mult += 0.50;
            if (mult != 1.0)
                _xp = ::Math.round(_xp * mult);
        }
        return original.call(this, _xp);
    };
});
