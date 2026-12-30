// Named champions keep the unit's profession in the type label, never as the individual's name.
// All draws use a campaign-local name stream so cosmetics cannot change spawns, loot, or combat rolls.
local S=::PaleSovereign;
local N={ Pools={}, Seen={} };
S.ChampionNames <- N;
local fill=function(key,first,last,beast=false)
{
    N.Pools[key] <- { Given=::split(first,","), Byname=::split(last,","), Beast=beast };
};
fill("north","阿尔布雷希特,伯恩哈德,鲁道夫,迪特里希,韦兰,维尔纳,乌尔里希,亨里克,埃克哈德,奥特弗里德,格尔哈德,哈特穆特,伦茨,西格蒙德,莱奥波德,雨果,布鲁诺,沃尔夫拉姆,康拉德,马蒂亚斯","灰堡,霍亨瓦尔德,铁手,鹿角,红溪,施泰因,鹰丘,河谷,黑杉,罗森塔尔,长矛,狮心,银盔,晨星,霜桥,猎隼,白鸦");
fill("common","阿诺,伯特,奥托,莱因哈德,艾克,维克托,利奥,科尔,迪尔克,老汉斯,阿克塞尔,格雷戈尔,伊沃,威廉,帕特里克,赫尔曼,施耐德,弗里茨,克劳斯,马丁","豁唇,赌徒,疤面,夜行客,独眼,弯刀,破门人,麻绳,掘墓人,断指,橡木,窄巷,长腿,屠夫,打铁人,猎鹿人");
fill("holy","西默盎,撒迦利亚,拉斐尔,约西亚,路西安,塔代乌斯,迦勒,奥古斯丁,伯多禄,亚伯拉罕,本笃,约纳,纳撒尼尔,基甸,以利亚,加百列","铁律,断誓者之敌,圣钟,执炬者,白焰,朝圣者,无赦者,圣盾,垂悯者,铁十字,苦修者,破晓之锤");
fill("witchhunter","马修,吉迪恩,所罗门,迦勒,以斯拉,撒迦利亚,约书亚,玛拉基,巴纳巴,西拉,弥迦,科尔,约瑟夫,安瑟姆,雅各布,亚伯","圣银之弩,黑烛,余烬,守夜人,银钉,逐巫者,余火,铁证,焚书者,告解之耳,灰烬之眼,断咒者,照魂灯,焦骨,沉默之矢");
fill("south","拉希德,哈立德,纳西尔,阿里,法里德,萨米尔,阿齐兹,哈桑,优素福,哈基姆,阿马尔,伊利亚斯,奥马尔,卡西姆,萨利赫,贾法尔,艾哈迈德,伊斯梅尔,阿卜杜拉,赛义德","伊本·法赫德,伊本·穆萨,伊本·拉菲克,伊本·扎伊德,伊本·萨巴赫,伊本·瓦利德,伊本·哈米德,阿尔·卡西尔,阿尔·拉马利,阿尔·沙欣,沙海之眼,绿洲守望,金隼,赤沙,月刃,黄铜匠");
fill("barbarian","托尔斯滕,哈康,拉格纳,斯温,贡纳,哈尔瓦德,奥尔夫,艾纳尔,埃里克,克努特,斯卡蒂,伊瓦尔,哈拉尔德,约伦,索尔芬,比约恩","断斧,食熊者,霜须,白牙,碎盾者,铁颚,狼皮,血鹰,饮雪者,红鬃,渡鸦之友,冰河之子,驯巨人者,角盔,雪岭狂人");
fill("orc","格罗克,乌尔扎,莫格鲁克,斯卡格,古尔格,库拉什,沃格,格里姆扎,布洛格,扎戈尔,杜罗克,格尔达克,莫尔古,鲁格扎,戈巴什,乌格鲁,斯诺格,卡戈尔","裂颅,断脊,砸骨,碎盔,劈山,吞铁,红牙,独獠,腥斧,剥皮,血吼,断锁,折翼,撕旗,锁喉,砍头");
fill("goblin","斯尼克,扎兹,吉兹,格拉克,奇格,尼布,戈兹,斯嘎,涅克,波克,希兹,布咔,库兹,喀兹,格雷克,布里兹,乌兹,斯奇格","毒钩,长耳,割袋,尖嗓,飞针,驯狼手,烂牙,陷坑,蛛丝,断趾,鼠尾,暗箭,偷靴贼,窃灯,黑舌,挖眼");
fill("ancient","卢修斯,昆图斯,马库斯,加尤斯,塞克图斯,提图斯,尤利乌斯,克劳狄乌斯,弗拉维乌斯,马塞勒斯,阿庇乌斯,提比略,奥勒留,盖乌斯,维斯帕,奥克塔维乌斯","瓦罗,卡西乌斯,塞维鲁斯,鲁弗斯,普里斯库斯,维图斯,阿奎拉,提图斯,马格努斯,科尔武斯,凯索,萨图尔尼努斯,诺瓦,利维乌斯,加卢斯");
fill("mummy","赫姆卡,森乌塞特,梅里拉,纳赫特,阿孟摩斯,拉霍特普,佩皮,奈菲尔,凯穆,孟图,萨胡拉,塞提,阿蒙奈姆,卡纳克,普塔赫,安赫","黑沙,日轮侍者,天秤左手,千墓之主,黄金面具,长眠者,蛇冠,朱鹭,七印,西岸守门人,封棺者,沉沙,死者之舌,冥河渡者");
fill("dead","维克托,莫里茨,奥斯瓦尔德,阿尔曼,埃米尔,瓦尔特,派克,约阿希姆,古斯塔夫,尤里安,奥托卡,雷蒙德,弗兰兹,鲁珀特,莱纳,康斯坦丁","背誓者,无眠者,墓门,绞索,空盔,丧钟,骨匣,食血者,镇墓人,白骨,腐冠,余恨,骸歌,葬鸦,灰袍,旧墓");
fill("sister","阿格妮丝,希尔达,格蕾塔,玛尔塔,英格丽,格尔达,艾妲,布伦希尔德,伊丽莎,塞尔玛,维拉,玛格达,尤蒂特,克拉拉,蕾娜,赫尔加","黑荆,枯井,哀歌,烛影,藏针,无面,夜纱,暮鸦,苍白之手,红线,迷魂者,血月,夜莺,灰眼");
fill("beast","焦土,赤岩,北坡,荒冢,黑林,废墟,瘴谷,雾湖,枯井,咸风,裂谷,古道,寒潭,残月,白骨坡,阴山","食骨者,独眼,噬魂者,尖啸,掠食者,血口,长影,碎脊者,屠夫,烙印,梦魇,断角,游荡者,巨颚,破阵者,白痕",true);
fill("dragon","赤岩,黑崖,大泽,碎峰,残阳,毒雾,灰烬,青焰,沼地,白烟,铁岭,深林,暮霭,铜脊,火山","裂翼,飞灾,巨吻,长尾,噬日者,弯钩,赤鳞,翼王,覆甲者,剧毒之喉,火吻,夜嚎,裂谷之王,振翅者",true);
fill("bird","寒岭,雪松,北风,鹰崖,白霜,暴雪,高天,赤霞,暮色,荒坟,南沙,残阳,沙海,焦骨,风暴,黑羽","铁喙,猎风者,风剪,穿云者,赤爪,啄眼者,金瞳,碎甲者,高翔者,掠影,断翎,羽冠,剔骨者,逐风者",true);
fill("bat","暗洞,深穴,乌月,钟楼,荒坟,枯井,残月,暮钟,血潭,红雾,长夜,旧城,墓室,天井,失落矿坑","夜翼,破喉,回声,食血者,无声之牙,赤耳,盲眼,黑帆,薄刃,夺灯者,尖啸,猩红之影,逐月者",true);
fill("spider","毒沼,黑水,沉潭,枯木,残月,灰林,断桥,暗洞,秽泉,荒墓,红沼,迷雾,密林,骨坑,阴谷,瘴池","织母,捕狼者,八眼,长足,铁颚,噬网者,悬丝,毒寡妇,白斑,断肢,伏猎者,封喉者,吞灯者,垂网",true);
fill("wolf","霜原,长岭,月下,荆林,灰坡,旧路,针叶林,落雪,野岭,红河,落日,山隘,长夜,雾林,白桦","狼王,血牙,银鬃,逐鹿者,赤瞳,长嚎,疾足,裂喉,断耳,雪爪,穿林者,啃骨者,灰吻,弯月",true);
fill("stone","黑曜,残殿,孤塔,断墙,铭石,旧王陵,黄铜门,暮钟,墓园,古井,灰岩,荒堡,圣坛,废城","石翼,不眠者,守门人,悬像,裂面,铁爪,镇墓者,雕像,飞岩,暗哨,断翼,啄石者,怒目,石吼",true);
fill("hyena","赤谷,枯井,盐原,残垣,沙丘,骨堆,黄沙,山口,裂岩,尸坑,石滩,断崖","夜笑,碎骨者,贪喉,黑斑,裂吻,断耳,红舌,伏猎者,黄鬃,逐血者",true);
fill("snake","古井,石林,泥潭,沙海,黑沙,绿洲,裂谷,盐滩,废城,毒泉,流沙,神庙","缠颈者,毒信,窒息之环,青鳞,白腹,王冠,双牙,盘踞者,绞杀者,吞咽者",true);
fill("gryphon","高峰,北境,银松,冷溪,古堡,寒岭,雪谷,铁杉,雪崖,云海,白山,悬崖","金鬃,霜冠,扫雪者,铜翼,狮心,猎马者,雪爪,裂空,掠盾者,红羽,尖峰之王,金瞳",true);
fill("vulture","焦骨,盐湖,荒原,白沙,旧墓,旱谷,黑日,朽木,赤地,沙海,黄昏,烈日","灰翼,秃冠,拾骨者,葬客,食眼者,腐羽,先兆,末路,剔骨者,逐尸者,枯喉,丧钟",true);
fill("troll","冰川,雾谷,荒原,雪线,白峰,断桥,长河,峭壁,冻土,灰岭,腐泽,石壁","巨拳,撼山者,裂岩,独眼,折树者,掷石者,雪背,断鼻,隆隆,巨足,钢齿,碎盾者",true);
fill("tree","密林,腐叶,寒林,绿沼,黑水,白桦,沉河,荒林,山脊,古林,悬崖","缚根者,枯冠,铁枝,独木,盘根,活墓,雾须,落雷,剥皮者,黑刺,守林人,扼喉者",true);
fill("cult","赫尔穆特,维特,阿尔诺,康拉德,沃尔夫,曼弗雷德,尼克劳斯,普法尔茨,洛伦茨,赫伯特,特奥,维克多","无灯者,披皮人,黑书,暗誓,献祭者,无面者,屠羊人,异梦,缝眼者,低语,赤手,执刃人");

N.has <- function( s,parts )
{
    foreach (word in parts) if (s.find(word)!=null) return true;
    return false;
};
N.fixed <- function( script )
{
    return this.has(script,["_boss","boss_","barbarian_king","undead_hero_boss","lindwurm_boss","kraken","conqueror","the_lorekeeper","lorekeeper","the_ijfrit","legendary_emperor"]);
};
N.culture <- function( script, region="" )
{
    local yes=@(parts) N.has(script,parts);
    if (yes(["witch_hunter","witchhunter"])) return "witchhunter";
    if (yes(["goblin","greenskin_gobbo"])) return "goblin";
    if (yes(["orc_","_orc","berserker_orc"])) return "orc";
    if (yes(["crusader","templar","paladin","oathbringer"]) || region=="holy") return "holy";
    if (yes(["mummy","pharaoh","anubis","embalmed","phylactery"])) return "mummy";
    if (yes(["hexen","witch_","banshee","sword_sister","sword_saint_female","woman","sorceress","shieldmaiden","female"])) return "sister";
    if (yes(["noble_","gryphon_knight","pegasus_knight","pegasus_scout"])) return "north";
    if (yes(["spider","webknecht","arachnid"])) return "spider";
    if (yes(["gargoyle","stone_golem"])) return "stone";
    if (yes(["vampiric_bat","giant_bat","blood_bat"])) return "bat";
    if (yes(["vulture","carrion"])) return "vulture";
    if (yes(["gryphon","griffin"])) return "gryphon";
    if (yes(["eagle_archer","conscript","southern","nomad","officer","assassin","gladiator","slave","gilded","vizier","desert_stalker","sand_mercenary"]) || region=="south") return "south";
    if (yes(["noble","knight","squire","footman","billman","sergeant","zweihander","greatsword","arbalester","arbalest","fencer","military","herald","standard_bearer","marshal","lancer"]) && !yes(["death_knight","ghost_knight","black_knight","skeleton","undead","zombie"])) return "north";
    if (yes(["eagle","raven","barrow_crows","crow_swarm","roc_","falcon"])) return "bird";
    if (yes(["wyvern","lindwurm","dragon","wurm"])) return "dragon";
    if (yes(["hyena","jackal"])) return "hyena";
    if (yes(["direwolf","dire_wolf","wolf_","wolfhound","hound","war_dog","warhound","wardog"])) return "wolf";
    if (yes(["serpent","snake"])) return "snake";
    if (yes(["unhold","troll","yeti"])) return "troll";
    if (yes(["schrat","tree","treant"])) return "tree";
    if (yes(["ifrit","sand_golem","golem","ghoul","nachzehrer","beast","lizard","alp_","_alp","flesh","boar","bear_","werewolf","weasel","ghast","stollwurm","hellcat","lion","demon"]) || script=="alp") return "beast";
    if (yes(["ancient","honor_guard","legionary","legionnaire","skeleton","fallen_hero_ancient","savant","necrosavant","auxiliary"])) return "ancient";
    if (yes(["vampire","zombie","wiederganger","geist","ghost","undead","fallen_hero","revenant","necromancer","lich","corpse","wraith","spectre","phantom","death_knight"])) return "dead";
    if (yes(["barbarian","northern","barb_","thrall","reaver","chosen","beastmaster","draugr","viking","berserker"])) return "barbarian";
    if (yes(["cultist","davkul","flesh_carver"])) return "cult";
    return region=="court"?"goblin":region=="north"?"north":"common";
};
// Keep the same identity on previews, promotion, re-entry, resurrection and actual campaign reload.
N.valid <- function( name, typeID=null )
{
    if (typeof name!="string" || name=="" || name=="Unknown" || name=="Variant" || name=="???" || name=="无名氏" || name=="Champion" || name=="Miniboss") return false;
    if (name.find("冠军")!=null || name.find(" Champion")!=null) return false;
    if (typeof typeID=="integer" && typeID>=0 && typeID<::Const.Strings.EntityName.len() && name==::Const.Strings.EntityName[typeID]) return false;
    return true;
};
N.draw <- function( script,region,serial,used )
{
    local salt="", v=41;
    if ("World" in ::getroottable() && ::World!=null && ::World.Assets!=null) salt=::World.Assets.getSeedString();
    local token=salt+"."+serial+"."+script;
    for (local i=0;i<token.len();++i) v=(v*131+token[i])&0x7fffffff;
    local pool=this.Pools[this.culture(script,region)];
    local n=pool.Given.len(), m=pool.Byname.len();
    local a=((v*1664525+1013904223)&0x7fffffff)/4096;
    local b=((a*1103515245+12345)&0x7fffffff)/256;
    for (local i=0;i<m*n;++i)
    {
        local left=pool.Given[(a+i)%n], right=pool.Byname[(b+(i/n)+(i%n))%m];
        local name=left+(pool.Beast?"的":"·")+right;
        if (used==null || !(name in used)) return name;
    }
    return pool.Given[a%n]+"·"+pool.Byname[b%m]+"·"+pool.Given[(a+1)%n];
};
N.roster <- function( t,u,d )
{
    if (d.Boss || !d.Champion && t.Variant==0 && d.Role!="hunter_champ") return;
    if ("ChampionName" in u) { t.Name=u.ChampionName; return; }
    if (this.valid(t.Name, "ID" in t ? t.ID : null)) { u.ChampionName <- t.Name; return; }
    t.Name=this.draw(t.Script,d.Kind,u.UID,null);
    u.ChampionName <- t.Name;
};
N.skip <- function( a )
{
    local f=a.getFlags();
    return f.has("FH_Boss") || f.has("PaleCrusaderBoss") || f.has("PaleLegendaryChampion") || f.has("FH_PatrolBoss")
        || f.has("IsPlayerCharacter") || ::isKindOf(a,"player");
};
N.nameActor <- function( a,t=null )
{
    if (a==null || ::MSU.isNull(a) || this.skip(a)) return false;
    local elite=a.m.IsMiniboss || a.getSkills().hasSkill("racial.champion");
    if (!elite && (t==null || !("Variant" in t) || !t.Variant)) return false;
    local script=S.scriptBase(::IO.scriptFilenameByHash(a.ClassNameHash));
    if (this.fixed(script)) return false;
    if (t==null) t=a.getWorldTroop();
    local profile=t!=null && "FH_Profile" in t?t.FH_Profile:null;
    if (profile!=null && profile.Boss) return false;
    local flags=a.getFlags(), id=a.getID(), old=flags.get("PaleChampionName"), name="", kind=profile!=null?profile.Kind:"";
    if (t!=null && "Name" in t && this.valid(t.Name,a.getType())) name=t.Name;
    else if (this.valid(old)) name=old;
    else if (this.valid(a.getNameOnly(),a.getType()) && (a.getNameOnly().find("·")!=null || a.getNameOnly().find("「")!=null))
        name=a.getNameOnly();
    if (name=="" || name in this.Seen && this.Seen[name]!=id)
    {
        local tag=profile!=null ? profile.UnitUID : ""+id;
        if (t!=null && "Party" in t && t.Party!=null && !::MSU.isNull(t.Party))
        {
            local troopIndex=t.Party.getTroops().find(t);
            if (troopIndex!=null) tag="p"+t.Party.getID()+"."+troopIndex+"."+t.Variant;
        }
        name=this.draw(script,kind,tag,this.Seen);
    }
    if (typeof old=="string" && old!=name && old in this.Seen && this.Seen[old]==id) delete this.Seen[old];
    this.Seen[name] <- id;
    flags.set("PaleChampionName",name);
    a.setName(name);
    a.m.IsGeneratingKillName=false;
    if (t!=null)
    {
        t.Name <- name;
        if (profile!=null && "FH" in S && S.FH.Enabled)
        {
            local u=S.FH.findUnit(profile.SourceHubUID,profile.UnitUID);
            if (u!=null) u.ChampionName <- name;
        }
    }
    return true;
};

S.Mod.hook("scripts/entity/tactical/actor",function(q)
{
    q.makeMiniboss = @(__original) function()
    {
        local result=__original();
        if (result && this.m.IsMiniboss)
        {
            N.nameActor(this);
            if ("FH" in S && "trainEnemy" in S.FH) S.FH.trainEnemy(this);
            S.Mounts.Enemies.syncBloodline(this);
        }
        return result;
    };
});
S.Mod.hook("scripts/entity/tactical/tactical_entity_manager",function(q)
{
    q.spawn = @(__original) function(p)
    {
        N.Seen.clear();
        return __original(p);
    };
    q.setupEntity = @(__original) function(a,t)
    {
        local result=__original(a,t);
        if ("FH" in S && "trainEnemy" in S.FH) S.FH.trainEnemy(a);
        if (a.m.IsMiniboss || "Variant" in t && t.Variant!=0 || a.getSkills().hasSkill("racial.champion")) N.nameActor(a,t);
        return result;
    };
});

N.catalog <- function( script )
{
    local pool=this.Pools[this.culture(script)], names=[];
    foreach (i,given in pool.Given)
        foreach (j,prefix in pool.Byname)
            if (j%3==i%3) names.push(given+(pool.Beast?"的":"·")+prefix);
    return names;
};
