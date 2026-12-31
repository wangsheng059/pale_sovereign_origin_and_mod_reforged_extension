local S=::PaleSovereign,F=S.FH,M=S.Mounts;
F.Racials <- {
    tundra_mammoth=["极北厚毛象躯","冰原巨兽，耐冰霜而畏火焰（火焰抗性 −25%）。雪原行走节省行动点数，深沼泽额外消耗行动点数。体型 9，免疫常规缠网与击退。","mammoth_body","mammoth_wild_charge mammoth_wild_sweep mammoth_stomp"],
    rock_unhold=["花岗岩脉躯","每轮恢复 5% 生命与 15 点岩壳，受燃烧或酸蚀时再生与修壳受抑。重锤单次损甲 ≥30，或雷电/强酸单次有效总伤 ≥25 / 触发感电或酸蚀异常即可震裂岩壳。","rock_body","rock_unhold_smash rock_unhold_shoulder_ram rock_unhold_quake"],
    bog_unhold=["腐沼厚皮","每轮恢复 10% 生命（受燃烧抑制再生），免疫沼泽惩罚。受近战攻击时可能向对方飞溅腐泥。","bog_body","bog_unhold_mire_slam"],
    barbarian_song=["战歌传承","传唱祖先的战歌，振奋北地同族。","song","fh_skald_song"],
    barbarian_ancestor=["祖灵意志","每战首次士气降低后恢复一档，溃逃时无效。","ancestor","fh_ancestor_chop"],
    barbarian_pack=["狼群战术","与同伙或友方恐狼夹击同一目标时，近战命中 +5。","pack","fh_wolf_howl"],
    barbarian_diver=["高空猎手","实骑寒岭巨鹰腾空时可俯掷。使用携带的投掷武器和弹药。","diver","fh_eagle_dive"],
    orc_scarhide=["百战铁疤躯","无甲或轻甲下保留铁疤物抗。受伤阈值提高 25%，流血缩短 1 回合。每轮首次直接失血引发痛楚激狂。","scars",""],
    orc_flayer=["嗜血剥皮","攻击流血或失去护甲的部位时近战命中 +8。","flayer","orc_flayer_rend"],
    orc_ironscar_berserk=["钉疤狂躯","每次击杀或单次失去至少 25 生命，铁怒增加 1 层。每层近伤 +5%，物理抗性 +2%，上限 4 层。","ire","orc_ironscar_slam"],
    orc_feral_reaver=["獠牙游骑","骑乘移动至少两格后可施展掠骑拖斩。","boar_crash","orc_reaver_hook_slash"],
    orc_blood_totem=["血骨巫脉","三格内赤疤同族因痛楚激狂时恢复 6 疲劳。同名光环只计一次。","shaman","orc_scar_bloodboil orc_scar_bone_shard"],
    khan=["极北血誓","战吼使同族冲破盾线，身边的神选者与蛮王会先发制人。","warcry","pale_fh_khan_warcry"],
    orc_bloodfang_lord=["铁颚督军","对眩晕或踉跄目标的护甲伤害提高 25%。","blood_lord","fh_blood_roar"],
    orc_mirefang_lord=["腐鳞龙酋","免疫毒与强酸，腾空时减少疲劳。","mire_lord","fh_wyvern_howl"],
    orc_scarhide_lord=["赤疤霸主","免疫眩晕。生命低于一半时主动值 +15，近战伤害 +20%。","scar_lord","fh_scar_roar fh_skull_crush"],
    conqueror_imperium=["黑石不朽帝躯","四格内友方亡灵近战技能 +8、近战防御 +6。免疫击退、强拉、眩晕、缴械、流血和毒素。生命降至 60% 以下或失马后进入二阶段真帝态（行动点数升至 12、近战伤害 +20% 并释放死灵冲击）。","emperor","pale_conqueror_imperial_edict pale_conqueror_obelisk_cleave pale_conqueror_awaken_guard"]
};
// [label, AP, fatigue, cooldown, min range, max range, mode, icon, tooltip, optional natural attack]
F.Actions <- {
    mammoth_wild_charge=["巨象冲撞",5,24,2,2,3,"rush","charge","沿直线冲向敌人，造成 42–60 钝击，按体型击退 3、1 或 0 格。",[42,60,1.2,0.35]],
    mammoth_wild_sweep=["巨牙横扫",4,18,2,1,1,"arc","sweep","横扫相邻三格，造成 30–44 钝击、破盾 25 并击退中小型敌人。",[30,44,1.2,0.35]],
    mammoth_stomp=["震地踏击",5,22,3,0,0,"pulse","stomp","践踏周身一格，造成 20–32 钝击并施加踉跄。",[20,32,1.1,0.3]],
    pale_mount_mammoth_sweep=["巨牙横扫",4,0,2,1,1,"arc","sweep","消耗 18 坐骑疲劳。横扫前方三格，破盾并击退中小型敌人。",[28,42,1.2,0.35]],
    rock_unhold_smash=["碎岩重砸",4,16,0,1,1,"hit","smash","造成 40–62 钝击与护甲凹损，击退目标一格。",[40,62,1.45,0.35]],
    rock_unhold_shoulder_ram=["岩肩撞击",5,22,2,1,2,"rush","ram","撞向两格内的目标，破坏盾牌或护甲 30 点，50% 概率击晕。",[38,56,1.25,0.35]],
    rock_unhold_quake=["双拳震地",6,26,2,1,1,"arc","quake","震击前方三格，造成 32–48 钝击并施加踉跄。",[32,48,1.25,0.35]],
    bog_unhold_mire_slam=["腐泥猛拍",5,20,2,1,1,"hit","mud","在敌人脚下留下两轮腐泥。移动消耗 +2 行动点，近战防御 −10。",[36,54,1.2,0.3]],
    fh_skald_song=["战歌",3,16,3,0,0,"call","song_action","两格内北地同族本轮决心 +8，恢复 6 疲劳。自身下次斧击附冰霜。"],
    fh_ancestor_chop=["破阵重劈",6,24,2,1,1,"hit","chop","用双手斧重劈，护甲伤害 +20%。"],
    fh_wolf_howl=["狼嚎",3,12,3,0,0,"call","howl","两格内友方恐狼和狼骑下轮主动值 +10。"],
    fh_eagle_dive=["俯掷",0,0,0,2,4,"throw","dive","俯冲投掷一件实有的投斧或标枪，命中 −5，每轮首次有效俯掷额外附冰霜。"],
    orc_scar_pounce=["飞扑撕扯",4,16,2,2,3,"rush","pounce","跃进两格，落于目标身旁并挥砍。命中 +8，令中小型敌人踉跄。"],
    orc_flayer_rend=["刮骨连斩",5,20,2,1,1,"hit","rend","以 70% 伤害连斩两次。目标已流血或无甲时，第二击穿甲率 +20%。"],
    orc_ironscar_slam=["碎骨狂砸",6,26,2,1,1,"hit","slam","护甲伤害 +25%，震裂两轮，物理抗性 −10%，并施加踉跄。"],
    orc_reaver_hook_slash=["掠骑拖斩",4,16,2,1,2,"hit","boar_crash","骑乘移动至少两格后，伤害 +15%，目标近战防御 −8 一回合。"],
    orc_scar_bloodboil=["沸血狂咒",4,16,2,1,4,"bless","bloodboil","燃去友军 12 点生命，换取两轮近伤 +15%、物抗 +5% 与无视临时伤势。"],
    orc_scar_bone_shard=["碎骨血咒",5,18,1,1,4,"spell","shard","施加 18–28 点死灵伤害和流血。"],
    pale_fh_khan_warcry=["极北战吼",3,20,3,0,0,"call","warcry","两格内同族本轮主动技能疲劳 −20%，下轮主动值 +35。自身与相邻至多两名神选者或蛮王获得肾上腺素。"],
    fh_blood_roar=["裂岩战吼",3,18,3,0,0,"call","blood_roar","三格内同族护甲伤害 +20% 并免疫击退。"],
    fh_wyvern_howl=["腐翼啸令",3,18,3,0,0,"call","venom_roar","三格内飞龙与巨魔获得毒酸附刃与额外主动值。"],
    fh_scar_roar=["裂颅血吼",3,18,3,0,0,"call","scar_roar","三格内同族进入沸血，下一次崩山碎颅击附死灵伤害。"],
    fh_skull_crush=["崩山碎颅击",6,25,2,1,1,"hit","crush","以巨锤击碎护甲。战吼后或目标流血时追加死灵伤害。"],
    pale_conqueror_imperial_edict=["古帝铁壁敕令",3,0,3,0,0,"call","edict","四格内持盾军团士兵立刻开盾墙，两轮内护甲伤害 +15%，免疫位移。"],
    pale_conqueror_obelisk_cleave=["黑石裂魂斩",6,0,2,1,2,"line","cleave","挥剑斩过两格，帝剑附伤改为 20–30 点死灵剑气并施加蚀魂。"],
    pale_conqueror_awaken_guard=["帝陵禁卫苏生",4,0,3,0,0,"wake","wake","真帝态。唤醒三格内两具古帝精锐尸体。场地容量不足时改为修复双甲各 40 并恢复 30 点生命。"]
};
F.addFrontierActions <- function(a,r)
{
    if (!(r in this.Racials)) return;
    local actions=this.Racials[r][3];
    if (actions!="") foreach (key in ::split(actions," ")) this.giveSkill(a,"actives/"+key);
    if (r=="orc_scarhide") this.giveSkill(a,"actives/orc_scar_pounce");
    if (r=="orc_ironscar_berserk" || r=="orc_flayer" || r=="orc_feral_reaver" || r=="orc_blood_totem" || r=="orc_scarhide_lord")
        this.giveSkill(a,"racial/fh_orc_scarhide");
    this.addBehavior(a);
};

F.FrontStatuses <- {
    song=["战歌","song_action","决心 +8。"], skald_axe=["霜刃战歌","song_action","下一次斧击附加冰霜伤害。"],
    howl=["狼嚎","howl","下轮主动值 +10。"],warcry=["极北战吼","warcry","本轮技能疲劳 −20%，下轮主动值 +35。"],
    adrenaline=["肾上腺素","warcry","下回合抢先行动。"],pain=["痛楚激狂","pain","每层主动值 +8、近战伤害 +8%，至多两层。"],
    blood_roar=["裂岩战吼","blood_roar","免疫击退，护甲伤害 +20%。"],wyvern_howl=["腐翼啸令","venom_roar","主动值 +15，获得毒酸附刃。"],
    boiling_blood=["沸血狂咒","bloodboil","近伤 +15%，物抗 +5%，忽略临时伤势。"],edict=["古帝铁壁敕令","edict","护甲伤害 +15%，免疫位移。"],
    hooked=["掠骑拖斩","boar_crash","近战防御 −8。"],mud=["腐泥飞溅","mud","近战防御 −8。"],
    trophy=["挂颅立威","trophy","近战技能 +8，决心 +10，物理抗性 +5%。"],mushroom=["狂战赤菇","red_eye","近伤 +20%，近战防御 −15。"],
    imperial_silence=["黑石缄默","silence","古帝祭司本回合无法施放恐怖或瘴气。"],
    shaken=["军魂动摇","shaken","主动值 −15，近战防御 −5。"],ambush=["措手不及","ambush","主动值 −25。"],
    red_eye=["红眼错乱","red_eye","孢雾侵入眼鼻，失控挥砍。"]
};
F.frontStatus <- function(a,key,turns)
{
    local sk=a.getSkills().getSkillByID("effects.fh_"+key);
    if (sk!=null && !::MSU.isNull(sk) && !sk.isGarbage()) {sk.m.Until=::Time.getRound()+turns;sk.m.Spent=false;return sk;}
    sk=::new("scripts/skills/effects/fh_frontier_status").configure(key,turns);
    a.getSkills().add(sk);
    return sk;
};
// Store transient terrain in the native tile property map. A Squirrel
// instance slot is not visible to Properties.has() or Properties.get().
F.mudUntil <- function(tile)
{
    if (tile==null) return 0;
    local p=tile.Properties;
    if (p.has("FH_MudUntil")) return p.get("FH_MudUntil");
    return "FH_MudUntil" in p?p.FH_MudUntil:0;
};
F.frontLive <- @(a) a!=null && !::MSU.isNull(a) && a.isAlive() && !a.isDying() && a.isPlacedOnMap();
F.adjacent <- @(a,b) F.frontLive(a) && F.frontLive(b) && a.getTile().getDistanceTo(b.getTile())==1;
F.openFlesh <- @(t) t.getSkills().hasSkill("effects.bleeding") || t.getArmor(::Const.BodyPart.Body)<=0;
F.exposed <- @(t) t.getSkills().hasSkill("effects.staggered") || t.getCurrentProperties().IsStunned;
F.isWolf <- function(a)
{
    local st=M.getState(a);
    return st!=null && st.Riding && st.Mount.ID=="tamed_direwolf" || a.ClassName.find("direwolf")!=null;
};
F.packAttack <- function(a,t)
{
    if (!this.adjacent(a,t)) return false;
    local tile=t.getTile();
    for (local j=0;j<6;++j) if (tile.hasNextTile(j))
    {
        local x=tile.getNextTile(j);
        if (!x.IsOccupiedByActor) continue;
        local u=x.getEntity();
        if (a.getID()!=u.getID() && u.isAlliedWith(a) && (this.isWolf(u) || u.getSkills().hasSkill("racial.barbarian_pack"))) return true;
    }
    return false;
};
F.nearbyActors <- function(a,r,friends)
{
    local set=[];
    if (!this.frontLive(a)) return set;
    foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
    {
        if (!this.frontLive(u) || (u.getID()==a.getID() || u.isAlliedWith(a))!=friends || a.getTile().getDistanceTo(u.getTile())>r) continue;
        set.push(u);
    }
    set.sort(@(x,y) x.getID()<=>y.getID());
    return set;
};
F.nearRace <- function(a,race,range)
{
    foreach (u in this.nearbyActors(a,range,true))
        if (u.getSkills().hasSkill("racial."+race) && !u.getFlags().has("FH_Defector")) return u;
    return null;
};
F.repairHide <- function(a,n)
{
    local b=a.getBaseProperties();
    foreach (part in [::Const.BodyPart.Body,::Const.BodyPart.Head]) b.Armor[part]=::Math.min(b.ArmorMax[part],b.Armor[part]+n);
    a.getSkills().update();
    this.paintBeast(a);
    a.setDirty(true);
};
F.frontCallTargets <- function(a,key)
{
    local radius=key=="pale_conqueror_imperial_edict"?4:key=="fh_skald_song" || key=="pale_fh_khan_warcry" || key=="fh_wolf_howl"?2:3;
    local out=[];
    foreach (u in this.nearbyActors(a,radius,true))
    {
        local id=u.ClassName,f=u.getFlags(),st=M.getState(u);
        if (key=="fh_wolf_howl") {if (!this.isWolf(u)) continue;}
        else if (key=="pale_conqueror_imperial_edict")
        {
            local shield=u.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
            if (!S.isUndeadTarget(u) || id.find("skeleton")==null || shield==null || !shield.isItemType(::Const.Items.ItemType.Shield)) continue;
        }
        else if (key=="fh_wyvern_howl")
        {
            if (id.find("wyvern")==null && id.find("unhold")==null && (st==null || !st.Riding || st.Mount.ID.find("wyvern")==null)) continue;
        }
        else if (key=="fh_skald_song" || key=="pale_fh_khan_warcry")
        {
            if (id.find("barbarian")==null && f.get("barbarian")!=true && f.get("FH_Kind")!="barbarian" && u!=a) continue;
        }
        else if (id.find("orc_")==null && !f.has("orc")) continue;
        out.push(u);
    }
    return out;
};
F.frontCall <- function(a,key)
{
    local count=0;
    if (key=="pale_conqueror_imperial_edict")
    {
        local mounted=M.isMounted(a);
        this.frontFX(a.getTile(),"rune",mounted?1.10:0.86,0,mounted?13:6);
        this.frontFX(a.getTile(),"edict_ring",mounted?1.26:1.02);
    }
    foreach (u in this.frontCallTargets(a,key))
    {
        local c=u.getSkills();
        switch(key)
        {
            case "fh_skald_song":
                if (!c.hasSkill("effects.fh_song")) u.setFatigue(::Math.max(0,u.getFatigue()-6));
                this.frontStatus(u,"song",1);break;
            case "fh_wolf_howl": this.frontStatus(u,"howl",2);break;
            case "pale_fh_khan_warcry":
                this.frontStatus(u,"warcry",2);
                if (u==a) this.frontStatus(u,"adrenaline",2);
                else if (count<2 && this.adjacent(a,u) && (u.ClassName=="barbarian_chosen" || u.ClassName=="barbarian_champion"))
                {this.frontStatus(u,"adrenaline",2);++count;}
                break;
            case "fh_blood_roar": this.frontStatus(u,"blood_roar",2);break;
            case "fh_wyvern_howl": this.frontStatus(u,"wyvern_howl",2);break;
            case "fh_scar_roar": this.frontStatus(u,"boiling_blood",2);break;
            case "pale_conqueror_imperial_edict":
                if (!c.hasSkill("effects.shieldwall")) c.add(::new("scripts/skills/effects/shieldwall_effect"));
                this.frontStatus(u,"edict",2);break;
        }
    }
    if (key=="fh_skald_song") this.frontStatus(a,"skald_axe",9999);
    if (key=="fh_scar_roar") a.getFlags().set("FH_CrushReady",true);
    return true;
};
// Evaluate only units the acting side can see. A footprint may contain additional
// actors at execution time, but their presence must not influence the choice.
F.CallEffects <- {
    fh_skald_song="song", fh_wolf_howl="howl", pale_fh_khan_warcry="warcry",
    fh_blood_roar="blood_roar", fh_wyvern_howl="wyvern_howl", fh_scar_roar="boiling_blood",
    pale_conqueror_imperial_edict="edict"
};
F.callValue <- function(a,key,foes,apLeft)
{
    local count=0, value=0.0, urgent=0, extra=0;
    foreach (u in this.frontCallTargets(a,key))
    {
        if (u.getCurrentProperties().IsStunned || u.getMoraleState()==::Const.MoraleState.Fleeing
            || u.getSkills().hasSkill("effects.fh_"+this.CallEffects[key])) continue;
        local d=99, threat=false;
        foreach (f in foes)
        {
            if (!f.Danger) continue;
            local dist=u.getTile().getDistanceTo(f.Tile);
            d=::Math.min(d,dist);
            if (f.Ready && (dist<=2 || f.Mounted && dist<=5 || f.Back && dist<=6)) threat=true;
        }
        local self=u.getID()==a.getID(), ready=self ? apLeft>=4 : !u.isTurnDone();
        if (d>5 && !threat) continue;
        local gain=12+(ready?12:0)+(d<=2?19:0);
        if (key=="pale_conqueror_imperial_edict")
        {
            if (threat && !u.getSkills().hasSkill("effects.shieldwall")) { gain+=35; ++urgent; }
        }
        else if (key=="fh_skald_song")
        {
            if (u.getFatigue()>=6) gain+=14;
            if (self && u.getSkills().hasSkill("effects.fh_skald_axe")) gain-=15;
            if (!ready && u.getFatigue()<6) continue;
        }
        else if (key=="pale_fh_khan_warcry")
        {
            if ((self || (extra<2 && this.adjacent(a,u) && (u.ClassName=="barbarian_chosen" || u.ClassName=="barbarian_champion")))
                && !u.getSkills().hasSkill("effects.adrenaline") && !u.getSkills().hasSkill("effects.fh_adrenaline"))
            {
                if (!self) ++extra;
                gain+=28;
            }
        }
        else if (key=="fh_blood_roar" && d<=2) gain+=14;
        else if (key=="fh_wyvern_howl" && ready && d<=4) gain+=15;
        else if (key=="fh_scar_roar" && self && d<=1 && !a.getFlags().has("FH_CrushReady"))
        {
            local crush=a.getSkills().getSkillByID("actives.fh_skull_crush");
            if (crush!=null && crush.isUsable() && apLeft>=crush.getActionPointCost()
                && a.getFatigueMax()-a.getFatigue()>=crush.getFatigueCost()+18) { gain+=85; ++urgent; }
        }
        if (gain>0) { value+=gain; ++count; }
    }
    if (count==0 || !urgent && count==1 && value<58) return 0;
    // Avoid using the last attack for an order that will only help next round.
    if (a.isEngagedInMelee() && apLeft<4 && !urgent && count<4) return 0;
    return 115+::Math.minf(170.0,value)+(urgent>0?42:0);
};

F.supportValue <- function(a,t,foes)
{
    if (t.getID()==a.getID() || t.getHitpoints()<=36 || t.getHitpointsPct()<0.28 ||
        t.getCurrentProperties().IsStunned || t.getMoraleState()==::Const.MoraleState.Fleeing ||
        t.getSkills().hasSkill("effects.fh_boiling_blood")) return 0;
    local best=0;
    foreach (f in foes)
    {
        if (!f.Danger || f.Air!=S.Flight.isAirborne(t)) continue;
        local dist=t.getTile().getDistanceTo(f.Tile);
        if (dist>3 && (!M.isMounted(t) || dist>5)) continue;
        best=::Math.max(best,(dist<=1?46:dist==2?25:10)+(f.Ready?12:0));
    }
    if (!best) return 0;
    return 96+best+(t.isTurnDone()?0:26)+(t.m.IsMiniboss?28:0)
        +(t.getSkills().hasSkill("racial.orc_ironscar_berserk")?21:0);
};

F.frontierHitValue <- function(a,sk,key,f)
{
    local t=f.Actor, current=t.getCurrentProperties(), hp=t.getHitpoints(), body=t.getArmor(::Const.BodyPart.Body);
    local spell=key=="orc_scar_bone_shard", hit=1.0, raw=0.0, value=0.0;
    if (spell)
    {
        raw=23.0;
        if (::Elemental.enabled())
        {
            local sheet=::Elemental.sheet(t);
            if (sheet.Immune[7]) return 0.0;
            raw*=(100-::Elemental.percent(sheet,7))*0.01;
        }
        value=::Math.minf(raw,hp)+(!current.IsImmuneToBleeding?7:0);
    }
    else
    {
        local source=key=="fh_eagle_dive"?this.diveWeapon(a):sk;
        if (source==null) return 0.0;
        local blow=M.AI.getBlow(a,source,t);
        hit=::Math.minf(1.0,::Math.maxf(0.0,blow.Hit));
        raw=blow.Raw;
        value=blow.Damage;
        if (key=="orc_flayer_rend")
        {
            value*=1.85; raw*=1.75;
            if (this.openFlesh(t)) value+=12;
        }
        if (key=="rock_unhold_shoulder_ram" && !current.IsImmuneToStun && !current.IsStunned)
            value+=f.Ready?34:17;
        if (key=="orc_ironscar_slam" && !t.getSkills().hasSkill("effects.fh_fracture")) value+=17;
        if (key=="orc_reaver_hook_slash" && !t.getSkills().hasSkill("effects.fh_hooked")) value+=12;
        if (key=="fh_skull_crush" && (a.getFlags().get("FH_CrushReady")==true || t.getSkills().hasSkill("effects.bleeding"))) value+=18;
        if (key=="fh_ancestor_chop" || key=="orc_ironscar_slam" || key=="rock_unhold_smash")
            value+=::Math.minf(19.0,body*0.11);
        if (key=="mammoth_wild_sweep" || key=="pale_mount_mammoth_sweep" || key=="rock_unhold_shoulder_ram")
        {
            local shield=::Elemental.equipped(t,::Const.ItemSlot.Offhand);
            if (shield!=null && shield.isItemType(::Const.Items.ItemType.Shield))
                value+=shield.getCondition()<=25?28:12;
        }
        if (key=="mammoth_stomp" || key=="rock_unhold_quake" || key=="orc_scar_pounce")
            if (!this.exposed(t)) value+=f.Ready?13:6;
        if (key=="bog_unhold_mire_slam" && ::PaleSovereign.FH.mudUntil(f.Tile)<=::Time.getRound()) value+=12;
        if (key=="fh_eagle_dive" && ::Elemental.enabled() && ::Elemental.once(a,"eagle",false)) value+=6;
    }
    local kill=::Math.maxf(0.0,::Math.minf(1.0,(raw/::Math.max(1,hp)-0.72)*1.85));
    local priority=(f.Ready?18:0)+(f.Back?23:0)+(f.Mounted?10:0);
    if (t.m.IsMiniboss || t.getSkills().hasSkill("actives.bgp_necro_raise")) priority+=18;
    if (t.getSkills().hasSkill("effects.pale_guard_shield")) { kill=0; value=10; }
    local focus=::Math.minf(30.0,32.0*value/::Math.maxf(1.0,hp+body*0.25));
    return hit*(value*1.25+priority+focus+kill*(f.Ready?100:70))*
        (t.getMoraleState()==::Const.MoraleState.Fleeing?0.38:1.0);
};

F.frontierAI <- function(a,foes)
{
    local best=this.mammothAdrenaline(a,foes), known={}, here=a.getTile(), skills=a.getSkills();
    foreach (f in foes) known[f.Actor.getID()] <- f;
    local ap=a.getActionPoints(), fatigue=a.getFatigueMax()-a.getFatigue();
    foreach (key,def in this.Actions)
    {
        local sk=skills.getSkillByID("actives."+key);
        if (sk==null || ::MSU.isNull(sk) || sk.isGarbage() || sk.isHidden() || !sk.isAffordable() || !sk.isUsable()) continue;
        local mode=def[6], targets=[], seen={};
        local left=ap-sk.getActionPointCost()-a.getCurrentProperties().AdditionalActionPointCost;
        if (mode=="pulse" || mode=="call" || mode=="wake") targets.push(a);
        else if (mode=="bless") targets=this.nearbyActors(a,def[5],true);
        else foreach (entry in foes) if (entry.Dist>=def[4] && entry.Dist<=def[5]) targets.push(entry.Actor);
        foreach (t in targets)
        {
            if (!this.frontLive(t) || !sk.onVerifyTarget(here,t.getTile()) || t!=a && !sk.isUsableOn(t.getTile())) continue;
            local score=0.0, count=0, pos=t.getTile();
            if (mode=="call") score=this.callValue(a,key,foes,left);
            else if (mode=="wake")
            {
                local guards=this.guardPlan(a);
                if (guards==null) continue;
                local missing=a.getHitpointsMax()-a.getHitpoints();
                foreach (part in [::Const.BodyPart.Head,::Const.BodyPart.Body])
                    missing+=::Math.min(40,a.getArmorMax(part)-a.getArmor(part));
                if (!guards.len() && missing==0) continue;
                score=guards.len()?350:106+::Math.min(125,missing);
            }
            else if (mode=="bless") score=this.supportValue(a,t,foes);
            else
            {
                local area=mode=="pulse" || mode=="arc" || mode=="line";
                local victims=area?this.frontArc(a,pos,mode):[t];
                local total=0.0, most=0.0;
                foreach (victim in victims)
                {
                    if (!this.frontLive(victim) || !(victim.getID() in known)) continue;
                    local id=victim.getID();
                    if (!(id in seen)) seen[id] <- this.frontierHitValue(a,sk,key,known[id]);
                    if (seen[id]<=0.0) continue;
                    ++count; total+=seen[id]; most=::Math.maxf(most,seen[id]);
                }
                if (!count) continue;
                score=100+most+0.82*(total-most)+23*(count-1);
                if (mode=="rush")
                {
                    local landing=this.rushLanding(a,pos,key);
                    if (landing==null || !M.AI.isTileVisibleForAI(a,landing)) continue;
                    if (landing.ID!=here.ID)
                    {
                        if (M.AI.hasNegativeTile(null,landing,a)) continue;
                        local threats=0, braced=false;
                        foreach (e in foes) if (e.Danger && !e.Air && e.Tile.getDistanceTo(landing)<=1)
                        {
                            ++threats;
                            if (e.Actor.getSkills().hasSkill("effects.spearwall")) braced=true;
                        }
                        if (braced) continue;
                        score+=32-::Math.max(0,threats-1)*(a.getHitpointsPct()<0.55?47:21);
                    }
                    if (key=="mammoth_wild_charge")
                    {
                        local line=this.mammothLine(a,t,landing,true);
                        if (line.Other!=null && line.Other.isAlliedWith(a)) continue;
                        if (line.Mode=="wall" || line.Mode=="actor") score+=54+line.Left*9;
                        score+=line.Fall*14;
                    }
                }
                // Stagger first, then sweep. Reversing this order pushes victims out of reach.
                if (key=="mammoth_stomp" && left>=4 && fatigue>=40 && count>=2)
                {
                    local sweep=skills.getSkillByID("actives.mammoth_wild_sweep");
                    if (sweep!=null && sweep.isUsable() && sweep.isAffordable()) score+=82;
                }
                if (key=="rock_unhold_smash" && left>=4 && fatigue>=32) score+=38;
                if (key=="rock_unhold_quake" && count<2 && ap>=8) score-=40;
                if (key=="orc_scar_bone_shard" && left>=4 && fatigue>=34) score+=18;
            }
            if (score<=0 || best!=null && (score<best.Score || score==best.Score && pos.ID>=best.Target.ID)) continue;
            best={Score=score*1.0,Skill=sk,Target=pos,TargetID=t.getID(),Hits=count};
        }
    }
    return best;
};

// Do not spend a full turn running into an untouched melee line. Waiting
// once lets a heavy hitter use its first attack before the next round.
F.heavyWait <- function(a,enemies,failed)
{
    if (a.ClassName!="orc_skullsplitter_boss" && a.ClassName!="orc_ironscar_ravager" && a.ClassName!="barbarian_firstborn") return null;
    local ai=M.AI, key="wait:fh_heavy", origin=a.getTile();
    if (ai.isPlayerAlliedFaction(a) || M.isMounted(a) || a.getActionPoints()<6 || a.isWaitActionSpent()
        || a.isEngagedInMelee() || a.getCurrentProperties().IsRooted || a.getMoraleState()<::Const.MoraleState.Steady
        || failed!=null && key in failed || ai.hasNegativeTile(null,origin,a) || ::Tactical.Entities.isEnemyRetreating()
        || !::Tactical.TurnSequenceBar.canEntityWait(a)) return null;
    local nearest=99, incoming=0;
    foreach (foe in enemies)
    {
        if (!ai.isEntityValid(foe) || !foe.isAttackable() || foe.isAlliedWith(a)
            || !ai.isTileVisibleForAI(a,foe.getTile()) || foe.getMoraleState()==::Const.MoraleState.Fleeing) continue;
        local distance=origin.getDistanceTo(foe.getTile());
        nearest=::Math.min(nearest,distance);
        if (distance<=3) return null;
        if (foe.isTurnDone() || foe.getCurrentProperties().IsStunned || foe.getActionPoints()<4) continue;
        if (distance<=8 && (S.Flight.isAirborne(foe) || ai.isHighValueBackliner(foe))) return null;
        if (distance<=6 && !foe.getCurrentProperties().IsRooted && !foe.isEngagedInMelee()) ++incoming;
    }
    if (!incoming || nearest>6 || (incoming<2 && this.nearbyActors(a,2,true).len()<2)) return null;
    local attack=ai.previewSwing(a);
    if (attack==null || attack.isHidden() || !attack.isAffordable() || !attack.isUsable()) return null;
    local steps=::Math.max(0,nearest-attack.getMaxRange());
    local discount=a.getSkills().hasSkill("perk.rf_vigorous_assault")?steps/2:0;
    if (steps*2+attack.getActionPointCost()-discount<=a.getActionPoints()) return null;
    return {Mode="wait",Key=key,Skill=null,SkillID="wait_fh_heavy",Target=null,TargetID=-1,
        TargetTile=origin,StepTile=null,LandingTile=null,Plan=null,Score=182.0+::Math.min(3,incoming)*14,
        Priority="normal",PaidAP=0};
};

// Mounted reavers can finish a two- or three-tile approach at longaxe range.
// Reserve the attack itself, including the actual Reforged movement discount.
F.reaverLane <- function(a,sk,t,pos,tiles,ap)
{
    if (!this.frontLive(t) || !M.isMounted(a) || a.isAlliedWith(t) || S.Flight.isAirborne(t)
        || !M.AI.isTileVisibleForAI(a,t.getTile()) || !M.AI.isTileVisibleForAI(a,pos)
        || !t.isAttackable() || t.getMoraleState()==::Const.MoraleState.Fleeing || !pos.IsEmpty
        || pos.hasZoneOfControlOtherThan(a.getAlliedFactions()) || pos.getDistanceTo(t.getTile())!=2
        || ::Math.abs(pos.Level-t.getTile().Level)>1 || M.AI.hasNegativeTile(null,pos,a)) return false;
    local race=a.getSkills().getSkillByID("racial.orc_feral_reaver");
    if (race==null || race.m.Steps+tiles<2 || sk==null || ::MSU.isNull(sk) || sk.isGarbage()
        || sk.m.Until>::Time.getRound() || sk.isHidden() || sk.getItem()==null
        || a.getSkills().hasSkill("effects.disarmed") || a.getFatigueMax()-a.getFatigue()<sk.getFatigueCost()) return false;
    local cost=sk.getActionPointCost();
    if (tiles>=2 && a.getSkills().hasSkill("perk.rf_vigorous_assault")) cost=::Math.min(cost,sk.m.Def[1]-1);
    return ap+cost+a.getCurrentProperties().AdditionalActionPointCost<=a.getActionPoints() && sk.onVerifyTarget(pos,t.getTile());
};

F.reaverStep <- function(behavior,a,enemies,failed)
{
    local ai=M.AI, here=a.getTile(), skills=a.getSkills();
    if (ai.isPlayerAlliedFaction(a) || !M.isMounted(a) || a.isEngagedInMelee() || a.getCurrentProperties().IsRooted
        || a.getActionPoints()<5 || enemies.len()==0) return null;
    local sk=skills.getSkillByID("actives.orc_reaver_hook_slash");
    if (sk==null || sk.isGarbage() || sk.m.Until>::Time.getRound() || sk.isHidden() || sk.getItem()==null
        || a.getFatigueMax()-a.getFatigue()<sk.getFatigueCost()) return null;
    local candidates=[];
    foreach (t in enemies)
    {
        if (!ai.isEntityValid(t) || !ai.isTileVisibleForAI(a,t.getTile()) || S.Flight.isAirborne(t)
            || t.isAlliedWith(a) || !t.isAttackable() || t.getMoraleState()==::Const.MoraleState.Fleeing) continue;
        local dist=here.getDistanceTo(t.getTile());
        if (dist<=2) return null;
        if (dist<=5) candidates.push(t);
    }
    if (!candidates.len()) return null;
    local best=null, allies=ai.collectAllies(a);
    foreach (step in ai.collectReachable(behavior,a,3,here,a.getActionPoints()-3,M.getMountFatigueAvailable(a)))
    {
        local pos=step.Tile, key="move_only:fh_reaver:"+pos.ID;
        if (failed!=null && key in failed || here.getDistanceTo(pos)<2) continue;
        foreach (t in candidates)
        {
            if (!this.reaverLane(a,sk,t,pos,step.Depth,step.AP)) continue;
            local threat=0, friends=0;
            foreach(e in enemies)
            {
                if (!ai.isEntityValid(e) || !ai.isTileVisibleForAI(a,e.getTile()) || S.Flight.isAirborne(e)
                    || e.getCurrentProperties().IsStunned || e.getMoraleState()==::Const.MoraleState.Fleeing) continue;
                if (pos.getDistanceTo(e.getTile())<=2) threat+=e.isTurnDone()?1:2;
            }
            foreach (u in allies) if (u.getTile().getDistanceTo(pos)<=2 && !S.Flight.isAirborne(u)) ++friends;
            if (threat>=5 && friends==0) continue;
            local worth=181+::Math.min(2,friends)*14-threat*12-step.AP*4+(pos.Level-here.Level)*8
                +(ai.isHighValueBackliner(t)?32:0)+(t.getHitpoints()<=50?36:0)
                +(t.getTile().getZoneOfControlCountOtherThan(t.getAlliedFactions())>0?25:0);
            if (best!=null && best.Score>=worth) continue;
            best={Mode="move_only",Key=key,Skill=sk,SkillID="move_fh_reaver",Target=t,TargetID=t.getID(),
                TargetTile=t.getTile(),StepTile=pos,LandingTile=pos,Plan=null,Score=worth*1.0,Priority="normal",PaidAP=step.AP};
        }
    }
    return best;
};

// The chanter inherits a young orc's melee agent. Move just far enough for
// the curse, or fall behind the front line when both spells have been spent.
F.chanterStep <- function(behavior,a,enemies,failed)
{
    local ai=M.AI;
    if (ai.isPlayerAlliedFaction(a) || a.isEngagedInMelee() || a.getCurrentProperties().IsRooted
        || a.getActionPoints()<2 || enemies.len()==0) return null;
    local here=a.getTile(), skills=a.getSkills(), spell=skills.getSkillByID("actives.orc_scar_bone_shard");
    if (spell==null || spell.isGarbage()) return null;
    local canCast=spell.isUsable() && spell.isAffordable(), reserve=canCast?spell.getActionPointCost()+a.getCurrentProperties().AdditionalActionPointCost:0;
    local ap=a.getActionPoints()-reserve, fatigue=a.getFatigueMax()-a.getFatigue()-(canCast?spell.getFatigueCost():0);
    if (ap<2 || fatigue<0) return null;
    local guards=ai.collectAllies(a), sight=[];
    foreach (e in enemies)
    {
        if (!ai.isEntityValid(e) || !e.isAttackable() || !ai.isTileVisibleForAI(a,e.getTile())
            || e.isAlliedWith(a) || e.getMoraleState()==::Const.MoraleState.Fleeing) continue;
        if (canCast && spell.isUsableOn(e.getTile())) return null;
        sight.push(e);
    }
    if (!sight.len()) return null;
    local value=function(tile)
    {
        local cover=0, worst=0, nearest=99, best=0;
        foreach (e in sight)
        {
            local d=tile.getDistanceTo(e.getTile());
            nearest=::Math.min(nearest,d);
            if (!S.Flight.isAirborne(e) && !e.getCurrentProperties().IsStunned && d<=3)
                worst+=(4-d)*(e.isTurnDone()?9:17);
            if (canCast && d>=spell.getMinRange() && d<=spell.getMaxRange() && spell.onVerifyTarget(tile,e.getTile()))
                best=::Math.max(best,85+(e.getHitpoints()<=22?36:0)+(ai.isHighValueBackliner(e)?15:0));
        }
        foreach (ally in guards)
        {
            if (S.Flight.isAirborne(ally) || ally.getMoraleState()==::Const.MoraleState.Fleeing || ally.isArmedWithRangedWeapon()
                || ally.getTile().getDistanceTo(tile)>2) continue;
            foreach (e in sight) if (ally.getTile().getDistanceTo(e.getTile())<tile.getDistanceTo(e.getTile()))
            {
                ++cover;
                break;
            }
            if (cover>=2) break;
        }
        return best+cover*14-worst-::Math.max(0,nearest-4)*20+tile.Level*4;
    };
    local start=value(here), best=null, gain=6;
    foreach (step in ai.collectReachable(behavior,a,2,here,ap,fatigue))
    {
        local pos=step.Tile, key="move_only:fh_chanter:"+pos.ID;
        if (failed!=null && key in failed || !ai.isTileVisibleForAI(a,pos) || ai.hasNegativeTile(behavior,pos,a)
            || pos.hasZoneOfControlOtherThan(a.getAlliedFactions())) continue;
        local score=value(pos)-start-step.AP*3;
        if (score<=gain) continue;
        gain=score;
        best={Mode="move_only",Key=key,Skill=null,SkillID="move_fh_chanter",Target=null,TargetID=-1,
              TargetTile=pos,StepTile=pos,LandingTile=pos,Plan=null,Score=137.0+score,Priority="normal",PaidAP=step.AP};
    }
    return best;
};

// Reach a launch hex without spending the AP or fatigue needed for the actual attack.
// The shared navigation behavior re-evaluates after arrival, so a moved target is never attacked blindly.
F.rushStep <- function(behavior,a,enemies,failed)
{
    if (M.isMounted(a) || a.isEngagedInMelee() || a.getCurrentProperties().IsRooted || a.getActionPoints()<6) return null;
    local sk=null, skills=a.getSkills();
    foreach (name in ["mammoth_wild_charge","rock_unhold_shoulder_ram","orc_scar_pounce"])
    {
        sk=skills.getSkillByID("actives."+name);
        if (sk!=null) break;
    }
    if (sk==null || sk.isHidden() || !sk.isUsable() || !sk.isAffordable()) return null;
    local here=a.getTile(), key=sk.m.Key, maxRange=sk.getMaxRange(), candidates=[];
    local reserve=sk.getActionPointCost()+a.getCurrentProperties().AdditionalActionPointCost;
    local room=a.getFatigueMax()-a.getFatigue()-sk.getFatigueCost();
    if (reserve>=a.getActionPoints() || room<0) return null;
    foreach (t in enemies)
    {
        if (!M.AI.isEntityValid(t) || t.isAlliedWith(a) || !t.isAttackable() || S.Flight.isAirborne(t)
            || !M.AI.isTileVisibleForAI(a,t.getTile())) continue;
        local dist=here.getDistanceTo(t.getTile());
        if (dist<=1) return null;
        if (dist<=maxRange && sk.isUsableOn(t.getTile()) && this.rushLanding(a,t.getTile(),key)!=null) return null;
        if (dist<=maxRange+2 && t.getMoraleState()!=::Const.MoraleState.Fleeing) candidates.push(t);
    }
    if (!candidates.len()) return null;
    local best=null, options=M.AI.collectReachable(behavior,a,2,here,a.getActionPoints()-reserve,room);
    foreach (step in options)
    {
        local pos=step.Tile, k="move_only:fh_rush:"+pos.ID;
        if (failed!=null && k in failed || !M.AI.isTileVisibleForAI(a,pos)) continue;
        foreach (t in candidates)
        {
            local target=t.getTile(), d=pos.getDistanceTo(target);
            if (d<2 || d>maxRange || d>=here.getDistanceTo(target) || ::Math.abs(target.Level-pos.Level)>sk.m.MaxLevelDifference) continue;
            local end=this.rushLanding(a,target,key,pos);
            if (end==null || !M.AI.isTileVisibleForAI(a,end) || M.AI.hasNegativeTile(behavior,end,a)) continue;
            local pressure=0, safe=true;
            foreach (e in enemies)
            {
                if (!this.frontLive(e) || end.getDistanceTo(e.getTile())!=1 || !M.AI.isTileVisibleForAI(a,e.getTile())
                    || S.Flight.isAirborne(e) || e.getCurrentProperties().IsStunned) continue;
                if (e.getSkills().hasSkill("effects.spearwall")) safe=false;
                ++pressure;
            }
            if (!safe || pressure>=3 && (key=="orc_scar_pounce" || a.getHitpointsPct()<0.5)) continue;
            local score=187+pos.Level*3-step.AP*6-12*pressure+(M.AI.isHighValueBackliner(t)?49:0)
                +(t.isTurnDone()?0:14)+(t.getHitpoints()<45?31:0);
            if (key=="mammoth_wild_charge")
            {
                local line=this.mammothLine(a,t,end,true);
                if (line.Other!=null && line.Other.isAlliedWith(a)) continue;
                if (line.Mode=="wall" || line.Mode=="actor") score+=50;
            }
            if (best!=null && best.Score>=score) continue;
            best={Mode="move_only",Key=k,Skill=sk,SkillID="move_frontier_rush",Target=t,TargetID=t.getID(),
                  TargetTile=target,StepTile=pos,LandingTile=end,Plan=null,Score=score*1.0,Priority="normal",PaidAP=step.AP};
        }
    }
    return best;
};

F.diveWeapon <- function(a)
{
    local st=M.getState(a), weapon=::Elemental.equipped(a,::Const.ItemSlot.Mainhand);
    if (st==null || !st.Riding || st.Mount.ID!="frost_eagle_mount" || !S.Flight.isAirborne(a) || weapon==null
        || !weapon.isWeaponType(::Const.Items.WeaponType.Throwing) || weapon.getAmmo()<=0) return null;
    foreach (sk in a.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
    {
        if (sk.getID()=="actives.fh_eagle_dive" || !sk.isAttack() || !sk.isRanged() || !sk.m.IsWeaponSkill) continue;
        if (sk.getItem()!=null && ::MSU.isEqual(sk.getItem(),weapon) && sk.isUsable() && sk.isAffordable()) return sk;
    }
    return null;
};
F.frontArc <- function(a,tile,mode)
{
    local here=a.getTile(), list=[], forward=mode=="pulse"?0:here.getDirectionTo(tile);
    if (mode=="line" && here.getDistanceTo(tile)>1)
    {
        list.push(tile.getEntity());
        if (here.hasNextTile(forward))
        {
            local middle=here.getNextTile(forward);
            if (middle.IsOccupiedByActor && !middle.getEntity().isAlliedWith(a)) list.push(middle.getEntity());
        }
        return list;
    }
    for (local i=mode=="pulse"?0:-1;i<(mode=="pulse"?6:2);++i)
    {
        local dir=(forward+i+6)%6;
        if (!here.hasNextTile(dir)) continue;
        local t=here.getNextTile(dir);
        if (!t.IsOccupiedByActor || ::Math.abs(here.Level-t.Level)>1) continue;
        local u=t.getEntity();
        if (!u.isAlliedWith(a) && this.frontLive(u) && !S.Flight.isAirborne(u)) list.push(u);
    }
    return list;
};
F.frontRaw <- function(a,t,sk,amount)
{
    if (!this.frontLive(t)) return;
    local h=clone ::Const.Tactical.HitInfo;
    h.DamageRegular=amount;h.DamageDirect=1.0;h.DamageArmor=0;h.DamageFatigue=0;
    h.BodyPart=::Const.BodyPart.Body;h.BodyDamageMult=1.0;h.Tile=t.getTile();
    h.PaleNonPhysical <- true; h.PaleMountPhysical <- false;
    t.onDamageReceived(a,sk,h);
};
F.rushLanding <- function(a,target,key,from=null)
{
    if (from==null) from=a.getTile();
    local jump=key=="orc_scar_pounce", d=from.getDistanceTo(target);
    if (d==1) return from;
    if (a.getCurrentProperties().IsRooted || a.isEngagedInMelee()) return null;
    for (local i=0;i<6;++i) if (target.hasNextTile(i))
    {
        local stop=target.getNextTile(i);
        if (stop.getDistanceTo(from)!=(jump?2:d-1) || !this.openTile(stop) || ::Math.abs(stop.Level-target.Level)>1) continue;
        if (jump && ::Math.abs(stop.Level-from.Level)<=1) return stop;
        if (jump) continue;
        local t=from, dir=(i+3)%6;
        for (local n=1;n<d;++n)
        {
            if (!t.hasNextTile(dir)) break;
            local next=t.getNextTile(dir);
            if (!this.openTile(next) || ::Math.abs(t.Level-next.Level)>1) break;
            t=next;
        }
        if (t.ID==stop.ID) return stop;
    }
    return null;
};
F.frontRush <- function(a,sk,tile)
{
    local landing=this.rushLanding(a,tile,sk.m.Key), victim=tile.getEntity();
    if (landing==null) return false;
    if (landing.ID==a.getTile().ID) { sk.attackEntity(a,victim);return true; }
    ::Tactical.getNavigator().teleport(a,landing,function(x,data)
    {
        if (F.adjacent(x,victim) && !x.isAlliedWith(victim)) sk.attackEntity(x,victim);
    },null,false,2.5);
    return true;
};
F.frontHit <- function(a,sk,t,part,hp,wear)
{
    local key=sk.m.Key, shield=::Elemental.equipped(t,::Const.ItemSlot.Offhand);
    if (shield!=null && !shield.isItemType(::Const.Items.ItemType.Shield)) shield=null;
    local stagger=false, push=0;
    switch(key)
    {
        case "orc_scar_pounce": stagger=this.bodySize(t)<=5;break;
        case "orc_ironscar_slam": stagger=true; if (::Elemental.enabled()) ::Elemental.counter(t,"fh_fracture","武器震裂",0,10);break;
        case "orc_reaver_hook_slash": this.frontStatus(t,"hooked",1);break;
        case "mammoth_stomp": case "rock_unhold_quake": stagger=true;break;
        case "mammoth_wild_charge": this.mammothPush(a,t,sk,null);break;
        case "mammoth_wild_sweep": case "pale_mount_mammoth_sweep":
            if (shield!=null) shield.applyShieldDamage(this.mammothTrait(this.mammothState(a),"siege_tusks")?30:25);
            if (this.bodySize(t)<=5 && !M.hasPhysicalMount(t)) push=1;
            break;
        case "rock_unhold_smash": if (::Elemental.enabled()) ::Elemental.dent(t);push=1;break;
        case "rock_unhold_shoulder_ram":
            if (shield!=null) shield.applyShieldDamage(30);
            else ::Elemental.stripArmor(t,part,30,a);
            if (::Math.rand(1,100)<=50 && !t.getCurrentProperties().IsImmuneToStun) t.getSkills().add(::new("scripts/skills/effects/stunned_effect"));
            break;
        case "bog_unhold_mire_slam":
            t.getTile().Properties.set("FH_MudUntil",::Time.getRound()+2);
            t.getSkills().update();
            break;
    }
    if (stagger && this.frontLive(t)) t.getSkills().add(::new("scripts/skills/effects/staggered_effect"));
    if (push>0) this.frontPush(a,t,sk);
};
F.frontPush <- function(a,t,sk)
{
    if (!this.frontLive(t) || !this.frontLive(a) || this.bodySize(t)>=9 || S.Flight.isAirborne(t) || t.getCurrentProperties().IsRooted || t.getCurrentProperties().IsImmuneToKnockBackAndGrab) return;
    local here=t.getTile(), dir=a.getTile().getDirectionTo(here);
    if (!here.hasNextTile(dir)) return;
    local next=here.getNextTile(dir);
    if (this.openTile(next) && next.Level<=here.Level+1) M.pushChargeTarget({Target=t,Rider=a,Skill=sk},next);
};
F.intactWeapon <- function(it)
{
    if (it==null || ::MSU.isNull(it) || typeof it=="integer") return false;
    try { if (!it.isItemType(::Const.Items.ItemType.Weapon)) return false; } catch (e) { return false; }
    local maxCond=0.0, cond=0.0;
    try { maxCond=it.getConditionMax(); cond=it.getCondition(); }
    catch (e) { try { maxCond=it.m.ConditionMax; cond=it.m.Condition; } catch (e2) { return true; } }
    return maxCond<=0 || cond>0;
};
F.isOneHandCleaver <- function(it)
{
    if (!this.intactWeapon(it)) return false;
    try
    {
        return it.isItemType(::Const.Items.ItemType.MeleeWeapon)
            && !it.isItemType(::Const.Items.ItemType.TwoHanded)
            && it.isWeaponType(::Const.Items.WeaponType.Cleaver);
    }
    catch (e) { return false; }
};
F.canFlayerRend <- function(a)
{
    if (!this.frontLive(a) || a.isDisarmed()) return false;
    local mh=::Elemental.equipped(a,::Const.ItemSlot.Mainhand);
    local oh=::Elemental.equipped(a,::Const.ItemSlot.Offhand);
    return this.isOneHandCleaver(mh) && this.isOneHandCleaver(oh);
};
F.bbfWeaponAcc <- function(it)
{
    if (it==null || ::MSU.isNull(it) || !("BBFusion" in ::getroottable())) return 0;
    local B=::BBFusion, r=B.field(it,"BBF",null);
    if (r==null || r.Kind!="weapon") return 0;
    local acc="AdditionalAccuracy" in r.Original ? r.Original.AdditionalAccuracy : 0;
    return B.change(acc>0 ? acc : 10, B.value(r.Stats,"ACC"));
};
S.Mod.hook("scripts/skills/actives/fh_frontier_action",function(q)
{
    q.getItem = @(__original) function()
    {
        if (!this.m.IsWeaponSkill) return null;
        local c=this.getContainer();
        if (c==null || ::MSU.isNull(c)) return null;
        local a=c.getActor();
        if (a==null || ::MSU.isNull(a)) return null;
        local slot=(this.m.Key=="orc_flayer_rend" && this.m.Secondary) ? ::Const.ItemSlot.Offhand : ::Const.ItemSlot.Mainhand;
        local it=::Elemental.equipped(a,slot);
        return it==null ? null : ::MSU.asWeakTableRef(it);
    };
    q.isUsable = @(__original) function()
    {
        local c=this.getContainer();
        if (c==null || ::MSU.isNull(c)) return false;
        local a=c.getActor();
        if (a==null || ::MSU.isNull(a)) return false;
        if (this.m.Key=="orc_flayer_rend")
            return this.skill.isUsable() && this.m.Until<=::Time.getRound() && F.canFlayerRend(a);
        if (this.m.IsWeaponSkill)
        {
            if (a.isDisarmed()) return false;
            local mh=::Elemental.equipped(a,::Const.ItemSlot.Mainhand);
            if (!F.intactWeapon(mh)) return false;
        }
        return __original();
    };
    q.onAnySkillUsed = @(__original) function(sk,t,p)
    {
        __original(sk,t,p);
        if (sk!=this || this.m.Key!="orc_flayer_rend") return;
        local c=this.getContainer();
        if (c==null || ::MSU.isNull(c)) return;
        local a=c.getActor();
        local mh=::Elemental.equipped(a,::Const.ItemSlot.Mainhand);
        local oh=::Elemental.equipped(a,::Const.ItemSlot.Offhand);
        if (this.m.Secondary)
        {
            if (oh!=null)
            {
                try { this.m.DirectDamageMult=oh.m.DirectDamageMult; } catch (e) {}
                if (mh!=null)
                {
                    p.DamageRegularMin-=mh.m.RegularDamage;
                    p.DamageRegularMax-=mh.m.RegularDamageMax;
                    if (mh.m.ArmorDamageMult>0) p.DamageArmorMult/=mh.m.ArmorDamageMult;
                    p.DamageDirectAdd-=mh.m.DirectDamageAdd;
                    p.HitChance[::Const.BodyPart.Head]-=mh.m.ChanceToHitHead;
                    local mhReach=0;
                    try { mhReach=mh.m.Reach; } catch (e) {}
                    p.Reach-=mhReach;
                }
                p.DamageRegularMin+=oh.m.RegularDamage;
                p.DamageRegularMax+=oh.m.RegularDamageMax;
                p.DamageArmorMult*=oh.m.ArmorDamageMult;
                p.DamageDirectAdd+=oh.m.DirectDamageAdd;
                p.HitChance[::Const.BodyPart.Head]+=oh.m.ChanceToHitHead;
                local ohReach=0;
                try { ohReach=oh.m.Reach; } catch (e) {}
                p.Reach+=ohReach;
                p.MeleeSkill+=F.bbfWeaponAcc(oh)-F.bbfWeaponAcc(mh);
            }
        }
        else if (mh!=null)
        {
            try { this.m.DirectDamageMult=mh.m.DirectDamageMult; } catch (e) {}
        }
    };
    q.onUse = @(__original) function(a,tile)
    {
        if (this.m.Key!="orc_flayer_rend") return __original(a,tile);
        if (!this.onVerifyTarget(a.getTile(),tile) || !F.canFlayerRend(a)) return false;
        local enemy=tile.getEntity(), ok=false, err=null;
        this.m.Secondary=false;
        try
        {
            this.attackEntity(a,enemy);
            ok=true;
            if (F.adjacent(a,enemy) && F.canFlayerRend(a))
            {
                this.m.Secondary=true;
                this.attackEntity(a,enemy);
            }
        }
        catch (e) { err=e; }
        this.m.Secondary=false;
        if (err!=null) throw err;
        if (ok) this.m.Until=::Time.getRound()+this.m.Def[3];
        return ok;
    };
});
F.ironScars <- function(a)
{
    if (!a.getSkills().hasSkill("racial.orc_scarhide")) return false;
    local body=::Elemental.equipped(a,::Const.ItemSlot.Body);
    if (body==null) return true;
    local f=body.getFlags();
    if (f.has("FH_BaseFatigue")) return f.getAsInt("FH_BaseFatigue")>=-14;
    local weight=body.m.StaminaModifier;
    if ("BBFusion" in ::getroottable())
    {
        local B=::BBFusion, r=B.field(body,"BBF",null);
        if (r!=null && "Original" in r && "StaminaModifier" in r.Original)
            weight=r.Original.StaminaModifier;
        else
        {
            local up=B.upgrade(body);
            if (up!=null)
            {
                local prev=B.field(up,"PreviousStamina",null);
                if (prev!=null) weight=prev;
                else
                {
                    local id=up.getID(), mod=-B.field(up,"StaminaModifier");
                    if (!mod && (id=="armor_upgrade.light_padding_replacement" || id=="armor_upgrade.ph_named_light_padding_replacement"))
                    {
                        local pct=B.field(up,"SpecialModifier",20);
                        if (pct>0 && pct<100) weight=::Math.round(weight.tofloat()*100.0/(100.0-pct)).tointeger();
                    }
                    else weight-=mod;
                }
            }
        }
    }
    return weight>=-14;
};
F.frontierResistance <- function(a,s)
{
    local sk=a.getSkills(), E=::Elemental;
    if (sk.hasSkill("racial.orc_scarhide") && !this.ironScars(a)) E.add(s,"身甲过重",0,-s.Base[0]);
    if (sk.hasSkill("effects.fh_boiling_blood")) E.add(s,"沸血狂咒",0,5);
    if (sk.hasSkill("trait.pale_soul_38")) E.add(s,"征服者之魂",0,10);
    if (sk.hasSkill("effects.fh_trophy")) E.add(s,"挂颅立威",0,5);
    if ("totemBuff" in this && this.totemBuff(a)) E.add(s,"巫骨图腾",1,10);
    if ("frontierPerks" in this) this.frontierPerks(a,s);
};
F.triumph <- function(killer,victim)
{
    if (!this.on("OrcHub") || !this.frontLive(killer) || victim==null || ::MSU.isNull(victim) || killer.getFlags().has("FH_Boss")) return;
    local flags=killer.getFlags(), k=flags.get("FH_Tribe");
    if (!this.isTribe(k) || killer.ClassName.find("orc_")!=0 || killer.ClassName.find("unhold")!=null) return;
    local id=victim.ClassName, f=victim.getFlags();
    if (!(victim.isPlayerControlled() || id.find("knight")!=null || id.find("heavy")!=null || id=="barbarian_champion"
          || M.getEntityMass(victim)>=185 || f.has("FH_Tribe") && f.get("FH_Tribe")!=k && (victim.m.IsMiniboss || id.find("warrior")!=null))) return;
    if (flags.get("FH_TriumphRound")!=::Time.getRound())
    {
        flags.set("FH_TriumphRound",::Time.getRound());
        killer.setHitpoints(::Math.min(killer.getHitpointsMax(),killer.getHitpoints()+::Math.floor(killer.getHitpointsMax()*0.15)));
    }
    killer.setMoraleState(::Const.MoraleState.Confident);
    this.frontStatus(killer,"trophy",9999);
};
