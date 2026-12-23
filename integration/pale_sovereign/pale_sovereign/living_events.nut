local S = ::PaleSovereign;

// 1.7.0 活人与亡灵的大地图随机事件（《活人与亡灵随机事件》），以及并肩 8 场胜仗后的适应事件。
// 与原版随机事件同池，共用 classes/pale_undead_event.nut；多角色用 Pools / Roles。

S.livingBros <- function()
{
    return this.humans().filter(@(_, bro) S.isLivingBro(bro));
};

S.residents <- function( _filter = null )
{
    return this.undead().filter(@(_, bro) bro.isAlive() && (_filter == null || _filter(bro)));
};

S.isSkeletonUnit <- function( _bro )
{
    local background = this.getUndeadBackground(_bro);
    return background != null && background.m.PaleSkeleton;
};

S.giveLivingTrait <- function( _event, _bro, _key )
{
    if (_bro == null || ::MSU.isNull(_bro))
        return false;
    local id = "trait.pale_" + _key;
    if (_bro.getSkills().hasSkill(id))
        return false;
    local trait = ::new("scripts/skills/traits/pale_undead_" + _key + "_trait");
    _bro.getSkills().add(trait);
    _bro.getSkills().update();
    _event.m.Effects.push({ id = 10, icon = trait.getIcon(), text = _bro.getName() + " 获得了【" + trait.getName() + "】" });
    return true;
};

S.moodBig <- function( _event, _bro, _reason )
{
    if (_bro == null || ::MSU.isNull(_bro))
        return;
    _bro.improveMood(3.0, _reason);
    _event.m.Effects.push({ id = 10, icon = ::Const.MoodStateIcon[_bro.getMoodState()], text = _bro.getName() + ::Const.MoodStateEvent[_bro.getMoodState()] });
};

S.CombatBackgrounds <- ["background.sellsword", "background.retired_soldier", "background.hedge_knight", "background.swordmaster",
    "background.militia", "background.gladiator", "background.squire", "background.deserter"];

S.UndeadEvents.living_borrow_lantern <- {
    Title = "借一盏灯", Image = "living_borrow_lantern", Cooldown = 15, RoleOrder = ["rookie", "skeleton"], MainRole = "skeleton",
    Text = "下半夜的寒雾顺着林缘漫进营地，火堆只剩几块噼啪轻响的暗红余炭。轮到%rookie%值夜，他入团没多久，抱着武器缩在车辕边，但凡林子里传来一声枯枝折断的脆响，他的肩膀便狠狠一抖，手里的油灯也跟着晃得影子乱蹿。\n\n正当他咬牙强撑眼皮时，身后暗影里忽然响起一阵极轻的骨节摩擦声。%rookie%险些喊出声，猛地回头举灯，却见%skeleton%正提着兵器无声走近。它既未发难，也不理会对方发白的脸色，只稳稳停在火光边缘的阴影里，眼眶中两点苍白魂火静静跳动，面朝漆黑荒野笔直立定，顺势替他挡住了最渗人的那片林地死角。\n\n你在帐帘缝隙后将这一切尽收眼底。一活一死相隔半步，一个捧着昏黄油灯，一个顶着冷白骨盔，竟就这么安安静静地并肩盯起了夜色。直到黎明换岗，%rookie%紧攥兵器的指节才一点点松开。",
    Score = function( _event )
    {
        if (!S.uevtNight())
            return 0;
        local rookies = S.livingBros().filter(@(_, bro) bro.getLevel() <= 4 && !S.isAcclimated(bro));
        local skeletons = S.residents(@(bro) S.isSkeletonUnit(bro));
        if (rookies.len() == 0 || skeletons.len() == 0)
            return 0;
        local favoredSk = skeletons.filter(@(_, bro) S.uevtHasAny(bro, ["trait.pale_sleepless", "trait.pale_skel_shield_lock", "trait.pale_archer_hollow_watch"]));
        _event.m.Pools = { rookie = rookies, skeleton = favoredSk.len() > 0 ? favoredSk : skeletons };
        local t = ::World.State.getPlayer().getTile().Type, T = ::Const.World.TerrainType;
        local score = [T.Swamp, T.Forest, T.LeaveForest, T.AutumnForest, T.SnowyForest].find(t) != null ? 13.5 : 9;
        return favoredSk.len() > 0 ? score * 1.4 : score;
    },
    Options = [
        {
            Text = "天亮后顺势替他破除心障，将其编入亡灵近侧。",
            Apply = function( _event )
            {
                local rookie = _event.role("rookie");
                S.giveLivingTrait(_event, rookie, "acclimated");
                S.uevtStat(_event, rookie, "Bravery", 3);
                S.uevtMood(_event, rookie, true, "不再害怕亡灵同袍");
                S.uevtXP(_event, _event.role("skeleton"), 300);
                return "次日拔营时，%rookie%再看那些白森森的战友已少了大半畏惧。他小声嘀咕着，比起满嘴谎话的活人佣兵，这具不声不响替自己盯了半宿梢的骷髅反倒更靠得住。";
            }
        },
        {
            Text = "命二人今后搭班列阵，磨合战中站位。",
            Apply = function( _event )
            {
                local rookie = _event.role("rookie");
                local skeleton = _event.role("skeleton");
                S.uevtStat(_event, rookie, "MeleeDefense", 2);
                S.uevtStat(_event, rookie, "Bravery", 1);
                local archer = S.isArcher(skeleton);
                S.uevtStat(_event, skeleton, archer ? "RangedDefense" : "MeleeDefense", archer ? 3 : 2);
                if (::Math.rand(1, 100) <= 45)
                {
                    if (archer)
                    {
                        if (!S.uevtGiveTrait(_event, skeleton, "archer_hollow_watch"))
                            S.uevtStat(_event, skeleton, "Stamina", 3);
                    }
                    else if (!S.uevtGiveTrait(_event, skeleton, "legion_discipline"))
                    {
                        S.uevtStat(_event, skeleton, "Stamina", 3);
                    }
                }
                return "你在战阵图上把这两个名字划到了一处。活人提防冷箭、死人硬扛劈砍，往后的厮杀里，一活一死互相补位的架势竟意外地稳固。";
            }
        },
        {
            Text = "多发半袋灯油，嘱咐他夜里不必独自硬撑。（25 克朗）",
            Usable = @(_event) ::World.Assets.getMoney() >= 25,
            Apply = function( _event )
            {
                S.uevtAsset(_event, "money", -25);
                S.uevtXP(_event, _event.role("rookie"), 200);
                foreach (bro in S.livingBros())
                    S.uevtMood(_event, bro, true, "守夜时多了灯油");
                local lantern = false;
                foreach (bro in ::World.getPlayerRoster().getAll())
                    foreach (item in bro.getItems().getAllItems())
                        if (item != null && item.getID() == "tool.pale_bone_lantern")
                            lantern = true;
                if (lantern)
                    S.uevtXP(_event, S.chief(), 100);
                return "你添了些好油和引火绳分给值夜的弟兄。营地里紧绷了几天的气氛随之松弛下来，%rookie%也不再把守夜当成送命的苦差事。";
            }
        }
    ]
};

S.UndeadEvents.living_payday_grumble <- {
    Title = "发薪日的嘲笑", Image = "living_payday_grumble", Cooldown = 3, RoleOrder = ["complainer", "zombie", "prodeath"], MainRole = "zombie",
    Text = "晌午发完军饷，营地里的气氛却没像往常那样松快下来。你刚合上账簿，就听见火堆旁传来几声阴阳怪气的嗤笑。%complainer%把刚领到的几枚克朗在掌心抛得叮当作响，眼睛却死死斜着不远处正在擦甲的%zombie%，嘴里故意拔高了嗓门，嚷嚷着活人拼死拼活就值这几个铜子，倒是一具连饭都不吃的臭尸体，身上套着的铁甲比大伙儿的还要厚实崭新。\n\n周围几个活人弟兄跟着起哄发笑，笑声里透着掩不住的酸气与怨怼。有人小声接茬，说活人挨了刀还得自己喝酒扛疼，死了说不定还要被填进尸车；反观那具行尸，压根听不懂嘲讽，只顾着低头笨拙地扣紧护肩皮带，发青的脸皮在日头下显得格外刺眼。\n\n抱怨声渐渐聚成一股暗流，连几个平日沉默的老兵也停下了手里的活计，齐刷刷地望向你的帐篷。这股火气若不趁早按下去，下次接战前怕是就要有人掉链子。",
    Score = function( _event )
    {
        if (S.uevtNight())
            return 0;
        local living = S.livingBros();
        local complainers = living.filter(@(_, bro) !S.isProDeath(bro) && (!S.isAcclimated(bro) || bro.getMoodState() < ::Const.MoodState.Euphoric));
        local zombies = S.residents(@(bro) !S.isSkeletonUnit(bro) && !S.isGhost(bro) && bro.getItems().getItemAtSlot(::Const.ItemSlot.Body) != null);
        if (living.len() < 2 || complainers.len() == 0 || zombies.len() == 0)
            return 0;
        zombies.sort(@(a, b) b.getItems().getItemAtSlot(::Const.ItemSlot.Body).getCondition() <=> a.getItems().getItemAtSlot(::Const.ItemSlot.Body).getCondition());
        _event.m.Pools = { complainer = complainers, zombie = [zombies[0]], prodeath = living.filter(@(_, bro) S.isProDeath(bro)) };
        return ::World.Assets.getMoney() < 1000 ? 11.2 : 8;
    },
    Options = [
        {
            Text = "加发一轮酒肉赏钱，安抚活人弟兄。（150 克朗）",
            Usable = @(_event) ::World.Assets.getMoney() >= 150,
            Apply = function( _event )
            {
                S.uevtAsset(_event, "money", -150);
                foreach (bro in S.livingBros())
                    S.uevtMood(_event, bro, true, "得了酒肉赏钱");
                S.uevtStat(_event, _event.role("complainer"), "Bravery", 1);
                return "你掀帘丢出一袋银币，命人去就近买酒添肉，顺带点明只要活人打得好，赏格绝不会亏待。火堆旁的酸话很快变成了碰杯的喧闹，风波就此平息。";
            }
        },
        {
            Text = "提杖走出帐篷，冷声立下战团规矩。",
            Apply = function( _event )
            {
                S.uevtStat(_event, S.chief(), "Bravery", 1);
                foreach (bro in S.livingBros())
                    if (!S.isProDeath(bro))
                        S.uevtMood(_event, bro, false, "被导师训斥");
                S.uevtXP(_event, _event.role("zombie"), 100);
                return "你提着骨杖站到人群正中，冷冷提醒他们，每回冲进敌阵硬吃头一轮重斧与箭雨的都是这些不会喊疼的死人——给肉盾穿好甲，省的是他们自己的命。火堆旁顿时鸦雀无声，众人只得闷头散去。";
            }
        },
        {
            Text = "让%prodeath%出面替这群活人算笔明白账。",
            Usable = @(_event) _event.role("prodeath") != null,
            Apply = function( _event )
            {
                foreach (bro in S.livingBros())
                    S.uevtMood(_event, bro, true, "听了一笔明白账");
                S.uevtStat(_event, _event.role("prodeath"), "Bravery", 2);
                local complainer = _event.role("complainer");
                S.uevtStat(_event, complainer, "Bravery", 1);
                if (::Math.rand(1, 100) <= 50)
                    S.giveLivingTrait(_event, complainer, "acclimated");
                return "%prodeath%咧嘴一笑，掰着指头替大伙儿算起了账：死人既不抢酒桶、也不分战利品，还替活人顶在最要命的缺口上挨刀，天底下哪找这么划算的买卖？%complainer%听得哑口无言，抓了抓后脑勺，也跟着自嘲地笑出了声。";
            }
        }
    ]
};

S.UndeadEvents.living_early_indenture <- {
    Title = "提前签好的卖身契", Image = "living_early_indenture", Cooldown = 20, RoleOrder = ["veteran"], MainRole = "veteran",
    Text = "深夜的营帐里只点着半截油蜡，帐帘忽然被人轻轻掀开。来人是%veteran%，他缓步挪进昏黄火光，身上那处永难痊愈的旧伤在夜风里隐隐作痛。你原以为他是来讨遣散费回乡养老的，可他只是沉默地走到案前，把随身兵刃横放桌上，又摸出一张按过暗红指印的粗羊皮纸推到你手边。\n\n他嗓音沙哑如砂纸磨铁，说自己这副残躯就算揣着银币回村，也不过是在干草堆里等死。他早见惯了常驻亡灵扛着断骨厮杀的模样，心里再无忌讳。只要你点头，他眼下便自愿减半军饷；等哪天真在战场上咽了气，不必入土，请导师亲手替他灌入黑气、换副好骨头，继续跟着老弟兄们走完剩下的路。\n\n蜡火在他布满疤痕的脸上跳动，那双浑浊的眼里没有半分求饶，只有看透生死的狠劲。你按住那张尚带体温的死契，沉默片刻，拿起了案头的骨笔。",
    Score = function( _event )
    {
        if (!S.uevtNight() || S.oath() == S.Oath.None || S.residents().len() == 0)
            return 0;
        local veterans = S.livingBros().filter(@(_, bro) bro.getLevel() >= 8 && !bro.getSkills().hasSkill("trait.pale_death_indenture")
            && bro.getSkills().query(::Const.SkillType.PermanentInjury).len() > 0);
        if (veterans.len() == 0)
            return 0;
        local heavy = veterans.filter(@(_, bro) bro.getSkills().query(::Const.SkillType.PermanentInjury).len() >= 2 || S.isAcclimated(bro));
        _event.m.Pools = { veteran = heavy.len() > 0 ? heavy : veterans };
        return heavy.len() > 0 ? 18 : 10;
    },
    Options = [
        {
            Text = "签下死契，许诺战死后亲手替他重塑骨肉。",
            Apply = function( _event )
            {
                S.giveLivingTrait(_event, _event.role("veteran"), "death_indenture");
                return "你在羊皮纸末尾烙下一枚苍白印记。%veteran%长长吐出一口浊气，仿佛卸下了压在心头许久的包袱，抓起兵器朝你重重一捶胸甲，转身大步走回了夜色之中。";
            }
        },
        {
            Text = "何必苦熬残躯？今夜便替你了断痛楚，重入队列。（4 点防腐尸骸、1 枚古代魂玉）",
            Usable = function( _event )
            {
                local veteran = _event.role("veteran");
                return veteran != null && !::MSU.isNull(veteran) && S.isLivingBro(veteran) && S.get("Reserve") >= 4 && S.countItems("misc.pale_jade") >= 1
                    && ::World.Assets.getStash().getNumberOfEmptySlots() >= veteran.getItems().getAllItems().len();
            },
            Apply = function( _event )
            {
                local veteran = _event.role("veteran");
                if (veteran == null || ::MSU.isNull(veteran) || !S.isLivingBro(veteran) || ::World.getPlayerRoster().getAll().find(veteran) == null)
                    return "这名老兵已不在队列之中。（未消耗材料）";
                if (S.get("Reserve") < 4 || S.countItems("misc.pale_jade") < 1)
                    return "所需材料不足，你挥手让%veteran%先退了下去。（未消耗材料）";
                local stash = ::World.Assets.getStash();
                local need = veteran.getItems().getAllItems().len();
                if (stash.getNumberOfEmptySlots() < need)
                    return "仓库空位不足（需要 " + need + " 格安放卸下的装备），你挥手让%veteran%先退了下去。（未消耗材料）";
                S.uevtAsset(_event, "reserve", -4);
                S.removeMaterial("jade");
                _event.m.Effects.push({ id = 10, icon = "ui/items/pale/jade.png", text = "失去 [color=" + ::Const.UI.Color.NegativeEventValue + "]1[/color] 古代魂玉" });
                local rec = S.snapshotBro(veteran);
                veteran.getItems().transferToStash(stash);
                ::World.getPlayerRoster().remove(veteran);
                local tier2 = S.canUseTierSystem();
                local undead = S.convertToUndead(rec, tier2);
                _event.m.Target = undead;
                if (_event.m.Roles != null)
                    _event.m.Roles["veteran"] <- undead;
                _event.m.Effects.push({ id = 10, icon = "ui/icons/special.png", text = undead.getName() + " 转为" + (tier2 ? "中阶" : "") + "常驻亡灵【" + undead.getBackground().getNameOnly() + "】，" + undead.getLevel() + " 级，获得【旧日同袍】" });
                S.uevtXP(_event, S.chief(), 500);
                return "你没有拖泥带水。冰冷的魂玉与死灵黑气很快吞没了最后一声闷哼，黎明破晓时，一具不再知晓疲惫与痛楚的熟悉身影重新站进了队列里，稳稳接回了自己用惯的旧兵刃。";
            }
        },
        {
            Text = "把死契烧进蜡火，劝他留着活命打完剩下的仗。",
            Apply = function( _event )
            {
                local veteran = _event.role("veteran");
                S.moodBig(_event, veteran, "导师烧掉了他的死契");
                S.uevtStat(_event, veteran, "Bravery", 2);
                S.uevtStat(_event, veteran, "Hitpoints", 3);
                foreach (bro in S.livingBros())
                    if (bro != veteran)
                        S.uevtMood(_event, bro, true, "导师不肯提前收活人的命");
                return "你把那张羊皮纸凑到蜡焰上烧成了一撮黑灰，拍着他的肩头说战团还没穷到要提前收活人的命。%veteran%怔了半晌，低头咧开缺牙的嘴笑了笑，默默把兵器重新挂回腰间。";
            }
        }
    ]
};

S.UndeadEvents.living_broken_prayer <- {
    Title = "半截断祷", Image = "living_broken_prayer", Cooldown = 15, RoleOrder = ["pious", "zombie"], MainRole = "zombie",
    Text = "月色冷得发青，营地早已沉入死寂，角落里却飘来一阵压得极低的祷告声。你循声拨开灌木，只见%pious%正跪在草地上，手里攥着一枚磨得发亮的旧护符，对着面前的%zombie%飞快地念着安魂经文。他声音抖得厉害，额头渗满冷汗，指尖还捏着一小撮不知从哪弄来的粗盐，正犹豫着要不要往行尸脑门上撒。\n\n%zombie%像截朽木般杵在原地，浑浊的眼珠直愣愣地回望着他，任凭那些斥退邪祟的圣词砸在自己发青的脸上，既没退后半步，也没冒出半缕黑烟。经文念到一半，%pious%的声音忽然卡在了喉咙里——他头一回真切地意识到，自己信了半辈子的神明根本没听见这声祈求，而眼前这具死尸，昨日才刚替他挡下一记劈向脑门的战斧。\n\n他攥着护符的指节发白，神情在虔诚与荒谬之间剧烈摇摆。你提着骨杖缓步走近，知道今夜正是决定他去留的关口。",
    Score = function( _event )
    {
        if (!S.uevtNight())
            return 0;
        local pious = S.livingBros().filter(@(_, bro) S.isPious(bro) && !bro.getSkills().hasSkill("trait.pale_fallen_saint"));
        local zombies = S.residents(@(bro) !S.isSkeletonUnit(bro) && !S.isGhost(bro));
        if (pious.len() == 0 || zombies.len() == 0)
            return 0;
        local favoredZ = zombies.filter(@(_, bro) S.uevtHasAny(bro, ["trait.pale_zombie_seeping_ichor", "trait.pale_zombie_charred_crust", "trait.pale_salted"]));
        _event.m.Pools = { pious = pious, zombie = favoredZ.len() > 0 ? favoredZ : zombies };
        local score = pious.filter(@(_, bro) bro.getMoodState() <= ::Const.MoodState.Neutral).len() > 0 ? 15 : 10;
        return favoredZ.len() > 0 ? score * 1.4 : score;
    },
    Options = [
        {
            Text = "趁势折断他的旧信仰，以死灵真理重塑心智。",
            Apply = function( _event )
            {
                local pious = _event.role("pious");
                pious.worsenMood(1.0, "丢掉了旧信仰");
                _event.m.Effects.push({ id = 10, icon = ::Const.MoodStateIcon[pious.getMoodState()], text = pious.getName() + ::Const.MoodStateEvent[pious.getMoodState()] });
                S.giveLivingTrait(_event, pious, "fallen_saint");
                S.uevtXP(_event, S.chief(), 100);
                return "你冷笑着点破真相：替他挡刀的是脚下这具行尸，而非高坐云端的虚无神祇。%pious%沉默良久，缓缓松开手，任那枚旧护符坠入泥泞，抬起头时眼底只剩冰冷的清醒。";
            }
        },
        {
            Text = "不加干涉，任他念完这场徒劳的安魂祷词。",
            Apply = function( _event )
            {
                local pious = _event.role("pious");
                S.uevtMood(_event, pious, true, "念完了一场安魂祷词");
                S.uevtStat(_event, pious, "Bravery", 2);
                S.giveLivingTrait(_event, pious, "acclimated");
                S.uevtXP(_event, _event.role("zombie"), 80);
                return "你没有出声打断。%pious%颤抖着念完最后一句经文，仿佛终于卸下了某种沉重的罪责，起身拍净膝上的泥土，再看向那具行尸的眼神竟多了几分古怪的平静。";
            }
        },
        {
            Text = "顺手收走他掌心的粗盐，拿来替行尸补敷创口。",
            Apply = function( _event )
            {
                local zombie = _event.role("zombie");
                zombie.setHitpoints(::Math.min(zombie.getHitpointsMax(), zombie.getHitpoints() + ::Math.floor(zombie.getHitpointsMax() * 0.25)));
                _event.m.Effects.push({ id = 16, icon = "ui/icons/health.png", text = zombie.getName() + " 恢复 25% 最大生命" });
                if (!S.uevtRemoveOne(_event, zombie, ["trait.pale_zombie_seeping_ichor"]))
                {
                    if (::Math.rand(1, 100) <= 40 && !S.uevtGiveTrait(_event, zombie, "salted"))
                    {
                        if (zombie.getSkills().hasSkill("trait.pale_salted") && !S.uevtGiveTrait(_event, zombie, "zombie_charred_crust"))
                            S.uevtStat(_event, zombie, "Hitpoints", 2);
                    }
                }
                local pious = _event.role("pious");
                pious.worsenMood(0.5, "祷告被导师打断");
                S.uevtXP(_event, pious, 80);
                return "你走上前掰开他的手指，把那撮粗盐全抹在了行尸肩头的旧裂口上，顺口夸了一句“正好缺这味防腐料”。%pious%张口结舌地僵在原地，半晌说不出一个字来。";
            }
        }
    ]
};

S.UndeadEvents.living_no_mercy_spar <- {
    Title = "不收力的陪练", Image = "living_no_mercy_spar", Cooldown = 5, RoleOrder = ["fighter", "skeleton"], MainRole = "skeleton",
    Text = "傍晚扎营不久，营地空地上便响起一阵密集刺耳的金铁交鸣。你以为有敌袭，抓起骨杖快步赶去，却见%fighter%正赤着胳膊挥汗如雨，与%skeleton%打得难解难分。围观的几名弟兄看得直咧嘴，连连往后退了两大步。\n\n寻常活人切磋总得收着三分力，免得失手卸了自家弟兄的胳膊，练久了反而畏手畏脚。可眼前这具骷髅既不知疼痛，也不怕磕崩骨头，招招都是古帝国军团里直奔咽喉与肋下的杀着。%fighter%显然打出了真火，每一剑都使出了十成狠劲，震得虎口发麻；%skeleton%的左肩虽已被劈出一道浅白豁口，反手挑刺的力道却丝毫不减。\n\n照这架势再硬碰硬地劈下去，活人迟早能在死斗里被古帝国战法逼出一身狠劲，可那具骷髅好不容易拼齐的骨头架子，怕是要先散成一地白碴。你抱着胳膊站在一旁，盘算着是赶紧喊停，还是顺水推舟。",
    Score = function( _event )
    {
        if (S.uevtNight())
            return 0;
        local fighters = S.livingBros().filter(@(_, bro) bro.getLevel() >= 3
            && bro.getBaseProperties().MeleeSkill >= bro.getBaseProperties().RangedSkill);
        local skeletons = S.residents(@(bro) (S.isSkeletonUnit(bro) && !S.isArcher(bro))
            || (S.isSoulbound(bro) && ["knight", "barrow", "blood"].find(bro.getFlags().get("PaleSoulbound")) != null));
        if (fighters.len() == 0 || skeletons.len() == 0)
            return 0;
        local favored = fighters.filter(@(_, bro) S.isAcclimated(bro) || S.CombatBackgrounds.find(S.backgroundID(bro)) != null);
        local favoredSk = skeletons.filter(@(_, bro) S.uevtHasAny(bro, ["trait.pale_skel_duelist_wrist", "trait.pale_skel_shield_lock", "trait.pale_skel_armor_breaker", "trait.pale_old_drill"]));
        _event.m.Pools = { fighter = favored.len() > 0 ? favored : fighters, skeleton = favoredSk.len() > 0 ? favoredSk : skeletons };
        local score = favored.len() > 0 ? 12 : 8;
        return favoredSk.len() > 0 ? score * 1.5 : score;
    },
    Options = [
        {
            Text = "备好骨胶与工具，准他们放手打完这一场。（1 点防腐尸骸、4 工具）",
            Usable = @(_event) S.get("Reserve") >= 1 && ::World.Assets.getArmorParts() >= 4,
            Apply = function( _event )
            {
                local fighter = _event.role("fighter");
                local skeleton = _event.role("skeleton");
                S.uevtAsset(_event, "reserve", -1);
                S.uevtAsset(_event, "tools", -4);
                S.uevtStat(_event, fighter, "MeleeSkill", 2);
                S.uevtStat(_event, fighter, "MeleeDefense", 1);
                S.uevtXP(_event, fighter, 300);
                S.uevtStat(_event, skeleton, "MeleeSkill", 2);
                S.uevtXP(_event, skeleton, 300);
                if (::Math.rand(1, 100) <= 35 && !S.uevtGiveTrait(_event, skeleton, "old_drill") && skeleton.getSkills().hasSkill("trait.pale_old_drill"))
                {
                    local altKeys = ["skel_duelist_wrist", "skel_armor_breaker"];
                    if (::Math.rand(0, 1) == 1) altKeys.reverse();
                    if (::Math.rand(1, 100) <= 40 && (S.uevtGiveTrait(_event, skeleton, altKeys[0]) || S.uevtGiveTrait(_event, skeleton, altKeys[1])))
                    {
                    }
                    else
                        S.uevtStat(_event, skeleton, "MeleeDefense", 1);
                }
                return "你挥手拦住想劝架的人，只等两人力竭停手才上前替骷髅粘合裂骨、重铆铁钉。%fighter%甩着发红的手腕哈哈大笑，这一场不留情面的死磕，抵得上半个月的寻常操练。";
            }
        },
        {
            Text = "敲杖改规矩，令%skeleton%只守不攻拆招喂招。",
            Apply = function( _event )
            {
                local fighter = _event.role("fighter");
                S.uevtStat(_event, fighter, "MeleeDefense", 2);
                S.uevtStat(_event, fighter, "Stamina", 2);
                S.uevtMood(_event, fighter, true, "和骷髅练了一场");
                S.uevtXP(_event, _event.role("skeleton"), 500);
                return "你敲响骨杖令骷髅收起杀招，专司格挡卸力。%fighter%虽没能劈个痛快，却在反复试探中摸清了古帝国军团的守势破绽，进退步法沉稳了不少。";
            }
        },
        {
            Text = "立刻喝止胡闹，战团的尸骨不是给活人砍着玩的。",
            Apply = function( _event )
            {
                local fighter = _event.role("fighter");
                local skeleton = _event.role("skeleton");
                fighter.worsenMood(0.5, "被导师喝止切磋");
                _event.m.Effects.push({ id = 10, icon = ::Const.MoodStateIcon[fighter.getMoodState()], text = fighter.getName() + ::Const.MoodStateEvent[fighter.getMoodState()] });
                S.uevtXP(_event, fighter, 60);
                skeleton.setHitpoints(::Math.min(skeleton.getHitpointsMax(), skeleton.getHitpoints() + ::Math.floor(skeleton.getHitpointsMax() * 0.15)));
                S.uevtXP(_event, skeleton, 80);
                return "你沉着脸拦在二人中间，提醒%fighter%重铆一副古骨架要耗多少工具与精力。%fighter%悻悻地收刃擦汗，围观的弟兄也一哄而散。";
            }
        }
    ]
};

S.UndeadEvents.living_ale_for_the_dead <- {
    Title = "倒在骨脚边的麦酒", Image = "living_ale_for_the_dead", Cooldown = 45, RoleOrder = ["living", "undead"], MainRole = "undead",
    Text = "恶战过后的头一夜总是格外难熬。大部分弟兄灌完劣酒便钻进帐篷蒙头大睡，唯有%living%拎着半壶麦酒，独自晃到营地边缘的暗影里，一屁股坐在了正在原地待命的%undead%脚边。\n\n他先仰头灌了一大口，接着又把壶口微微倾斜，将半杯泛着泡沫的麦酒缓缓倒在了那双沾满血泥的骨靴旁。借着酒劲，%living%絮絮叨叨地说了起来——先是咒骂白天差点劈碎自己头盔的敌人，随后嗓音渐渐低下去，开始说起早已记不清模样的旧家，以及夜里总也闭不上的眼睛。%undead%既不插嘴，也不嘲笑，只静静垂着头立在风里，空洞的目光落在那摊迅速渗入泥土的酒渍上。\n\n活人之间总有藏不住的猜忌与讥讽，反倒是一具绝不会泄密的死人，成了营地里最好的听众。你站在一旁暗处听了几句，思量着要不要走过去打破这片刻的安宁。",
    Score = function( _event )
    {
        if (!S.uevtNight() || S.uevtSinceVictory() > 48 || S.get("AleEvents") >= 2)
            return 0;
        local living = S.livingBros();
        local undead = S.residents();
        if (living.len() == 0 || undead.len() == 0)
            return 0;
        local sad = living.filter(@(_, bro) bro.getHitpoints() < bro.getHitpointsMax() || bro.getMoodState() <= ::Const.MoodState.Neutral);
        _event.m.Pools = { living = sad.len() > 0 ? sad : living, undead = undead };
        return sad.len() > 0 ? 12.8 : 8;
    },
    Options = [
        {
            Text = "悄悄退回暗影，把这一夜留给他们。",
            Apply = function( _event )
            {
                S.set("AleEvents", S.get("AleEvents") + 1);
                local living = _event.role("living");
                S.moodBig(_event, living, "在亡灵脚边倒了半夜苦水");
                S.uevtStat(_event, living, "Bravery", 2);
                S.giveLivingTrait(_event, living, "acclimated");
                S.uevtXP(_event, _event.role("undead"), 100);
                return "你轻手轻脚地退回帐篷，没有惊动那一活一死。次日天明时，%living%眼底的阴郁散得一干二净，整装列队时还顺手替%undead%扶正了歪斜的护肩。";
            }
        },
        {
            Text = "走过去添一壶好酒，敬生者也敬死者。（40 克朗）",
            Usable = @(_event) ::World.Assets.getMoney() >= 40,
            Apply = function( _event )
            {
                S.set("AleEvents", S.get("AleEvents") + 1);
                S.uevtAsset(_event, "money", -40);
                foreach (bro in S.livingBros())
                    S.uevtMood(_event, bro, true, "敬了生者也敬了死者");
                local living = _event.role("living");
                local undead = _event.role("undead");
                S.uevtStat(_event, living, "Bravery", 2);
                S.uevtStat(_event, living, "Hitpoints", 2);
                S.uevtStat(_event, undead, "Hitpoints", 3);
                if (::Math.rand(1, 100) <= 40 && !S.uevtGiveTrait(_event, undead, "grudge") && undead.getSkills().hasSkill("trait.pale_grudge"))
                    S.uevtStat(_event, undead, "MeleeDefense", 1);
                return "你从辎重车里拎出一壶烈酒放下，说了句简短的祝词。陆续被酒香引来的几名老兵也默契地各倒了一口敬在地上，营地里那股生与死的隔阂，仿佛在酒气里悄然化开了几分。";
            }
        },
        {
            Text = "上前拧上酒壶，训斥他别把酒水糟蹋在死人身上。",
            Apply = function( _event )
            {
                S.set("AleEvents", S.get("AleEvents") + 1);
                local living = _event.role("living");
                living.worsenMood(1.0, "被导师夺了酒壶");
                _event.m.Effects.push({ id = 10, icon = ::Const.MoodStateIcon[living.getMoodState()], text = living.getName() + ::Const.MoodStateEvent[living.getMoodState()] });
                S.uevtItem(_event, "supplies/ground_grains_item");
                S.uevtXP(_event, S.chief(), 60);
                return "你冷着脸夺过酒壶，提醒他死人不需要怜悯，活人更不该拿军粮买醉。%living%讪讪地抹了把嘴起身回营，临走前还是回头看了一眼站在风里的沉默身影。";
            }
        }
    ]
};

// 并肩 8 场胜仗后：凡人背景的活人适应亡灵同袍
S.UndeadEvents.living_acclimation <- {
    Title = "见怪不怪", Image = "living_acclimation", Cooldown = 1, RoleOrder = ["living"], MainRole = "living",
    Text = "收队时，%living%顺手替身边那具骷髅扶正了歪掉的头盔，又帮行尸把松开的护肩扣好，动作熟得像在整理自己的行李。他自己都没注意到，从什么时候起，夜里听见骨节咔哒作响，他已经不会再惊醒了。\n\n和死人并肩打完这么多仗，该怕的早就怕过了。",
    Score = function( _event )
    {
        local list = S.acclimationCandidates();
        if (list.len() == 0)
            return 0;
        _event.m.Pools = { living = list };
        return 40;
    },
    Options = [
        {
            Text = "“习惯就好。”",
            Apply = function( _event )
            {
                local living = _event.role("living");
                S.giveLivingTrait(_event, living, "acclimated");
                return "从今往后，%living%再不会被亡灵同袍吓得心神不宁。";
            }
        }
    ]
};

// ---------------- 活人背景专属大地图事件（6 个） ----------------

// Helper: find one salt or beast-hide/trophy material in stash for Black-Thread Stitching.
S.findBlackStitchMaterial <- function()
{
    if (!("Assets" in ::World) || ::World.Assets == null || ::World.Assets.getStash() == null)
        return null;
    local exactIds = [
        "misc.salt",
        "misc.unhold_hide",
        "misc.direwolf_pelt",
        "misc.hyena_fur",
        "misc.lindwurm_scales",
        "misc.webknecht_silk",
        "misc.serpent_skin",
        "misc.alp_skin",
        "misc.nachzehrer_horn",
        "misc.kraken_tentacle"
    ];
    foreach (item in ::World.Assets.getStash().getItems())
    {
        if (item == null)
            continue;
        local id = item.getID();
        if (exactIds.find(id) != null)
            return id;
        if (id.find("misc.") == 0 && (id.find("pelt") != null || id.find("hide") != null || id.find("fur") != null
            || id.find("silk") != null || id.find("skin") != null || id.find("scales") != null))
            return id;
    }
    return null;
};

// Helper: Fisher-Yates shuffle without external array-shuffle dependency.
S.uevtShuffle <- function( _arr )
{
    for (local i = _arr.len() - 1; i > 0; --i)
    {
        local j = ::Math.rand(0, i);
        local tmp = _arr[i];
        _arr[i] = _arr[j];
        _arr[j] = tmp;
    }
    return _arr;
};

// 1. 《换一副不疼的骨头》：残废 / 乞丐带永久伤且参战 ≥ 3 场，可跳过 8 级要求提前 2 尸骸转化
S.UndeadEvents.living_cripple_bones <- {
    Title = "换一副不疼的骨头", Image = "living_ritual", Cooldown = 25, RoleOrder = ["cripple"], MainRole = "cripple",
    Text = "后半夜雨气湿冷，%cripple%一瘸一拐地摸进你的帐篷。他扯开沾满泥浆的破袄，露出那处每逢阴天便钻心抽痛的残缺旧伤，喉结艰难地滚动了一下。\n\n“导师，我这副破身子从进团前就烂透了，这些日子跟着大伙儿拼过几场，也算替自己挣过几回脸面。”他盯着帐外那排静默伫立的常驻亡灵，眼里竟没有恐惧，反倒透出一股近乎解脱的渴望，“您手底下那些骨头架子从不喊冷，也不会半夜疼得睡不着。听说常人得立够大功才配换身子——可我怕熬不到那一天。您只管拿我去吧，替我换一副不疼的骨头，我照样替您往前冲。”",
    Score = function( _event )
    {
        if (S.residents().len() == 0)
            return 0;
        local list = S.livingBros().filter(function( _, bro )
        {
            local norm = S.normalizeBgID(S.backgroundID(bro));
            if (norm != "background.cripple" && norm != "background.beggar")
                return false;
            if (S.uevtCount(bro, "cripple_bones") > 0)
                return false;
            if (bro.getSkills().query(::Const.SkillType.PermanentInjury).len() <= 0)
                return false;
            local wins = 0;
            try { wins = bro.getLifetimeStats().Battles; } catch (e) { wins = 0; }
            local uWins = bro.getFlags().has("PaleUndeadWins") ? bro.getFlags().getAsInt("PaleUndeadWins") : 0;
            return wins >= 3 || uWins >= 3;
        });
        if (list.len() == 0)
            return 0;
        _event.m.Pools = { cripple = list };
        local heavy = list.filter(@(_, b) b.getSkills().query(::Const.SkillType.PermanentInjury).len() >= 2 || S.isAcclimated(b));
        return heavy.len() > 0 ? 18 : 13;
    },
    Options = [
        {
            Text = "成全他的请求，以 2 点防腐尸骸提前重塑亡灵躯壳。（免除 8 级门槛）",
            Usable = function( _event )
            {
                local bro = _event.role("cripple");
                return bro != null && !::MSU.isNull(bro) && S.isLivingBro(bro) && S.get("Reserve") >= 2
                    && ::World.Assets.getStash().getNumberOfEmptySlots() >= bro.getItems().getAllItems().len();
            },
            Apply = function( _event )
            {
                local bro = _event.role("cripple");
                if (bro == null || ::MSU.isNull(bro) || !S.isLivingBro(bro) || ::World.getPlayerRoster().getAll().find(bro) == null)
                    return "此人已不在战团名册之中。（未消耗材料）";
                if (S.get("Reserve") < 2)
                    return "营中防腐尸骸不足 2 点，你只得令他先退下歇息。（未消耗材料）";
                local stash = ::World.Assets.getStash();
                local need = bro.getItems().getAllItems().len();
                if (stash.getNumberOfEmptySlots() < need)
                    return "仓库空位不足（需要 " + need + " 格安放卸下的装备），仪式暂时搁置。（未消耗材料）";
                S.uevtAsset(_event, "reserve", -2);
                local tier2 = bro.getLevel() >= S.ConvertLevel && S.canUseTierSystem();
                local rec = S.snapshotBro(bro);
                bro.getItems().transferToStash(stash);
                ::World.getPlayerRoster().remove(bro);
                local undead = S.convertToUndead(rec, tier2);
                _event.m.Target = undead;
                if (_event.m.Roles != null)
                    _event.m.Roles["cripple"] <- undead;
                _event.m.Effects.push({ id = 10, icon = "ui/icons/special.png",
                    text = undead.getName() + " 提前转为" + (tier2 ? "中阶" : "") + "常驻亡灵【" + undead.getBackground().getNameOnly() + "】，" + undead.getLevel() + " 级，摆脱了凡胎痛楚" });
                S.uevtXP(_event, S.chief(), 250);
                return "你没有多言，只在冷火旁亲手替他合上了眼皮。苍白死气涌入残缺的筋骨，天明时重新站起的那具身影步履沉稳，再也不用拖着那条发疼的坏腿在泥地里挣扎。";
            }
        },
        {
            Text = "按住他的肩头，劝他留着活命和弟兄们并肩走下去。",
            Apply = function( _event )
            {
                local bro = _event.role("cripple");
                S.uevtMark(bro, "cripple_bones");
                S.moodBig(_event, bro, "导师留住了他的活命");
                S.uevtStat(_event, bro, "Bravery", 3);
                S.uevtStat(_event, bro, "Hitpoints", 4);
                S.giveLivingTrait(_event, bro, "acclimated");
                return "你递给他半壶烈酒，冷声说战团养得起一具喘气的残躯，轮不到他急着躺进棺材。%cripple%红着眼眶把酒一口闷干，抹了把脸，抓起旧兵器大步走回了篝火旁。";
            }
        }
    ]
};

// 2. 《火刑架下的旧账》：猎巫人或【堕落圣徒】在立誓且击败过圣教军后触发
S.UndeadEvents.living_pyre_ledger <- {
    Title = "火刑架下的旧账", Image = "crusader_edict", Cooldown = 20, RoleOrder = ["avenger"], MainRole = "avenger",
    Text = "营火将熄时，%avenger%把一卷焦黑卷边的羊皮纸拍在了你的案桌上。纸页上满是净世圣廷内部的暗记、巡逻路线与几桩被压下的火刑记录——有些批注甚至是他当年亲手写下的。\n\n“圣廷那帮伪君子嘴上念着净世救赎，背地里烧死的无辜人比亡灵杀的还多。”%avenger%的指尖死死按在一枚红蜡封印上，嗓音冷得像冰，“我熟透了他们的补给暗号，也懂他们给圣器祝圣时留下的破绽。导师，这笔旧账该怎么算，您拿主意。”",
    Score = function( _event )
    {
        if (S.oath() == S.Oath.None || S.get("CrusaderWins") <= 0)
            return 0;
        local list = S.livingBros().filter(function( _, bro )
        {
            local norm = S.normalizeBgID(S.backgroundID(bro));
            return norm == "background.witchhunter" || norm == "background.rf_witchhunter"
                || bro.getSkills().hasSkill("trait.pale_fallen_saint");
        });
        if (list.len() == 0)
            return 0;
        _event.m.Pools = { avenger = list };
        local hasDesec = ("desecratableStashItems" in S) && S.desecratableStashItems().len() > 0;
        return hasDesec ? 19 : 13;
    },
    Options = [
        {
            Text = "顺着密线标出一处圣教据点，传令全军备战清剿。",
            Apply = function( _event )
            {
                local avenger = _event.role("avenger");
                local campName = ("revealCrusaderCamp" in S) ? S.revealCrusaderCamp(true) : null;
                S.set("NextCrusaderResolveBonus", 10);
                if (campName != null)
                    _event.m.Effects.push({ id = 10, icon = "ui/icons/vision.png", text = "在地图上标出圣教据点【" + campName + "】" });
                _event.m.Effects.push({ id = 10, icon = "ui/icons/bravery.png", text = "下场对阵净世圣廷战斗：全队决心 [color=" + ::Const.UI.Color.PositiveEventValue + "]+10[/color]" });
                S.uevtStat(_event, avenger, "Bravery", 2);
                S.uevtMood(_event, avenger, true, "即将向净世圣廷讨回旧账");
                return campName != null
                    ? ("%avenger%用炭笔在行军图上狠狠圈出【" + campName + "】的位置，又把圣廷哨兵换岗的死角一一讲给全队听。营中战意陡升，人人都在等下一场正面撞上圣教军团。")
                    : "圣廷在近处的营垒早已尽数暴露，%avenger%干脆把教廷阵型的破绽讲了个通透，令全队在下一场对阵圣教军团时底气大增。";
            }
        },
        {
            Text = "借他熟知的祝圣破绽，当场免费亵渎一件仓库里的圣教祝圣装备。",
            Usable = @(_event) ("desecratableStashItems" in S) && S.desecratableStashItems().len() > 0,
            Apply = function( _event )
            {
                local avenger = _event.role("avenger");
                local items = S.desecratableStashItems();
                if (items.len() == 0)
                    return "仓库中已无可供亵渎的祝圣圣器。";
                local chosen = items[0];
                local oldName = chosen.getName();
                S.desecrateCrusaderItem(chosen);
                _event.m.Effects.push({ id = 10, icon = "ui/items/" + chosen.getIcon(),
                    text = "免费亵渎【" + oldName + "】→【" + chosen.getName() + "】（亡灵可穿戴）" });
                S.uevtXP(_event, S.chief(), 300);
                S.uevtXP(_event, avenger, 250);
                return "%avenger%冷笑着在圣徽核心划出三道逆向刻痕，你顺势灌入一缕幽蓝魂火。只听一声轻响，【" + oldName + "】上刺眼的圣光应声熄灭，化作了听候亡者驱使的【" + chosen.getName() + "】。";
            }
        },
        {
            Text = "先收好这份密档，免得全军被旧恨冲昏头脑。",
            Apply = function( _event )
            {
                local avenger = _event.role("avenger");
                S.uevtXP(_event, avenger, 150);
                S.uevtStat(_event, avenger, "Bravery", 1);
                return "你把那卷焦黑羊皮纸收入行囊。%avenger%虽有些不甘，也明白对付圣廷急不得，沉默着退回了自己的岗哨。";
            }
        }
    ]
};

// 3. 《黑线走针》：5 级以上裁缝 + 常驻行尸/幽魂 + 仓库矿盐或兽皮
S.UndeadEvents.living_black_stitch <- {
    Title = "黑线走针", Image = "reserve_workshop", Cooldown = 18, RoleOrder = ["tailor", "undead"], MainRole = "undead",
    Text = "营地工棚里亮着一盏孤灯，%tailor%正戴着皮指套，借着火光仔细端详着站在面前的%undead%。他手边摆着浸过松脂与黑醋的粗麻线、三枚弯头骨针，还有一叠从战利品里挑出的边角料。\n\n“寻常裁缝只缝绸缎棉衣，可跟着导师久了，我也摸出了点偏门手艺。”%tailor%推了推鼻梁，眼中闪着匠人特有的亢奋，“只要借我仓库里一袋粗盐或一张兽皮，我就能顺着筋络和魂衣的薄弱处走一趟密针——缝好了能叫它结实一大截；当然，活计精细，也有小概率失手绷断。”",
    Score = function( _event )
    {
        if (S.findBlackStitchMaterial() == null)
            return 0;
        local tailors = S.livingBros().filter(@(_, bro) S.normalizeBgID(S.backgroundID(bro)) == "background.tailor" && bro.getLevel() >= 5);
        local targets = S.residents(@(bro) !S.isSkeletonUnit(bro) && !S.isSoulbound(bro));
        if (tailors.len() == 0 || targets.len() == 0)
            return 0;
        _event.m.Pools = { tailor = tailors, undead = targets };
        return S.uevtNight() ? 15 : 11;
    },
    Options = [
        {
            Text = "准他取仓库里一份粗盐或兽皮，替%undead%精工加固。（消耗 1 份材料）",
            Usable = @(_event) S.findBlackStitchMaterial() != null,
            Apply = function( _event )
            {
                local tailor = _event.role("tailor");
                local undead = _event.role("undead");
                local matId = S.findBlackStitchMaterial();
                if (matId == null || !S.uevtConsumeItem(_event, matId))
                    return "仓库里的材料已先一步用尽，缝补只得作罢。";
                if (::Math.rand(1, 100) <= 82)
                {
                    local gaveTrait = false;
                    if (S.isGhost(undead))
                    {
                        local gPool = ["ghost_condensed", "ghost_ethereal", "ghost_ice_shroud", "ghost_nightmist"];
                        S.uevtShuffle(gPool);
                        foreach (tk in gPool)
                        {
                            if (S.uevtGiveTrait(_event, undead, tk))
                            {
                                gaveTrait = true;
                                break;
                            }
                        }
                        if (!gaveTrait)
                        {
                            S.uevtStat(_event, undead, "Hitpoints", 10);
                            S.uevtStat(_event, undead, "MeleeDefense", 2);
                        }
                    }
                    else
                    {
                        if (::Math.rand(1, 100) <= 50)
                        {
                            local zPool = ["thick_hide", "salted", "zombie_iron_sinew", "zombie_charred_crust"];
                            S.uevtShuffle(zPool);
                            foreach (tk in zPool)
                            {
                                if (S.uevtGiveTrait(_event, undead, tk))
                                {
                                    gaveTrait = true;
                                    break;
                                }
                            }
                        }
                        if (!gaveTrait)
                        {
                            S.uevtStat(_event, undead, "Hitpoints", 10);
                            S.uevtStat(_event, undead, "Stamina", 2);
                        }
                    }
                    S.uevtXP(_event, tailor, 250);
                    S.uevtMood(_event, tailor, true, "完成了一件惊世骇俗的黑线缝活");
                    return "弯针在昏黄灯光下上下翻飞，%tailor%屏住呼吸足足忙活了两个时辰。最后一针落结时，黑线仿佛长进了%undead%的躯壳之中，整具亡灵透出一股令人心安的沉厚气息。";
                }
                else
                {
                    tailor.worsenMood(1.0, "黑线缝补失手绷裂了材料");
                    _event.m.Effects.push({ id = 10, icon = ::Const.MoodStateIcon[tailor.getMoodState()], text = tailor.getName() + ::Const.MoodStateEvent[tailor.getMoodState()] });
                    S.uevtAsset(_event, "reserve", 2);
                    S.uevtXP(_event, tailor, 100);
                    return "眼看快要收口，一根浸药粗线却骤然崩断，带着刚贴上去的辅料滑落一地。%tailor%懊恼地直拍大腿，好在切下来的浸盐碎料还能回收进尸骸库里充作备料。";
                }
            }
        },
        {
            Text = "别折腾主躯了，顺手替它收紧护具与绷带即可。",
            Apply = function( _event )
            {
                local tailor = _event.role("tailor");
                local undead = _event.role("undead");
                undead.setHitpoints(::Math.min(undead.getHitpointsMax(), undead.getHitpoints() + ::Math.floor(undead.getHitpointsMax() * 0.25)));
                _event.m.Effects.push({ id = 16, icon = "ui/icons/health.png", text = undead.getName() + " 恢复 25% 最大生命" });
                S.uevtXP(_event, tailor, 120);
                S.uevtXP(_event, undead, 150);
                return "%tailor%应声收起弯针，只替%undead%把松脱的绑带与甲衬逐一扎紧。虽无奇效，却也稳妥省料。";
            }
        }
    ]
};

// 4. 《断戟上的旧军号》：历史学家 + 常驻近战骷髅/军团锁魂者
S.UndeadEvents.living_old_legion_horn <- {
    Title = "断戟上的旧军号", Image = "ruin_treasure", Cooldown = 22, RoleOrder = ["historian", "skeleton"], MainRole = "skeleton",
    Text = "午后休整时，%historian%忽然蹲在%skeleton%身旁一动不动，手里举着一块磨得发亮的铜片，眼睛瞪得滚圆。你走近一看，那原是嵌在骷髅旧甲内衬里的一枚古帝国军团编号铭牌，上面的拉丁刻纹竟还辨认得出。\n\n“错不了！这是当年驻守北境长墙的第七重步军团！”%historian%激动得嗓音发颤，翻出随身携带的残破史籍对照起来，“史书上连这支军团的操典口令和当年埋骨的营垒方位都记着一二——导师，您想先唤醒它骨头里的旧操法，还是顺藤摸瓜去找那处沉睡的古遗址？”",
    Score = function( _event )
    {
        local historians = S.livingBros().filter(@(_, bro) S.normalizeBgID(S.backgroundID(bro)) == "background.historian");
        local skels = S.residents(@(bro) (S.isSkeletonUnit(bro) && !S.isArcher(bro))
            || (S.isSoulbound(bro) && bro.getFlags().get("PaleSoulbound") == "legion"));
        if (historians.len() == 0 || skels.len() == 0)
            return 0;
        _event.m.Pools = { historian = historians, skeleton = skels };
        return S.uevtNight() ? 11 : 15;
    },
    Options = [
        {
            Text = "照着史籍里的旧军团口令逐条校对，唤醒%skeleton%的战阵记忆。",
            Apply = function( _event )
            {
                local historian = _event.role("historian");
                local skeleton = _event.role("skeleton");
                S.uevtStat(_event, skeleton, "MeleeSkill", 2);
                S.uevtStat(_event, skeleton, "MeleeDefense", 2);
                S.uevtXP(_event, historian, 250);
                S.uevtMood(_event, historian, true, "亲眼印证了古帝国军团操典");
                return "%historian%清了清嗓子，用晦涩的古语念出一串失传已久的列阵口令。%skeleton%空洞的眼眶骤然亮起幽火，骨臂本能地抬盾横戟，动作竟比先前利落稳健了许多。";
            }
        },
        {
            Text = "按编号追索该军团当年的驻防地，在地图上标出一处古代遗址。",
            Apply = function( _event )
            {
                local historian = _event.role("historian");
                local name = S.revealAncient(false, true, true, false);
                if (name == null)
                    name = S.revealAncient(false, false, true, false);
                S.uevtXP(_event, historian, 200);
                S.uevtStat(_event, historian, "Bravery", 1);
                if (name != null)
                {
                    _event.m.Effects.push({ id = 10, icon = "ui/icons/vision.png", text = "在地图上标出古代遗址【" + name + "】" });
                    return "%historian%铺开泛黄地图反复比对山川古名，终于用羽毛笔圈出了【" + name + "】的准确方位。那处沉睡多年的古冢，此刻已尽数落入你的掌中。";
                }
                S.uevtAsset(_event, "money", 250);
                return "史官反复比对后发现附近的古军团遗迹早已被你们踏遍，只得把那枚铭牌仔细拓印下来，转手卖给了路过的藏书商，替战团换回一笔克朗。";
            }
        }
    ]
};

// 5. 《死人也认军鼓》：老兵 / 剑圣 + 至少 3 名常驻骷髅
S.UndeadEvents.living_dead_march_drum <- {
    Title = "死人也认军鼓", Image = "undead_midnight_drill", Cooldown = 18, RoleOrder = ["veteran", "sk1", "sk2"], MainRole = "sk1",
    Text = "入夜后的营地空地上忽地响起一阵沉稳低缓的木鼓声。你掀帘望去，只见%veteran%正坐在一只翻扣的木桶旁，拿两截断矛杆有板有眼地敲着行军拍子；而在他面前的月光下，%sk1%、%sk2%以及队列里其余几具骷髅，竟真的顺着鼓点整齐划一地迈步、举盾、变阵。\n\n“活人新兵教十遍还老顺拐，这帮死人倒听得懂老规矩。”%veteran%看见你走来，难得露出一丝带着烟火气的冷笑，“军鼓一响，它们骨子里那点军营本能全回来了。导师，今晚要练盾阵稳脚，还是拆招练杀着？”",
    Score = function( _event )
    {
        local vets = S.livingBros().filter(function( _, bro )
        {
            local norm = S.normalizeBgID(S.backgroundID(bro));
            return norm == "background.retired_soldier" || norm == "background.swordmaster"
                || norm == "background.rf_old_swordmaster" || norm == "background.rf_renowned_swordmaster";
        });
        local skels = S.residents(@(bro) S.isSkeletonUnit(bro) && !S.isSoulbound(bro));
        if (vets.len() == 0 || skels.len() < 3)
            return 0;
        _event.m.Pools = { veteran = vets, sk1 = skels, sk2 = skels };
        return S.uevtNight() ? 16 : 11;
    },
    Options = [
        {
            Text = "准他擂鼓操演盾步合阵，磨出滴水不漏的防守架势。",
            Apply = function( _event )
            {
                local veteran = _event.role("veteran");
                local sk1 = _event.role("sk1");
                local sk2 = _event.role("sk2");
                if (sk1 != null) S.uevtStat(_event, sk1, "MeleeDefense", 2);
                if (sk2 != null) S.uevtStat(_event, sk2, "MeleeDefense", 2);
                S.uevtXP(_event, veteran, 200);
                S.uevtMood(_event, veteran, true, "听见了整齐划一的军鼓步点");
                return "木鼓声从慢转急，%sk1%与%sk2%在老兵的喝令下反复演练错步补防。等到天际泛白，两具骷髅持盾架刃的章法已沉稳得如同生前精锐。";
            }
        },
        {
            Text = "命他改练破阵杀着，让两具骷髅把实战经验吃透。",
            Apply = function( _event )
            {
                local veteran = _event.role("veteran");
                local sk1 = _event.role("sk1");
                local sk2 = _event.role("sk2");
                if (sk1 != null) S.uevtXP(_event, sk1, 600);
                if (sk2 != null) S.uevtXP(_event, sk2, 600);
                S.uevtXP(_event, veteran, 200);
                S.uevtStat(_event, veteran, "Bravery", 1);
                return "%veteran%换了急促的突击鼓点，亲自持木棍上场喂招。一场高强度夜练下来，两具骷髅对进退时机的拿捏大有长进。";
            }
        },
        {
            Text = "荒野夜深不宜生事，命他收鼓歇息。",
            Apply = function( _event )
            {
                local veteran = _event.role("veteran");
                local sk1 = _event.role("sk1");
                local sk2 = _event.role("sk2");
                veteran.worsenMood(0.5, "夜练被导师叫停");
                _event.m.Effects.push({ id = 10, icon = ::Const.MoodStateIcon[veteran.getMoodState()], text = veteran.getName() + ::Const.MoodStateEvent[veteran.getMoodState()] });
                if (sk1 != null) S.uevtXP(_event, sk1, 150);
                if (sk2 != null) S.uevtXP(_event, sk2, 150);
                return "你抬手止住了鼓声，提醒他莫要把附近游荡的敌军引来。%veteran%悻悻丢下矛杆，骷髅们也随之无声退回队列。";
            }
        }
    ]
};

// 6. 《义庄暗格》：6 级以上盗墓贼 / 掘墓人在沼泽/荒地/苔原/森林触发
S.UndeadEvents.living_morgue_vault <- {
    Title = "义庄暗格", Image = "mortuary", Cooldown = 28, RoleOrder = ["robber"], MainRole = "robber",
    Text = "战团穿过一片荒废多年的乱葬岗边缘时，走在探路前列的%robber%突然吹了声短促的口哨，招手把你引到一堵半塌的青砖义庄残墙前。\n\n他用铁铲柄敲了敲青苔底下的石板，里头传出沉闷的空响。“老行当的眼力错不了，这底下藏着当年停尸房私砌的暗格！”%robber%压低嗓门，脸上闪着见猎心喜的油光，“外室准有封好的干尸和镇尸铁链；再往里那层封着黑蜡的石匣透着股邪门寒气，兴许关着只难得一见的无根幽魂，但也说不准藏着要命的尸毒。”",
    Score = function( _event )
    {
        local robbers = S.livingBros().filter(function( _, bro )
        {
            local norm = S.normalizeBgID(S.backgroundID(bro));
            return (norm == "background.graverobber" || norm == "background.gravedigger") && bro.getLevel() >= 6;
        });
        if (robbers.len() == 0)
            return 0;
        local t = ::World.State.getPlayer().getTile().Type;
        local T = ::Const.World.TerrainType;
        local okTerrain = [T.Swamp, T.Tundra, T.Forest, T.LeaveForest, T.AutumnForest, T.SnowyForest];
        if ("Badlands" in T)
            okTerrain.push(T.Badlands);
        if ("Steppe" in T)
            okTerrain.push(T.Steppe);
        if (okTerrain.find(t) == null)
            return 0;
        _event.m.Pools = { robber = robbers };
        return S.uevtNight() ? 15 : 10;
    },
    Options = [
        {
            Text = "稳妥撬开外室暗格，收走缚魂锁链与防腐尸骸。",
            Apply = function( _event )
            {
                local robber = _event.role("robber");
                S.uevtItem(_event, "misc/pale_chain_item");
                S.uevtAsset(_event, "reserve", 3);
                S.uevtXP(_event, robber, 250);
                if (::Math.rand(1, 100) <= 20)
                {
                    S.uevtItem(_event, "misc/pale_bound_ghost_item");
                    return "%robber%手脚麻利地撬开砖缝，除了几具保存完好的干尸与一条旧锁链，竟还在夹层里摸出一只寒气森森的拘魂匣——里面封着一缕尚未散尽的无根幽魂！";
                }
                return "%robber%三下五除二撬开暗格，熟门熟路地拖出几具风干完好的尸骸，还顺手从石棺铆钉里拆下一条成色尚佳的缚魂锁链。";
            }
        },
        {
            Text = "令他撬开最里层的黑蜡石匣，赌一把里面的稀有阴物。",
            Apply = function( _event )
            {
                local robber = _event.role("robber");
                local roll = ::Math.rand(1, 100);
                if (roll <= 35)
                {
                    S.uevtItem(_event, "misc/pale_bound_ghost_item");
                    S.uevtAsset(_event, "reserve", 2);
                    S.uevtXP(_event, robber, 300);
                    return "黑蜡剥落的刹那，一阵刺骨阴风扑面而来，却被你袖中魂火稳稳兜住！石匣里果然镇着一只完好的无根幽魂魂匣，外加两具上佳干尸。";
                }
                if (roll <= 80)
                {
                    S.uevtItem(_event, "misc/pale_chain_item");
                    S.uevtAsset(_event, "reserve", 3);
                    S.uevtXP(_event, robber, 200);
                    return "石匣里的幽魂早已消散殆尽，只剩一条沉重的旧锁链与外室收拢的几具干尸——虽未撞见大运，也算满载而归。";
                }
                S.uevtHurt(_event, robber, 0.25);
                robber.worsenMood(1.0, "撬暗格时被腐气呛得半死");
                _event.m.Effects.push({ id = 10, icon = ::Const.MoodStateIcon[robber.getMoodState()], text = robber.getName() + ::Const.MoodStateEvent[robber.getMoodState()] });
                S.uevtAsset(_event, "reserve", 2);
                return "封蜡刚一撬裂，积攒了数十年的恶臭腐气便迎面喷了%robber%一身，呛得他连退数步呕吐不止。众人只得匆忙收拢外室两具尸骸，狼狈撤离。";
            }
        },
        {
            Text = "只在外室草草收敛尸骸，不碰来路不明的机关。",
            Apply = function( _event )
            {
                local robber = _event.role("robber");
                S.uevtAsset(_event, "reserve", 3);
                S.uevtXP(_event, robber, 120);
                return "你抬手拦住了跃跃欲试的%robber%，只命人把外室完好的干尸装上尸车便迅速拔营。";
            }
        }
    ]
};
