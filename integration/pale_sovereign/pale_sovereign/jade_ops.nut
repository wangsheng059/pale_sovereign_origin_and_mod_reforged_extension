local S = ::PaleSovereign;

// 1.7.0 古代魂玉的双路线用途：冠军「魂玉铭刻」「灵阶突破」；天灾「魂玉统领」「锁魂者破限」；炼化的虚弱期

// ---------------- 冠军：魂玉铭刻 ----------------
S.InscriptionOrder <- ["dread", "resonance", "pact", "edge"];
S.Inscriptions <- {
    dread = { Name = "玉骨威压", Desc = "勇士出棺或击杀敌人时，2 格内的非亡灵敌人做一次 −10 的士气检定（导师在 4 格内时 −15），失败者 2 回合内造成的伤害 −50%。" },
    resonance = { Name = "苍白共鸣", Desc = "勇士每回合第一次攻击【勇士猎物】时命中 +15、穿甲伤害比例 +15%，命中后返还 2 行动点。" },
    pact = { Name = "守墓死契", Desc = "勇士在导师 2 格内时，导师受到的生命伤害有 35% 转由勇士承受；每替导师分担一次，勇士获得 1 层护主之怒（伤害 +10%、近战技能 +5，最多 3 层，持续到战斗结束）。" },
    edge = { Name = "裂魂锋芒", Desc = "勇士攻击生命值不高于 50% 或带【勇士猎物】标记的目标时穿甲伤害比例 +15%；击杀敌人时恢复 15% 最大生命值，头、身护甲各修复 25 点。" }
};
S.inscriptionCap <- @() this.isAscended() ? 4 : 3;
S.inscriptionCount <- function( _pet )
{
    local n = 0;
    foreach (key in this.InscriptionOrder)
        if (this.petGet(_pet, "Inscribe." + key) != 0)
            ++n;
    return n;
};

// ---------------- 冠军：灵阶突破 ----------------
S.BreakCost <- { Marrow = 2, Shell = 3, MarrowLimit = 3 };
S.canBreakthrough <- @(_pet) this.isLich(_pet) || this.petGet(_pet, "Devours") >= 1;
S.canJadeShell <- @(_pet) this.petGet(_pet, "Devours") >= 2 || this.isAscended();

// One-time migration for legacy saves: V2 converts +20 HP -> +5 Stamina per stack, and cap-3 clamps stacks > MarrowLimit with jade refund.
S.migrateBreakthrough <- function( _pet )
{
    if (_pet == null || _pet.m.PaleID == 0)
        return;
    local marrow = this.petGet(_pet, "Breakthrough");
    local changed = false;
    if (this.petGet(_pet, "BreakthroughV2") == 0)
    {
        this.petSet(_pet, "BreakthroughV2", 1);
        if (marrow > 0)
        {
            _pet.m.Attributes.Hitpoints = ::Math.max(1, _pet.m.Attributes.Hitpoints - 20 * marrow);
            _pet.m.Attributes.Stamina += 5 * marrow;
            changed = true;
        }
    }
    if (marrow > this.BreakCost.MarrowLimit)
    {
        local excess = marrow - this.BreakCost.MarrowLimit;
        this.petSet(_pet, "Breakthrough", this.BreakCost.MarrowLimit);
        _pet.m.Attributes.Stamina = ::Math.max(20, _pet.m.Attributes.Stamina - 5 * excess);
        if ("pendingItem" in this)
        {
            try { this.pendingItem("misc/pale_jade_item", this.BreakCost.Marrow * excess); } catch (e) {}
        }
        changed = true;
    }
    if (changed)
        _pet.updateCompanion();
};

S.jadeChampionPanel <- function( _event, _screen )
{
    local pet = this.mainPet();
    if (pet == null)
        return this.craftPage(_screen, "为勇士铭刻古代魂玉、突破灵阶。", "先把勇士的棺椁装进导师的饰品栏。");
    this.migrateBreakthrough(pet);
    local cut = this.inscriptionCount(pet), cap = this.inscriptionCap(), marrow = this.petGet(pet, "Breakthrough"), limit = this.BreakCost.MarrowLimit, shell = this.petGet(pet, "JadeShell") != 0;
    this.craftPage(_screen, pet.m.Name + "：铭刻 " + cut + " / " + cap + "，玉髓重铸 " + marrow + " / " + limit + "，不朽玉壳" + (shell ? "已成" : "未成") + "。");
    local ready = [{ text = "勇士晋升尸妖王或吞魂 1 次", short = "勇士未突破", ok = this.canBreakthrough(pet) }];
    foreach (key in this.InscriptionOrder)
    {
        local inscription = key, def = this.Inscriptions[key], done = this.petGet(pet, "Inscribe." + key) != 0;
        this.craftRow(_screen, { verb = "铭刻", name = def.Name, icon = "skills/pale_inscription_status.png", sub = "魂玉铭刻", kind = "魂玉铭刻 · " + cut + " / " + cap, traits = [{ name = "", desc = def.Desc, bad = false }], cost = this.craftCost(0, 0, 1),
            need = done ? [] : [{ text = "空余铭刻位", short = "铭刻已满", ok = cut < cap }], state = done ? "已铭刻" : "", off = done ? "已经铭刻" : "" }, function()
        {
            if (S.inscriptionCount(pet) >= S.inscriptionCap() || !S.removeMaterial("jade"))
                return null;
            S.petSet(pet, "Inscribe." + inscription, 1);
            return "你用骨针把魂玉的碎屑一点点刻进勇士的颅骨。碧光沿着刻痕亮了一夜才慢慢沉下去。\n\n（" + pet.m.Name + " 获得铭刻【" + S.Inscriptions[inscription].Name + "】）";
        });
    }
    this.craftRow(_screen, { verb = "重铸", name = "玉髓重铸", icon = "skills/pale_jade_undying_status.png", sub = "灵阶一阶 · " + marrow + " / " + limit, kind = "灵阶一阶 · 已重铸 " + marrow + " / " + limit + " 次", traits = [this.craftTrait("每次重铸：行动点 +1，疲劳值上限 +5")],
        cost = this.craftCost(0, 0, this.BreakCost.Marrow), need = ready, state = marrow >= limit ? "已满" : "", off = marrow >= limit ? "重铸次数已满" : "" }, function()
    {
        if (S.petGet(pet, "Breakthrough") >= S.BreakCost.MarrowLimit || S.countItems("misc.pale_jade") < S.BreakCost.Marrow)
            return null;
        for (local i = 0; i < S.BreakCost.Marrow; ++i)
            S.removeMaterial("jade");
        S.migrateBreakthrough(pet);
        S.petSet(pet, "BreakthroughV2", 1);
        S.petSet(pet, "Breakthrough", S.petGet(pet, "Breakthrough") + 1);
        pet.m.Attributes.Stamina += 5;
        pet.updateCompanion();
        return "两枚古代魂玉在铁钵里熔成碧色的浆，顺着骨缝灌进勇士的髓腔。它的骨头发出一阵低沉的鸣响。\n\n（永久行动点 +1、疲劳值上限 +5，已重铸 " + S.petGet(pet, "Breakthrough") + " / " + S.BreakCost.MarrowLimit + " 次）";
    });
    this.craftRow(_screen, { verb = "结壳", name = "不朽玉壳", icon = "skills/pale_jade_shell_status.png", sub = "灵阶二阶", kind = "灵阶二阶", traits = [this.craftTrait("免死：每场首次受到致命伤害时，生命锁定为 20%，清除眩晕、定身与流血"), this.craftTrait("玉壳：触发后 1 回合内受到的伤害 −50%")],
        cost = this.craftCost(0, 0, this.BreakCost.Shell), need = [ready[0], { text = "吞魂 2 次或导师飞升", short = "吞魂不足", ok = this.canJadeShell(pet) }], state = shell ? "已成" : "", off = shell ? "玉壳已成" : "" }, function()
    {
        if (S.countItems("misc.pale_jade") < S.BreakCost.Shell)
            return null;
        for (local i = 0; i < S.BreakCost.Shell; ++i)
            S.removeMaterial("jade");
        S.petSet(pet, "JadeShell", 1);
        return "魂玉碾成的碧粉在勇士的骨架外结了一层薄壳，摸上去像冷玉。\n\n（" + pet.m.Name + " 获得【不朽玉壳】）";
    });
};

// 放出冠军时挂上铭刻与突破效果
S.applyJadePet <- function( _pet, _entity )
{
    this.migrateBreakthrough(_pet);
    local skills = _entity.getSkills();
    local keys = this.InscriptionOrder.filter(@(_, key) S.petGet(_pet, "Inscribe." + key) != 0);
    if (keys.len() > 0 && !skills.hasSkill("effects.pale_inscription"))
    {
        local effect = ::new(this.SkillDir + "effects/pale_inscription_effect");
        effect.setKeys(keys);
        skills.add(effect);
        if (keys.find("pact") != null)
        {
            local chief = this.chief();
            if (chief != null && chief.isPlacedOnMap())
            {
                local pact = chief.getSkills().getSkillByID("effects.pale_grave_pact");
                if (pact == null)
                {
                    pact = ::new(this.SkillDir + "effects/pale_grave_pact_effect");
                    chief.getSkills().add(pact);
                }
                pact.setChampion(_entity);
            }
        }
        if (keys.find("dread") != null)
            effect.terrify();
    }
    local marrow = ::Math.min(this.BreakCost.MarrowLimit, this.petGet(_pet, "Breakthrough"));
    if (marrow > 0 && !skills.hasSkill("effects.pale_breakthrough"))
    {
        local effect = ::new(this.SkillDir + "effects/pale_breakthrough_effect");
        effect.m.Stacks = marrow;
        skills.add(effect);
    }
    if (this.petGet(_pet, "JadeShell") != 0 && !skills.hasSkill("effects.pale_jade_shell"))
        skills.add(::new(this.SkillDir + "effects/pale_jade_shell_effect"));
};

local applyPetProgressJade = S.applyPetProgress;
S.applyPetProgress = function( _pet, _entity )
{
    applyPetProgressJade.call(this, _pet, _entity);
    if (_pet.m.PaleID != 0)
        this.applyJadePet(_pet, _entity);
};

// ---------------- 天灾：魂玉统领 ----------------
S.LeaderCost <- 2;
S.LeaderCrownCost <- 300;
S.LeaderLevel <- 7;
S.LeaderAuras <- [
    null,
    { Name = "执念共鸣", Desc = "2 格内的友方常驻亡灵共享统领的第 1 个正面亡灵专属特质；已拥有或互斥时改为伤害 +8%。" },
    { Name = "噬生回流", Desc = "2 格内的友方常驻亡灵与召唤物每击杀一名敌人，击杀者恢复 12 点生命值、统领恢复 8 点生命值；范围内常驻亡灵受到的死灵治疗 +25%。" },
    { Name = "死兆导引", Desc = "统领 3 格内被尸弹命中、或处于衰弱术 / 尸毒 / 岁月诅咒的敌人，受到友方亡灵的伤害 +15%，受到尸爆的伤害 +25%。" }
];
S.leaderCap <- @() this.isAscended() ? 5 : 3;
S.leaderAura <- function( _bro )
{
    return _bro.getFlags().has("PaleLeader") ? _bro.getFlags().getAsInt("PaleLeader") : 0;
};
S.leaders <- @() this.undead().filter(@(_, bro) S.leaderAura(bro) > 0);

S.migrateLegacyLeader <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro) || !this.isUndead(_bro))
        return;
    if (this.leaderAura(_bro) <= 0 || _bro.getFlags().has("PaleLeaderV2"))
        return;
    local props = _bro.getBaseProperties();
    foreach (key in this.Attributes)
    {
        if (key == "RangedDefense" && this.isGhost(_bro))
            continue;
        props[key] += 1;
    }
    props.Hitpoints += 10;
    _bro.getFlags().set("PaleLeaderV2", 1);
    _bro.getSkills().update();
    _bro.setHitpoints(::Math.min(_bro.getHitpointsMax(), _bro.getHitpoints() + 11));
};

S.leaderPanel <- function( _event, _screen )
{
    local count = this.leaders().len(), cap = this.leaderCap(), aura = [{ name = "统领", desc = "8 项属性各 +3，生命值再 +20", bad = false }, { name = "共通光环", desc = "2 格内友方常驻亡灵近战技能 +4、远程技能 +4、近战防御 +3，多名统领取一份", bad = false }];
    for (local i = 1; i < this.LeaderAuras.len(); ++i)
        aura.push({ name = this.LeaderAuras[i].Name, desc = this.LeaderAuras[i].Desc, bad = false });
    local units = this.undead().filter(@(_, bro) S.leaderAura(bro) == 0 && bro.getLevel() >= S.LeaderLevel && !S.isSoulbound(bro));
    this.craftPage(_screen, "册封 " + this.LeaderLevel + " 级以上的常驻亡灵或无根幽魂为统领，每名统领从三种光环里选一种。现有 " + count + " / " + cap + " 名。",
        units.len() + count == 0 ? "没有 " + this.LeaderLevel + " 级以上的常驻亡灵或无根幽魂。" : "");
    foreach (bro in this.leaders())
    {
        local leader = bro, name = this.LeaderAuras[this.leaderAura(leader)].Name;
        this.unitRow(_screen, leader, { verb = "切换光环", sub = "统领 · " + name, state = "已册封", traits = aura, cost = this.craftCost(0, 0, 1) }, function() { S.PickUnitID = leader.getID(); S.PickValue = "switch"; return "@x_leader_aura"; });
    }
    foreach (bro in units)
    {
        local target = bro;
        this.unitRow(_screen, target, { verb = "册封", traits = aura, cost = this.craftCost(0, this.LeaderCrownCost, this.LeaderCost), need = [{ text = "空余统领名额", short = "名额已满", ok = count < cap }] },
            function() { S.PickUnitID = target.getID(); S.PickValue = "crown"; return "@x_leader_aura"; });
    }
};

S.leaderAuraPanel <- function( _event, _screen )
{
    local bro = this.findUndeadByID(this.PickUnitID);
    if (bro == null)
    {
        this.craftPage(_screen, "选定统领的光环。", "人选已经不在了。");
        return;
    }
    local crown = this.PickValue == "crown";
    this.craftPage(_screen, "为 " + bro.getName() + " 选定一种光环。");
    for (local i = 1; i < this.LeaderAuras.len(); ++i)
    {
        local aura = i, active = !crown && this.leaderAura(bro) == i;
        this.craftRow(_screen, { verb = crown ? "册封" : "切换", name = this.LeaderAuras[i].Name, icon = "skills/pale_dead_command.png", sub = "统领光环", kind = "统领光环", traits = [{ name = "", desc = this.LeaderAuras[i].Desc, bad = false }],
            cost = this.craftCost(0, crown ? this.LeaderCrownCost : 0, crown ? this.LeaderCost : 1), state = active ? "使用中" : "", off = active ? "正在使用这种光环" : "" }, function()
        {
            local cost = crown ? S.LeaderCost : 1;
            if (S.countItems("misc.pale_jade") < cost || (crown && (::World.Assets.getMoney() < S.LeaderCrownCost || S.leaders().len() >= S.leaderCap() || S.leaderAura(bro) != 0)))
                return null;
            for (local n = 0; n < cost; ++n)
                S.removeMaterial("jade");
            if (crown)
            {
                ::World.Assets.addMoney(-S.LeaderCrownCost);
                local b = bro.getBaseProperties();
                foreach (key in S.Attributes)
                {
                    if (key == "RangedDefense" && S.isGhost(bro))
                        continue;
                    b[key] += 3;
                }
                b.Hitpoints += 20;
                bro.getFlags().set("PaleLeaderV2", 1);
                bro.getSkills().update();
                bro.setHitpoints(::Math.min(bro.getHitpointsMax(), bro.getHitpoints() + 23));
            }
            bro.getFlags().set("PaleLeader", aura);
            return (crown ? "两枚古代魂玉被嵌进 " + bro.getName() + " 的胸腔，它的魂火变成了碧色。\n\n（" + bro.getName() + " 成为魂玉统领，光环【" : "统领胸腔里的魂玉换了颜色。\n\n（光环改为【")
                + S.LeaderAuras[aura].Name + "】）";
        });
    }
};

// ---------------- 天灾：锁魂者破限 ----------------
S.limitBreaks <- function( _bro )
{
    return _bro.getFlags().has("PaleLimitBreak") ? _bro.getFlags().getAsInt("PaleLimitBreak") : 0;
};

S.limitPanel <- function( _event, _screen )
{
    local units = this.undead().filter(@(_, bro) S.isSoulbound(bro));
    this.craftPage(_screen, "用古代魂玉补上锁魂者缺掉的残魂，每名可破限两阶。", units.len() == 0 ? "战团里没有锁魂者。" : "");
    foreach (bro in units)
    {
        local unit = bro, stage = this.limitBreaks(unit);
        if (stage == 0)
            this.unitRow(_screen, unit, { verb = "补魂", sub = "一阶 · 补魂", cost = this.craftCost(0, 0, 1), traits = [{ name = "补魂", desc = "8 项属性各 +3，生命值再 +15，获得 1 个特技点", bad = false }] }, function()
            {
                if (S.limitBreaks(unit) != 0 || !S.removeMaterial("jade"))
                    return null;
                local props = unit.getBaseProperties();
                foreach (key in S.SoulboundStatKeys)
                    props[key] += 3;
                props.Hitpoints += 15;
                unit.m.PerkPoints += 1;
                unit.getFlags().set("PaleLimitBreak", 1);
                unit.getSkills().update();
                return "魂玉碎在锁魂者的胸骨上，缺掉的残魂一点点补了回来。\n\n（" + unit.getName() + " 完成补魂）";
            });
        else
            this.unitRow(_screen, unit, { verb = "玉魂不灭", sub = "二阶 · 玉魂不灭", cost = this.craftCost(0, 0, 2), need = stage > 1 ? [] : [{ text = "9 级", short = "需 9 级", ok = unit.getLevel() >= 9 }],
                state = stage > 1 ? "已破限" : "", off = stage > 1 ? "两阶破限都已完成" : "", traits = [{ name = "玉魂不灭", desc = "获得 1 个特技点；每场首次被击倒时，若导师在场，以 35% 生命值站起", bad = false },
                    { name = "配合镣铐", desc = "佩戴缚魂镣铐且其复起未用掉时，改为以 50% 生命值站起、恢复 25 疲劳，2 回合内受到的伤害 −50%", bad = false }] }, function()
            {
                if (S.limitBreaks(unit) != 1 || S.countItems("misc.pale_jade") < 2)
                    return null;
                S.removeMaterial("jade");
                S.removeMaterial("jade");
                unit.m.PerkPoints += 1;
                unit.getFlags().set("PaleLimitBreak", 2);
                unit.getSkills().update();
                return "两枚古代魂玉沉进锁魂者的颅腔，它眼里的魂火再也不会被一刀砍灭。\n\n（" + unit.getName() + " 获得【玉魂不灭】）";
            });
    }
};

S.addPage("x_jade_champion", "魂玉铭刻与灵阶突破", "jade_inscriptions", @(_event, _screen) S.jadeChampionPanel(_event, _screen));
S.addPage("x_leader", "魂玉统领", "jade_leader", @(_event, _screen) S.leaderPanel(_event, _screen));
S.addPage("x_leader_aura", "魂玉统领", "jade_leader", @(_event, _screen) S.leaderAuraPanel(_event, _screen), "@x_leader");
S.addPage("x_limit", "锁魂者破限", "jade_limit", @(_event, _screen) S.limitPanel(_event, _screen));

local campPanelJade = S.campPanel;
S.campPanel = function( _event, _screen )
{
    if (this.oath() == this.Oath.Champion && this.mainPet() != null)
        this.option(_screen, "魂玉铭刻与灵阶突破", @() "@x_jade_champion");
    if (this.oath() == this.Oath.Scourge && this.undead().len() > 0)
        this.option(_screen, "册封魂玉统领", function() { return "@x_leader"; });
    if (this.oath() == this.Oath.Scourge && this.undead().filter(@(_, bro) S.isSoulbound(bro)).len() > 0)
        this.option(_screen, "锁魂者破限", @() "@x_limit");
    return campPanelJade.call(this, _event, _screen);
};

// ---------------- 炼化：虚弱期 ----------------
S.isRefineWeak <- function()
{
    local now = ::World.getTime().Days + ::World.getTime().Hours / 24.0;
    return !this.isAscended() && ::World.Flags.getAsFloat("Pale.RefineWeakUntil") > now;
};

local canRefineJade = S.canRefine;
S.canRefine = function()
{
    return !this.isRefineWeak() && canRefineJade.call(this);
};

local refineJade = S.refineUndead;
S.refineUndead = function( _bro )
{
    local before = this.countItems("misc.pale_jade");
    local result = refineJade.call(this, _bro);
    if (this.countItems("misc.pale_jade") > before && !this.isAscended())
    {
        ::World.Flags.set("Pale.RefineWeakUntil", ::World.getTime().Days + ::World.getTime().Hours / 24.0 + 2.0);
        local chief = this.chief();
        if (chief != null)
            chief.getSkills().update();
        result += "\n\n（导师虚弱 2 天）";
    }
    return result;
};

// ---------------- 战斗：统领光环 ----------------
S.isLeaderActor <- function( _actor )
{
    return this.tierActorOnMap(_actor) && _actor.getSkills().hasSkill("effects.pale_jade_leader");
};

S.fieldLeaders <- function( _aura )
{
    local ret = [];
    foreach (bro in ::World.getPlayerRoster().getAll())
        if (this.isLeaderActor(bro) && this.leaderAura(bro) == _aura)
            ret.push(bro);
    return ret;
};

S.nearLeader <- function( _actor, _aura, _range )
{
    if (!this.tierActorOnMap(_actor))
        return null;
    foreach (leader in this.fieldLeaders(_aura))
        if (leader.getID() != _actor.getID() && leader.getTile().getDistanceTo(_actor.getTile()) <= _range)
            return leader;
    return null;
};

S.nearAnyLeader <- function( _actor, _range )
{
    if (!this.tierActorOnMap(_actor))
        return null;
    foreach (leader in ::World.getPlayerRoster().getAll())
        if (this.isLeaderActor(leader) && leader.getID() != _actor.getID() && leader.getTile().getDistanceTo(_actor.getTile()) <= _range)
            return leader;
    return null;
};

S.firstPositivePaleTrait <- function( _bro )
{
    foreach (trait in _bro.getSkills().query(::Const.SkillType.Trait))
    {
        local id = trait.getID();
        if (id.find("trait.pale_") == 0 && !this.isNegativeUndeadTrait(id) && !("PaleShared" in trait.m))
            return trait;
    }
    return null;
};

S.refreshLeaderAuras <- function()
{
    if (this.Battle == null || !::Tactical.isActive())
        return;
    local anyLeader = false;
    foreach (bro in ::World.getPlayerRoster().getAll())
        if (this.isLeaderActor(bro))
            anyLeader = true;
    if (!anyLeader && !("HadLeaders" in this.Battle))
    {
        if ("refreshScourgeFormation" in this)
            this.refreshScourgeFormation();
        return;
    }
    this.Battle.HadLeaders <- true;
    foreach (faction in ::Tactical.Entities.getAllInstances())
    {
        foreach (actor in faction)
        {
            if (!this.tierActorOnMap(actor))
                continue;
            local skills = actor.getSkills();
            if (this.isFriendlyUndead(actor) && this.isUndead(actor))
            {
                // Shared non-stacking 2-tile base aura from any Jade Leader.
                local baseLeader = this.nearAnyLeader(actor, 2);
                local baseAura = skills.getSkillByID("effects.pale_jade_leader_aura");
                if (baseLeader != null && baseAura == null)
                    skills.add(::new(this.SkillDir + "effects/pale_jade_leader_aura_effect"));
                else if (baseLeader == null && baseAura != null)
                    baseAura.removeSelf();

                // 执念共鸣
                local leader = this.nearLeader(actor, 1, 2);
                local shared = skills.getSkillsByFunction(@(skill) "PaleShared" in skill.m);
                local trait = leader == null ? null : this.firstPositivePaleTrait(leader);
                local wantID = trait == null ? null : trait.getID();
                foreach (skill in shared)
                    if (skill.getID() != wantID && skill.getID() != "effects.pale_leader_echo")
                        skill.removeSelf();
                local echo = skills.getSkillByID("effects.pale_leader_echo");
                local needEcho = false;
                if (trait != null)
                {
                    local owned = skills.getSkillByID(wantID);
                    local blocked = false;
                    foreach (other in skills.query(::Const.SkillType.Trait))
                        if (this.traitExcludes(other, wantID) || this.traitExcludes(trait, other.getID()))
                            blocked = true;
                    if (owned == null && !blocked)
                    {
                        try
                        {
                            local copy = ::new(::IO.scriptFilenameByHash(trait.ClassNameHash));
                            copy.m.PaleShared <- true;
                            copy.m.IsSerialized = false;
                            skills.add(copy);
                        }
                        catch (e)
                        {
                            needEcho = true;
                        }
                    }
                    else if (owned == null || !("PaleShared" in owned.m))
                        needEcho = true;
                }
                if (needEcho && echo == null)
                {
                    skills.add(::new(this.SkillDir + "effects/pale_leader_echo_effect"));
                }
                else if (!needEcho && echo != null)
                    echo.removeSelf();
            }
            else
            {
                local chief = this.chief();
                if (chief == null || actor.isAlliedWith(chief))
                    continue;
                // 死兆导引
                local doomed = this.nearLeader(actor, 3, 3) != null && (skills.hasSkill("effects.pale_shot_mark") || skills.hasSkill("effects.pale_weaken")
                    || skills.hasSkill("effects.pale_corpse_poison") || skills.hasSkill("effects.bgp_curse_of_ages"));
                local mark = skills.getSkillByID("effects.pale_doom_mark");
                if (doomed && mark == null)
                    skills.add(::new(this.SkillDir + "effects/pale_doom_mark_effect"));
                else if (!doomed && mark != null)
                    mark.removeSelf();
            }
        }
    }
    if ("refreshScourgeFormation" in this)
        this.refreshScourgeFormation();
};

S.clearLeaderShares <- function()
{
    foreach (bro in ::World.getPlayerRoster().getAll())
    {
        local skills = bro.getSkills();
        foreach (skill in skills.getSkillsByFunction(@(skill) "PaleShared" in skill.m))
            skill.removeSelf();
        skills.collectGarbage();
        skills.removeByID("effects.pale_leader_echo");
        skills.removeByID("effects.pale_jade_leader_aura");
    }
};

S.Mod.hook("scripts/skills/skill_container", function(q)
{
    q.onCombatStarted = @(__original) function()
    {
        local actor = this.getActor();
        if (S.Battle != null && S.isUndead(actor) && S.leaderAura(actor) > 0 && !this.hasSkill("effects.pale_jade_leader"))
            this.add(::new(S.SkillDir + "effects/pale_jade_leader_effect"));
        if (S.Battle != null && S.isUndead(actor) && S.limitBreaks(actor) >= 2 && !this.hasSkill("effects.pale_jade_undying"))
            this.add(::new(S.SkillDir + "effects/pale_jade_undying_effect"));
        __original();
    };
    q.onMovementFinished = @(__original) function()
    {
        __original();
        S.refreshLeaderAuras();
    };
    q.onTurnStart = @(__original) function()
    {
        __original();
        S.refreshLeaderAuras();
    };
});

// 噬生回流：击杀者与统领回血；死兆导引与尸弹标记
S.KillHooks <- [];
S.onPaleKill <- function( _killer, _victim )
{
    if (_killer == null || ::MSU.isNull(_killer) || !_killer.isAlive() || !this.isFriendlyUndead(_killer))
        return;
    local leader = this.nearLeader(_killer, 2, 2);
    if (leader == null && this.leaderAura(_killer) == 2 && this.isLeaderActor(_killer))
        leader = _killer;
    if (leader == null)
        return;
    _killer.setHitpoints(::Math.min(_killer.getHitpointsMax(), _killer.getHitpoints() + 12));
    leader.setHitpoints(::Math.min(leader.getHitpointsMax(), leader.getHitpoints() + 8));
    this.playActorArt("leader_echo", _killer, 26, 0.95);
    _killer.setDirty(true);
    leader.setDirty(true);
};
S.KillHooks.push(S.onPaleKill);

S.Mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.kill = @(__original) function( _killer = null, _skill = null, _fatality = ::Const.FatalityType.None, _silent = false )
    {
        // Do not gate on !isDying(): actor.onDamageReceived sets IsDying = true before calling kill().
        local wasAlive = S.Battle != null && this.isAlive() && this.isPlacedOnMap();
        local result = __original(_killer, _skill, _fatality, _silent);
        if (wasAlive && !this.isAlive())
            foreach (hook in S.KillHooks)
            {
                try { hook.call(S, _killer, this); } catch (e) { ::logError("[PaleSovereign] kill hook: " + e); }
            }
        return result;
    };
});

S.preventPaleDeath <- function( _actor )
{
    local skills = _actor.getSkills();
    local shell = skills.getSkillByID("effects.pale_jade_shell");
    if (shell != null && !shell.m.Spent)
    {
        shell.m.Spent = true;
        _actor.setHitpoints(::Math.max(1, ::Math.floor(_actor.getHitpointsMax() * 0.2)));
        local cleanse = ["effects.stunned", "effects.rooted", "effects.net", "effects.bleeding"];
        foreach (skill in skills.getSkillsByFunction(@(sk) cleanse.find(sk.getID()) != null))
            skill.removeSelf();
        skills.collectGarbage();
        skills.add(::new(this.SkillDir + "effects/pale_jade_guard_effect"));
        skills.update();
        _actor.setDirty(true);
        ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_actor) + " 的玉壳碎了，替它挡下了致命一击。");
        return true;
    }
    local undying = skills.getSkillByID("effects.pale_jade_undying");
    local chief = this.chief();
    if (undying != null && !undying.m.Spent && chief != null && chief.isAlive() && chief.isPlacedOnMap())
    {
        undying.m.Spent = true;
        this.playActorArt("jade_undying", _actor, 25, 1.10);
        local shackle = skills.getSkillByID("effects.pale_shackle");
        local merged = shackle != null && !shackle.m.Spent;
        if (merged)
            shackle.m.Spent = true;
        _actor.setHitpoints(::Math.max(1, ::Math.floor(_actor.getHitpointsMax() * (merged ? 0.5 : 0.35))));
        try { skills.removeByType(::Const.SkillType.DamageOverTime); } catch (e) {}
        if (merged)
        {
            _actor.setFatigue(::Math.max(0, _actor.getFatigue() - 25));
            local guard = ::new(this.SkillDir + "effects/pale_jade_guard_effect");
            guard.m.Turns = 2;
            skills.add(guard);
        }
        skills.update();
        _actor.setDirty(true);
        ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_actor) + " 眼里的魂火没有熄灭，它又站了起来。");
        return true;
    }
    return false;
};

// Run pale_jade_shell / pale_jade_undying (with shackle merge) before standalone pale_shackle in MV_onBeforeDeathConfirmed.
local tryPaleCheatDeathBase = S.tryPaleCheatDeath;
S.tryPaleCheatDeath = function( _actor )
{
    if (this.preventPaleDeath(_actor))
        return true;
    return tryPaleCheatDeathBase.call(this, _actor);
};

// 噬生回流：范围内常驻亡灵受到的死灵治疗 +25%
local bgpHealLeader = ::BGP.heal;
::BGP.heal = function( _a, _amount )
{
    try
    {
        if (_amount > 0 && S.Battle != null && S.isUndead(_a) && S.nearLeader(_a, 2, 2) != null)
            _amount = ::Math.floor(_amount * 1.25);
    }
    catch (e)
    {
    }
    return bgpHealLeader(_a, _amount);
};

// 尸弹命中留下 2 回合标记（死兆导引用）
S.Mod.hook("scripts/skills/actives/pale_corpse_shot", function(q)
{
    q.onTargetHit = @(__original) function( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        __original(_skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor);
        if (_skill == this && _targetEntity != null && !::MSU.isNull(_targetEntity) && _targetEntity.isAlive())
        {
            local mark = _targetEntity.getSkills().getSkillByID("effects.pale_shot_mark");
            if (mark == null)
                _targetEntity.getSkills().add(::new(S.SkillDir + "effects/pale_shot_mark_effect"));
            else
                mark.m.Turns = 2;
        }
    };
});

S.Mod.hook("scripts/states/world_state", function(q)
{
    q.onCombatFinished = @(__original) function()
    {
        if (S.isActive())
        {
            try { S.clearLeaderShares(); } catch (e) { ::logError("[PaleSovereign] clear leader shares: " + e); }
        }
        return __original();
    };
});
