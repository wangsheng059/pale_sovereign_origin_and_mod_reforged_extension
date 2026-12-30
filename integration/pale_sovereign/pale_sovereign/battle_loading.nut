local S = ::PaleSovereign;

local attackBattles = ["SecretPassage", "AssaultTheGate", "BurnTheCastle", "AssaultTheCourtyard", "DefendersSallyForth", "ConquestAssault"];
local defenseBattles = ["Stronghold", "ConquestSiege", "DefendHolySite"];

local enemyScenes = [
    { Scene = "FlightFlamewingBoss", Scripts = ["bp_flamewing_wyvern_boss"] },
    { Scene = "FlightSwampWyverns", Scripts = ["wild_wyvern", "orc_sky_raider", "orc_wyvern_rider", "orc_shaman", "_wyvern"] },
    { Scene = "FlightMountainGryphons", Scripts = ["wild_gryphon", "wild_eagle", "frost_eagle", "bp_ash_vulture", "bp_gargoyle", "noble_gryphon_knight", "noble_pegasus_", "_gryphon", "_pegasus", "_eagle", "_vulture"] },
    { Scene = "FlightNightSwarms", Scripts = ["vampiric_bat", "rf_draugr_frost_raven", "pale_barrow_crows", "goblin_bat_rider", "goblin_sky_hunter", "_bat"] },
    { Scene = "CrusaderRoam", Scripts = ["pale_crusader_"] },
    { Scene = "Barbarian", Scripts = ["barbarian_"] },
    { Scene = "Orc", Scripts = ["orc_"] },
    { Scene = "Goblin", Scripts = ["goblin_"] },
    { Scene = "Ancient", Scripts = ["skeleton", "ancient_", "mummy"] },
    { Scene = "Revenant", Scripts = ["undead", "zombie", "necromancer", "draugr", "ghost"] },
    { Scene = "Beast", Scripts = ["wolf", "hyena", "serpent", "lindwurm", "spider", "unhold", "schrat", "ghoul", "alp", "hexen", "kraken"] },
    { Scene = "Desert", Scripts = ["sand_golem"] }
];

local flightSceneSet = {
    FlightFlamewingBoss = true,
    FlightSwampWyverns = true,
    FlightMountainGryphons = true,
    FlightNightSwarms = true
};

local scenes = {
    CrusaderHQ = [
        {
            Covers = ["crusader_hq_in", "pale_flight_battle_sanctum_gryphon"],
            Tips = [
                "圣火铜盆沿石阶彻夜长明，瓦勒里安、红衣主教与首席猎巫人已列阵高地。击斩大团长与红衣主教即可崩碎圣廷结界！",
                "净世圣廷主阶之上，大团长瓦勒里安跨坐披挂祝圣重铠的圣廷狮鹫压阵高空。稳住防空火力削弱狮鹫双翼，谨防俯冲重剑撕裂后排！"
            ]
        },
        {
            Covers = ["crusader_hq_out"],
            Tips = ["净世圣廷的圣火已被黑烟吞没，苍白战旗高悬主祭坛之巅。清点地下宝库的古代魂玉与传奇圣器，踏过残阶凯旋。"]
        }
    ],
    FlightSwampWyverns = [
        {
            Covers = ["pale_flight_battle_swamp_wyverns"],
            Tips = ["沼泽上空掠过双足飞龙的暗绿翼影，部落骨杖的绿焰正在木栅后亮起。备好投网与弓弩压制翼伤，留神剧毒喷吐与越障俯冲。"]
        },
        {
            Covers = ["orc_out", "orc_out_2", "orc_out_3"],
            Tips = [
                "采石场与泥沼重归寂静。收拢双足飞龙褪落的厚鳞与毒腺，再把合格遗骸装车。",
                "泥地里到处是碎裂的铁盾与折断的骨杖。把能封存的尸骸装上辎重车，尽快撤离营地。"
            ]
        }
    ],
    FlightMountainGryphons = [
        {
            Covers = ["pale_flight_battle_mountain_gryphons"],
            Tips = ["山脊风声骤紧，披甲狮鹫与盘旋的巨鹰已锁定高地阵线。架起矛墙迎击俯冲落点（俯冲撞上矛墙承伤 ×2.00），优先射落施加【巨鹰标记】的斥候。"]
        },
        {
            Covers = ["beast_out", "beast_out_2", "beast_out_3"],
            Tips = [
                "山谷间的狂风吹散了残羽。清点狮鹫羽翼、利爪与巨鹰羽毛，赶在天黑前离开高地。",
                "在浅溪边洗净锁甲上的血污与爪痕，点起营灯歇一口气，再清点剩余箭矢。"
            ]
        }
    ],
    FlightNightSwarms = [
        {
            Covers = ["pale_flight_battle_night_swarms"],
            Tips = ["残月被成群的夜蝠与寒鸦遮蔽，古墓火把在冷雾里摇晃。暗洞轻蝠与吸血巨蝠无视夜战视野惩罚，收紧后排阵型，以燃烧箭与火器驱散空袭。"]
        },
        {
            Covers = ["salvage", "revenant_out_2", "revenant_out_3"],
            Tips = [
                "夜雾里的扑翼声终于平息。收好完整的血蝠翼膜与寒鸦霜羽，再清点可封存的遗骸。",
                "荒原墓地渐渐透出晨光。踏过泥泞车辙离开这里，把未散的寒气留在身后。"
            ]
        }
    ],
    FlightFlamewingBoss = [
        {
            Covers = ["pale_flight_battle_flamewing_boss"],
            Tips = ["黑色金字塔断柱之上，炎翼双足飞龙展开焦裂炽红的巨翼。散开队列避开三格烈焰吐息；将它重创至折翼落地后，再合围应对二阶段狂暴反扑！"]
        },
        {
            Covers = ["desert_out", "desert_out_2", "desert_out_3"],
            Tips = [
                "断柱间的烈焰渐渐熄灭，焦黑沙地上留下了完整的炎翼龙骸。将其妥善封存，运回魂炉重铸冥铁骸骨飞龙。",
                "暮色铺满干裂盐滩。扎紧车上的龙骸、盐箱与棺木，照着残图赶往远处的绿洲火光。"
            ]
        }
    ],
    CrusaderRoam = [
        {
            Covers = ["crusader_roam_in", "crusader_roam_in_2"],
            Tips = [
                "金红十字旗在官道前方展开。提防猎巫人冠军的零耗【诉罪】（近战与远程防御 −22），用盾线或尸妖王护紧导师，同时留心附近北方贵族援军！",
                "圣教军遗骸受祝圣庇佑无法复活（仍可用于尸爆、血肉重铸与战后封存）；牧师与大审判官会焚毁地上的尸体，但无法驱散【岁月诅咒】。"
            ]
        },
        {
            Covers = ["crusader_roam_out", "crusader_roam_out_2"],
            Tips = [
                "折断的金红战旗倒在血泊中。圣教祝圣装备可交给非亡灵法师的活人弟兄披挂，名器或传奇祝圣装备亦可运回古堡魂炉以幽火亵渎重铸。",
                "把完好的遗骸封入盐桶，赶在北方领主第二波巡骑赶来前拔营转移。"
            ]
        }
    ],
    DavkulCamp = [
        {
            Covers = ["davkul_camp_in"],
            Tips = ["祭坛边响起了鼓声。戴兜帽的侍僧抬起头，捕手把长柄捕人叉横在营地入口。"]
        },
        {
            Covers = ["davkul_camp_out"],
            Tips = ["身后的祭火仍亮着。队尾的人把脚步放慢，等伤员一道走过营地边的木笼。"]
        }
    ],
    DavkulRoam = [
        {
            Covers = ["davkul_roam_in"],
            Tips = ["前方的吟唱声忽然停了。教徒猎手拿起长柄投石索，披着旧皮兜帽的人从道路两侧围上来。"]
        },
        {
            Covers = ["davkul_roam_out"],
            Tips = ["林间还看得见零星火把。等最后一人跟上，战团才沿来路离开。"]
        }
    ],
    Barbarian = [
        {
            Covers = ["barbarian_in", "barbarian_in_2", "barbarian_in_3"],
            Tips = [
                "风雪遮住了山口，野蛮人的圆盾已在对面排开。让前排站稳，给导师留出退路。",
                "冰霜巨魔被铁链驱赶着冲下雪谷。别让常驻亡灵孤军深入，保持阵线接应。",
                "野蛮人神选者提着重斧冲下雪坡。趁它们落脚未稳，优先限制挥击角度。"
            ]
        },
        {
            Covers = ["barbarian_out", "barbarian_out_2", "barbarian_out_3"],
            Tips = [
                "北风重新吹过山口。把冻硬的盾带解开，趁天黑前将棺木拖回营地。",
                "雪地里散落着劈裂的圆盾与兽皮。把合格的遗骸装上雪橇，天黑前离开隘口。",
                "岩檐下的松枝火烧得正旺。给受伤的弟兄裹紧绷带，让无声的骷髅哨兵盯紧雪坡。"
            ]
        }
    ],
    Orc = [
        {
            Covers = ["orc_in", "orc_in_2", "orc_in_3"],
            Tips = [
                "兽人的黑旗出现在采石场上方。接敌前，让勇士与导师保持照应。",
                "狂暴的兽人狂战士拎着裂人巨斧顺泥坡冲来。先稳住盾线，避免阵型被冲散。",
                "重甲兽人战士在木栅外列成铁壁。给高穿甲武器和死灵法术留出穿插的空当。"
            ]
        },
        {
            Covers = ["orc_out", "orc_out_2", "orc_out_3"],
            Tips = [
                "采石场里只剩风声。先清点队员，再把战后留下的合格遗骸装车。",
                "泥地里到处是碎裂的铁盾与残甲。把能封存的尸骸装上辎重车，尽快撤离营地。",
                "残火还在木栅边冒烟。趁夜色未深把账簿清点完毕，给磕坏的盾牌敲直护边。"
            ]
        }
    ],
    Goblin = [
        {
            Covers = ["goblin_in", "goblin_in_2", "goblin_in_3"],
            Tips = [
                "树上的地精带着淬毒的箭。常驻亡灵免疫中毒，可以先守住阵线。",
                "雾气里冲出一队地精狼骑。别让脆皮后排落单，注意封住侧翼绕行路线。",
                "沼泽深处的地精萨满正在唤起藤蔓。优先压制施法与暗箭，别被拖入泥潭。"
            ]
        },
        {
            Covers = ["goblin_out", "goblin_out_2", "goblin_out_3"],
            Tips = [
                "树台上的火光熄了。战团在溪边重新集结，将受损的亡灵带回营地修补。",
                "把扎在盾面上的毒箭逐根折断，再替受损的骷髅重新绑紧铜线与锈甲。",
                "晨雾从林间小径升起。抬好棺木与战利品，沿着泥路走出这片阴湿的树谷。"
            ]
        }
    ],
    Ancient = [
        {
            Covers = ["ancient_in", "ancient_in_2", "ancient_in_3"],
            Tips = [
                "古代军团从石门后排成盾阵。给导师留出施法的位置，别让两支骨军混在一起。",
                "柱廊深处的古代祭司提起了香炉。留心毒瘴与恐惧术，优先清除施法者。",
                "死灵学者自残破穹顶的黑雾中现身。护紧导师与远程后排，谨防闪现突袭。"
            ]
        },
        {
            Covers = ["ancient_out", "ancient_out_2", "ancient_out_3"],
            Tips = [
                "墓室重归寂静。攻破古代遗址后会自动弹出「遗址古藏」结算战利品，站在 2 格内打开亡者营地账簿还可征召一次常驻亡灵。",
                "灯火照亮石棺缝隙里的阴冷碧石。收好古代魂玉，再清点还能带走的铜甲。",
                "晨雾笼罩着崩塌的神庙台阶。把拾回的兵器捆好，留给这座古冢最后的寂静。"
            ]
        }
    ],
    Revenant = [
        {
            Covers = ["tomb", "revenant_in_2", "revenant_in_3"],
            Tips = [
                "墓门后响起拖拽声。给导师留出施法的位置，也留神重新站起来的尸体。",
                "雾中的堕落英雄拖着缺口巨斧走来。先处理威胁最大的重甲死尸，别让尸体反复起身。",
                "荒冢丘顶的敌方死灵法师唤来了哀嚎恶灵。保持高决心站位，尽早打断对方复活。"
            ]
        },
        {
            Covers = ["salvage", "revenant_out_2", "revenant_out_3"],
            Tips = [
                "确认倒下的亡者已经安静，再清点可以封存的合格遗骸。",
                "趁雾还没散尽，撒上粗盐将残甲与遗骸扎进手推车，在账簿上记清这一笔。",
                "荒原墓地渐渐透出晨光。踏过泥泞车辙离开这里，把未散的寒气留在身后。"
            ]
        }
    ],
    Beast = [
        {
            Covers = ["beast_in", "beast_in_2", "beast_in_3"],
            Tips = [
                "林间响起爪子踩断枯枝的声音。让常驻亡灵守在外围，给导师留出回撤的路。",
                "林德蠕龙在乱石峡谷上方盘起酸液横流的巨躯。注意头尾夹击，别让轻甲近身。",
                "暮色里的恐狼与食尸鬼沿着林道逼近。先护住尸体，别让食尸鬼趁机吞噬壮大。"
            ]
        },
        {
            Covers = ["beast_out", "beast_out_2", "beast_out_3"],
            Tips = [
                "溪水冲淡了兽径上的痕迹。回营后清点防腐尸骸，受损的亡灵每日可用它修补。",
                "把剥下的兽皮与尖牙绑上驮骡。天黑前离开兽巢一带，别引来第二波觅食者。",
                "在浅溪边洗净锁甲上的血污与爪痕，点起营灯歇一口气，再清点剩余箭矢。"
            ]
        }
    ],
    Assault = [
        {
            Covers = ["siege", "assault_in_2", "assault_in_3"],
            Tips = [
                "攻城的号角尚未响起。在城门外整好队形，给导师和勇士留出照应的位置。",
                "顶着城垛上的弩箭将撞车推向城门。让抗箭的骷髅挡在前头，掩护活人破门。",
                "火光照亮暗道拱门后的石庭。穿过缺口后迅速展开阵线，抢在守军合围前站稳。"
            ]
        },
        {
            Covers = ["smoke", "assault_out_2", "assault_out_3"],
            Tips = [
                "城门下的烟还未散尽。若已取胜，留在战场的合格遗骸可以封存。",
                "苍白战旗已挂上城头。清点庭院里的缴获与器械，在守军援兵抵达前整备妥当。",
                "从闸门碎木里拔出铁矢，把装满遗骸与残甲的尸车推过焦黑的石板路。"
            ]
        }
    ],
    Defense = [
        {
            Covers = ["defend_in", "defense_in_2", "defense_in_3"],
            Tips = [
                "城垛上的守卫已经看见敌旗。让常驻亡灵守住缺口，给导师留出施法的位置。",
                "冷雨浇湿了木栅缺口外的拒马。卡死入口宽度，让敌军只能逐批撞上盾墙。",
                "火盆在城墙上噼啪作响。依托高地视野压制攀城敌军，守住通往内庭的阶梯。"
            ]
        },
        {
            Covers = ["defend_out", "defense_out_2", "defense_out_3"],
            Tips = [
                "城内换上了新的守夜人。休整时翻开营地账簿，检查该修补的队员和剩下的防腐尸骸。",
                "晨雾从空荡的山谷升起。城垛上还插着断箭，趁这阵安宁把防线缺口补齐。",
                "内院石井旁堆起了缴获的头盔与盐桶。修补裂盾、清点箭囊，记下这一战的损耗。"
            ]
        }
    ],
    Snow = [
        {
            Covers = ["moon", "snow_in_2", "snow_in_3"],
            Tips = [
                "月光照亮雪地里的盾阵。若在夜间开战，导师额外获得 20 点决心。",
                "冰裂的寒湖上已能看见对岸敌火。深雪会拖慢脚步，接敌前留足疲劳余量。",
                "暴雪卷过古老立石。把队形收紧在掩体附近，莫让风雪割裂前后呼应。"
            ]
        },
        {
            Covers = ["snowbound", "snow_out_2", "snow_out_3"],
            Tips = [
                "脚印正被新雪填平。把伤员和棺木带回营地，再清点名册。",
                "沉重的橡木棺橇在深雪里划出两道深辙。赶在夜风更烈前回到避风处。",
                "松枝下支起一口化雪的铁锅。活人烤火歇脚，霜雪覆甲的骷髅在火光外无声值守。"
            ]
        }
    ],
    Desert = [
        {
            Covers = ["dunes", "desert_in_2", "desert_in_3"],
            Tips = [
                "盐风沿着断柱刮过。整队时给活人队员和导师留下可以互相照应的位置。",
                "沙暴中站起活化的岩魔与南方匪徒。留神巨石投掷与合体分裂，别把轻甲挤成一团。",
                "新月照亮干涸的水道残柱。夜色正适合亡者突袭，沿着沙脊包抄火光处的敌营。"
            ]
        },
        {
            Covers = ["desert_out", "desert_out_2", "desert_out_3"],
            Tips = [
                "盐地的余温还在上升。天黑前推过这段干河床，营火就在石柱背后。",
                "断柱阴影下难得有一丝凉意。省着喝完水袋，抖落锁甲里的细沙再上路。",
                "暮色铺满干裂盐滩。扎紧车上的盐箱与棺木，照着残图赶往远处的绿洲火光。"
            ]
        }
    ]
};

local fieldScreens = [
    {
        Covers = ["moon", "bridge", "tomb", "field_in_4", "field_in_5"],
        Tips = [
            "部署时给亡灵法师导师留出退路。导师阵亡，战役就此结束。",
            "夜战中，亡灵法师导师额外获得 20 点决心。",
            "常驻亡灵不会因盟友阵亡而动摇，可以让它们守住阵线。",
            "标记强敌、击杀并获胜后即可注魂或收编。斩首不影响结算。",
            "亡灵天灾可消耗防腐尸骸投掷尸弹，落点会留下可复活或引爆的尸体。"
        ]
    },
    {
        Covers = ["salvage", "embers", "repair", "field_out_4", "field_out_5"],
        Tips = [
            "胜利后，留在战场上的合格遗骸可以封存为防腐尸骸。",
            "常驻亡灵若受损，每日可消耗防腐尸骸修补。",
            "清剿古代遗址后会自动结算「遗址古藏」，立誓后站在 2 格内打开亡者营地账簿可征召一次常驻亡灵。",
            "勇士路线中，常驻亡灵达到 7 级后可在营地查看可用的升阶分支。",
            "为勇士选择注魂方式时，才会扣除一根缚魂锁链。"
        ]
    }
];

local lastBattleCovers = {};

local function pickCover( _key, _covers )
{
    if (_covers.len() <= 1)
        return _covers[0];
    local last = (_key in lastBattleCovers) ? lastBattleCovers[_key] : null;
    local pool = _covers.filter(@(_, c) c != last);
    if (pool.len() == 0)
        pool = _covers;
    local picked = pool[::Math.rand(0, pool.len() - 1)];
    lastBattleCovers[_key] <- picked;
    return picked;
}

local function enemyScene( _script )
{
    foreach (enemy in enemyScenes)
        foreach (name in enemy.Scripts)
            if (_script.find(name) != null)
                return enemy.Scene;
    return "Field";
}

local function isDavkulCamp( _location )
{
    return (typeof _location == "table" || typeof _location == "instance")
        && "Template" in _location && typeof _location.Template == "array"
        && _location.Template.len() != 0 && _location.Template[0] == "tactical.cultist_camp";
}

local function isCrusaderHQLoc( _location )
{
    return (typeof _location == "table" || typeof _location == "instance")
        && "Template" in _location && typeof _location.Template == "array"
        && _location.Template.len() != 0 && _location.Template[0] == "tactical.pale_crusader_hq";
}

local function isBattleEnemy( _properties, _faction )
{
    return !::World.FactionManager.isAlliedWithPlayer(_faction)
        || ("TemporaryEnemies" in _properties && _properties.TemporaryEnemies.find(_faction) != null);
}

local function hasTroopScript( _troop )
{
    return "Script" in _troop && typeof _troop.Script == "string" && _troop.Script != "";
}

local function selectScene( _combatID, _tile, _enemies, _parties, _atDavkulCamp, _paleOrigin, _atCrusaderHQ = false )
{
    if (_atCrusaderHQ)
        return "CrusaderHQ";
    local crusaders = 0;
    local cultists = 0;
    local flightBoss = 0;
    local flightCounts = {};
    local bestFlightScene = null;
    local bestFlightCount = 0;
    foreach (enemy in _enemies)
    {
        if (enemy.Script.find("pale_crusader_") != null)
            ++crusaders;
        else if (enemy.Script.find("scripts/entity/tactical/cultist/mod_cultist_") == 0)
            ++cultists;
        local eScene = enemyScene(enemy.Script);
        if (eScene in flightSceneSet)
        {
            if (eScene == "FlightFlamewingBoss")
                ++flightBoss;
            local fc = (eScene in flightCounts) ? flightCounts[eScene] + 1 : 1;
            flightCounts[eScene] <- fc;
            if (fc > bestFlightCount)
            {
                bestFlightCount = fc;
                bestFlightScene = eScene;
            }
        }
    }
    if (flightBoss > 0)
        return "FlightFlamewingBoss";
    if (crusaders > 0 && !_paleOrigin && ::PaleSovereign.isCrusadersEnabled() && crusaders * 2 >= _enemies.len())
        return "CrusaderRoam";
    if (bestFlightScene != null && !_paleOrigin)
        return bestFlightScene;
    // Defenders may be populated only after the entry screen, by location.onBeforeCombatStarted().
    local camp = _atDavkulCamp && (cultists != 0 || _enemies.len() == 0);
    if (!_paleOrigin && !camp && cultists == 0)
        return null;

    if (attackBattles.find(_combatID) != null)
        return _paleOrigin ? "Assault" : null;
    if (defenseBattles.find(_combatID) != null)
        return _paleOrigin ? "Defense" : null;

    local contract = ::World.Contracts.getActiveContract();
    if (contract != null && contract.getType() == "contract.nem_defend_settlement_nobles")
        foreach (party in _parties)
            if (contract.m.UnitsSpawned.find(party.getID()) != null)
                return _paleOrigin ? "Defense" : null;

    if (camp)
        return "DavkulCamp";
    if (cultists * 2 > _enemies.len())
        return "DavkulRoam";
    if (!_paleOrigin)
        return null;
    if (bestFlightScene != null)
        return bestFlightScene;

    local counts = {};
    local best = "Field";
    local most = 0;
    foreach (enemy in _enemies)
    {
        local scene = enemyScene(enemy.Script);
        local count = scene in counts ? counts[scene] + 1 : 1;
        counts.rawset(scene, count);
        if (count > most)
        {
            best = scene;
            most = count;
        }
    }
    if (best != "Field" || _tile == null)
        return best;

    local terrain = ::Const.World.TerrainType;
    if (_tile.Type == terrain.Snow)
        return "Snow";
    if (_tile.Type == terrain.Desert || _tile.Type == terrain.Badlands)
        return "Desert";
    return "Field";
}

local fhScenes = {
    court = ["巢穴供给地精骑兵。先断蛛丝和猎蝠，王庭就得派更多步兵守门。", "豪华鞍甲上刻着一串刻痕，那是地精为每头归巢巨兽留下的记号。"],
    citadel = ["家族的旗帜插在主堡上。守军会分批入场，留一队人盯着城门。", "军械库能再开炉，战死的老兵却没有那么快补回来。"],
    city = ["城邦的臼炮需要硫磺，御林骑手需要巨鹰。两种补给都得经过商路。", "沙海吞没了车辙，城门下的账房还在清点没有回来的商队。"],
    hunt = ["看清来路和退路。护卫若能把辎重送抵目的地，敌军很快就会整装再战。", "有人在捡拾散落的货物，有人在为失去同伴的驮兽解开缰绳。"],
    aerie = ["腾空可以越过障碍，落地仍需一块空地。留意敌人的投网和弩箭。", "折翼的战兽正沿坡道慢慢下来，骑手牵着缰绳，一步也不敢催。"]
};
S.battleLoadingScene <- function( _properties, _pos = null, _paleOrigin = true )
{
    local chosen = null;
    if (_properties != null && "FH_Scene" in _properties) chosen = _properties.FH_Scene;
    if (chosen == null && "FH" in S && S.FH.Ready && S.FH.Active != null && "Scene" in S.FH.Active) chosen = S.FH.Active.Scene;
    if (chosen == null && _properties != null && "Parties" in _properties && _properties.Parties != null)
        foreach (p in _properties.Parties)
        {
            if (p == null || ::MSU.isNull(p) || !("getFlags" in p)) continue;
            local tag = p.getFlags().get("FH_Scene");
            if (tag != null && tag in fhScenes) { chosen = tag; break; }
        }
    if (chosen != null && chosen in fhScenes) return "fh_" + (_paleOrigin ? "pale_" : "") + chosen;
    if (_properties != null)
    {
        local opponents = _properties.Entities.filter(@(_, troop) hasTroopScript(troop)
            && (!("Faction" in troop) || isBattleEnemy(_properties, troop.Faction)));
        local location = "LocationTemplate" in _properties ? _properties.LocationTemplate : null;
        local atHQ = isCrusaderHQLoc(location);
        local atCamp = isDavkulCamp(location);
        if (atCamp)
        {
            local owner = "OwnedByFaction" in location ? location.OwnedByFaction : 0;
            atCamp = (owner == 0 || owner == null)
                ? (opponents.len() != 0 || _properties.Entities.len() == 0) : isBattleEnemy(_properties, owner);
        }
        return selectScene(_properties.CombatID, _properties.Tile, opponents, _properties.Parties, atCamp, _paleOrigin, atHQ);
    }

    local tile = ::World.getTile(::World.worldToTile(_pos));
    local radius = ::Const.World.CombatSettings.CombatPlayerDistance;
    // Read the encounter without calling getLocalCombatProperties, which starts the world combat.
    local eligible = @(_, party) party.isAlive() && !party.isPlayerControlled()
        && party.isAttackable() && party.getFaction() != 0 && party.getVisibilityMult() != 0;
    local parties = ::World.getAllEntitiesAtPos(_pos, radius).filter(eligible);
    foreach (party in parties)
    {
        if (party.isLocation() && party.isLocationType(::Const.World.LocationType.Unique))
        {
            parties = parties.filter(@(_, other) other.isLocation() && other.isLocationType(::Const.World.LocationType.Unique));
            break;
        }
        if (party.isInCombat())
        {
            parties = ::World.getAllEntitiesAtPos(_pos, radius * 2.0).filter(eligible);
            break;
        }
    }
    parties = parties.filter(@(_, party) !party.isAlliedWithPlayer());
    local opponents = [];
    local atDavkulCamp = false;
    local atCrusaderHQ = false;
    foreach (party in parties)
    {
        if (party.isLocation() && isCrusaderHQLoc(party.getCombatLocation())
            && (parties.len() == 1 || party.getTile().getDistanceTo(tile) == 0))
            atCrusaderHQ = true;
        if (party.isLocation() && isDavkulCamp(party.getCombatLocation())
            && (parties.len() == 1 || party.getTile().getDistanceTo(tile) == 0))
            atDavkulCamp = true;
        opponents.extend(party.getTroops().filter(@(_, troop) hasTroopScript(troop)));
    }
    return selectScene("", tile, opponents, parties, atDavkulCamp, _paleOrigin, atCrusaderHQ);
};

S.battleLoadingData <- function( _entering, _scene )
{
    local direction = _entering ? 0 : 1;
    if (typeof _scene == "string" && _scene.find("fh_") == 0)
    {
        local suffix = _scene.slice(_scene.find("fh_pale_") == 0 ? 8 : 3);
        if (suffix in fhScenes) return {
            imagePath = "ui/screens/pale_sovereign_battle_" + _scene + (_entering ? "_in.jpg" : "_out.jpg"),
            text = fhScenes[suffix][direction], PaleSovereignTitle = _entering ? "战前军令" : "战后手记"
        };
    }
    local slot = (_scene in scenes) ? scenes[_scene][direction] : fieldScreens[direction];
    local key = (_scene in scenes ? _scene : "Field") + ":" + direction;
    local cover = pickCover(key, slot.Covers);
    local tipIdx = slot.Covers.find(cover);
    local tip = (tipIdx != null && tipIdx < slot.Tips.len())
        ? slot.Tips[tipIdx]
        : slot.Tips[::Math.rand(0, slot.Tips.len() - 1)];
    // Only the Pale Sovereign origin finds Soul Jade in the Crusader HQ.
    if (_scene == "CrusaderHQ" && !_entering && !S.isActive())
        tip = ::MSU.String.replace(tip, "古代魂玉与", "");
    if (S.isActive() && cover.find("pale_flight_battle_") == 0)
        cover = "pale_flight_battle_pale_" + cover.slice("pale_flight_battle_".len());
    local imgPath = cover.find("pale_flight_battle_") == 0
        ? ("ui/screens/" + cover + ".jpg")
        : ("ui/screens/pale_sovereign_battle_" + cover + ".jpg");
    return {
        imagePath = imgPath,
        text = tip,
        PaleSovereignTitle = _entering ? "战前军令" : "战后手记"
    };
};
