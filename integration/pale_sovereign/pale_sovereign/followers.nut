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
            "遗骸封存率提高（天灾 3:2、勇士 2:1）；僵尸系最大生命值 +10%、火焰抗性 +15%",
            "工具 +50、弹药 +100、医疗 +100；僵尸系受击重伤阈值 +10%",
            "装备修理速度 +50%、常驻亡灵与亡灵坐骑每日修补量 +10%（含野性特质重塑）；僵尸系疲劳值上限 +10",
            "僵尸系每回合开始回复 4% 最大生命值",
            "僵尸系物理抗性 +10%（受 50% 上限约束）；开局头身各 +15 临时护甲",
            "勇士路线常驻亡灵升阶从 3 级起步（7 级升阶为 3 级）；僵尸系开局头身临时护甲升至 +30、近战伤害 +5%；亡灵坐骑每日修补同步修补鞍甲 +25%；古堡魂炉炼制油膏与鞍甲防腐尸骸消耗 −25%"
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
            "亡灵营地标记冷却缩至 4 天；触发「遗址古藏」时额外必出 1 件高价值古董；摧毁任意敌对枢纽设施额外获得 1 份该阵营稀有材料",
            "清剿任意普通野外营地时，缚魂锁链与古代魂玉掉率各 +10%",
            "清剿古代遗址额外获得 1 件古代武器或古代金币，摧毁黑石方尖碑设施、兽人三部设施/巨垒、北地核心设施额外获得 1 件高价值古董或名器；不良地形（雪地/沼泽/沙漠/森林/山地）大地图移速惩罚 −25%",
            "清剿任意普通野外营地时，缚魂锁链与古代魂玉掉率再各 +10%（合计各 +20%）"
        ]
    },
    blood_steward = {
        Name = "血宴管家", Archetype = "Healer", Image = "ui/campfire/pale_blood_steward",
        BaseCost = 5000, Surcharge = 5000,
        Description = "一个举止得体的吸血鬼，深谙如何让活人的血保持新鲜。战团接受了这个有些滑稽的安排，只是没人愿意和他单独吃饭。",
        XPHint = "击败人类部队 +2 经验；熬制急救骨髓膏 +2 经验；战后触发活人/亡灵伤势修补 +1 经验（每日上限 2）。",
        Effects = [
            "活人回血 +50%，击倒必幸存且无永久伤；战后全系常驻亡灵（僵尸/骷髅/幽魂）、活体坐骑与驯化宠物恢复 20% 最大生命值",
            "所有临时伤势恢复时间减少 1 天（最低 1 天）；大地图移速 +10%；战团食物保鲜期 +7 天（可与厨师叠加）；全战团（活人/常驻亡灵/锁魂者）圣光抗性 +10%",
            "大地图移速升至 +20%；全系常驻亡灵与锁魂者击杀敌人恢复 10 点生命值",
            "血族锁魂者造成的伤害 +5%；酒馆花钱打听可标出 1 处未发现亡灵营地（冷却 7 天），并附带北地/兽人/地精/圣教军远征动向或血斗坑情报；北地关系与兽人三部威慑自然衰减速度 −25%",
            "击败人类、北地、地精、兽人三部部队额外掠夺 +25% 克朗（击败人类部队仍保留 30% 概率额外搜刮 1 件珠宝/古董）；北地换物/招募/征召、兽人营外交易与血盟试炼费用 −15%",
            "合同谈判容忍度大幅提升（预付上限 75%）、友好关系衰减 −15%、敌对关系衰减加速 +50%、正面势力关系增幅 +15%、合同克朗报酬 +15%；北地关系正向增幅 +20%、兽人三部威慑增幅 +15%（仍受单场上限 12 约束）；占领城镇贸易繁荣升级门槛由 6 点降至 5 点"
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
            "骷髅系攻击与防御时的触及忽略各 +1；我方骑兵（地面与飞行骑兵）发起骑兵冲锋或编队冲锋时，己方冲锋有效质量 +10%",
            "击杀敌方冠军得 250 克朗，击杀阵营固定首领额外得 1,500 克朗；骷髅系武器技能疲劳消耗 −2",
            "骷髅系造成的伤害 +5%"
        ]
    },
    banshee = {
        Name = "女妖", Archetype = "Agent", Image = "ui/campfire/pale_banshee",
        BaseCost = 6000, Surcharge = 6000,
        Description = "只有守夜的人听见过她的歌声。第二天早上，他们谁也不肯复述那首歌。",
        XPHint = "携无根幽魂出战取胜 +1 经验；夜战取胜 +1 经验；战中每令敌人崩溃/溃逃 3 人 +1 经验（单场上限 3）。",
        Effects = [
            "战斗中所有非亡灵敌人决心 −5（夜战 −10）；幽灵系（无根幽魂 1–3 阶）最大生命值 +5、近战防御 +5、决心 +5、魔法抗性 +10%",
            "夜间大地图视野 +50%；幽灵系近战穿甲伤害比例 +5%",
            "幽灵系移动无视控制区（ZoC）；非同盟敌对势力巡逻队大地图警戒距离 −15%",
            "幽灵系攻击士气低于「稳定」的敌人时伤害 +5%",
            "开局随机魅惑 1 名敌人 2 回合，为我方作战（人类、野蛮人、兽人、地精与狼、鬣狗、小食尸鬼等普通野兽；冠军无效）；非同盟敌对势力巡逻队大地图警戒距离增至 −30%",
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
    // Blood Steward Lv 1: post-battle +20% max HP heal for permanent undead, living mounts, and tamed living pets.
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
        if ("Mounts" in this && this.Mounts != null)
        {
            local M = this.Mounts;
            local seenMount = {};
            local healLivingMount = function( _rec )
            {
                if (_rec == null || !M.isKnown(_rec) || _rec.Wreck || _rec.Dur <= 0 || _rec.Dur >= _rec.DurMax)
                    return false;
                if (M.Mounts[_rec.Mount].Undead || (_rec.UID in seenMount))
                    return false;
                seenMount[_rec.UID] <- true;
                local gain = ::Math.max(1, ::Math.floor(_rec.DurMax * 0.20).tointeger());
                _rec.Dur = ::Math.min(_rec.DurMax, _rec.Dur + gain).tointeger();
                if ("Pets" in M && M.Pets != null && M.Pets.isPetMountRecord(_rec))
                    M.Pets.syncPetMountWounds(_rec);
                return true;
            };
            local seenPets = [];
            local healLivingPet = function( _it )
            {
                if (_it == null || ::MSU.isNull(_it) || !("Pets" in M) || M.Pets == null)
                    return false;
                if (!M.Pets.isCompanionItem(_it) || M.Pets.isUndeadPetItem(_it) || S.isCoffin(_it))
                    return false;
                if (seenPets.find(_it) != null)
                    return false;
                seenPets.push(_it);
                local w = 0;
                try { w = _it.m.Wounds; } catch (e) { w = 0; }
                if (w <= 0)
                    return false;
                _it.m.Wounds = ::Math.max(0, w - 20);
                return true;
            };
            try
            {
                foreach (bro in ::World.getPlayerRoster().getAll())
                {
                    if (bro == null || ::MSU.isNull(bro))
                        continue;
                    local rec = M.getBoundRecord(bro);
                    if (rec != null && healLivingMount(rec))
                    {
                        M.updateBoundRecord(bro, rec);
                        healedAny = true;
                    }
                    local items = bro.getItems();
                    if (items != null)
                    {
                        if (healLivingPet(items.getItemAtSlot(::Const.ItemSlot.Accessory)))
                            healedAny = true;
                        foreach (bi in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
                            if (healLivingPet(bi))
                                healedAny = true;
                    }
                }
            }
            catch (e) {}
            try
            {
                foreach (it in ::World.Assets.getStash().getItems())
                {
                    if (it == null || ::MSU.isNull(it))
                        continue;
                    local itID = "";
                    try { itID = it.getID(); } catch (e) { itID = ""; }
                    if (itID == M.MountItemID)
                    {
                        local rec = it.getRecord();
                        if (rec != null && healLivingMount(rec))
                        {
                            it.setRecord(rec);
                            healedAny = true;
                        }
                    }
                    else if (healLivingPet(it))
                    {
                        healedAny = true;
                    }
                }
            }
            catch (e) {}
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
    else if (_key == "gravekeeper" && _level >= 5)
    {
        // Reduce world-map bad-terrain movement speed penalty by 25%: target = 1 - (1 - base) * 0.75.
        foreach (t, baseSpeed in ::Const.World.TerrainTypeSpeedMult)
        {
            if (baseSpeed > 0.0 && baseSpeed < 1.0 && t < ::World.Assets.m.TerrainTypeSpeedMult.len())
            {
                local target = 1.0 - (1.0 - baseSpeed) * 0.75;
                ::World.Assets.m.TerrainTypeSpeedMult[t] *= (target / baseSpeed);
            }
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

// Blood Steward Lv 5: +25% crown plunder vs Human, Barbarian, Goblin, and Three Orc Tribe forces
// (still keeps 30% extra gem/antique roll when defeating Human enemies).
S.ValuableLoot <- ["loot/gemstones_item", "loot/golden_chalice_item", "loot/jeweled_crown_item", "loot/ancient_gold_coins_item",
    "loot/signet_ring_item", "loot/silver_bowl_item", "loot/silverware_item", "loot/ornate_tome_item"];
S.followerLoot = function( _loot )
{
    if (this.followerLevel("blood_steward") < 5 || this.Battle == null)
        return;
    local humanKills = this.Battle.HumanKills;
    local plunderKills = ("BloodPlunderKills" in this.Battle) ? this.Battle.BloodPlunderKills : 0;
    if (humanKills <= 0 && plunderKills <= 0)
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
    local bonus = ::Math.floor(coins * 0.25).tointeger();
    if (bonus > 0)
    {
        ::World.Assets.addMoney(bonus);
        ::Tactical.EventLog.log("血宴管家从战利品中又刮出了 " + bonus + " 克朗。");
    }
    if (humanKills <= 0 || ::Math.rand(1, 100) > 30)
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

// Blood Steward Lv 4: live faction/frontier expedition & Blood Pit intel appended to paid tavern rumors.
S.bloodStewardIntelRumor <- function()
{
    if (!("FH" in this) || this.FH == null || !this.FH.Enabled || this.FH.D == null)
        return "";
    local F = this.FH;
    local reports = [];
    local player = ::World.State.getPlayer();
    local pTile = player != null ? player.getTile() : null;
    local dirText = function( _from, _to )
    {
        if (_from == null || _to == null)
            return "";
        local dx = _to.SquareCoords.X - _from.SquareCoords.X;
        local dy = _to.SquareCoords.Y - _from.SquareCoords.Y;
        local ns = dy > 3 ? "北方" : (dy < -3 ? "南方" : "");
        local ew = dx > 3 ? "东方" : (dx < -3 ? "西方" : "");
        return (ew + ns) != "" ? (ew + ns + "约 " + _from.getDistanceTo(_to) + " 格") : ("附近约 " + _from.getDistanceTo(_to) + " 格");
    };

    // 1. Active Blood Pit invitation.
    if ("Front" in F.D && F.D.Front != null && "Pit" in F.D.Front && F.D.Front.Pit != null && F.pitValid(F.D.Front.Pit, false))
    {
        local pit = F.D.Front.Pit;
        local h = F.getHub(pit.Home);
        if (h != null)
            reports.push(h.Name + "的血斗坑正立着骨旗，第 " + pit.End + " 天前可前往营外应约。");
    }

    // 2. Active expedition/warband movements from Crusader, North, Orc Tribes, or Goblin Court.
    local watchKinds = { holy = "净世圣教军", barbarian = "北地部族", court = "地精王庭",
        orc_bloodfang = "血牙部", orc_mirefang = "腐鳞毒沼氏族", orc_skullsplitter = "赤疤狂战群" };
    local activeMoves = [];
    if ("Parties" in F.D && F.D.Parties != null)
    {
        foreach (uid, g in F.D.Parties)
        {
            if (g == null || !("Source" in g) || !("ID" in g))
                continue;
            local h = F.getHub(g.Source);
            if (h == null || !(h.Kind in watchKinds))
                continue;
            local party = F.entity(g.ID);
            if (party == null)
                continue;
            local prio = ("Kind" in g && (g.Kind == "assault" || g.Kind == "raid" || g.Kind == "expedition" || g.Kind == "reconquest" || g.Kind == "vanguard" || g.Kind == "hunt")) ? 0 : 1;
            local where = dirText(pTile, party.getTile());
            local dest = ("Destination" in g && g.Destination != null) ? F.entity(g.Destination) : null;
            local destStr = dest != null ? ("，动向指向" + dest.getName()) : "";
            activeMoves.push({ Prio = prio, Text = watchKinds[h.Kind] + "的「" + party.getName() + "」正在" + (where != "" ? where : "野外") + "活动" + destStr + "。" });
        }
    }
    if (activeMoves.len() > 0)
    {
        activeMoves.sort(@(a, b) a.Prio <=> b.Prio);
        reports.push(activeMoves[0].Text);
    }

    // 3. Active mobilization plans if no expedition was spotted on the map.
    if (reports.len() == 0 && "Plans" in F.D && F.D.Plans != null)
    {
        foreach (uid, pl in F.D.Plans)
        {
            if (pl == null || !("Source" in pl))
                continue;
            local h = F.getHub(pl.Source);
            if (h == null || !(h.Kind in watchKinds))
                continue;
            reports.push(watchKinds[h.Kind] + "（" + h.Name + "）近日正在集结人马，恐有远征动作。");
            break;
        }
    }

    // 4. Fallback live standing summary.
    if (reports.len() == 0 && "Front" in F.D && F.D.Front != null)
    {
        local z = F.D.Front;
        local bits = [];
        if (F.on("BarbarianHub") && "NorthRelation" in z && z.NorthRelation >= 0)
            bits.push("北地关系 " + z.NorthRelation + "（" + F.northStanding(z.NorthRelation) + "）");
        if (F.on("OrcHub") && "Tribes" in F && F.Tribes.len() > 0)
        {
            local topK = F.Tribes[0], topV = F.intimidation(topK);
            foreach (k in F.Tribes)
            {
                local v = F.intimidation(k);
                if (v > topV) { topK = k; topV = v; }
            }
            bits.push(F.SideNames[topK] + "威慑 " + topV + "（" + F.tribeMood(topV) + "）");
        }
        if (bits.len() > 0)
            reports.push("各方远征队暂未见大规模出动；当前边疆风向：" + bits.reduce(@(a, b) a + "，" + b) + "。");
    }

    if (reports.len() == 0)
        return "";
    return "血宴管家又压低声音递来一条边疆密报：“" + reports.reduce(@(a, b) a + " " + b) + "”";
};

// Blood Steward Lv 4: paid tavern rumors reveal 1 undiscovered undead camp (7d CD) and append live faction/Blood Pit intel.
S.Mod.hook("scripts/entity/world/settlements/buildings/tavern_building", function(q)
{
    q.getRumor = @(__original) function( _isPaidFor = false )
    {
        local ret = __original(_isPaidFor);
        if (!_isPaidFor || !S.isActive() || S.followerLevel("blood_steward") < 4 || ::World.State.getPlayer() == null)
            return ret;
        local notes = [];
        if (S.worldHours() >= S.get("BloodRumorAfter"))
        {
            local lead = S.revealAncient(true, true, false, false);
            if (lead != null)
            {
                S.set("BloodRumorAfter", S.worldHours() + 7 * 24);
                notes.push("血宴管家端着酒杯回到桌边，低声补了一句：“" + lead + "那边，有人还守着没被撬开的墓。”（已在地图上标出位置）");
            }
        }
        local intel = S.bloodStewardIntelRumor();
        if (intel != "")
            notes.push(intel);
        if (notes.len() > 0)
        {
            local extra = notes.reduce(@(a, b) a + "\n\n" + b);
            ret = (ret == null || ret == "") ? extra : (ret + "\n\n" + extra);
        }
        return ret;
    };
});

// Banshee R2 forest/swamp ambush immunity removed; keep helper returning false for compatibility.
S.isAmbushSafe = function()
{
    return false;
};

// Banshee Lv 3 / Lv 5: all non-allied hostile faction patrols spot the company at −15% / −30% distance.
S.WaryFactionTypes <- [::Const.FactionType.NobleHouse, ::Const.FactionType.OrientalCityState, ::Const.FactionType.Settlement];
S.isWaryHumanParty = function( _party )
{
    if (!this.isActive() || this.followerLevel("banshee") < 3 || _party == null || ::MSU.isNull(_party))
        return false;
    local fid = _party.getFaction();
    if (fid == 0 || fid == ::Const.Faction.Player)
        return false;
    local faction = ::World.FactionManager.getFaction(fid);
    if (faction == null || faction.getType() == ::Const.FactionType.Player)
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

// Identify faction fixed bosses for Wight Captain Lv 5 (+1,500 crowns total per boss kill).
S.FactionFixedBossClasses <- {
    pale_crusader_boss_grandmaster = true,
    pale_crusader_boss_cardinal = true,
    pale_crusader_boss_chief_witch_hunter = true
};

S.isFactionFixedBoss <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return false;
    local f = _actor.getFlags();
    if (f.has("FH_PatrolBoss") || f.has("PaleRaised") || f.has("FH_DuelMirror") || f.has("FH_Defector"))
        return false;
    if (f.has("FH_Boss") || f.has("PaleCrusaderBoss"))
        return true;
    return _actor.ClassName in this.FactionFixedBossClasses;
};

S.isBloodPlunderEnemy <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return false;
    local f = _actor.getFlags();
    if (f.has("human") || f.has("goblin") || f.has("orc") || f.has("FH_Tribe"))
        return true;
    local cn = _actor.ClassName;
    return cn.find("goblin_") == 0 || cn.find("orc_") == 0 || cn.find("barbarian_") == 0;
};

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

    q.kill = @(__original) function( _killer = null, _skill = null, _fatality = ::Const.FatalityType.None, _silent = false )
    {
        // Native death can retire the actor or replace its faction before returning.
        local battle = S.Battle;
        local chief = battle != null && this.isAlive() && S.isActive() ? S.chief() : null;
        local enemy = chief != null && this.getFaction() != ::Const.Faction.PlayerAnimals
            && !this.getFlags().has("PaleRaised") && !this.isAlliedWith(chief);
        local plunder = enemy && S.isBloodPlunderEnemy(this);
        local boss = enemy && S.followerLevel("wight_captain") >= 5 && S.isFactionFixedBoss(this)
            && _killer != null && !::MSU.isNull(_killer) && _killer.isAlliedWith(chief);
        local eid = boss ? this.getID() : 0;
        local alreadyChamp = boss && this.getSkills().hasSkill("racial.champion");
        local ret = __original(_killer, _skill, _fatality, _silent);
        if (!enemy || S.Battle != battle || this.isAlive())
            return ret;
        if (plunder)
        {
            if (!("BloodPlunderKills" in S.Battle))
                S.Battle.BloodPlunderKills <- 0;
            ++S.Battle.BloodPlunderKills;
        }
        if (boss)
        {
            if (!("WightBossPaid" in S.Battle))
                S.Battle.WightBossPaid <- {};
            if (!(eid in S.Battle.WightBossPaid))
            {
                S.Battle.WightBossPaid[eid] <- true;
                // Cap total payout at 1,500 crowns even if the fixed boss also carries racial.champion.
                local reward = alreadyChamp ? 1250 : 1500;
                ::World.Assets.addMoney(reward);
                ::Tactical.EventLog.log("尸妖王侍卫长清点了敌军首领的遗物，战团" + (alreadyChamp ? "额外" : "") + "获得 " + reward + " 克朗。");
            }
        }
        return ret;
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

// Blood Steward Lv 2: +7 days food shelf life applied after resetToDefaults (which runs Retinue/Cook = 5),
// so it stacks cleanly with Cook (+12 total) without double-stacking across saves.
S.Mod.hook("scripts/states/world/asset_manager", function(q)
{
    q.resetToDefaults = @(__original) function()
    {
        local ret = __original();
        if (S.isActive() && S.followerLevel("blood_steward") >= 2)
            this.m.FoodAdditionalDays += 7;
        return ret;
    };
});

// Wight Captain Lv 4 replaced ranged skeleton night-penalty immunity with +10% cavalry charge mass;
// re-apply night penalty for ranged skeletons when Wight Captain >= 4 unless carrying pale_lantern,
// and keep background tooltip id=12 aligned without modifying pale_undead_background.nut.
S.Mod.hook("scripts/skills/backgrounds/pale_undead_background", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        if (this.m.PaleRanged && ret != null)
        {
            foreach (entry in ret)
            {
                if (entry != null && typeof entry == "table" && "id" in entry && entry.id == 12)
                {
                    entry.text = "夜间视野 −1、远程技能 −15%，为通常惩罚的一半。装备守夜人的骨灯时免除此惩罚。";
                    break;
                }
            }
        }
        return ret;
    };

    q.onUpdate = @(__original) function( _properties )
    {
        __original(_properties);
        local battle = ::PaleSovereign.Battle;
        if (this.m.PaleRanged && battle != null && battle.Night
            && !this.getContainer().hasSkill("effects.pale_lantern")
            && ::PaleSovereign.followerLevel("wight_captain") >= 4)
        {
            _properties.Vision -= 1;
            _properties.RangedSkillMult *= 0.85;
        }
    };
});

// Wire Embalmer Lv 6 Soul Furnace Reserve -25% into Mounts.Content armor/barding recipes after Late load.
S.Mod.queue([">mod_msu"], function()
{
    if (!("Mounts" in S) || S.Mounts == null || !("Content" in S.Mounts) || S.Mounts.Content == null)
        return;
    local MC = S.Mounts.Content;
    if ("getBardingDesecrateCost" in MC)
    {
        local origDesecrateCost = MC.getBardingDesecrateCost;
        MC.getBardingDesecrateCost = function()
        {
            local cost = origDesecrateCost.call(this);
            if (cost != null && "Reserve" in cost && cost.Reserve > 0 && "forgeReserveDiscounted" in S)
                cost.Reserve = S.forgeReserveDiscounted(cost.Reserve);
            return cost;
        };
    }
    if ("ForgeRecipes" in MC && "forgeReserveDiscounted" in S)
    {
        local syncArmorForgeReserve = function()
        {
            foreach (r in MC.ForgeRecipes)
            {
                if (r == null || !("Kind" in r) || r.Kind != "armor" || !("Reserve" in r))
                    continue;
                if (!("BaseReserve" in r))
                    r.BaseReserve <- r.Reserve;
                r.Reserve = S.forgeReserveDiscounted(r.BaseReserve);
            }
        };
        if ("isMountForgeJobAffordable" in MC)
        {
            local origAff = MC.isMountForgeJobAffordable;
            MC.isMountForgeJobAffordable = function( _key, _town = null )
            {
                syncArmorForgeReserve();
                return origAff.call(this, _key, _town);
            };
        }
        if ("payMountForgeUpfront" in MC)
        {
            local origPay = MC.payMountForgeUpfront;
            MC.payMountForgeUpfront = function( _town, _slot, _job, _extra )
            {
                syncArmorForgeReserve();
                return origPay.call(this, _town, _slot, _job, _extra);
            };
        }
        if ("forgeJobPanel" in S)
        {
            local origPanel = S.forgeJobPanel;
            S.forgeJobPanel = function( _event, _screen )
            {
                syncArmorForgeReserve();
                return origPanel.call(this, _event, _screen);
            };
        }
    }
}, ::Hooks.QueueBucket.AfterHooks);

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
