local S = ::PaleSovereign;

// 1.6.33 常驻行尸 / 骷髅的大地图随机事件（与原版随机事件同池）。正文来自《资源重做与常驻亡灵事件设计案》第七节。

// ---------------- 共用判定 ----------------

S.uevtUnits <- function( _skeleton )
{
    return this.undead().filter(function( _, bro )
    {
        if (!bro.isAlive() || bro.getFlags().has("PaleSoulbound"))
            return false;
        local background = S.getUndeadBackground(bro);
        return background != null && !background.m.PaleGhost && background.m.PaleSkeleton == _skeleton;
    });
};

S.uevtMeleeSkeletons <- function()
{
    return this.uevtUnits(true).filter(@(_, bro) !S.isArcher(bro));
};

S.uevtArchers <- function()
{
    return this.uevtUnits(true).filter(@(_, bro) S.isArcher(bro));
};

S.uevtSoulbounds <- function( _classes = null )
{
    return this.undead().filter(function( _, bro )
    {
        if (!bro.isAlive() || !bro.getFlags().has("PaleSoulbound"))
            return false;
        if (_classes == null)
            return true;
        local cls = bro.getFlags().get("PaleSoulbound");
        return typeof cls == "string" && _classes.find(cls) != null;
    });
};

S.uevtJoin <- function( _a, _b )
{
    local out = clone _a;
    foreach (item in _b)
        if (out.find(item) == null)
            out.push(item);
    return out;
};

S.uevtHasOrigin <- function( _bro, _indices )
{
    if (_bro == null || ::MSU.isNull(_bro) || _indices == null || _indices.len() == 0)
        return false;
    local flags = _bro.getFlags();
    if (flags.has("PaleFormerLiving") || !flags.has("PaleLoreOrigin"))
        return false;
    return _indices.find(flags.getAsInt("PaleLoreOrigin")) != null;
};

S.uevtWeightLinked <- function( _event, _units, _base, _traitIds, _traitMult, _originIndices = null, _originMult = 1.5 )
{
    _event.m.Candidates = _units;
    if (_units.len() == 0)
        return 0;
    if (_traitIds != null && _traitIds.len() > 0)
    {
        local byTrait = _units.filter(@(_, bro) S.uevtHasAny(bro, _traitIds));
        if (byTrait.len() > 0)
        {
            _event.m.Candidates = byTrait;
            return _base * _traitMult;
        }
    }
    if (_originIndices != null && _originIndices.len() > 0)
    {
        local byOrigin = _units.filter(@(_, bro) S.uevtHasOrigin(bro, _originIndices));
        if (byOrigin.len() > 0)
        {
            _event.m.Candidates = byOrigin;
            return _base * _originMult;
        }
    }
    return _base;
};

S.uevtGhosts <- function()
{
    return this.undead().filter(function( _, bro )
    {
        if (!bro.isAlive() || bro.getFlags().has("PaleSoulbound"))
            return false;
        local background = S.getUndeadBackground(bro);
        return background != null && background.m.PaleGhost;
    });
};

S.uevtCount <- function( _bro, _key )
{
    local flag = "PaleEvt." + _key;
    return _bro.getFlags().has(flag) ? _bro.getFlags().getAsInt(flag) : 0;
};

S.uevtMark <- function( _bro, _key )
{
    _bro.getFlags().set("PaleEvt." + _key, this.uevtCount(_bro, _key) + 1);
};

S.uevtHasAny <- function( _bro, _ids )
{
    foreach (id in _ids)
        if (_bro.getSkills().hasSkill(id))
            return true;
    return false;
};

// 候选人里任一带有指定特质时权重乘以 _mult
S.uevtWeight <- function( _event, _units, _base, _ids, _mult )
{
    _event.m.Candidates = _units;
    if (_units.len() == 0)
        return 0;
    if (_ids != null)
    {
        local weighted = _units.filter(@(_, bro) S.uevtHasAny(bro, _ids));
        if (weighted.len() > 0)
        {
            _event.m.Candidates = weighted;
            return _base * _mult;
        }
    }
    return _base;
};

S.uevtLiving <- function( _prefer = false )
{
    local living = this.humans().filter(@(_, bro) !S.isChief(bro));
    if (living.len() == 0)
        return null;
    if (_prefer)
    {
        local others = living.filter(@(_, bro) bro.getBackground().getID() != "background.graverobber");
        if (others.len() > 0)
            living = others;
    }
    return ::MSU.Array.rand(living);
};

S.uevtNight <- @() !::World.getTime().IsDaytime;
S.uevtSinceVictory <- @() this.get("LastVictoryHour") == 0 ? 99999 : this.worldHours() - this.get("LastVictoryHour");
S.uevtFood <- @() ::World.Assets.getFood();

// ---------------- 共用结果 ----------------

S.AttributeIcons <- { Hitpoints = "health", Stamina = "fatigue", Bravery = "bravery", Initiative = "initiative",
    MeleeSkill = "melee_skill", RangedSkill = "ranged_skill", MeleeDefense = "melee_defense", RangedDefense = "ranged_defense" };

S.uevtStat <- function( _event, _bro, _key, _value )
{
    _bro.getBaseProperties()[_key] += _value;
    _bro.getSkills().update();
    local color = _value >= 0 ? ::Const.UI.Color.PositiveEventValue : ::Const.UI.Color.NegativeEventValue;
    _event.m.Effects.push({ id = 16, icon = "ui/icons/" + this.AttributeIcons[_key] + ".png",
        text = _bro.getName() + " " + this.AttributeNames[_key] + " [color=" + color + "]" + (_value >= 0 ? "+" : "") + _value + "[/color]" });
};

S.uevtTraitScript <- @(_key) _key.find("ghost_") == 0
    ? ("scripts/skills/traits/pale_" + _key + "_trait")
    : ("scripts/skills/traits/pale_undead_" + _key + "_trait");

// 加一个亡灵专属特质；已有或与现有特质冲突时返回 false
S.uevtGiveTrait <- function( _event, _bro, _key )
{
    local trait = ::new(this.uevtTraitScript(_key));
    local skills = _bro.getSkills();
    if (skills.hasSkill(trait.getID()))
        return false;
    foreach (other in skills.query(::Const.SkillType.Trait))
        if (this.traitExcludes(other, trait.getID()) || this.traitExcludes(trait, other.getID()))
            return false;
    skills.add(trait);
    skills.update();
    _event.m.Effects.push({ id = 10, icon = trait.getIcon(), text = _bro.getName() + " 获得了【" + trait.getName() + "】" });
    return true;
};

// 从 _ids 里随机移除一个已有的特质，返回是否移除
S.uevtRemoveOne <- function( _event, _bro, _ids )
{
    local owned = _ids.filter(@(_, id) _bro.getSkills().hasSkill(id));
    if (owned.len() == 0)
        return false;
    local trait = _bro.getSkills().getSkillByID(::MSU.Array.rand(owned));
    _event.m.Effects.push({ id = 10, icon = trait.getIcon(), text = _bro.getName() + " 失去了【" + trait.getName() + "】" });
    _bro.getSkills().removeByID(trait.getID());
    _bro.getSkills().collectGarbage();
    _bro.getSkills().update();
    return true;
};

S.uevtXP <- function( _event, _bro, _amount )
{
    _bro.addXP(_amount, false);
    _bro.updateLevel();
    _event.m.Effects.push({ id = 16, icon = "ui/icons/xp_received.png",
        text = _bro.getName() + " 获得 [color=" + ::Const.UI.Color.PositiveEventValue + "]" + _amount + "[/color] 经验" });
};

S.uevtHurt <- function( _event, _bro, _pct )
{
    local loss = ::Math.max(1, ::Math.floor(_bro.getHitpoints() * _pct));
    _bro.setHitpoints(::Math.max(1, _bro.getHitpoints() - loss));
    _event.m.Effects.push({ id = 16, icon = "ui/icons/days_wounded.png",
        text = _bro.getName() + " 损失 [color=" + ::Const.UI.Color.NegativeEventValue + "]" + loss + "[/color] 点生命" });
};

S.uevtMood <- function( _event, _bro, _good, _reason )
{
    if (_bro == null || ::MSU.isNull(_bro) || this.isUndead(_bro) || this.isChief(_bro))
        return;
    if (_good)
        _bro.improveMood(1.0, _reason);
    else if (!this.undeadMood(_bro, 1.0, _reason))
        return;
    _event.m.Effects.push({ id = 10, icon = ::Const.MoodStateIcon[_bro.getMoodState()],
        text = _bro.getName() + ::Const.MoodStateEvent[_bro.getMoodState()] });
};

S.uevtMoodAll <- function( _event, _good, _reason )
{
    foreach (bro in this.humans())
        this.uevtMood(_event, bro, _good, _reason);
};

S.uevtAsset <- function( _event, _kind, _amount )
{
    local assets = ::World.Assets;
    local icon = "", label = "";
    switch (_kind)
    {
        case "money": assets.addMoney(_amount); icon = "asset_money"; label = "克朗"; break;
        case "tools": assets.addArmorParts(_amount); icon = "asset_supplies"; label = "工具"; break;
        case "ammo": assets.addAmmo(_amount); icon = "asset_ammo"; label = "弹药"; break;
        case "reserve":
            local before = this.get("Reserve");
            this.changeReserve(_amount);
            _amount = this.get("Reserve") - before;
            icon = "pale_camp"; label = "防腐尸骸";
            break;
    }
    if (_amount == 0)
        return;
    local color = _amount > 0 ? ::Const.UI.Color.PositiveEventValue : ::Const.UI.Color.NegativeEventValue;
    _event.m.Effects.push({ id = 10, icon = "ui/icons/" + icon + ".png",
        text = (_amount > 0 ? "获得 " : "失去 ") + "[color=" + color + "]" + ::Math.abs(_amount) + "[/color] " + label });
};

S.uevtTakeFood <- function( _event, _amount )
{
    local left = _amount;
    local stash = ::World.Assets.getStash();
    foreach (item in clone stash.getItems())
    {
        if (left <= 0)
            break;
        if (item == null || !item.isItemType(::Const.Items.ItemType.Food))
            continue;
        local amount = item.getAmount();
        local take = ::Math.min(amount, left);
        left -= take;
        if (take >= amount)
            stash.remove(item);
        else
            item.setAmount(amount - take);
    }
    try { ::World.Assets.updateFood(); } catch (e) {}
    _event.m.Effects.push({ id = 10, icon = "ui/icons/asset_food.png",
        text = "失去 [color=" + ::Const.UI.Color.NegativeEventValue + "]" + (_amount - left) + "[/color] 食物" });
};

S.uevtItem <- function( _event, _script )
{
    local item = ::new("scripts/items/" + _script);
    local stash = ::World.Assets.getStash();
    if (stash.hasEmptySlot())
    {
        stash.add(item);
        _event.m.Effects.push({ id = 10, icon = "ui/items/" + item.getIcon(), text = "获得 " + item.getName() });
    }
    else
    {
        this.pendingItem(_script);
        _event.m.Effects.push({ id = 10, icon = "ui/items/" + item.getIcon(), text = "仓库已满，" + item.getName() + " 将在腾出空位后自动入库" });
    }
};

S.uevtConsumeItem <- function( _event, _id )
{
    local stash = ::World.Assets.getStash();
    foreach (item in stash.getItems())
    {
        if (item != null && item.getID() == _id)
        {
            local icon = "ui/items/" + item.getIcon();
            local name = item.getName();
            stash.remove(item);
            _event.m.Effects.push({ id = 10, icon = icon,
                text = "失去 [color=" + ::Const.UI.Color.NegativeEventValue + "]1[/color] " + name });
            return true;
        }
    }
    return false;
};

S.uevtRelation <- function( _event, _town, _change, _reason )
{
    if (_town == null)
        return;
    try
    {
        ::World.FactionManager.getFaction(_town.getFaction()).addPlayerRelation(_change, _reason);
        _event.m.Effects.push({ id = 10, icon = "ui/icons/relations.png",
            text = _town.getName() + " 的关系 " + (_change >= 0 ? "改善" : "恶化") });
    }
    catch (e)
    {
    }
};

S.isArcher <- function( _bro )
{
    local background = this.getUndeadBackground(_bro);
    return background != null && background.m.PaleRanged;
};

// ---------------- 八个事件 ----------------

S.UndeadEvents <- {};

S.UndeadEvents.zombie_rain_bloat <- {
    Title = "雨季的发胀", Image = "undead_rain_bloat", Cooldown = 5,
    Text = "连续几日的阴湿水汽像针一样扎进了骨缝里。行军停歇时，一股甜腻得令人反胃的酸腐味顺着风飘进营地，几名活人弟兄捂着口鼻骂骂咧咧地退到了上风口。你拎着骨杖走过去，只见%zombie%正僵立在泥泞里，原本靠粗盐和松脂绷紧的皮囊如今吸饱了湿气，肿得像一头在河底泡了半个月的死猪。\n\n它皮下的暗绿汁液正顺着旧缝线往外渗，肩窝和肘弯鼓起一个个透亮的水泡，随着僵硬的动作微微发颤。一群绿头苍蝇绕着它的下巴打转，一只肥硕的蛆虫甚至从它眼角慢吞吞地爬了出来。%zombie%对此毫无察觉，听见你的脚步声，便咔哒一声转过头，浑浊的眼珠直勾勾地等着号令。\n\n几名活人已经开始在树丛边干呕。再放任这身腐肉泡下去，不等上战场，它的胳膊怕是自己就得烂断在泥潭里。你掂了掂手里的工具袋，盘算着该拿这具发胀的尸体怎么办。",
    Score = function( _event )
    {
        local t = ::World.State.getPlayer().getTile().Type, T = ::Const.World.TerrainType;
        if ([T.Swamp, T.Forest, T.LeaveForest, T.AutumnForest, T.SnowyForest].find(t) == null)
            return 0;
        local units = S.uevtUnits(false).filter(@(_, bro) S.uevtCount(bro, "rain_bloat") < 2);
        return S.uevtWeightLinked(_event, units, 8, ["trait.pale_putrid", "trait.pale_maggot_ridden", "trait.pale_zombie_seeping_ichor"], 2.5, [3, 7, 17], 1.4);
    },
    Options = [
        {
            Text = "刮去腐肉，重新敷盐填料。（2 点防腐尸骸、100 克朗）",
            Usable = @(_event) S.get("Reserve") >= 2 && ::World.Assets.getMoney() >= 100,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "rain_bloat");
                S.uevtAsset(_event, "reserve", -2);
                S.uevtAsset(_event, "money", -100);
                if (!S.uevtRemoveOne(_event, bro, ["trait.pale_putrid", "trait.pale_maggot_ridden", "trait.pale_zombie_seeping_ichor"]))
                {
                    S.uevtStat(_event, bro, "Hitpoints", 5);
                    if (::Math.rand(1, 100) <= 60)
                    {
                        local keys = ["salted", "embalmed"];
                        if (::Math.rand(0, 1) == 1) keys.reverse();
                        if (!S.uevtGiveTrait(_event, bro, keys[0]))
                            S.uevtGiveTrait(_event, bro, keys[1]);
                    }
                }
                return "你割开泡烂的皮肉，挤出黑水，用新备的尸骸碎片与粗盐重新填实缝合。天亮时恶臭散了大半，%zombie%的躯壳比发胀前更加紧实。";
            }
        },
        {
            Text = "戳破水泡，让毒汁浸透表皮。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "rain_bloat");
                S.uevtHurt(_event, bro, 0.25);
                S.uevtMoodAll(_event, false, "受不了行尸的尸毒恶臭");
                if (!S.uevtGiveTrait(_event, bro, "toxic_flesh"))
                {
                    if (::Math.rand(1, 100) <= 45 && S.uevtGiveTrait(_event, bro, "zombie_charred_crust"))
                    {
                    }
                    else
                    {
                        S.uevtStat(_event, bro, "MeleeDefense", 2);
                        S.uevtStat(_event, bro, "Hitpoints", 2);
                    }
                }
                return "你拿短刀逐一划破水泡，暗绿色的尸毒瞬间糊满了它的双臂与胸口。营地里骂声一片，可但凡活人敢靠近它半步，光闻那股毒气就得腿软。";
            }
        },
        {
            Text = "拴在尸车尾通风晾着。",
            Apply = function( _event )
            {
                S.uevtMark(_event.m.Target, "rain_bloat");
                S.uevtXP(_event, _event.m.Target, 200);
                return "你懒得大费周章，命人把%zombie%牵去队尾吹风。活人总算不用再边走边吐，它自己晃荡着走了一整天，皮囊也慢慢瘪了回去。";
            }
        }
    ]
};

S.UndeadEvents.zombie_endless_hunger <- {
    Title = "无底的空腹", Image = "undead_endless_hunger", Cooldown = 10, Living = true, LivingPrefer = false,
    Text = "后半夜的营火刚塌成一堆暗红的炭灰，值夜的%living%便提着火把冲进帐篷，脸色白得像刚咽气。他压低声音说粮车那边有动静，既不像耗子，也不像偷粮的野狗。你抓起骨杖跟着过去，刚绕过驴车，便听见一阵令人牙酸的湿滑咀嚼声。\n\n火光一晃，%zombie%正跪在掀翻的麻袋堆里，双手死死抓着半条风干肉和发硬的黑面包，不管不顾地往嘴里猛塞。它早就没了胃袋，嚼得稀烂的肉渣和面团顺着咽喉滑进胸腔，又从腹部一道没缝严实的旧裂口扑簌簌掉回泥地里。可它浑然不觉，低下头又用发青的手指把沾泥的碎块捏起来，继续往嘴里填。\n\n死灵术能攥住尸体的筋骨，却未必抹得净临死前的执念——它生前多半是活活饿毙在路沟里的。%living%握紧腰间的短剑，低声问要不要给它来上一记狠的，免得明早大家只能啃泥巴。",
    Score = function( _event )
    {
        if (!S.uevtNight() || S.uevtFood() < 20 || S.uevtLiving() == null)
            return 0;
        local weight = S.uevtWeightLinked(_event, S.uevtUnits(false), 7, ["trait.pale_gnawing", "trait.pale_zombie_slaughter_instinct"], 1.8, [18, 20], 1.5);
        return S.uevtFood() >= 50 ? weight * 1.5 : weight;
    },
    Options = [
        {
            Text = "顺着这股凶性，喂它一袋生肉。（15 食物、1 点防腐尸骸）",
            Usable = @(_event) S.uevtFood() >= 15 && S.get("Reserve") >= 1,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtTakeFood(_event, 15);
                S.uevtAsset(_event, "reserve", -1);
                S.uevtStat(_event, bro, "MeleeSkill", 2);
                if (::Math.rand(1, 100) <= 65 && !S.uevtGiveTrait(_event, bro, "gnawing"))
                {
                    if (bro.getSkills().hasSkill("trait.pale_gnawing") && ::Math.rand(1, 100) <= 45 && S.uevtGiveTrait(_event, bro, "zombie_slaughter_instinct"))
                    {
                    }
                    else if (bro.getSkills().hasSkill("trait.pale_gnawing"))
                        S.uevtStat(_event, bro, "Hitpoints", 5);
                }
                return "你顺手丢过去一袋生肉，并以死灵黑气灌注它的颌骨。%zombie%喉间爆出一声低沉的嘶吼，咬合的凶性被彻底引了出来，以后对阵活人时它的牙口怕是比钝剑还利。";
            }
        },
        {
            Text = "用铁钩和麻绳缝死它的嘴与腹腔。（4 工具）",
            Usable = @(_event) ::World.Assets.getArmorParts() >= 4,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtAsset(_event, "tools", -4);
                S.uevtMoodAll(_event, true, "再也听不见夜里的吞咽声");
                if (!S.uevtGiveTrait(_event, bro, "thick_hide"))
                    S.uevtStat(_event, bro, "MeleeDefense", 3);
                return "你按下它僵硬的脑袋，用浸过油的麻绳把腹裂与下颌一道道勒紧锁死。营地里再不会响起那渗人的吞咽声，密实的缝线也替它护住了躯干要害。";
            }
        },
        {
            Text = "施法强行压制这缕残存执念。",
            Apply = function( _event )
            {
                S.uevtXP(_event, S.chief(), 500);
                S.uevtXP(_event, _event.m.Target, 500);
                return "骨杖上的魂火骤然大亮，死灵契约瞬间压垮了那点可怜的本能。%zombie%松开手里的半块面包，呆滞地起身退回队列，连同你对死灵的掌控也精进了几分。";
            }
        }
    ]
};

S.UndeadEvents.zombie_familiar_face <- {
    Title = "泥垢下的熟面孔", Image = "undead_familiar_face", Cooldown = 10, Living = true, LivingPrefer = true,
    Text = "队伍顺着泥路绕过%townname%外的驿站时，阵雨恰好停了。水珠顺着头盔檐往下滴，把%zombie%左脸上糊了半个月的灰泥冲掉了一大片，露出一道豁开的断眉，以及左手无名指上死死卡进肿肉里的一枚旧铜戒。\n\n走在队列中段的%living%突然像踩了捕兽夹一样定在原地，手里的长矛差点滑脱。他盯着那具行尸的侧脸看了足足十息，喉结艰难地滚了两下，才挤出一声发颤的呼喊——那是几年前在边界巡逻时失踪的老同乡。%zombie%听见声音，机械地偏过僵硬的脖颈，浑浊的眼珠直愣愣地望过来，既无认出的欣喜，也无半点怨恨，只像一截听见风声的朽木。\n\n路边挑水的农夫正狐疑地朝这边张望，队列里的气氛骤然绷紧。%living%嘴唇发白，指节捏得咯吱作响，僵在原地挪不开步子。你冷冷扫过这具皮囊，决定趁麻烦闹大前先了断此事。",
    Score = function( _event )
    {
        if (!::World.State.getPlayer().getTile().HasRoad || S.nearTown(8) == null || S.uevtLiving() == null)
            return 0;
        local weight = S.uevtWeightLinked(_event, S.uevtUnits(false), 6, null, 1, [1, 5, 6, 9, 23], 1.6);
        return ::World.Assets.getBusinessReputation() >= 300 ? weight * 1.3 : weight;
    },
    Options = [
        {
            Text = "褪下铜戒并递上封口费，打发路人。（40 克朗）",
            Usable = @(_event) ::World.Assets.getMoney() >= 40,
            Apply = function( _event )
            {
                S.uevtAsset(_event, "money", -40);
                S.uevtHurt(_event, _event.m.Target, 0.10);
                S.uevtRelation(_event, S.nearTown(8), 3, "你的人替路人解了围");
                return "你干脆利落地折下那截肿胀的手指，连同铜戒塞进%living%掌心，又丢了几枚银币打发走探头探脑的农夫。队伍很快消失在官道尽头，没人再提那个生前的名字。";
            }
        },
        {
            Text = "顺手搜刮它衣领夹层里的旧遗物。",
            Apply = function( _event )
            {
                S.uevtAsset(_event, "money", ::Math.rand(90, 140));
                if (::Math.rand(1, 100) <= 50)
                    S.uevtItem(_event, "loot/signet_ring_item");
                S.uevtRelation(_event, S.nearTown(8), -2, "有人看见你的人搜刮死人");
                S.uevtMoodAll(_event, false, "看着导师搜刮同乡的遗骸");
                return "死人留着钱财毫无用处。你割开%zombie%早已被血水浸透的贴身内袋，抖出了一小把沾泥的硬币。活人弟兄们纷纷别过脸去，连路边的农夫也吓得丢下水桶跑远了。";
            }
        },
        {
            Text = "默许%living%替故人整好甲带再上路。",
            Apply = function( _event )
            {
                local living = _event.m.Living;
                if (living != null && !::MSU.isNull(living))
                {
                    S.uevtMood(_event, living, false, "认出了变成行尸的同乡");
                    S.uevtStat(_event, living, "Bravery", 2);
                }
                S.uevtStat(_event, _event.m.Target, "MeleeDefense", 2);
                if (::Math.rand(1, 100) <= 50 && !S.uevtGiveTrait(_event, _event.m.Target, "deathgrip")
                    && _event.m.Target.getSkills().hasSkill("trait.pale_deathgrip") && ::Math.rand(1, 100) <= 40)
                    S.uevtGiveTrait(_event, _event.m.Target, "zombie_iron_sinew");
                return "%living%咬着牙走上前，替那具浑身发臭的躯壳扣紧了松开的护肩皮带，低声说了句体面的告别。从此他再不畏惧死亡，而%zombie%在往后的厮杀中，似乎总下意识地挡在队列最前。";
            }
        }
    ]
};

S.UndeadEvents.zombie_spear_brace <- {
    Title = "卡在肩胛里的断矛", Image = "undead_spear_brace", Cooldown = 10,
    Text = "趁着夜色还未合拢，你在营地里逐一清点上一仗的亡灵损耗，很快便在%zombie%身上停住了脚步。半截生锈的敌军矛头斜斜楔在它的左肩胛骨里，断口处还沾着几缕扯断的锁子甲环，看深度差点把整个肩窝撬散架。\n\n换作活人，这会儿早该疼得满地打滚、失血送命了。可%zombie%毫不在意，刚才收拾战利品时，它抡起左臂搬动重盾的架势反倒比往常更稳更沉。你凑近拨开翻卷的皮肉一瞧，才明白缘由：那截硬铁阴差阳错地顶住了松垮的筋腱，正好替它烂掉半截的骨节充当了支点，每次发力都借上了铁器的死劲。\n\n只是铁锈混着黑血，久了难免把周围的残肉彻底磨烂。旁边的活人弟兄直咂舌，说死人打起仗来连废铁都能当骨头使。你拿捏着镊子和铁锤，盘算着是顺势改造，还是老老实实清创。",
    Score = function( _event )
    {
        if (S.uevtSinceVictory() > 24)
            return 0;
        local units = S.uevtJoin(S.uevtUnits(false), S.uevtSoulbounds(["knight", "barrow"])).filter(@(_, bro) bro.getLevel() >= 3 && bro.getHitpointsPct() < 0.85 && S.uevtCount(bro, "spear_brace") == 0);
        return S.uevtWeight(_event, units, 10, ["trait.pale_broken_fingers", "trait.pale_stiff_corpse", "trait.pale_zombie_leaden_gait"], 2);
    },
    Options = [
        {
            Text = "干脆把铁片铆死在骨肉里做支架。（6 工具、1 点防腐尸骸）",
            Usable = @(_event) ::World.Assets.getArmorParts() >= 6 && S.get("Reserve") >= 1,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "spear_brace");
                S.uevtAsset(_event, "tools", -6);
                S.uevtAsset(_event, "reserve", -1);
                if (!S.uevtRemoveOne(_event, bro, ["trait.pale_broken_fingers", "trait.pale_stiff_corpse", "trait.pale_zombie_leaden_gait"]))
                {
                    if (::Math.rand(1, 100) <= 45 && (S.uevtGiveTrait(_event, bro, "zombie_dead_weight") || S.uevtGiveTrait(_event, bro, "zombie_iron_sinew")))
                    {
                    }
                    else
                    {
                        S.uevtStat(_event, bro, "Hitpoints", 3);
                        S.uevtStat(_event, bro, "Stamina", 3);
                        S.uevtStat(_event, bro, "Initiative", -2);
                    }
                }
                return "你敲平尖锐的断口，用铁箍和防腐油布把这截矛头直接钉死在了肩骨上。虽然动作略显沉钝，但这一记铁骨支架让它的臂力与抗打能力凭空长了一截。";
            }
        },
        {
            Text = "仔细拔出断铁并填补创口。（2 点防腐尸骸）",
            Usable = @(_event) S.get("Reserve") >= 2,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "spear_brace");
                S.uevtAsset(_event, "reserve", -2);
                bro.setHitpoints(bro.getHitpointsMax());
                _event.m.Effects.push({ id = 16, icon = "ui/icons/health.png", text = bro.getName() + " 的生命恢复到满值" });
                S.uevtXP(_event, bro, 500);
                return "你用钳子一点点拧出锈铁，清掉烂肉后再用上等尸骸补齐肩窝。修补完备的%zombie%很快恢复如初，省去了连日慢养的工夫。";
            }
        },
        {
            Text = "把断铁撬出来扔进工具箱。",
            Apply = function( _event )
            {
                S.uevtMark(_event.m.Target, "spear_brace");
                S.uevtAsset(_event, "tools", 5);
                return "你一脚踩住它的肩膀，硬生生把矛头拽了出来。虽然创口敞着不太好看，但这块熟铁回炉敲打敲打，够修好几副破盾牌了。";
            }
        }
    ]
};

S.UndeadEvents.skeleton_midnight_drill <- {
    Title = "午夜的空队列", Image = "undead_midnight_drill", Cooldown = 3,
    Text = "子夜无风，林子外头连猫头鹰都不叫一声，营地边缘却突然传出一阵整齐得令人头皮发麻的脚步声。你披衣走出帐篷，只见月色冷冷洒在草地上，以%skeleton%为首的几具常驻骷髅不知何时自行起了身，正扛着兵器排成一道笔直的半月阵。\n\n没人下令，也没人击鼓，可它们迈步、顿足、横盾、出刺的节拍却分毫不差，骨节敲击甲片的咔哒声像一架上了发条的旧钟表。那套步法沉稳古拙，绝非如今各路领主惯用的野路子，分明是早被黄土埋进史书里的古帝国军团操典。它们空洞的眼窝里幽火明灭，死死盯着黑漆漆的荒野，仿佛正面对着一支看不见的千军万马。\n\n几个起夜的活人弟兄吓得缩在车辕后头不敢出声，生怕这群白骨突然调转矛头。你靠在骨杖上细细打量这幕跨越百年的幽灵操演，思忖着该如何借题发挥。",
    Score = function( _event )
    {
        local units = S.uevtJoin(S.uevtUnits(true), S.uevtSoulbounds(["legion"]));
        if (!S.uevtNight() || units.len() < 2)
            return 0;
        local weight = S.uevtWeightLinked(_event, units, 8, ["trait.pale_legion_discipline", "trait.pale_skel_shield_lock", "trait.pale_sb_imperial_aegis"], 1.6, [0, 5, 11, 15, 24], 1.5);
        return units.len() >= 3 ? weight * 1.5 : weight;
    },
    Options = [
        {
            Text = "屏息旁观，顺着旧日军纪默许演练。",
            Apply = function( _event )
            {
                local units = S.uevtUnits(true);
                local drilled = [];
                while (drilled.len() < 3 && units.len() > 0)
                    drilled.push(units.remove(::Math.rand(0, units.len() - 1)));
                foreach (bro in drilled)
                    S.uevtXP(_event, bro, 250);
                local melee = drilled.filter(@(_, bro) !S.isArcher(bro));
                local gained = false;
                if (melee.len() > 0 && ::Math.rand(1, 100) <= 65)
                {
                    local chosen = ::MSU.Array.rand(melee);
                    gained = S.uevtGiveTrait(_event, chosen, "legion_discipline");
                    if (!gained && chosen.getSkills().hasSkill("trait.pale_legion_discipline") && ::Math.rand(1, 100) <= 45)
                        gained = S.uevtGiveTrait(_event, chosen, "skel_shield_lock");
                }
                if (!gained)
                {
                    S.uevtStat(_event, _event.m.Target, "MeleeDefense", 2);
                    S.uevtStat(_event, _event.m.Target, "RangedDefense", 2);
                }
                return "你没有打断这场跨越百年的夜训。直到天边泛白，它们才整齐划一地收刃归位，彼此结阵时的默契肉眼可见地深了几分。";
            }
        },
        {
            Text = "敲响骨杖，按现代战法强行纠偏。（3 工具）",
            Usable = @(_event) ::World.Assets.getArmorParts() >= 3,
            Apply = function( _event )
            {
                S.uevtAsset(_event, "tools", -3);
                local forgetful = S.uevtUnits(true).filter(@(_, bro) bro.getSkills().hasSkill("trait.pale_forgotten_drill"));
                if (forgetful.len() > 0)
                    S.uevtRemoveOne(_event, forgetful[0], ["trait.pale_forgotten_drill"]);
                else if (::Math.rand(1, 100) <= 55 && !S.uevtGiveTrait(_event, _event.m.Target, "old_drill")
                    && _event.m.Target.getSkills().hasSkill("trait.pale_old_drill"))
                    S.uevtStat(_event, _event.m.Target, S.isArcher(_event.m.Target) ? "RangedSkill" : "MeleeSkill", 3);
                return "你用骨杖敲出新的节拍，替它们拧紧磨松的扣带，强行把僵化的古步法掰向当下战场的节奏。%skeleton%的架势很快锋利起来，不再只是盲目重复旧梦。";
            }
        },
        {
            Text = "把缩在车后的活人弟兄也拎出来陪练。",
            Usable = @(_event) S.uevtLiving() != null,
            Apply = function( _event )
            {
                local living = S.humans().filter(@(_, bro) !S.isChief(bro));
                local count = ::Math.min(living.len(), ::Math.rand(1, 2));
                for (local i = 0; i < count; ++i)
                {
                    local bro = living.remove(::Math.rand(0, living.len() - 1));
                    S.uevtStat(_event, bro, "MeleeDefense", 2);
                    S.uevtMood(_event, bro, false, "被拉去和骷髅走了半宿方阵");
                }
                S.uevtXP(_event, _event.m.Target, 80);
                return "几个活人骂骂咧咧地被赶进了白骨队列。跟一群不知疲倦的死人走了半宿方阵，他们天亮时累得直翻白眼，可架盾换位的步法确实扎实了许多。";
            }
        }
    ]
};

S.UndeadEvents.skeleton_loose_pins <- {
    Title = "松脱的骨钉", Image = "undead_loose_pins", Cooldown = 5,
    Text = "这一路行军，队列里总混着一阵刺耳的“咔哒”声，听起来比没上油的破驴车还要烦人。你勒住步子循声排查，最后把目光定格在%skeleton%身上。它每往前迈一步，左膝盖便不自然地向外撇开半寸，连带着下颌骨也一磕一磕地跟着打颤。\n\n你挥手令它站定，掀开它那件带着铜绿的旧护甲仔细端详，不由得皱起眉头。当年替它拼接骨节的细铁丝和木销早就锈蚀糟烂，肩胛与肘弯处的骨钉更是松脱了大半，全靠几缕稀薄的死灵黑气勉强吊着不散架。眼下只是走平路就晃成这样，若真在战场上硬吃一记战锤重击，怕是整条胳膊都得连着兵器一块儿甩飞出去。\n\n骷髅自己当然不会喊累，它只是安静地立在原地，空荡荡的眼眶倒映着灰蒙蒙的天色。你掂量着所剩不多的工具和尸车里的存货，盘算着怎么替它修补这副老骨头。",
    Score = function( _event )
    {
        if (::World.Assets.isCamping())
            return 0;
        local units = S.uevtJoin(S.uevtUnits(true), S.uevtSoulbounds(["legion", "hex"])).filter(@(_, bro) S.uevtCount(bro, "loose_pins") == 0);
        return S.uevtWeight(_event, units, 8, ["trait.pale_rusted_pins", "trait.pale_brittle", "trait.pale_loose_skull", "trait.pale_skel_heavy_frame", "trait.pale_skel_warped_hip"], 2.5);
    },
    Options = [
        {
            Text = "用工具和铜丝彻底重铆关节。（8 工具、100 克朗）",
            Usable = @(_event) ::World.Assets.getArmorParts() >= 8 && ::World.Assets.getMoney() >= 100,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "loose_pins");
                S.uevtAsset(_event, "tools", -8);
                S.uevtAsset(_event, "money", -100);
                if (!S.uevtRemoveOne(_event, bro, ["trait.pale_rusted_pins", "trait.pale_brittle", "trait.pale_loose_skull", "trait.pale_skel_heavy_frame", "trait.pale_skel_warped_hip"]))
                {
                    S.uevtStat(_event, bro, "Stamina", 3);
                    S.uevtStat(_event, bro, "Initiative", 5);
                    if (::Math.rand(1, 100) <= 60 && !S.uevtGiveTrait(_event, bro, "refined_joints") && !S.isArcher(bro))
                        S.uevtGiveTrait(_event, bro, "skel_duelist_wrist");
                }
                return "你拆掉发黑的烂铁丝，按古帝国军械匠的手艺逐一打入新铜销。再起身时，%skeleton%关节咬合紧密无声，挥刃收势轻快得判若两具尸骨。";
            }
        },
        {
            Text = "从尸车拆几块厚骨片绑上去加固。（2 点防腐尸骸）",
            Usable = @(_event) S.get("Reserve") >= 2,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "loose_pins");
                S.uevtAsset(_event, "reserve", -2);
                if (!S.uevtGiveTrait(_event, bro, "dense_bone"))
                    S.uevtStat(_event, bro, "Hitpoints", 5);
                S.uevtStat(_event, bro, "Initiative", -2);
                return "你挑了几块格外厚实的胫骨片夹在关节外侧，死死捆紧并以死灵术粘合。这副骨架沉了不少，但以后再挨闷锤也绝不会轻易散架。";
            }
        },
        {
            Text = "扯块破布缠两圈先凑合上路。",
            Apply = function( _event )
            {
                S.uevtMark(_event.m.Target, "loose_pins");
                if (::Math.rand(1, 100) <= 30)
                    S.uevtHurt(_event, _event.m.Target, 0.10);
                return "战团眼下没工夫伺候一具死人的关节。你随便缠了两圈麻布消音，它倒也照旧迈开步子跟了上来，只是不知还能撑过几场硬仗。";
            }
        }
    ]
};

S.UndeadEvents.skeleton_ferryman_coin <- {
    Title = "舌下的冥河渡资", Image = "undead_ferryman_coin", Cooldown = 15,
    Text = "营地休整时，%skeleton%像往常一样蹲在火堆外围的暗影里，用一块磨石慢慢刮掉兵器刃口的血锈。它微微低头的刹那，发黄的下颌骨突然发出一声闷响，“当啷”一声，一枚发黑的圆片从它空荡荡的牙关里滑落出来，滚到了泥地里。\n\n你走近弯腰拾起，抹去上面结块的黑垢，指腹顿时触到了古帝国皇帝清晰的侧像——那是一枚货真价实的古代金币。按古俗，战死的兵卒下葬时总要在舌下含一枚渡资，好付给冥河边的摆渡人；这枚金币不知怎的一直卡在它颚骨深处，直到今日才松动跌落。%skeleton%停下了手里的磨石，缓缓俯身盯着你掌心的金币，眼眶里的苍白魂火罕见地剧烈摇曳起来，滋滋作响。\n\n它显然早已忘了生前的名姓，却还死死记着某种买路的规矩。看着这枚在古堡魂炉和打造镣铐时都能派上大用场的古币，你一时起了不同的心思。",
    Score = function( _event )
    {
        if (S.get("Victories") < 3 && S.localSite(0) == null)
            return 0;
        local units = S.uevtJoin(S.uevtUnits(true), S.uevtSoulbounds(["legion", "hex"]));
        return S.uevtWeightLinked(_event, units, 7, null, 1, [4, 6, 13, 16, 23], 1.6);
    },
    Options = [
        {
            Text = "弯腰收进战团的宝箱。",
            Apply = function( _event )
            {
                S.uevtItem(_event, "loot/ancient_gold_coins_item");
                return "死人已经上了岸，哪还用得着渡船钱。你面不改色地把金币揣进钱囊，%skeleton%眼中的魂火随之黯淡了一瞬，随后便重新低下头，继续安静地打磨起手里的兵刃。";
            }
        },
        {
            Text = "把金币塞回它牙关，低念一句古安魂辞。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                if (::Math.rand(1, 100) <= 60)
                {
                    local keys = ["soulfire", "grudge"];
                    if (::Math.rand(0, 1) == 1) keys.reverse();
                    if (!S.uevtGiveTrait(_event, bro, keys[0]) && !S.uevtGiveTrait(_event, bro, keys[1])
                        && bro.getSkills().hasSkill("trait.pale_soulfire") && bro.getSkills().hasSkill("trait.pale_grudge"))
                        S.uevtStat(_event, bro, S.isArcher(bro) ? "RangedSkill" : "MeleeSkill", 5);
                }
                S.uevtStat(_event, S.chief(), "Bravery", 2);
                return "你替它把渡资重新卡回颌骨深处，顺口念出一段古帝国的出征祷词。%skeleton%缓缓直起脊背，向你行了一个标准得令人发冷的帝国军礼，眼中的魂火骤然烧得雪亮。";
            }
        },
        {
            Text = "将古币锤扁，嵌进它的眉骨当护符。（5 工具）",
            Usable = @(_event) ::World.Assets.getArmorParts() >= 5,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtAsset(_event, "tools", -5);
                if (!S.uevtGiveTrait(_event, bro, "hollow_skull"))
                {
                    if (!S.isArcher(bro) && ::Math.rand(1, 100) <= 40 && S.uevtGiveTrait(_event, bro, "skel_frost_marrow"))
                    {
                    }
                    else
                    {
                        S.uevtStat(_event, bro, "RangedDefense", 3);
                        S.uevtStat(_event, bro, "Hitpoints", 3);
                    }
                }
                return "既不愿离身，便让它派上实打实的用场。你把古币敲成弧片铆在它的眉心，残留的古帝国祈护铭文贴着苍白颅骨微微发烫，替它挡下了不少致命的劈砍。";
            }
        }
    ]
};

S.UndeadEvents.skeleton_picky_scavenger <- {
    Title = "挑剔的拾骨者", Image = "undead_picky_scavenger", Cooldown = 20,
    Text = "厮杀刚歇，战场上到处都是横七竖八的残尸与断刃。别的亡灵都听从号令守在尸车旁等候清点，唯有%skeleton%独自脱了队，正蹲在一堆敌尸中间挑挑拣拣，活像集市上挑剔猪腿的厨子。\n\n你走过去喝止，却见它正用力掰下一具强壮敌尸的小腿骨，抖落上面的碎肉和泥浆，然后小心翼翼地贴在自己布满细密裂纹的尺骨与肋骨旁反复比划。它左看看右瞧瞧，空洞的颅骨微微偏斜，竟流露出几分说不清道不明的嫌弃，似乎极度不满自己如今这副在地下埋了不知几百年的老旧骨架。随后它又顺手摸了摸旁边几块厚实的骨殖，迟迟不肯撒手。\n\n一旁帮忙收拾尸骸的弟兄看得直发愣，低声嘀咕说头一回见骷髅还嫌自己骨头不够结实的。你扫了眼那截成色极佳的硬骨，又看看%skeleton%跃跃欲试的架势，开口作出了决断。",
    Score = function( _event )
    {
        if (S.uevtSinceVictory() > 24 || S.get("LastVictoryHumanoid") == 0)
            return 0;
        return S.uevtWeight(_event, S.uevtUnits(true), 9, ["trait.pale_cracked_ribs", "trait.pale_frail_bone", "trait.pale_skel_warped_hip", "trait.pale_archer_fractured_clavicle"], 2.5);
    },
    Options = [
        {
            Text = "顺手替它换骨，以死灵术重新粘合。（2 点防腐尸骸）",
            Usable = @(_event) S.get("Reserve") >= 2,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtAsset(_event, "reserve", -2);
                if (!S.uevtRemoveOne(_event, bro, ["trait.pale_cracked_ribs", "trait.pale_frail_bone", "trait.pale_skel_warped_hip", "trait.pale_archer_fractured_clavicle"]))
                {
                    S.uevtStat(_event, bro, "Hitpoints", 3);
                    if (S.isArcher(bro))
                    {
                        S.uevtStat(_event, bro, "RangedSkill", 2);
                        S.uevtStat(_event, bro, "Hitpoints", 2);
                    }
                    else if (::Math.rand(1, 100) <= 55)
                        S.uevtGiveTrait(_event, bro, "tall_frame");
                }
                return "你顺了这具死人的意，替它拆掉发脆的旧骨，换上这几截粗壮的新骨并灌入黑气弥合。%skeleton%活动了一下变宽的肩背，骨节发出令人满意的沉闷轻响。";
            }
        },
        {
            Text = "制止换骨，把硬骨磨成兵器配重或骨镞。（3 工具）",
            Usable = @(_event) ::World.Assets.getArmorParts() >= 3,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtAsset(_event, "tools", -3);
                if (S.isArcher(bro))
                {
                    S.uevtStat(_event, bro, "RangedSkill", 2);
                    S.uevtAsset(_event, "ammo", 20);
                    if (::Math.rand(1, 100) <= 40 && !S.uevtGiveTrait(_event, bro, "archer_slit_aim"))
                        S.uevtGiveTrait(_event, bro, "archer_swift_nock");
                }
                else
                {
                    S.uevtStat(_event, bro, "MeleeSkill", 2);
                    S.uevtStat(_event, bro, "Stamina", 2);
                    if (::Math.rand(1, 100) <= 40)
                        S.uevtGiveTrait(_event, bro, "skel_armor_breaker");
                }
                return "好骨头用在杀敌上比装在自己身上更划算。你命人把这截硬骨削磨成型，添作兵器配重与尖锐骨镞，%skeleton%试了试手感，很快就安静地归了队。";
            }
        },
        {
            Text = "喝令它归队，合格骨殖一律入库。",
            Apply = function( _event )
            {
                S.uevtAsset(_event, "reserve", 2);
                return "规矩就是规矩，谁也不能私吞战利品。你拿骨杖敲了敲它的头盖骨，把几块上好的骸骨统统收进尸车，%skeleton%只好空着手闷头走回队列。";
            }
        }
    ]
};

// ---------------- Four Permanent Ghost World Events ----------------

S.UndeadEvents.ghost_frost_hearth <- {
    Title = "熄灭的营火", Image = "ghost_frost_hearth", Cooldown = 8, Living = true, LivingPrefer = true,
    Text = "入夜后的林间冷得刺骨，活人弟兄们好不容易在石圈里点起一堆干柴，正围着铁锅等着肉汤烧开。可没过半刻，营火旁突然传来几声压抑的咒骂与牙齿打颤的咯咯声。你拄着骨杖走近一瞧，只见%ghost%正半悬在火堆上方，像生前的旅人一样，微微俯身把一双惨白的雾手伸到锅沿上烤火。\n\n鬼魂早已没了体温，它周身涌出的森寒灵雾一触到炭火，橘红的火舌便嘶嘶作响地萎缩下去。铁锅的提梁和支架转眼结出一排细密的白冰棱，连锅里原本咕嘟冒泡的肉汤都凝起了一层薄冰。%living%和身旁的弟兄冻得连连后退，一边哈着白气搓手，一边冲那团阴冷的幽影怒目而视。\n\n%ghost%却似乎并未察觉活人的怨气，只是空洞地望着逐渐熄灭的红炭，仿佛还在回忆某种早已遗忘的暖意。你眯起眼，打量着这股足以降霜灭焰的寒气，决定如何处置眼前的闹剧。",
    Score = function( _event )
    {
        if (!S.uevtNight() || S.uevtLiving() == null)
            return 0;
        local units = S.uevtGhosts().filter(@(_, bro) S.uevtCount(bro, "frost_hearth") < 2);
        return S.uevtWeightLinked(_event, units, 8, ["trait.pale_ghost_cold_edge", "trait.pale_ghost_nightmist", "trait.pale_ghost_ice_shroud"], 1.8, [0, 10, 15], 1.5);
    },
    Options = [
        {
            Text = "顺势引出寒雾，替它的兵刃淬上一层霜锋。（3 工具、60 克朗）",
            Usable = @(_event) ::World.Assets.getArmorParts() >= 3 && ::World.Assets.getMoney() >= 60,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "frost_hearth");
                S.uevtAsset(_event, "tools", -3);
                S.uevtAsset(_event, "money", -60);
                if (!S.uevtGiveTrait(_event, bro, "ghost_cold_edge"))
                {
                    if (::Math.rand(1, 100) <= 45 && S.uevtGiveTrait(_event, bro, "ghost_ice_shroud"))
                    {
                    }
                    else
                    {
                        S.uevtStat(_event, bro, "MeleeSkill", 2);
                        S.uevtStat(_event, bro, "Initiative", 4);
                    }
                }
                return "你取来粗盐与磨石，将%ghost%散逸的阴寒死气一缕缕封进它的武器刃口。冰霜爬满冷铁的瞬间，营火虽彻底熄了，这缕游魂的杀意却比先前凌厉了数分。";
            }
        },
        {
            Text = "另起一堆干柴给活人暖身，令%ghost%改去营外夜巡。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "frost_hearth");
                S.uevtMoodAll(_event, true, "喝上了重新烧热的肉汤");
                if (::Math.rand(1, 100) <= 60 && S.uevtGiveTrait(_event, bro, "ghost_nightmist"))
                {
                }
                else
                {
                    S.uevtStat(_event, bro, "MeleeDefense", 2);
                    S.uevtXP(_event, bro, 150);
                }
                return "你喝令%ghost%远离营火，独自游弋到林缘雾气深处警戒。活人们很快重燃干柴、喝上了滚烫的热汤，而重归夜色的%ghost%在黑雾里反而愈发如鱼得水。";
            }
        },
        {
            Text = "由它贴着残炭静静凝思，趁寒夜打磨控魂之术。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "frost_hearth");
                S.uevtXP(_event, S.chief(), 350);
                S.uevtXP(_event, bro, 350);
                S.uevtStat(_event, bro, "Bravery", 2);
                return "你挥手让活人各回帐篷，自己留在寒气四溢的火堆旁静静诵念契约真言。待黎明将至，%ghost%散乱的执念已被彻底驯服，你对无根灵体的掌控也愈发纯熟。";
            }
        }
    ]
};

S.UndeadEvents.ghost_mirror_echo <- {
    Title = "井水中的倒影", Image = "ghost_mirror_echo", Cooldown = 12,
    Text = "战团穿过一座长满青苔的荒废石院时，原本紧随队尾的%ghost%忽然停在了院中那口干裂的古井旁。它低俯着苍白的灵躯，定定凝视着井口深处一汪漆黑的积水，周身幽雾竟开始不受控制地向四周细细剥落。\n\n你提着枯骨法杖上前查看，借着晦暗的天光往井里一瞥，只见水面无风起皱，一圈圈涟漪中央隐约晃动着一张绝望而模糊的活人面孔。井底回荡起一阵低沉而尖厉的嗡鸣，像是临死前被死死掐断的呼救。站在一旁的几名骷髅与活人守卫都下意识握紧了兵刃，不敢靠前半步。\n\n无根游魂本就是靠执念维系形体，一旦被旧日记忆的回响牵动，轻则魂核动荡，重则溃散成无主冷风。你摸了摸怀里的灵材与骨杖，思忖着该借机重凝它的魂魄，还是干脆把这段残影一棒打散。",
    Score = function( _event )
    {
        if (::World.Assets.isCamping())
            return 0;
        local units = S.uevtGhosts().filter(@(_, bro) S.uevtCount(bro, "mirror_echo") < 2);
        return S.uevtWeight(_event, units, 8, ["trait.pale_ghost_frayed", "trait.pale_ghost_faint_echo", "trait.pale_ghost_stagnant", "trait.pale_ghost_storm_rift"], 2.5);
    },
    Options = [
        {
            Text = "以一枚幽灵之泪重凝它的灵核。（1 幽灵之泪）",
            Usable = @(_event) S.countItems("misc.rf_geist_tear") >= 1,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "mirror_echo");
                S.uevtConsumeItem(_event, "misc.rf_geist_tear");
                S.uevtRemoveOne(_event, bro, ["trait.pale_ghost_frayed", "trait.pale_ghost_faint_echo", "trait.pale_ghost_stagnant", "trait.pale_ghost_storm_rift"]);
                if (!S.uevtGiveTrait(_event, bro, "ghost_condensed"))
                {
                    S.uevtStat(_event, bro, "Hitpoints", 8);
                    S.uevtStat(_event, bro, "MeleeDefense", 3);
                }
                return "你拔开瓶塞，将那滴冰冷晶莹的幽灵之泪倾入井水。幽蓝雾气骤然倒卷，尽数没入%ghost%的胸口；它涣散的轮廓瞬间收紧凝实，再无半分动摇之象。";
            }
        },
        {
            Text = "引爆井中的怨念回声，任其凝作刺骨哀嚎。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "mirror_echo");
                S.uevtMoodAll(_event, false, "听了一整晚古井边凄厉的幽魂哀嚎");
                if (!S.uevtRemoveOne(_event, bro, ["trait.pale_ghost_faint_echo"]))
                {
                    if (!S.uevtGiveTrait(_event, bro, "ghost_wailing"))
                    {
                        if (::Math.rand(1, 100) <= 50 && (S.uevtGiveTrait(_event, bro, "ghost_dread_flute") || S.uevtGiveTrait(_event, bro, "ghost_flaw_gaze")))
                        {
                        }
                        else
                        {
                            S.uevtStat(_event, bro, "MeleeSkill", 3);
                            S.uevtStat(_event, bro, "Bravery", 8);
                        }
                    }
                }
                else
                {
                    S.uevtStat(_event, bro, "Bravery", 6);
                }
                return "你反向拨动契约咒纹，将那缕悲恸尽数扭作狂怒。一声震得石砖簌簌落灰的凄厉尖啸冲井而出，活人弟兄们捂着耳朵脸色发青，而%ghost%的怨毒却愈发彻骨。";
            }
        },
        {
            Text = "以枯骨法杖击碎水面，干脆斩断执念。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "mirror_echo");
                S.uevtXP(_event, S.chief(), 400);
                S.uevtXP(_event, bro, 300);
                S.uevtStat(_event, S.chief(), "Bravery", 2);
                return "死人没有资格回望过去。你一杖砸碎了漆黑的井面，水花四溅间，那张模糊的倒影顷刻化作泡影。%ghost%发出一声短促的低咽，旋即沉默地退回队列之中。";
            }
        }
    ]
};

S.UndeadEvents.ghost_noon_haze <- {
    Title = "烈日下的薄雾", Image = "ghost_noon_haze", Cooldown = 10,
    Text = "正午的毒日头烤得官道尘土滚烫，连赶车的骡夫都躲到篷布阴凉下直抹汗。行至一片毫无遮蔽的开阔荒原时，队列后方忽然传来一阵细微的“滋滋”声——像是冷水泼上了滚烫的铁锅。\n\n你掀开车帘回头望去，只见炽白刺眼的日光正穿透%ghost%半透明的灵躯。它边缘的苍白幽雾在烈日炙烤下不断化作稀薄水汽向上蒸腾，原本清晰的身形肉眼可见地淡了一圈。它蜷缩着飘向棺车投下的那道窄长阴影，空洞的眼眶里透出本能的焦躁与不适。\n\n白昼行军本就是灵体大忌，若任凭烈日再晒上几个时辰，这缕好不容易收束成形的游魂怕是会元气大伤。你取出压箱底的浸盐黑布与黑铁灵匣，盘算着是花些工夫替它加固魂壳，还是干脆借酷日反过来磨砺它的灵核。",
    Score = function( _event )
    {
        if (S.uevtNight())
            return 0;
        local t = ::World.State.getPlayer().getTile().Type, T = ::Const.World.TerrainType;
        if ([T.Plains, T.Steppe, T.Desert, T.Badlands, T.Hills, T.Tundra].find(t) == null)
            return 0;
        local units = S.uevtGhosts().filter(@(_, bro) S.uevtCount(bro, "noon_haze") == 0);
        return S.uevtWeightLinked(_event, units, 8, ["trait.pale_ghost_sun_shy", "trait.pale_ghost_frayed", "trait.pale_ghost_beacon_mist"], 2.5, [8, 18, 22], 1.6);
    },
    Options = [
        {
            Text = "以盐布与灵材为它重塑避光魂壳。（2 点防腐尸骸、80 克朗）",
            Usable = @(_event) S.get("Reserve") >= 2 && ::World.Assets.getMoney() >= 80,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "noon_haze");
                S.uevtAsset(_event, "reserve", -2);
                S.uevtAsset(_event, "money", -80);
                if (!S.uevtRemoveOne(_event, bro, ["trait.pale_ghost_sun_shy", "trait.pale_ghost_frayed", "trait.pale_ghost_beacon_mist"]))
                {
                    if (::Math.rand(1, 100) <= 65 && S.uevtGiveTrait(_event, bro, "ghost_ethereal"))
                    {
                    }
                    else
                    {
                        S.uevtStat(_event, bro, "MeleeDefense", 3);
                        S.uevtStat(_event, bro, "Initiative", 6);
                    }
                }
                return "你以粗盐黑布遮住骄阳，借防腐死气替%ghost%重新收束散逸的灵丝。待它再度飘出车影时，形体在日光下已不再发颤，飘忽难测的身法反倒更胜从前。";
            }
        },
        {
            Text = "逼它在烈日下行军，以炽光淬炼灵核。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "noon_haze");
                S.uevtHurt(_event, bro, 0.15);
                S.uevtStat(_event, bro, "Hitpoints", 5);
                S.uevtStat(_event, bro, "Bravery", 5);
                S.uevtXP(_event, bro, 350);
                return "逃避阳光只会让它永远畏缩。你强令%ghost%顶着正午骄阳跟在队列外侧，炽光灼去了一层虚浮外雾，留下的灵核却如百炼冷铁般愈发坚韧不屈。";
            }
        },
        {
            Text = "令它躲进棺车阴影下歇到黄昏。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "noon_haze");
                S.uevtXP(_event, bro, 200);
                return "没必要在赶路时白白损耗战力。你掀开棺车篷布一角让%ghost%蛰伏其中，待暮色重新铺满荒原，它便无声无息地滑出阴影，完好无损地归了队。";
            }
        }
    ]
};

S.UndeadEvents.ghost_silent_scout <- {
    Title = "雾中引路人", Image = "ghost_silent_scout", Cooldown = 15,
    Text = "暮霭低垂，前方林洼被一层湿冷的浓雾彻底吞没。腐泥与青苔覆盖着湿滑的乱石滩，重甲步兵与尸车若是贸然闯入，保不齐就会陷进泥潭，或是撞进盗匪设下的埋伏。\n\n正当提灯探路的斥候踌躇不前时，%ghost%悄无声息地滑出了队列。它贴着水面与泥沼上方三尺轻盈掠过，既不惊起水花，也不留半个脚印，只在浓雾里拖出一道若有似无的幽蓝尾迹。不多时，它便从密林深处折返，朝斜坡下一座半塌的古石冢微微颔首——顺着它指明的窄道望去，枯树盘根间竟卡着一只锈迹斑斑的包铁旧箱，四周却隐约传来枯枝折断的细响，不知是野兽还是暗哨。\n\n斥候压低嗓门请示：趁夜色跟上这缕幽影去起出那口古箱，还是让它先去惊散暗处的眼睛？",
    Score = function( _event )
    {
        local t = ::World.State.getPlayer().getTile().Type, T = ::Const.World.TerrainType;
        local misty = [T.Swamp, T.Forest, T.LeaveForest, T.AutumnForest, T.SnowyForest, T.Hills, T.Mountains].find(t) != null;
        if (!misty && !S.uevtNight())
            return 0;
        local units = S.uevtGhosts();
        return S.uevtWeight(_event, units, 7, ["trait.pale_ghost_silent_glide", "trait.pale_ghost_nightmist", "trait.pale_ghost_shackle_breaker"], 1.6);
    },
    Options = [
        {
            Text = "顺着灵雾轨迹摸进泥洼，起出树根下的铁箱。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtAsset(_event, "money", ::Math.rand(110, 180));
                if (::Math.rand(1, 100) <= 35)
                    S.uevtItem(_event, "loot/rf_geist_tear_item");
                else
                    S.uevtItem(_event, "loot/ancient_gold_coins_item");
                if (!S.uevtRemoveOne(_event, bro, ["trait.pale_ghost_stagnant"]))
                {
                    if (::Math.rand(1, 100) <= 50 && S.uevtGiveTrait(_event, bro, "ghost_silent_glide"))
                    {
                    }
                    else
                        S.uevtStat(_event, bro, "Initiative", 5);
                }
                return "借着%ghost%留下的淡淡光痕，你带着几名好手踩着暗石稳稳绕过烂泥，撬开了那只尘封已久的包铁旧箱。满载而归时，雾里窥视的暗影早已不知所踪。";
            }
        },
        {
            Text = "命%ghost%抢先潜入雾中惊散暗处的伏兵与野兽。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtXP(_event, bro, 350);
                if (::Math.rand(1, 100) <= 50 && (S.uevtGiveTrait(_event, bro, "ghost_shackle_breaker") || S.uevtGiveTrait(_event, bro, "ghost_flaw_gaze") || S.uevtGiveTrait(_event, bro, "ghost_silent_glide") || S.uevtGiveTrait(_event, bro, "ghost_ethereal")))
                {
                }
                else
                {
                    S.uevtStat(_event, bro, "MeleeSkill", 2);
                    S.uevtStat(_event, bro, "MeleeDefense", 2);
                }
                return "%ghost%如冷风般扑进树影深处，雾中很快响起一阵惊慌失措的惨叫与杂乱脚步声。等它飘然归队时，前路已彻底清净，它的猎杀本能也在夜雾里愈发老练。";
            }
        },
        {
            Text = "只让它沿途标出干路与路边残骸，稳妥绕行。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtAsset(_event, "reserve", 2);
                S.uevtXP(_event, bro, 200);
                S.uevtMoodAll(_event, true, "靠幽灵带路绕开了泥潭与伏击");
                return "你不愿为一只来路不明的旧箱冒险。%ghost%在前头无声引路，带战团顺着高地干路安稳绕出浓雾，沿途还顺手收拢了几具尚可封存的路边残骸。";
            }
        }
    ]
};

// ---------------- 2.1.2 Six New Trait & Origin Exclusive World Events (200-380 chars prose) ----------------

S.UndeadEvents.archer_damp_bowstring <- {
    Title = "潮湿的旧弓弦", Image = "archer_damp_bowstring", Cooldown = 10,
    Text = "入夜后的林洼落起绵密冷雨，篷布边缘滴水成线。你提灯巡过辎重车，只见%archer%正蹲在车辕暗影里，僵硬的指骨一遍遍摩挲着弓臂上那根泡得发软的旧筋弦。湿气浸透了牛筋与麻缠，原本紧绷的弓弦如今松垮下垂，轻轻一拨便只发出一声沉闷哑响。\n\n若带着这副受潮的弓弦与发涩的肩锁骨接战，明日放出的冷箭怕连寻常锁甲都穿透不了。旁边的箭囊里倒还插着半捆尖锐骨镞，雨洼边缘漂着几层泛绿的腐泥瘴水。你拎起工具囊里的松脂与备用牛筋，斟酌着该如何替这具枯骨重整弓具。",
    Score = function( _event )
    {
        local t = ::World.State.getPlayer().getTile().Type, T = ::Const.World.TerrainType;
        local wet = [T.Swamp, T.Forest, T.LeaveForest, T.AutumnForest, T.SnowyForest].find(t) != null;
        if (!wet && !S.uevtNight())
            return 0;
        local units = S.uevtArchers().filter(@(_, bro) S.uevtCount(bro, "damp_bowstring") < 2);
        return S.uevtWeightLinked(_event, units, 8, ["trait.pale_archer_damp_string", "trait.pale_archer_fractured_clavicle", "trait.pale_rusted_pins"], 2.5, [7, 17, 21], 2.0);
    },
    Options = [
        {
            Text = "以松脂牛筋重绞弓弦并校准肩骨。（4 工具、60 克朗）",
            Usable = @(_event) ::World.Assets.getArmorParts() >= 4 && ::World.Assets.getMoney() >= 60,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "damp_bowstring");
                S.uevtAsset(_event, "tools", -4);
                S.uevtAsset(_event, "money", -60);
                if (!S.uevtRemoveOne(_event, bro, ["trait.pale_archer_damp_string", "trait.pale_archer_fractured_clavicle", "trait.pale_rusted_pins"]))
                {
                    if (::Math.rand(1, 100) <= 60 && S.uevtGiveTrait(_event, bro, "archer_swift_nock"))
                    {
                    }
                    else
                    {
                        S.uevtStat(_event, bro, "RangedSkill", 2);
                        S.uevtStat(_event, bro, "Initiative", 4);
                    }
                }
                return "你在灯火旁烤化松脂涂满新绞的牛筋弦，又替%archer%紧固了肩锁铜钉。它试拉一弦，箭羽贴指无声滑出，整副弓具利落得宛如脱胎换骨。";
            }
        },
        {
            Text = "借尸油与腐泥毒汁浸涂箭簇。（1 点防腐尸骸）",
            Usable = @(_event) S.get("Reserve") >= 1,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "damp_bowstring");
                S.uevtAsset(_event, "reserve", -1);
                S.uevtMoodAll(_event, false, "闻见营地里熬煮腐泥毒箭的恶臭");
                if (::Math.rand(1, 100) <= 65 && S.uevtGiveTrait(_event, bro, "archer_venom_bodkin"))
                {
                }
                else
                {
                    S.uevtAsset(_event, "ammo", 25);
                    S.uevtStat(_event, bro, "RangedSkill", 2);
                }
                return "弓弦略沉无妨，箭簇够毒便足以致命。你命人把尸骸黑水混着腐泥抹上箭尖，天明时%archer%背囊里的每支羽箭都泛起令人发寒的暗绿油光。";
            }
        },
        {
            Text = "由它趁夜拆旧箭、挑直杆省着耗材。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "damp_bowstring");
                S.uevtXP(_event, bro, 250);
                S.uevtAsset(_event, "ammo", 15);
                return "你没动用珍贵牛筋，只让%archer%把潮软的旧箭逐支拆挑烘干。它彻夜未歇，天亮前倒真替队伍理出一小捆笔直趁手的好箭。";
            }
        }
    ]
};

S.UndeadEvents.archer_horizon_watch <- {
    Title = "高坡上的孤矢", Image = "archer_horizon_watch", Cooldown = 15,
    Text = "午后阴云压低荒坡，战团正顺着碎石谷道缓步推进，走在后阵的%archer%却突然脱列，踩着乱石无声攀上了道旁高崖。未等你挥杖喝止，它已抬臂开弓、微微偏首，眼窝深处两点苍白魂火死死锁住百步外的灰雾山口，随手便松开弓弦。\n\n一声尖锐破风响彻山谷，远方岩脊后竟惊起一阵慌乱黑羽——一支冷箭精准贯落了敌方斥候放出的信鸦，谷底隐约传来几声咒骂与匆忙奔逃的马蹄声。%archer%缓缓收弓，空洞的颅骨仍望向地平线尽头，仿佛生前某座荒废箭楼的本能再次苏醒。你望向崖下散落的斥候踪迹，随即作出决断。",
    Score = function( _event )
    {
        if (S.uevtNight())
            return 0;
        local t = ::World.State.getPlayer().getTile().Type, T = ::Const.World.TerrainType;
        if ([T.Hills, T.Mountains, T.Steppe, T.Badlands, T.Tundra].find(t) == null)
            return 0;
        local units = S.uevtArchers().filter(@(_, bro) S.uevtCount(bro, "horizon_watch") < 2);
        return S.uevtWeightLinked(_event, units, 8, ["trait.pale_archer_hollow_watch", "trait.pale_archer_slit_aim"], 2.0, [0, 6, 16, 18], 2.0);
    },
    Options = [
        {
            Text = "顺势在崖边设远靶，演练高打低穿缝狙射。（15 弹药）",
            Usable = @(_event) ::World.Assets.getAmmo() >= 15,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "horizon_watch");
                S.uevtAsset(_event, "ammo", -15);
                local keys = ["archer_slit_aim", "archer_hollow_watch"];
                if (::Math.rand(0, 1) == 1) keys.reverse();
                if (::Math.rand(1, 100) <= 65 && (S.uevtGiveTrait(_event, bro, keys[0]) || S.uevtGiveTrait(_event, bro, keys[1])))
                {
                }
                else
                {
                    S.uevtStat(_event, bro, "RangedSkill", 3);
                    S.uevtStat(_event, bro, "RangedDefense", 2);
                }
                return "你在山崖对面挂起几顶破铁盔充作远靶，放任%archer%一口气射空半囊羽箭。待队伍重新启程时，它瞄准甲缝与远距猎物的准头已愈发骇人。";
            }
        },
        {
            Text = "派人顺着箭落处搜捡惊逃斥候丢下的包袱。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "horizon_watch");
                S.uevtAsset(_event, "money", ::Math.rand(90, 140));
                S.uevtAsset(_event, "ammo", 12);
                S.uevtXP(_event, bro, 200);
                foreach (h in S.humans())
                {
                    if (!S.isChief(h) && ["background.hunter", "background.poacher", "background.bowyer"].find(h.getBackground().getID()) != null)
                        S.uevtMood(_event, h, true, "赞叹骷髅弓手百步穿杨的箭术");
                }
                return "弟兄们摸进雾谷，从斥候仓皇丢弃的鞍囊里翻出一小袋银币与一捆新箭。队里几名活人射手啧啧称奇，看%archer%的眼神多了几分佩服。";
            }
        },
        {
            Text = "敲杖召它归队，清点箭囊节省消耗。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "horizon_watch");
                S.uevtAsset(_event, "ammo", 20);
                S.uevtXP(_event, bro, 200);
                return "荒坡不宜久留。你喝令%archer%速速下崖，顺手收拢了谷口遗落的几支完整羽箭，整支战团很快借着山势阴影隐入前路。";
            }
        }
    ]
};

S.UndeadEvents.zombie_charred_oven <- {
    Title = "焦土里的旧炉渣", Image = "zombie_charred_oven", Cooldown = 12,
    Text = "战团在一座被战火焚毁的村头锻坊外歇脚，矮砖炭窑里还埋着半熄未凉的暗红余烬。活人弟兄都忙着翻捡废铁，唯有%zombie%僵步挪到炉膛边单膝跪下，竟抓起一把烫手的黑灰与松烟，不管不顾地往肩窝渗水的旧缝线上狠狠拍去。\n\n焦灰触到腐肉顿时冒起几缕酸呛白烟，原本松垮外翻的伤口边缘反倒被炭渣生生烤焦封住，凝出一层干硬乌黑的粗痂。墙头两名活人佣兵握紧兵器面面相觑，只觉这具死尸疯得离奇。你看着尚带余温的炭窑与旁边散落的铁钳，盘算着是借火替它焙烤定型，还是趁热催出它躯壳里的凶劲。",
    Score = function( _event )
    {
        if (S.uevtSinceVictory() > 36 && S.nearTown(10) == null)
            return 0;
        local units = S.uevtJoin(S.uevtUnits(false), S.uevtSoulbounds(["knight", "barrow"])).filter(@(_, bro) S.uevtCount(bro, "charred_oven") < 2);
        return S.uevtWeightLinked(_event, units, 8, ["trait.pale_zombie_charred_crust", "trait.pale_zombie_seeping_ichor", "trait.pale_zombie_leaden_gait"], 2.2, [8, 14, 16, 22], 1.8);
    },
    Options = [
        {
            Text = "借炭火松烟焙烤定型，再用铜线重缝。（2 点防腐尸骸、4 工具）",
            Usable = @(_event) S.get("Reserve") >= 2 && ::World.Assets.getArmorParts() >= 4,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "charred_oven");
                S.uevtAsset(_event, "reserve", -2);
                S.uevtAsset(_event, "tools", -4);
                if (!S.uevtRemoveOne(_event, bro, ["trait.pale_zombie_seeping_ichor", "trait.pale_zombie_leaden_gait"]))
                {
                    local keys = ["zombie_charred_crust", "zombie_iron_sinew"];
                    if (::Math.rand(0, 1) == 1) keys.reverse();
                    if (::Math.rand(1, 100) <= 65 && (S.uevtGiveTrait(_event, bro, keys[0]) || S.uevtGiveTrait(_event, bro, keys[1])))
                    {
                    }
                    else
                    {
                        S.uevtStat(_event, bro, "Hitpoints", 4);
                        S.uevtStat(_event, bro, "MeleeDefense", 2);
                    }
                }
                return "你趁窑灰未冷，用松脂与粗盐替%zombie%焙硬表皮，再穿入铜线勒紧肩筋。再站起身时，它浑身漆黑如焦木，寻常刀火一时都难劈开半分。";
            }
        },
        {
            Text = "掷去血肉酒糟，借余热激发它的凶悍残劲。（15 食物）",
            Usable = @(_event) S.uevtFood() >= 15,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "charred_oven");
                S.uevtTakeFood(_event, 15);
                S.uevtHurt(_event, bro, 0.15);
                local keys = ["zombie_slaughter_instinct", "zombie_dead_weight"];
                if (::Math.rand(0, 1) == 1) keys.reverse();
                if (::Math.rand(1, 100) <= 60 && (S.uevtGiveTrait(_event, bro, keys[0]) || S.uevtGiveTrait(_event, bro, keys[1])))
                {
                }
                else
                {
                    S.uevtStat(_event, bro, "MeleeSkill", 2);
                    S.uevtStat(_event, bro, "Hitpoints", 4);
                }
                return "炙热黑烟混着血腥味猛地刺激了它僵死的筋骨。%zombie%低吼着掰断一根铁钳，虽然皮肉被燎去一片，挥臂劈砍的狠劲却陡增一截。";
            }
        },
        {
            Text = "拉它归队，顺手搜刮锻坊废铁充作工具。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "charred_oven");
                S.uevtAsset(_event, "tools", ::Math.rand(6, 10));
                S.uevtXP(_event, bro, 180);
                return "你怕它真把自己烤成焦炭，挥杖将它唤回队列，顺手把炉旁完好的铁钳、铆钉与锻锤统统装进了战团工具箱。";
            }
        }
    ]
};

S.UndeadEvents.skeleton_broken_shieldwall <- {
    Title = "古碑前的残盾", Image = "skeleton_broken_shieldwall", Cooldown = 14,
    Text = "灰蒙蒙的荒原寒风掠过齐膝枯草，队列前方的%skeleton%忽然止步不前，僵立在一块半埋泥土的古帝国阵亡石碑前。碑座旁斜倚着一面锈蚀斑驳的青铜军团大盾，盾面上留着三道深可见骨的巨斧劈痕。\n\n%skeleton%缓缓伸出左手指骨，顺着青铜盾沿的旧铆钉轻敲了两下，空洞眼窝里幽蓝魂火随之明暗摇曳，仿佛在辨认某段早已失传的古军团番号。它停顿的姿态一板一眼，左肩微微前倾，竟仍是当年教头操练盾墙时的标准架势。你拄着骨杖走上前，细细打量这面残盾与古碑底座下隐约露出的铜角，思忖着该如何借此锤炼这副枯骨。",
    Score = function( _event )
    {
        if (::World.Assets.isCamping())
            return 0;
        local t = ::World.State.getPlayer().getTile().Type, T = ::Const.World.TerrainType;
        if ([T.Plains, T.Steppe, T.Tundra, T.Badlands, T.Hills].find(t) == null)
            return 0;
        local units = S.uevtJoin(S.uevtMeleeSkeletons(), S.uevtSoulbounds(["legion"])).filter(@(_, bro) S.uevtCount(bro, "broken_shieldwall") < 2);
        return S.uevtWeightLinked(_event, units, 8, ["trait.pale_skel_shield_lock", "trait.pale_skel_armor_breaker", "trait.pale_skel_heavy_frame", "trait.pale_skel_warped_hip", "trait.pale_sb_imperial_aegis"], 2.2, [0, 15, 18, 20, 22, 24], 1.8);
    },
    Options = [
        {
            Text = "拆下古盾精铜饰边，重校它的盾臂与髋枢。（6 工具、80 克朗）",
            Usable = @(_event) ::World.Assets.getArmorParts() >= 6 && ::World.Assets.getMoney() >= 80,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "broken_shieldwall");
                S.uevtAsset(_event, "tools", -6);
                S.uevtAsset(_event, "money", -80);
                if (!S.uevtRemoveOne(_event, bro, ["trait.pale_skel_heavy_frame", "trait.pale_skel_warped_hip"]))
                {
                    local keys = ["skel_shield_lock", "skel_armor_breaker"];
                    if (::Math.rand(0, 1) == 1) keys.reverse();
                    if (::Math.rand(1, 100) <= 65 && (S.uevtGiveTrait(_event, bro, keys[0]) || S.uevtGiveTrait(_event, bro, keys[1])))
                    {
                    }
                    else
                    {
                        S.uevtStat(_event, bro, "MeleeDefense", 2);
                        S.uevtStat(_event, bro, "MeleeSkill", 2);
                    }
                }
                return "你卸下残盾上尚未锈烂的精铜护条，替%skeleton%重新铆正肩肘与骨盆卡榫。待它再度立正举械，古军团严苛的守势与破甲章法仿佛尽数回到了骨节之中。";
            }
        },
        {
            Text = "由它对着古碑残刻，独演一轮古法轻锋剑招。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "broken_shieldwall");
                S.uevtXP(_event, S.chief(), 250);
                local keys = ["skel_duelist_wrist", "skel_frost_marrow"];
                if (::Math.rand(0, 1) == 1) keys.reverse();
                if (::Math.rand(1, 100) <= 55 && (S.uevtGiveTrait(_event, bro, keys[0]) || S.uevtGiveTrait(_event, bro, keys[1])))
                {
                }
                else
                {
                    S.uevtStat(_event, bro, "MeleeSkill", 2);
                    S.uevtStat(_event, bro, "Initiative", 5);
                }
                return "你在碑前静静注视%skeleton%独自拆解了几套早已失传的步法与冷峭刺击。收剑那一刻，荒原寒风骤静，它的出手比先前更刁钻凌厉了几分。";
            }
        },
        {
            Text = "撬开碑座石缝，起出陪葬的古铜钱与完好甲片。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "broken_shieldwall");
                S.uevtAsset(_event, "money", ::Math.rand(90, 130));
                S.uevtAsset(_event, "tools", 4);
                if (::Math.rand(1, 100) <= 30)
                    S.uevtItem(_event, "loot/ancient_gold_coins_item");
                return "死人的纪念碑换不来军饷。你命人撬开风化的碑座，抖出一小把泛绿的古钱与尚能打铁的青铜片；%skeleton%安静看着一切，很快默默回到了行军队列。";
            }
        }
    ]
};

S.UndeadEvents.ghost_shattered_bell <- {
    Title = "雾夜里的碎铃", Image = "ghost_shattered_bell", Cooldown = 12,
    Text = "午夜浓雾锁住了林间泥路，行军车辕下那只用来防野兽的铜铃突然无风自鸣，紧接着“啪”地一声炸成数片，叮当滚落在青苔碎石间。值夜的活人哨兵提着昏黄油灯吓得贴紧车轮，只见%ghost%正悬在泥洼半尺上方，手中寒刃泛着冷霜，周身淡青灵雾忽明忽暗地剧烈鼓荡。\n\n一阵刺耳却极细微的啸音从它灵核深处荡开，像是断笛哀鸣，又像铁链崩断前的颤响。灵雾过盛时亮得宛如孤灯显形，震荡过猛时边缘又险些裂散。林雾外隐约传来受惊野兽的低吼，你捏紧法杖，盘算着该立刻稳固这缕失衡的游魂，还是顺势放任怨啸震慑暗处的窥伺者。",
    Score = function( _event )
    {
        if (!S.uevtNight() || ::World.Assets.isCamping())
            return 0;
        local units = S.uevtGhosts().filter(@(_, bro) S.uevtCount(bro, "shattered_bell") < 2);
        return S.uevtWeightLinked(_event, units, 8, ["trait.pale_ghost_dread_flute", "trait.pale_ghost_shackle_breaker", "trait.pale_ghost_beacon_mist", "trait.pale_ghost_storm_rift"], 2.4, [2, 11, 18, 19, 23], 1.8);
    },
    Options = [
        {
            Text = "以一枚幽灵之泪收束失稳的灵核。（1 幽灵之泪）",
            Usable = @(_event) S.countItems("misc.rf_geist_tear") >= 1,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "shattered_bell");
                S.uevtConsumeItem(_event, "misc.rf_geist_tear");
                if (!S.uevtRemoveOne(_event, bro, ["trait.pale_ghost_beacon_mist", "trait.pale_ghost_storm_rift"]))
                {
                    local keys = ["ghost_shackle_breaker", "ghost_ice_shroud"];
                    if (::Math.rand(0, 1) == 1) keys.reverse();
                    if (!S.uevtGiveTrait(_event, bro, keys[0]) && !S.uevtGiveTrait(_event, bro, keys[1]))
                    {
                        S.uevtStat(_event, bro, "MeleeDefense", 3);
                        S.uevtStat(_event, bro, "Initiative", 6);
                    }
                }
                return "晶莹冰冷的幽灵之泪落进雾心，失控的灵光顷刻敛回幽暗深处。%ghost%的轮廓变得沉静而凝实，宛如一片挣脱束缚的冬湖寒雾。";
            }
        },
        {
            Text = "以防腐死气与盐符收束失稳的灵核。（2 点防腐尸骸、100 克朗）",
            Usable = @(_event) S.get("Reserve") >= 2 && ::World.Assets.getMoney() >= 100,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "shattered_bell");
                S.uevtAsset(_event, "reserve", -2);
                S.uevtAsset(_event, "money", -100);
                if (!S.uevtRemoveOne(_event, bro, ["trait.pale_ghost_beacon_mist", "trait.pale_ghost_storm_rift"]))
                {
                    local keys = ["ghost_shackle_breaker", "ghost_ice_shroud"];
                    if (::Math.rand(0, 1) == 1) keys.reverse();
                    if (::Math.rand(1, 100) <= 65 && (S.uevtGiveTrait(_event, bro, keys[0]) || S.uevtGiveTrait(_event, bro, keys[1])))
                    {
                    }
                    else
                    {
                        S.uevtStat(_event, bro, "MeleeDefense", 3);
                        S.uevtStat(_event, bro, "Initiative", 6);
                    }
                }
                return "你撒出粗盐符灰并引动尸车阴气，替%ghost%重新勒紧震荡的灵核。刺耳杂音戛然而止，它在夜雾里重新浮得轻盈而沉着。";
            }
        },
        {
            Text = "顺势放任怨啸震散林雾里的伏兽与暗哨。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "shattered_bell");
                S.uevtMoodAll(_event, false, "被雾夜里震碎铜铃的鬼啸吓得一夜难眠");
                local keys = ["ghost_dread_flute", "ghost_flaw_gaze"];
                if (::Math.rand(0, 1) == 1) keys.reverse();
                if (::Math.rand(1, 100) <= 60 && (S.uevtGiveTrait(_event, bro, keys[0]) || S.uevtGiveTrait(_event, bro, keys[1])))
                {
                }
                else
                {
                    S.uevtStat(_event, bro, "Bravery", 8);
                    S.uevtStat(_event, bro, "MeleeSkill", 2);
                }
                return "你非但没有压制，反手以咒文推高了那声撕裂夜雾的凄厉鸣啸。林子深处顿时传来野兽仓皇逃窜的枝叶声，而%ghost%的摄魂寒意愈发慑人。";
            }
        },
        {
            Text = "轻叩骨杖压下啸音，趁寒夜静修灵契。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "shattered_bell");
                S.uevtXP(_event, S.chief(), 400);
                S.uevtXP(_event, bro, 350);
                S.uevtStat(_event, S.chief(), "Bravery", 1);
                return "枯骨法杖轻点地面，一圈无声死气迅速抹平了铃碎后的余波。你在雾夜里细细校对封魂咒文，与这缕游魂的契约又深了一层。";
            }
        }
    ]
};

S.UndeadEvents.undead_origin_echo <- {
    Title = "旧物唤醒的执念", Image = "undead_origin_echo", Cooldown = 20,
    Text = "黄昏在古石废墟旁扎营清点战利品时，平日一向唯命是从的%undead%忽然停在了敞开的铁皮旧箱前。它沉默地蹲下身，从杂乱铁器与碎布里摸出一件早该被世人遗忘的旧物，举到昏暗天光下久久端详，眼眶里原本呆滞的苍白魂火竟随之剧烈明灭起来。\n\n死灵契约能抹平名姓与年月，却未必能把生前刻进骨血里的习惯擦得一干二净。看着它浑身微微绷紧的姿态，你知道这缕残存执念既可能化作令人胆寒的本命专长，也可能勾起沉埋已久的死气暗伤。你拄着骨杖走近箱旁，决定如何引导这场迟来的生前共鸣。",
    Score = function( _event )
    {
        local units = S.undead().filter(function( _, bro )
        {
            if (!bro.isAlive() || bro.getFlags().has("PaleSoulbound") || bro.getFlags().has("PaleFormerLiving"))
                return false;
            if (!bro.getFlags().has("PaleLoreOrigin") || bro.getLevel() < 4 || S.uevtCount(bro, "origin_echo") >= 1)
                return false;
            return S.getUndeadBackground(bro) != null;
        });
        if (units.len() == 0)
            return 0;
        local matched = units.filter(function( _, bro )
        {
            local bias = S.originBiasTraitsFor(bro);
            return bias.len() > 0 && S.uevtHasAny(bro, bias);
        });
        if (matched.len() > 0)
        {
            _event.m.Candidates = matched;
            return 12.5;
        }
        _event.m.Candidates = units;
        return 5;
    },
    Options = [
        {
            Text = "顺势以死气唤醒它的生前本命专长。（2 点防腐尸骸）",
            Usable = @(_event) S.get("Reserve") >= 2,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "origin_echo");
                S.uevtAsset(_event, "reserve", -2);
                local bias = S.originBiasTraitsFor(bro);
                local granted = false;
                local posBias = [];
                foreach (tid in bias)
                    if (!S.isNegativeUndeadTrait(tid) && tid.find("trait.pale_") == 0 && !bro.getSkills().hasSkill(tid))
                        posBias.push(tid.slice("trait.pale_".len()));
                if (posBias.len() > 0)
                {
                    local pickKey = posBias[::Math.rand(0, posBias.len() - 1)];
                    granted = S.uevtGiveTrait(_event, bro, pickKey);
                }
                if (!granted)
                {
                    S.uevtStat(_event, bro, S.isArcher(bro) ? "RangedSkill" : "MeleeSkill", 3);
                    S.uevtXP(_event, bro, 400);
                }
                return "你顺着那缕微弱共鸣灌入防腐死气，将它生前打磨多年的本能重新钉回魂火深处。%undead%缓缓放下旧物起身归队，一举一动皆透出久违的老辣锋芒。";
            }
        },
        {
            Text = "以死灵契约斩断杂念，顺带剔除暗伤。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "origin_echo");
                if (!S.uevtRemoveOne(_event, bro, S.UndeadNegativeTraits))
                {
                    S.uevtStat(_event, bro, S.isArcher(bro) ? "RangedSkill" : "MeleeSkill", 2);
                    S.uevtStat(_event, bro, "Hitpoints", 4);
                }
                return "死人无须沉溺旧梦。你抬杖斩碎那缕牵绊，趁机顺着魂火脉络剜去了它躯壳里潜藏的顽疾；%undead%眼中的摇曳瞬间平息，重新化作冷酷无情的死兵。";
            }
        },
        {
            Text = "默许它守着旧物静坐至天明。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "origin_echo");
                S.uevtXP(_event, bro, 350);
                local living = S.uevtLiving(false);
                if (living != null)
                {
                    S.uevtMood(_event, living, true, "看见亡灵同袍对着旧物静坐到天明");
                    S.uevtStat(_event, living, "Bravery", 1);
                }
                return "你没有打扰它。这一夜%undead%静静守在废墟箱旁直到晨雾散尽，几个远远瞧见的活人弟兄神情复杂，心头对死者的畏惧倒似又淡了几分。";
            }
        }
    ]
};

// ---------------- 2.1.2 Three New Soulbound Exclusive World Events (200-380 chars prose) ----------------

S.UndeadEvents.sb_straining_chains <- {
    Title = "发烫的缚魂链", Image = "sb_straining_chains", Cooldown = 14,
    Text = "深夜的营地陷入死寂，唯独拴在%soulbound%脊骨与护喉间的黄铜缚魂链忽然烧得暗红发烫，沉重链环在暗影里绷得咯咯作响。它单膝压地稳住身躯，眼窝里的幽蓝魂火剧烈翻涌，生前统领军阵或纵横暗夜的凶悍傲气正与死灵契约激烈冲撞。\n\n几名值夜的活人弟兄提着火把远远退到木箱后头，连大气都不敢喘。虽然锁链一时还未崩断，但任凭这股反噬暗劲反复冲刷符环，早晚会拖垮它的气力，甚至令魂火顺着裂口外泄。你拄着骨杖缓步走近，思量着是重锻符环顺势同频，还是以铁腕强行压服这具凶灵。",
    Score = function( _event )
    {
        if (!S.uevtNight())
            return 0;
        local units = S.uevtSoulbounds().filter(@(_, bro) S.uevtCount(bro, "sb_straining_chains") < 2);
        return S.uevtWeight(_event, units, 8, ["trait.pale_sb_chain_backlash", "trait.pale_sb_cracked_shackle", "trait.pale_grudge"], 2.5);
    },
    Options = [
        {
            Text = "以防腐死气与工具重锻符环、理顺链脉。（2 点防腐尸骸、5 工具）",
            Usable = @(_event) S.get("Reserve") >= 2 && ::World.Assets.getArmorParts() >= 5,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "sb_straining_chains");
                S.uevtAsset(_event, "reserve", -2);
                S.uevtAsset(_event, "tools", -5);
                if (!S.uevtRemoveOne(_event, bro, ["trait.pale_sb_chain_backlash", "trait.pale_sb_cracked_shackle"]))
                {
                    if (::Math.rand(1, 100) <= 65 && S.uevtGiveTrait(_event, bro, "sb_chain_resonator"))
                    {
                    }
                    else
                    {
                        S.uevtStat(_event, bro, "MeleeSkill", 2);
                        S.uevtStat(_event, bro, "Stamina", 4);
                    }
                }
                return "你趁黄铜链环尚未冷却，用铁钳修平裂口并灌入死灵黑气。暗红灼光很快转作沉稳幽蓝，%soulbound%缓缓垂首，锁链反倒与你的法杖生出了几分微妙共鸣。";
            }
        },
        {
            Text = "取一条新的缚魂锁链烙入双层主仆契印。（1 条缚魂锁链）",
            Usable = @(_event) S.countItems("misc.pale_chain") >= 1,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "sb_straining_chains");
                S.uevtConsumeItem(_event, "misc.pale_chain");
                S.uevtRemoveOne(_event, bro, ["trait.pale_sb_chain_backlash", "trait.pale_sb_cracked_shackle"]);
                if (!S.uevtGiveTrait(_event, bro, "sb_chain_resonator"))
                {
                    S.uevtStat(_event, bro, "MeleeSkill", 3);
                    S.uevtStat(_event, bro, "MeleeDefense", 3);
                }
                S.uevtStat(_event, S.chief(), "Bravery", 2);
                return "你干脆再套上一重铭文铜链，以双环锁死它的凶魂。%soulbound%发出一声低沉闷响后彻底臣服，从此只要站在你的法杖近侧，战意便稳如磐石。";
            }
        },
        {
            Text = "亲自执杖彻夜镇压这股不甘残识。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "sb_straining_chains");
                S.uevtHurt(_event, bro, 0.15);
                S.uevtXP(_event, S.chief(), 450);
                S.uevtXP(_event, bro, 400);
                return "你没有浪费半点耗材，单凭枯骨法杖硬生生压着这具强敌僵持到天亮。%soulbound%的躯壳虽被反噬震损些许，你与它对死灵契约的掌控却一同精进。";
            }
        }
    ]
};

S.UndeadEvents.sb_crimson_hunt <- {
    Title = "暗夜的血腥归巢", Image = "sb_crimson_hunt", Cooldown = 16,
    Text = "后半夜换岗清点哨位时，原本立在尸车侧影里的%soulbound%竟不翼而飞，草地上只留着半截拖进浓雾密林的黄铜链痕。正当值夜活人握紧长矛惊疑不定时，一阵冷风掠过树梢，%soulbound%已悄无声息地落回林缘空地。\n\n它手里的兵刃正往下滴落温热兽血，脚边横躺着两头被瞬间撕开咽喉的灰毛恶狼，旁边还丢着一只不知从哪位倒霉盗匪身上扯来的旧皮囊。它垂眸敛去凶光，腕间锁链轻轻晃动，显然只是按捺不住捕食本能出去独自巡猎了一圈。你提灯扫过那滩狼血与猎物，很快拿定主意。",
    Score = function( _event )
    {
        if (!S.uevtNight())
            return 0;
        local t = ::World.State.getPlayer().getTile().Type, T = ::Const.World.TerrainType;
        if ([T.Forest, T.LeaveForest, T.AutumnForest, T.SnowyForest, T.Swamp, T.Hills, T.Steppe].find(t) == null)
            return 0;
        local units = S.uevtSoulbounds(["blood", "barrow"]).filter(@(_, bro) S.uevtCount(bro, "sb_crimson_hunt") < 2);
        return S.uevtWeight(_event, units, 8, ["trait.pale_sb_crimson_aristocrat", "trait.pale_sb_barrow_frostbite", "trait.pale_gnawing", "trait.pale_ghost_sun_shy"], 2.2);
    },
    Options = [
        {
            Text = "准它饮尽温血淬炼凶性，顺手稳固锁链。（1 点防腐尸骸）",
            Usable = @(_event) S.get("Reserve") >= 1,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "sb_crimson_hunt");
                S.uevtAsset(_event, "reserve", -1);
                S.uevtMoodAll(_event, false, "看见锁魂者在林边饮血猎兽");
                local cls = bro.getFlags().get("PaleSoulbound");
                local done = false;
                if (cls == "blood" && S.uevtRemoveOne(_event, bro, ["trait.pale_ghost_sun_shy"]))
                    done = true;
                if (!done)
                {
                    local sig = cls == "blood" ? "sb_crimson_aristocrat" : "sb_barrow_frostbite";
                    if (::Math.rand(1, 100) <= 65 && S.uevtGiveTrait(_event, bro, sig))
                        done = true;
                }
                if (!done)
                {
                    S.uevtStat(_event, bro, "MeleeSkill", 3);
                    S.uevtStat(_event, bro, "Initiative", 5);
                }
                return "你默许这头暗夜猎手享用战利品，同时以死灵黑气稳住腕间铜链。活人弟兄看得脊背发凉，可%soulbound%抬起头时，那股嗜血冷酷的杀伐气势已凌厉得叫人不敢直视。";
            }
        },
        {
            Text = "割取狼肉充作军粮，顺手翻检盗匪旧皮囊。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "sb_crimson_hunt");
                S.uevtItem(_event, "supplies/cured_venison_item");
                S.uevtAsset(_event, "money", ::Math.rand(70, 120));
                S.uevtXP(_event, bro, 250);
                return "白送上门的鲜肉和银币没有不要的道理。你命伙夫收拾起两头恶狼，又从皮囊里抖出一把沾血克朗；%soulbound%擦净刃口，安静退回了暗影之中。";
            }
        },
        {
            Text = "勒紧锁链责罚擅自离营，严立队列禁令。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "sb_crimson_hunt");
                S.uevtStat(_event, bro, "MeleeDefense", 2);
                S.uevtStat(_event, bro, "Bravery", 4);
                S.uevtMoodAll(_event, true, "安心于导师牢牢锁住了凶悍的锁魂者");
                return "无论生前多么桀骜，既入苍白战旗便容不得私自离列。你猛地收紧契约令它跪伏领罚，围观的活人弟兄顿时松了口气，觉得导师的缰绳果然攥得足够牢靠。";
            }
        }
    ]
};

S.UndeadEvents.sb_ancient_oath_echo <- {
    Title = "旧主残章的回响", Image = "sb_ancient_oath_echo", Cooldown = 16,
    Text = "阴云压低了散落断柱的古战场旧道，队列中的%soulbound%忽然放慢步子，低头凝视泥泞里半截镌着旧世军徽与祷文的残破铜铁。它胸前的黄铜锁链轻轻绷紧，却没有半点挣扎之意，只缓缓抬起伤痕累累的铁手按在胸前，朝荒芜天际行了一个早已绝迹百年的庄重古礼。\n\n随行的活人老兵看得暗暗凛然——哪怕成了死灵囚徒，这副强敌躯壳里沉淀的旧世宿卫誓、骑士铁律与古祭司威仪仍未彻底湮灭。你拄着骨杖驻足旁观，思量着是借这些古铁残章重修它的甲骨咒刻，还是干脆熔作军资赶路。",
    Score = function( _event )
    {
        if (S.uevtSinceVictory() > 36 && !::World.State.getPlayer().getTile().HasRoad)
            return 0;
        local units = S.uevtSoulbounds(["legion", "knight", "hex"]).filter(@(_, bro) S.uevtCount(bro, "sb_ancient_oath_echo") < 2);
        return S.uevtWeight(_event, units, 8, ["trait.pale_sb_imperial_aegis", "trait.pale_sb_rusted_caparison", "trait.pale_sb_cursed_scripture", "trait.pale_skel_heavy_frame", "trait.pale_sb_cracked_shackle"], 2.2);
    },
    Options = [
        {
            Text = "以古铁纹章重修它的甲骨与咒刻。（6 工具、80 克朗）",
            Usable = @(_event) ::World.Assets.getArmorParts() >= 6 && ::World.Assets.getMoney() >= 80,
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "sb_ancient_oath_echo");
                S.uevtAsset(_event, "tools", -6);
                S.uevtAsset(_event, "money", -80);
                if (!S.uevtRemoveOne(_event, bro, ["trait.pale_sb_cracked_shackle", "trait.pale_skel_heavy_frame"]))
                {
                    local cls = bro.getFlags().get("PaleSoulbound");
                    local sig = cls == "legion" ? "sb_imperial_aegis" : (cls == "knight" ? "sb_rusted_caparison" : "sb_cursed_scripture");
                    if (::Math.rand(1, 100) <= 65 && S.uevtGiveTrait(_event, bro, sig))
                    {
                    }
                    else
                    {
                        S.uevtStat(_event, bro, "MeleeDefense", 3);
                        S.uevtStat(_event, bro, "Hitpoints", 5);
                    }
                }
                return "你命人将那块古铜残章锤平铆进它的护胸与符环，顺带修补了多处暗裂。再站定列阵时，%soulbound%周身那股沉凝厚重的旧世威压仿佛彻底回到了巅峰。";
            }
        },
        {
            Text = "命它与队中活人老兵拆招演武，印证古法。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "sb_ancient_oath_echo");
                S.uevtXP(_event, bro, 350);
                local living = S.uevtLiving(true);
                if (living != null)
                {
                    S.uevtStat(_event, living, "MeleeSkill", 2);
                    S.uevtStat(_event, living, "Bravery", 2);
                    S.uevtMood(_event, living, true, "从锁魂者身上见识了失传古战法");
                }
                return "你在断柱旁划出空地，令%soulbound%收着杀意演示旧世战阵步法。几名活人老兵越看越心惊，一番拆解下来，对生死与搏杀的理解竟凭空深了一层。";
            }
        },
        {
            Text = "撬起残铁与碑底旧币充入辎重，命全军赶路。",
            Apply = function( _event )
            {
                local bro = _event.m.Target;
                S.uevtMark(bro, "sb_ancient_oath_echo");
                S.uevtAsset(_event, "tools", ::Math.rand(6, 9));
                if (::Math.rand(1, 100) <= 35)
                    S.uevtItem(_event, "loot/ancient_gold_coins_item");
                else
                    S.uevtAsset(_event, "money", ::Math.rand(80, 120));
                return "逝去的帝国早该化作眼前的军资。你收起铜牌和泥里的旧钱，轻敲骨杖唤回队伍；%soulbound%静静放下铁手，一言不发地重新迈入行军序列。";
            }
        }
    ]
};
