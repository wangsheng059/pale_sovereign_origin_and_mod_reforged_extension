// Mount traits belong to the individual record. The species definitions stay immutable.
local S=::PaleSovereign, M=S.Mounts;
M.Traits <- { Registry={}, Pools={}, Excluded={}, Cache={}, Empty={Keys=[], Has={}, Stats={}} };
local T=M.Traits;
local function define(key, pool, name, side, text, training, stats, deadName=null)
{
    local entry={Key=key,Pool=pool,Name=name,UndeadName=deadName,Polarity=side,Text=text,Train=training,Stats=stats};
    T.Registry[key] <- entry;
    if (!(pool in T.Pools)) T.Pools[pool] <- [];
    T.Pools[pool].push(entry);
    T.Excluded[key] <- {};
}

// Side 0 is positive, 1 mixed, 2 negative. Training 1 is living, 2 is soul forge.
define("living_nimble","living","矫健",0,"主动值 +5、坐骑疲劳值上限 +6",0,{Ini=5,Max=6});
define("living_longwind","living","长气",0,"坐骑疲劳每回合恢复 +1、移动坐骑疲劳消耗 −8%",0,{Rec=1,Move=-8});
define("living_stout","living","厚身板",1,"坐骑最大耐久 +8%、实体质量 +6。主动值 −5",0,{Dur=8,Mass=6,Ini=-5});
define("living_fiery","living","烈性",1,"冲锋撞击伤害 +7%。骑乘远程命中额外 −3%、被钩拉或击退时稳住的概率 50% → 58%",0,{Ram=7,Jolt=-3,Pull=8});
define("living_skittish","living","怯阵",2,"骑手决心 −3。坐骑耐久 <50% 时主动值 −6",1,{Resolve=-3});
define("living_glutton","living","大胃口",2,"每日食物消耗 +1",0,{Food=1});
define("living_old_wound","living","带旧伤",2,"主动值 −6、冲锋坐骑疲劳消耗 +2",0,{Ini=-6,Charge=2});
define("undead_soulfire","undead","旺魂",0,"主动值 +5、坐骑疲劳每回合恢复 +1",0,{Ini=5,Rec=1});
define("undead_salted","undead","厚盐腌",0,"坐骑最大耐久 +6%、每日防腐额外修复 +5% 最大耐久",0,{Dur=6,Balm=5});
define("undead_leaden","undead","灌铅骨",1,"实体质量 +8、坐骑最大耐久 +8%。坐骑疲劳值上限 −6、主动值 −4",0,{Mass=8,Dur=8,Max=-6,Ini=-4});
define("undead_miasma","undead","漏尸瘴",1,"相邻非亡灵敌人决心 −2、每次近战命中我方身体时攻击者疲劳 +2。坐骑受火焰伤害 +12%（排除火免坐骑）",0,{Fire=12});
define("undead_loose_joints","undead","松骨节",2,"坐骑最大耐久 −6%、遭钩拉/击退稳住门槛升至 58%",2,{Dur=-6,Pull=8});
define("undead_sluggish","undead","死气涩",2,"坐骑疲劳值上限 −5、每回合疲劳恢复 −1",2,{Max=-5,Rec=-1});
define("fly_broad_wings","flight","宽翼",0,"滞空费 −1（最低 2）、触发「翼伤」的耐久阈值由 35% 降至 30%",0,{Hover=-1,Wing=-5});
define("fly_tailwind","flight","借风",0,"腾空时主动值 +6、起飞坐骑疲劳消耗 −2",0,{Lift=-2});
define("fly_heavy_wings","flight","沉翼",1,"对地俯冲实体质量 +8、俯冲撞击伤害 +5%。滞空费 +1",0,{DiveMass=8,Dive=5,Hover=1});
define("fly_brittle_wings","flight","脆翅",2,"触发「翼伤」的耐久阈值由 35% 升至 40%、失力迫降/坠落伤害 +12%",2,{Wing=5,Fall=12});
define("horse_steady_ranks","horse","熟阵",0,"冲锋后本回合免疫「惊马」，当回合骑手近战防御 +2",0,{});
define("horse_draft_blood","horse","重挽血",0,"骑手全身总负重折算系数由 50% 降至 45%、坐骑疲劳值上限 +6",0,{Load=-5,Max=6});
define("horse_hot_charge","horse","冲劲猛",1,"直线冲锋（未转向）撞击伤害 +8%。本回合移动后远程命中额外 −5%",0,{Straight=8,MovedJolt=-5});
define("horse_spear_shy","horse","怕长枪",2,"遭拒马迎刺或矛墙拦截时，坐骑承担的伤害额外 +8%",1,{Intercept=8});
define("wolf_pack_bond","wolf","合群",0,"相邻存在至少 1 名友方狼/地狱犬骑兵或狼类宠物时，骑手近战技能 +2、「撕咬」伤害 +8%（单档不叠层）",0,{});
define("wolf_wood_runner","wolf","穿林",0,"森林地形或夜战时主动值 +6，森林地形移动坐骑疲劳 −15%",0,{});
define("wolf_rabid_fangs","wolf","疯咬",1,"「撕咬」穿甲伤害比例 +6%、对流血目标伤害 +6%。坐骑身体承伤比例 +3%",0,{Share=3});
define("wolf_loner","wolf","不合群",2,"陷阵（≥2 邻敌）时骑手决心 −3、主动值 −5",1,{});
define("hyena_bone_jaw","hyena","碎骨颚",0,"冲锋与骑手近战对护甲伤害 +6%，攻击残甲（护甲 <30%）目标伤害 +5%",0,{Armor=6});
define("hyena_greedy_feast","hyena","贪腐",0,"「食腐」额外恢复 5 点坐骑耐久与 6 点坐骑疲劳",0,{});
define("hyena_blood_laugh","hyena","见血笑",1,"2 格内存在尸体或流血敌人时主动值 +6、骑手近战技能 +2。近战防御 −2",0,{Def=-2});
define("hyena_bully","hyena","欺软",2,"冲锋目标生命值 ≥80% 时，冲锋撞击伤害 −8%",1,{});
define("boar_thick_hide","boar","糙厚皮",0,"实体质量 +8、坐骑受到的穿刺与劈砍伤害 −8%",0,{Mass=8,Slash=-8});
define("boar_tusk_breaker","boar","大獠牙",0,"冲锋对盾牌与护甲伤害 +10%，冲锋时被矛墙/迎刺命中的坐骑伤害 −8%",0,{Smash=10,Intercept=-8});
define("boar_red_eye","boar","红眼猪",1,"坐骑耐久 +8%、遭钩拉/击退稳住门槛降至 38%。主动值 −6、「回马」坐骑疲劳 +3",0,{Dur=8,Pull=-12,Ini=-6,Wheel=3});
define("boar_reckless","boar","莽撞",2,"冲锋后本回合若陷入 ≥2 邻敌围攻，近战防御 −2、远程防御 −3",1,{});
define("camel_desert_born","camel","耐旱",0,"沙地/旱草地坐骑疲劳每回合恢复 +1，骑手总负重折算由 50% 降至 45%",0,{Load=-5});
define("camel_steady_gait","camel","稳步",0,"骑乘远程颠簸惩罚减轻 2%，遭钩拉/击退稳住时少损 2 点坐骑耐久（默认 10→8）",0,{Jolt=2,PullLoss=-2});
define("camel_musk","camel","腥膻",1,"「惊马」范围内敌方马骑手近战技能额外 −2、主动值 −5。相邻己方马骑手主动值 −3",0,{});
define("camel_stubborn","camel","倔脾气",2,"主动值 −6、冲锋坐骑疲劳消耗 +2",1,{Ini=-6,Charge=2});
define("spider_sticky_silk","spider","黏丝",0,"「吐网」坐骑疲劳消耗 −2，被网目标挣脱时额外消耗 5 点疲劳",0,{Net=-2});
define("spider_cliff_crawler","spider","攀壁",0,"骑乘远程防御惩罚由 −10 减至 −8。占据高地（高于目标）时骑手攻击命中 +3%",0,{RangeDef=2});
define("spider_dry_shell","spider","轻干壳",1,"主动值 +8、坐骑疲劳恢复 +1。「畏火」每次受火焰伤害的额外耐久损失再 +3",0,{Ini=8,Rec=1});
define("spider_dry_gland","spider","丝腺枯",2,"「吐网」坐骑疲劳消耗 +4、坐骑最大耐久 −8%",2,{Net=4,Dur=-8});
define("hound_ghost_trail","hellhound","拖幽焰",0,"冲锋穿越敌方控制区时，沿途擦过的敌人疲劳 +3 并触发 −2 决心士气检定",0,{});
define("hound_cold_flame","hellhound","冷焰骨",0,"坐骑疲劳值上限 +8、坐骑受到的火焰伤害 −15%",0,{Max=8,Fire=-15});
define("hound_soul_scorch","hellhound","焚骨煞",1,"骑手对非亡灵敌人伤害 +4%、冲锋命中使目标额外疲劳 +4。每次冲锋坐骑自损 3 点耐久",0,{});
define("hound_biting_reins","hellhound","咬缰",2,"骑手近战防御 −2、冲锋骑手疲劳消耗 +2",2,{Def=-2,RiderCharge=2});
define("serpent_old_scales","serpent","老蛇鳞",0,"坐骑受到的穿刺与劈砍伤害 −6%、鞍甲受到的磨损 −8%",0,{Slash=-6,Wear=-8});
define("serpent_coiled","serpent","盘身",0,"2 邻敌陷阵时近战防御惩罚减轻 2 点，相邻敌人试图脱离控制区时借机攻击命中 +5%",0,{});
define("serpent_full_gland","serpent","鼓毒囊",1,"「毒牙突咬」的「冥蛇蚀毒」每回合毒伤 +2、目标主动值额外 −4。坐骑最大耐久 −7%",0,{Dur=-7});
define("serpent_cold_blooded","serpent","怕冷",2,"雪地/苔原地形或夜战时，主动值 −8、坐骑疲劳每回合恢复 −1",0,{});
define("bat_sharp_ears","giant_bat","尖耳",0,"全天候视野 +1、腾空时骑手近战防御 +2",0,{Sight=1});
define("bat_silent_wings","giant_bat","悄翼",0,"夜战滞空费额外 −1（最低 1）、夜战对地俯冲武器命中 +4%",0,{});
define("bat_blood_membrane","giant_bat","贪血翼",1,"俯冲或空战近战命中非亡灵敌人时恢复 3 点坐骑耐久。坐骑最大耐久 −8%",0,{Dur=-8});
define("bat_day_blind","giant_bat","怕光",2,"白昼战斗时主动值 −6、骑手近战与远程技能 −2",0,{});
define("vulture_thermal","vulture","盘风",0,"战场上存在 ≥2 具尸体时滞空费 −1（最低 2）、地面每回合疲劳恢复 +1",0,{});
define("vulture_carrion_nose","vulture","嗅腐",0,"落地「掠食」额外清除骑手 5 点疲劳，对残血（<50% 生命值）目标俯冲伤害 +6%",0,{});
define("vulture_feast_frenzy","vulture","抢尸",1,"2 格内存在尸体时，俯冲与近战攻击伤害 +6%。骑手近战防御 −2",0,{Def=-2});
define("vulture_timid","vulture","忌战",2,"坐骑耐久 <50% 时主动值 −6、对地俯冲撞击伤害 −8%",1,{});
define("raptor_keen_eye","raptor","利眼",0,"腾空时视野 +1、俯射命中惩罚减轻 2%（巨鹰 −5% → −3%）",0,{Angle=2});
define("raptor_hook_talons","raptor","钩爪",0,"攻击带有「巨鹰标记」的目标时，骑手伤害 +5%、爆头率 +5%",0,{});
define("raptor_swift_pinion","raptor","急羽",1,"空中冲锋（截击/俯冲）撞击伤害 +6%、主动值 +5。坐骑最大耐久 −6%",0,{AirRam=6,Ini=5,Dur=-6});
define("raptor_ground_shy","raptor","厌地",2,"落地状态下骑手近战防御 −2、地面移动坐骑疲劳消耗 +15%",1,{});
define("pegasus_cloud_step","pegasus","踏云",0,"起飞坐骑疲劳消耗 −2，落地冲锋撞击倍率由 ×0.65 提升至 ×0.72",0,{Lift=-2});
define("pegasus_ward_wing","pegasus","护主翼",0,"活体：骑手决心 +4。亡灵：相邻非亡灵敌人决心 −2",0,{},"阴风翼");
define("pegasus_sky_lance","pegasus","飞枪势",1,"俯冲与骑枪冲锋的武器段伤害 +6%。滞空费 +1",0,{Hover=1});
define("pegasus_delicate","pegasus","娇贵",2,"坐骑受到的穿甲伤害 +6%、每日自然/防腐修复效率 −4%",0,{Direct=6,Repair=-4});
define("gryphon_king_aura","gryphon","兽王气",0,"实体质量 +8、俯冲落点 1 格内非亡灵敌人触发 −2 决心士气检定",0,{Mass=8});
define("gryphon_armor_bearer","gryphon","能驮甲",0,"披挂中/重型翼鞍时，鞍甲对主动值与坐骑疲劳值上限的惩罚减轻 25%（向下取整）",0,{});
define("gryphon_giant_slayer","gryphon","好斗大物",1,"对大型/巨型目标（体型 ≥7，含骑兵、飞兽、巨魔、林德蠕龙等）伤害 +6%。骑手近战防御 −2",0,{Def=-2});
define("gryphon_heavy_frame","gryphon","笨重",2,"滞空费 +1、主动值 −4",0,{Hover=1,Ini=-4});
define("wyvern_old_scales","wyvern","老龙鳞",0,"坐骑受到的物理伤害 −5%，骑手受到的毒液与酸液伤害 −20%",0,{Physical=-5});
define("wyvern_boiler_gland","wyvern","沸毒腺",0,"「喷吐毒液 / 冥焰龙息」坐骑疲劳消耗 −3、伤害 +5%",0,{Breath=-3},"冥焰核");
define("wyvern_savage","wyvern","凶龙性",1,"实体质量 +11、俯冲武器对护甲伤害 +8%。滞空费 +1，骑手决心 <60 时主动值 −4",0,{Mass=11,Hover=1});
define("wyvern_slothful","wyvern","懒散",2,"主动值 −6、起飞坐骑疲劳消耗 +3",1,{Ini=-6,Lift=3});
define("siege_tusks","mammoth","碎城巨牙",0,"冲撞护甲伤害 +15%，巨牙横扫破盾 +5",0,{});
define("winter_fleece","mammoth","雪原厚绒",0,"冰霜抗性 +15%，雪原移动坐骑疲劳 −2",0,{IceRes=15});
define("massive_frame","mammoth","千钧骨架",1,"实体质量 +20，主动值 −5",0,{Mass=20,Ini=-5});
define("battle_tried","mammoth","久经战阵",1,"坐骑疲劳恢复 +2，最大耐久 −5%",0,{Rec=2,Dur=-5});
define("old_knee","mammoth","老伤巨膝",2,"非雪地移动坐骑疲劳 +2",1,{});
define("worn_tusks","mammoth","磨损象牙",2,"巨牙横扫护甲伤害 −15%",1,{});
define("acq_veteran","acquired","老战骑",0,"坐骑最大耐久 +5%、骑手决心 +3、遭钩拉/击退稳住少损 1 点耐久",0,{Dur=5,Resolve=3,PullLoss=-1});
define("acq_iron_band","acquired","铁箍骨",1,"坐骑最大耐久 −4%、实体质量 +5、遭钩拉/击退稳住少损 1 点耐久",0,{Dur=-4,Mass=5,PullLoss=-1});

// Pairs are symmetric even when the second trait is inherited or taught later.
local function exclude(a, others)
{
    foreach (b in others) { T.Excluded[a][b] <- true; T.Excluded[b][a] <- true; }
}
exclude("living_nimble",["living_old_wound","camel_stubborn","wyvern_slothful","living_stout"]);
exclude("living_longwind",["living_glutton"]);
exclude("undead_soulfire",["undead_sluggish","serpent_cold_blooded"]);
exclude("undead_salted",["undead_loose_joints","undead_miasma"]);
exclude("undead_leaden",["spider_dry_shell","raptor_swift_pinion","undead_loose_joints"]);
exclude("fly_broad_wings",["fly_brittle_wings","fly_heavy_wings","gryphon_heavy_frame"]);
exclude("wolf_pack_bond",["wolf_loner"]);
exclude("spider_sticky_silk",["spider_dry_gland"]);
exclude("bat_silent_wings",["bat_day_blind"]);
exclude("siege_tusks",["worn_tusks"]);
exclude("acq_veteran",["living_skittish"]);
T.FireWard <- { nightmare=true, hellfire_destrier=true, hellhound=true, ash_vulture=true };
T.Flying <- {giant_bat=true,vulture=true,raptor=true,pegasus=true,gryphon=true,wyvern=true};

T.join <- function(keys,sep=",")
{
    local text="";
    foreach (key in keys) text+=(text==""?"":sep)+key;
    return text;
};

// Read-only index, keyed by the immutable text rather than a campaign UID. No actor references.
T.index <- function(rec)
{
    if (rec==null || !("Traits" in rec) || typeof rec.Traits!="string" || rec.Traits=="") return this.Empty;
    local text=rec.Traits;
    if (text in this.Cache) return this.Cache[text];
    local out={Keys=[], Has={}, Stats={}};
    foreach (key in ::split(text,","))
    {
        if (!(key in this.Registry) || key in out.Has) continue;
        out.Has[key] <- true;
        out.Keys.push(key);
        foreach (k,v in this.Registry[key].Stats) out.Stats[k] <- (k in out.Stats ? out.Stats[k] : 0)+v;
    }
    if (this.Cache.len()>=2048) this.Cache.clear();
    this.Cache[text] <- out;
    return out;
};
T.hasTrait <- function(rec,key) { return key in this.index(rec).Has; };
T.sumStat <- function(rec,key)
{
    local stats=this.index(rec).Stats;
    return key in stats ? stats[key] : 0;
};
T.massBonus <- function(rec,dive=false) { return this.sumStat(rec,"Mass")+(dive?this.sumStat(rec,"DiveMass"):0); };
T.durabilityMult <- function(rec) { return 100+this.sumStat(rec,"Dur"); };
T.canAdd <- function(def,keys,key)
{
    if (!(key in this.Registry) || keys.find(key)!=null) return false;
    local tr=this.Registry[key], pool=tr.Pool;
    if (pool=="acquired")
    {
        if (key=="acq_iron_band" && !def.Undead) return false;
    }
    else if (pool!=def.Family && pool!=(def.Undead ? "undead":"living") && !(pool=="flight" && def.Family in this.Flying))
        return false;
    if (key=="undead_miasma" && def.ID in this.FireWard) return false;
    foreach (k in keys) if (k in this.Excluded[key]) return false;
    return true;
};
T.clean <- function(def,text)
{
    if (typeof text!="string" || text=="") return "";
    local keys=[];
    foreach (key in ::split(text,",")) if (this.canAdd(def,keys,key)) keys.push(key);
    return this.join(keys);
};

// Each quality row is [zero threshold, one threshold, positive, mixed, negative, guarantee].
T.Quality <- {
    ordinary=[20,80,45,25,30,false], high=[15,75,55,25,20,false], forge=[10,70,65,25,10,false],
    champion=[0,55,70,30,0,true], elite=[0,50,65,35,0,true]
};
T.quality <- function(def,rec,opts)
{
    if (rec.Champ || (opts!=null && "TraitChampion" in opts && opts.TraitChampion)) return "champion";
    if (def.Consecrated || rec.Source=="hq_reward" || def.ID=="bone_dragon") return "elite";
    if (rec.Source=="promotion_gift" || (opts!=null && "ForgeTier" in opts && opts.ForgeTier>=3)) return "forge";
    return def.Tier>=3 ? "high" : "ordinary";
};
T.choose <- function(def,keys,firstFamily,weights,positiveOnly=false)
{
    local byForm=[def.Undead?"undead":"living"];
    if (def.Family in this.Flying) byForm.push("flight");
    foreach (family in [firstFamily,!firstFamily])
    {
        local bins=[[],[],[]], total=0;
        foreach (pool in (family?[def.Family]:byForm))
        {
            if (!(pool in this.Pools)) continue;
            foreach (d in this.Pools[pool])
            {
                local s=d.Polarity;
                if ((positiveOnly && s!=0) || weights[s+2]<=0 || !this.canAdd(def,keys,d.Key)) continue;
                if (bins[s].len()==0) total+=weights[s+2];
                bins[s].push(d.Key);
            }
        }
        if (total==0) continue;
        local die=::Math.rand(1,total);
        foreach (s,bin in bins) if (bin.len()>0)
        {
            die-=weights[s+2];
            if (die<=0) return bin[::Math.rand(0,bin.len()-1)];
        }
    }
    return null;
};
T.roll <- function(def,rec,opts=null)
{
    if (opts!=null && "Traits" in opts)
    {
        if (rec.Source=="raised_temp") return this.join(this.index(rec).Keys);
        return this.clean(def,opts.Traits);
    }
    if ((opts!=null && "SkipTraits" in opts && opts.SkipTraits) ||
        rec.Source=="raised_temp" || rec.Source=="spectral_recondense") return "";
    local row=this.Quality[this.quality(def,rec,opts)], die=::Math.rand(1,100);
    local count=die<=row[0]?0:(die<=row[1]?1:2), keys=[];
    for (local i=0;i<count;++i)
    {
        local own=i==0 && (row[5] || count==2 || ::Math.rand(1,100)<=70);
        local key=this.choose(def,keys,own,row,i==0 && row[5]);
        if (key!=null) keys.push(key);
    }
    return this.join(keys);
};
T.derive <- function(from,to,forgeTier=0)
{
    local def=M.Mounts[to], out=[], other=[];
    foreach (key in this.index(from).Keys)
    {
        if (this.Registry[key].Pool=="living" && def.Undead) { other.push(key); continue; }
        if (this.canAdd(def,out,key)) out.push(key);
    }
    // Preserve specific and acquired traits in a conflict, regardless of original order.
    foreach (key in other)
    {
        local next=null;
        if (key=="living_nimble" || key=="living_longwind") next="undead_soulfire";
        if (key=="living_stout") next="undead_leaden";
        if (key=="living_fiery" && ::Math.rand(1,100)<=35) next="undead_miasma";
        if (key=="living_old_wound" && (forgeTier<3 || ::Math.rand(1,100)>50)) next="undead_loose_joints";
        if (next!=null && this.canAdd(def,out,next)) out.push(next);
    }
    return this.join(out);
};
T.replaceKeys <- function(rec,keys)
{
    local oldMax=M.getMaxDurability(rec), boosted=rec.DurMax!=oldMax && rec.DurMax==M.getMaxDurability(rec,true);
    local prev=rec.DurMax;
    rec.Traits=this.join(keys);
    rec.DurMax=M.getMaxDurability(rec,boosted);
    if (prev!=rec.DurMax && prev>0) rec.Dur=M.rescale(rec.Dur,prev,rec.DurMax);
    return rec;
};
T.learn <- function(rec,key)
{
    if (!M.isKnown(rec)) return false;
    local keys=clone this.index(rec).Keys;
    if (key=="acq_veteran" && keys.find("living_skittish")!=null) keys.remove(keys.find("living_skittish"));
    if (!this.canAdd(M.Mounts[rec.Mount],keys,key)) return false;
    keys.push(key);
    this.replaceKeys(rec,keys);
    return true;
};
T.remove <- function(rec,key)
{
    local keys=clone this.index(rec).Keys, pos=keys.find(key);
    if (pos==null) return false;
    keys.remove(pos);
    this.replaceKeys(rec,keys);
    return true;
};
T.win <- function(rec)
{
    if (!M.isKnown(rec) || rec.Wreck || rec.Dur<=0 || rec.Source=="raised_temp" || rec.Source=="spectral_recondense") return false;
    rec.Victories+=1;
    if (rec.Victories<15 || this.hasTrait(rec,"acq_veteran") || !this.learn(rec,"acq_veteran")) return false;
    rec.VeteranDay <- ::World.getTime().Days;
    return true;
};
T.scar <- function(rec)
{
    if (!M.isKnown(rec) || !M.Mounts[rec.Mount].Undead || this.hasTrait(rec,"acq_iron_band")) return false;
    return ::Math.rand(1,100)<=15 && this.learn(rec,"acq_iron_band");
};

T.petKey <- function(def,path)
{
    if (typeof path!="string") return null;
    local q=path;
    foreach (part in ::split(path,"/.")) q=part;
    if (q.find("companions_")==0) q=q.slice(11);
    if (q.find("bgp_quirk_")==0) q="bgp_"+q.slice(10);
    local f=def.Family, dead=def.Undead;
    if (q=="healthy" || q=="bgp_undying_flesh") return dead?"undead_salted":"living_stout";
    if (q=="berserker_rage")
    {
        if (f=="wolf") return "wolf_rabid_fangs";
        if (f=="hyena") return "hyena_blood_laugh";
        if (f=="wyvern") return "wyvern_savage";
        return dead?"undead_soulfire":"living_fiery";
    }
    if (q=="poison_coat" || q=="poisonous" || q=="bgp_plague")
    {
        if (f=="spider") return "spider_sticky_silk";
        if (f=="serpent") return "serpent_full_gland";
        if (f=="wyvern") return "wyvern_boiler_gland";
    }
    if (q=="bgp_rot_stench" && dead) return "undead_miasma";
    if (q=="soften_blows")
    {
        if (f=="boar") return "boar_thick_hide";
        if (f=="serpent") return "serpent_old_scales";
        if (f=="wyvern") return "wyvern_old_scales";
        if (f=="gryphon") return "gryphon_armor_bearer";
    }
    if (q=="regenerative") return dead?"undead_salted":"living_longwind";
    if (q=="good_boy")
    {
        if (f=="wolf") return "wolf_pack_bond";
        if (f=="pegasus") return "pegasus_ward_wing";
        if (!dead) return "living_nimble";
    }
    if (q=="bgp_soul_siphon" || q=="bgp_necro_pact") return f=="hellhound"?"hound_cold_flame":(dead?"undead_soulfire":null);
    return null;
};
T.petRoll <- function(def,quirks,champion)
{
    local first=[],second=[],keys=[];
    foreach (path in quirks)
    {
        local key=this.petKey(def,path);
        if (key==null) continue;
        if (this.Registry[key].Pool==def.Family) first.push(key);
        else second.push(key);
    }
    local row=this.Quality[champion?"champion":(def.Tier>=3?"high":"ordinary")];
    if (champion)
    {
        foreach (k in first) if (this.Registry[k].Polarity==0 && this.canAdd(def,keys,k)) { keys.push(k); break; }
        if (!keys.len()) keys.push(this.choose(def,keys,true,row,true));
    }
    first.extend(second);
    foreach (k in first) if (keys.len()<2 && this.canAdd(def,keys,k)) keys.push(k);
    if (keys.len()==0) keys.push(this.choose(def,keys,::Math.rand(1,100)<=70,row));
    return this.join(keys);
};
T.petMeta <- function(rec,meta)
{
    // A trained pet with no remaining traits must not receive a fresh roll.
    meta.tr <- rec.Traits=="" ? "-" : rec.Traits;
    meta.tv <- ""+rec.Victories;
    meta.tt <- rec.Trained?"1":"0";
    meta.td <- ""+rec.LastTraitDay;
    meta.tu <- rec.UID;
    local history={Mount=rec.Mount,UID=rec.UID};
    M.copyCareer(rec,history);
    meta.career <- M.pack(history);
};

T.name <- function(rec,key)
{
    local d=this.Registry[key];
    return d.UndeadName!=null && M.Mounts[rec.Mount].Undead ? d.UndeadName : d.Name;
};
T.tags <- function(rec)
{
    local names=[];
    foreach (key in this.index(rec).Keys) names.push(this.name(rec,key));
    return names.len()==0?"":"【"+this.join(names,"·")+"】";
};
T.rows <- function(rec)
{
    local out=[];
    foreach (key in this.index(rec).Keys)
    {
        local d=this.Registry[key], dead=M.Mounts[rec.Mount].Undead, text=d.Text;
        if (key=="pegasus_ward_wing") text=dead?"相邻非亡灵敌人决心 −2":"骑手决心 +4";
        if (key=="wyvern_boiler_gland") text=(rec.Mount=="bone_dragon"?"「冥焰龙息」":"「喷吐毒液」")+"坐骑疲劳消耗 −3，伤害 +5%";
        local train=rec.Trained ? 0 : (d.Train==(dead?2:1)?d.Train:0);
        local suffix=train==1?"（可调训）":(train==2?"（可重塑）":"");
        local color=d.Polarity==0?::Const.UI.Color.PositiveValue:(d.Polarity==1?"#54330e": ::Const.UI.Color.NegativeValue);
        out.push({key=key,name=this.name(rec,key),color=color,polarity=d.Polarity,text=text+suffix,train=train});
    }
    return out;
};
T.history <- function(rec)
{
    return "随军胜场 "+rec.Victories+(rec.Victories<15 && !this.hasTrait(rec,"acq_veteran")?" / 15":"")+
        (rec.Trained?"　已完成调训或重塑":"");
};
T.appendTooltip <- function(rec,ret)
{
    if (!M.isKnown(rec)) return;
    foreach (row in this.rows(rec))
        ret.push({ id=505, type="text",icon=this.Registry[row.key].Pool=="mammoth"?"skills/fh_"+row.key+".png":"ui/icons/special.png",text="[color="+row.color+"]【"+row.name+"】[/color]"+row.text });
    if ("Victories" in rec && rec.Source!="enemy" && rec.Source!="raised_temp" && rec.Source!="spectral_recondense")
        ret.push({ id=506,type="text",icon="ui/icons/kills.png",text=this.history(rec) });
};

T.healRatio <- function(rec,ratio)
{
    local balm=M.Mounts[rec.Mount].Undead?this.sumStat(rec,"Balm"):0;
    return (ratio+balm*0.01)*(100+this.sumStat(rec,"Repair"))*0.01;
};
T.logVeteran <- function(owner,rec)
{
    local msg=owner+"的"+M.nameOf(rec)+"随军赢得了 15 场战斗，领悟了【老战骑】。";
    ::logInfo("[PaleSovereign] "+msg);
    if (::Tactical!=null && ::Tactical.isActive()) ::Tactical.EventLog.log(msg);
};

// Re-resolve the physical owner at the instant a transaction commits. Never trust
// a displayed row, price, copied mount or the current sort order in the UI.
T.owned <- function(uid)
{
    if (typeof uid!="string" || uid=="") return null;
    local found=null;
    foreach (bro in ::World.getPlayerRoster().getAll())
    {
        local r=M.getBoundRecord(bro);
        if (r==null || r.UID!=uid) continue;
        if (found!=null) return null;
        found={Record=r,Bro=bro,Item=null,Slot=""};
    }
    foreach (entry in M.Content.stashMountItems())
    {
        if (entry.Record.UID!=uid) continue;
        if (found!=null) return null;
        found={Record=entry.Record,Bro=null,Item=entry.Item,Slot=""};
    }
    if ("Coffins" in M) foreach (it in M.Coffins.collectCoffinItems())
    {
        local data=M.Coffins.readData(it);
        foreach (slot in ["LichRec","SelfRec","NativeRec"]) if (data[slot]!="")
        {
            local r=M.unpack(data[slot]);
            if (r==null || r.UID!=uid) continue;
            if (found!=null) return null;
            found={Record=r,Bro=null,Item=it,Slot=slot};
        }
    }
    return found;
};
T.writeOwned <- function(owner,rec)
{
    if (owner.Bro!=null) M.updateBoundRecord(owner.Bro,rec);
    else if (owner.Slot=="") owner.Item.setRecord(rec);
    else
    {
        local data=M.Coffins.readData(owner.Item), old=M.unpack(data[owner.Slot]);
        if (old==null || old.UID!=rec.UID) throw "mount moved";
        data[owner.Slot]=M.pack(rec);
        M.Coffins.writeData(owner.Item,data);
    }
};
T.station <- function()
{
    local town=::World.State.getCurrentTown();
    if (town!=null && !::MSU.isNull(town)) return town;
    local here=::World.State.getPlayer().getTile();
    foreach (s in ::World.EntityManager.getSettlements())
        if (s!=null && !::MSU.isNull(s) && s.isAlive() && s.getTile().ID==here.ID) return s;
    return null;
};
T.hasHandler <- function()
{
    if (S.isActive() && S.hasCraft("groom")) return true;
    local ids=["background.houndmaster","background.companions_beastmaster","background.groom"];
    if ("LivingCraftByKey" in S && "groom" in S.LivingCraftByKey) ids.extend(S.LivingCraftByKey.groom.Backgrounds);
    foreach (b in ::World.getPlayerRoster().getAll())
    {
        if (b==null || !b.isAlive() || b.getFlags().has("undead") || b.getFlags().has("PaleSoulbound")) continue;
        local bg=b.getBackground();
        if (bg!=null && !::MSU.isNull(bg) && ids.find(bg.getID())!=null) return true;
    }
    return false;
};
T.trainingBlock <- function(dead)
{
    local town=this.station();
    if (dead)
    {
        if (!S.isActive()) return "只有亡灵主宰能在魂炉中重塑坐骑。";
        if (S.followerLevel("embalmer")>=3 || (town!=null && M.Content.castleTierOf(town)>=2)) return "";
        return "请停驻在至少 2 级的亡灵古堡，或带上至少 3 级的防腐师。";
    }
    if (this.hasHandler() || (town!=null && town.isAlliedWithPlayer() && (town.getSize()>=3 || town.isMilitary()))) return "";
    return "请停驻在友好的大型城镇或军事城堡，或让马夫、驯犬师或驯兽师随军。";
};
T.tuition <- function(rec)
{
    local def=M.Mounts[rec.Mount], reserve=def.Undead?2*def.Tier:0, money=(def.Undead?250:300)*def.Tier;
    return {money=money,reserve=reserve,label=""+money+" 克朗"+(reserve>0?"、"+reserve+" 点防腐尸骸":"")};
};
T.train <- function(uid,key)
{
    local owner=this.owned(uid);
    if (owner==null) return {ok=false,error="找不到这匹坐骑，请刷新整备页。"};
    local rec=owner.Record, dead=M.Mounts[rec.Mount].Undead;
    if (rec.Trained) return {ok=false,error="这匹坐骑已完成过一次调训或重塑。"};
    if (rec.Wreck || rec.Dur<=0) return {ok=false,error="先修复坐骑残骸。"};
    if (typeof key!="string" || !(key in this.Registry) || this.Registry[key].Train!=(dead?2:1) ||
        this.Registry[key].Polarity!=2 || !this.hasTrait(rec,key)) return {ok=false,error="这项特性不能通过调训或重塑祛除。"};
    local block=this.trainingBlock(dead);
    if (block!="") return {ok=false,error=block};
    local fee=this.tuition(rec), updated=M.cloneRecord(rec);
    if (!this.remove(updated,key)) return {ok=false,error="特性已经发生变化。"};
    updated.Trained=true;
    if (!M.Content.payCost(fee.reserve,fee.money,[])) return {ok=false,error="所需资源不足，需要 "+fee.label+"。"};
    try
    {
        this.writeOwned(owner,updated);
        local check=this.owned(uid);
        if (check==null || !check.Record.Trained || check.Record.Traits!=updated.Traits) throw "mount training readback failed";
    }
    catch(e)
    {
        M.Content.refundCost(fee.reserve,fee.money,[]);
        this.writeOwned(owner,rec);
        return {ok=false,error="整备中断，费用和原特性已恢复。"};
    }
    return {ok=true,message=M.nameOf(updated)+"完成"+(dead?"魂炉重塑":"调训")+"，祛除了【"+this.name(rec,key)+"】，花费 "+fee.label+"。"};
};
