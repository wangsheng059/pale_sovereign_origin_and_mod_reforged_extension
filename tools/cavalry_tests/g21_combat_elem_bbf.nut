// Candidate-only probes. All campaign flags and equipment are confined to disposable worlds.
local mod=::Hooks.register("z_tmp_cavalry_test_g21","1.0.0","Frontier acceptance 21");
if (!("CavTestFastUIRegistered" in ::getroottable()))
{
    ::CavTestFastUIRegistered <- true;
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
}
local planAActive=false;
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.hook("scripts/states/tactical_state",function(q)
{
    q.onUpdate = @(__original) function()
    {
        __original();
        if (planAActive) ::Time.setVirtualSpeed(50.0);
    };
});
mod.queue([">mod_msu",">mod_reforged",">mod_pale_sovereign",">mod_conquest",">mod_stronghold",">mod_elemental_reforged",">bbfusion_framework"],function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest,S=::PaleSovereign,F=S.FH,M=S.Mounts,E=::Elemental,B=::BBFusion;
    local player=::Const.Faction.Player,enemy=::Const.Faction.Enemy;

    local root="scripts/entity/tactical/", weapons="scripts/items/weapons/";
    local normalize=F.normalize;
    F.normalize=function(raw,pale)
    {
        local settings=clone raw;
        foreach(key in F.Switches) settings[key]=true;
        settings.ElementalPhys=true;
        return normalize.call(this,settings,pale);
    };
    local arena=null,actors=[];
    local function actor(x=1,y=1,path="enemies/orc_young",side=null)
    {
        local unit=T.spawnUnit(root+path,side==null?enemy:side,arena.X+x,arena.Y+y);
        if (unit==null) throw "no actor "+path;
        actors.push(unit);
        return unit;
    }
    local function clear()
    {
        foreach (a in actors)
        {
            if (!E.valid(a)) continue;
            if (M.getState(a)!=null) M.detach(a);
            T.despawnUnit(a);
        }
        actors.clear();
    }
    local function values(xs)
    {
        local v="";
        foreach(i,n in xs) v+=(i==0?"":",")+n;
        return v;
    }
    local function emit(kind,id,s)
    {
        local delta=[];
        foreach(i,n in s.Raw) delta.push(n-s.Base[i]);
        T.logPair(kind+"_"+id,{matched=s.Key,innate=values(s.Base),delta=values(delta),final=values(s.Values),cap=s.Cap,fracture=s.Break});
    }
    local function lifecycle(it,path)
    {
        local data=::MSU.Class.SerializationEmulator(::MSU.System.Serialization.SerializationMetaData);
        it.onSerialize(data);
        local other=::new(path);
        other.onDeserialize(::MSU.Class.DeserializationEmulator(data.getMetaData(),data.getData()));
        return other;
    }
    local function equipped(u,id,slot)
    {
        local old=u.getItems().getItemAtSlot(slot);
        if (old!=null) u.getItems().unequip(old);
        local it=::new(id);
        u.getItems().equip(it);u.getSkills().update();
        return it;
    }
    local function health(u,n)
    {
        u.getBaseProperties().Hitpoints=n;
        u.getSkills().update();u.setHitpoints(u.getHitpointsMax());
    }
    local function resistance(c)
    {
        c.ok(E.enabled() && F.on("OrcHub"),"new game defaults");
        c.eq(E.physical(47.5,15),40,"post armor, single rounding");
        c.eq(E.fracture(29,false),0,"normal 29");c.eq(E.fracture(30,false),8,"normal 30");
        c.eq(E.fracture(19,true),0,"master 19");c.eq(E.fracture(20,true),12,"master 20");
        foreach(row in [["champion",15,2],["champion",16,1],["champion",35,1],["champion",36,0],
            ["caster",20,2],["caster",21,1],["caster",50,1],["caster",51,0],["elite",15,1],["elite",16,0]])
            c.eq(E.enemyPerks(row[0],row[1]),row[2],row[0]+" "+row[1]);
        c.eq(E.PermanentGhosts.len(),8,"permanent ghost roster");
        foreach(k in E.PermanentGhosts)
        {
            local s=E.newSheet(k,E.innate(k));
            c.eq(s.Base[0],50,k+" innate");
            E.add(s,"steel",0,5);E.finalize(s);
            c.eq(s.Values[0],55,k+" modest bonus");
            E.add(s,"plate",0,10);E.finalize(s);
            c.eq(s.Values[0],60,k+" ceiling");
            s.Break=8;E.finalize(s);
            c.eq(E.percent(s,0),52,k+" fracture after cap");
            c.eq(E.percent(s,0,8),44,k+" penetration after fracture");
            emit("ghost",k,s);
        }
        foreach(k in ["ghost","ghost_knight","rf_hollenhund","bgp_pet_ghost","pale_barrow_crows","militia"])
        {
            local s=E.newSheet(k,E.innate(k));E.add(s,"equipment",0,75);
            c.eq(E.finalize(s).Values[0],50,k+" independent cap");
        }
        foreach(k in E.ScarBodies)
        {
            local s=E.newSheet(k,E.innate(k));E.add(s,"equipment",0,75);
            c.eq(E.finalize(s).Values[0],50,k+" standard physical cap");
            s.Break=8;
            c.eq(E.percent(E.finalize(s),0,8),34,k+" fracture then pierce after cap");
        }
        local test=E.newSheet("militia",E.zero());
        E.add(test,"magic",1,15);E.add(test,"chill",3,-120);E.add(test,"fire",2,80);E.finalize(test);
        c.eq(values(test.Values),"0,15,60,-50,15,15,15,15","magic distributed once");
        c.eq(E.percent(test,4,20),0,"pierce magic only");
        c.eq(values(E.innate("conscript")),"0,0,0,0,0,0,0,0","conscript");
        c.eq(E.innate("rf_zombie_orc_young")[0],0,"zombie youth");
    }
    local function roster(c)
    {
        local u=actor(), flags=u.getFlags(), total=0;
        foreach(k,row in E.Innate)
        {
            flags.set("FH_Species",k);
            local s=E.sheet(u);
            c.eq(s.Key,k,"matched "+k);c.eq(s.Values.len(),8,"eight columns");
            c.eq(values(s.Base),values(row),"innate "+k);
            emit("unit",k,s);++total;
        }
        flags.remove("FH_Species");
        c.eq(E.Riders.len(),223,"rider count");
        foreach(alias,k in E.Riders)
        {
            local rider=actor(4,4,"mounted/"+alias);
            local s=E.sheet(rider);
            c.ok(k in E.Innate && s.Key==k,"rider "+alias);
            c.eq(values(s.Base),values(E.Innate[k]),"rider base "+alias);
            emit("rider",alias,s);
            if (M.getState(rider)!=null) M.detach(rider);
            T.despawnUnit(rider);actors.pop();
        }
        c.eq(E.MountRows.len(),70,"mount roster");
        foreach(k,row in E.MountRows)
        {
            c.ok(k in M.Mounts,"registered "+k);
            local r=M.newRecord(k,{SkipTraits=true}),s=E.mountSheet({Mount=M.Mounts[k],Record=r});
            c.eq(values(s.Base),values(row),"mount base "+k);
            c.eq(s.Values[0],0,"no physical mount resistance "+k);
            emit("mount",k,s);
        }
        c.ok(total>=350,"coverage");
        T.logPair("entity_coverage",{actors=total,riders=E.Riders.len(),mounts=E.MountRows.len()});
    }
    local function channels(c)
    {
        local u=actor(), attacker=actor(2,1,"enemies/bandit_thug",player);
        health(u,2100);
        foreach(row in [["wild_giant_spider",125],["pale_barrow_crows",130],["schrat",135],["rf_draugr_thrall",120]])
        {
            u.getFlags().set("FH_Species",row[0]);
            local sheet=E.sheet(u), n=u.getHitpoints();
            local actual=E.deal(u,attacker,null,2,100,"direct",0,false);
            c.eq(actual,row[1],"fire "+row[0]);
            c.eq(n-u.getHitpoints(),row[1],"once "+row[0]);
            T.logPair("fire_"+row[0],{before=n,after=u.getHitpoints(),actual=actual,ground=E.percent(sheet,2,0,true)});
            if (row[0]=="schrat" || row[0]=="rf_draugr_thrall")
            {
                c.eq(E.percent(sheet,2,0,true),row[0]=="schrat"?-100:-50,"native ground");
                c.eq(E.deal(u,attacker,null,2,100,"dot",0,false),row[1],"no extra periodic multiplier");
            }
        }
        u.getFlags().set("FH_Species","pale_ghost");
        c.eq(E.deal(u,attacker,null,6,100,"direct",0,false),130,"holy hits ghost directly");
        u.getFlags().set("FH_Species","conscript");
        c.eq(E.deal(u,attacker,null,6,100,"direct",0,false),100,"living holy baseline");
        u.getFlags().set("FH_Species","bp_flamewing_wyvern_boss");
        c.eq(E.deal(u,attacker,null,2,100,"direct",0,false),0,"fire immune");
        u.getFlags().set("FH_Species","militia");
        local initial=u.getHitpoints();
        E.deal(u,attacker,null,4,9999,"direct",0,false,null,false,true);
        c.ok(initial>1 && u.getHitpoints()==1 && u.isAlive(),"nonlethal cap");
        c.eq(E.deal(u,attacker,null,4,0.25,"dot",0,false,null,false,true),0,"minimum cannot defeat nonlethal floor");
    }
    local function mounts(c)
    {
        foreach(row in [["war_boar",70,84],["ironmane_boar",118,141],["nightmare",127,152],["undead_mammoth",138,165]])
        {
            c.eq(M.maxDurabilityOf(row[0],false),row[1],row[0]+" durability");
            c.eq(M.maxDurabilityOf(row[0],false,true),row[2],row[0]+" champion");
        }
        c.eq(F.frontierDef("barbarian_khan_boss")[7][7],16,"khan dismounted ranged defense");
        c.eq(M.MammothIDs.len(),4,"all mammoths");
        local u=actor(1,1,"humans/barbarian_chosen");
        F.applyFrontierActor(u,{Origin="barbarian",Kind="barbarian",Role="barbarian_khan_boss",Boss=true,Mount="war_mammoth"},{});
        local record=M.newRecord("war_mammoth",{SkipTraits=true,Champ=true,Armor="mammoth_iron_spiked_barding",ArmorVal=165});
        M.attach(u,record,{Unit="",IsEnemyMount=true});
        local st=M.getState(u);
        c.ok(st!=null && st.Riding && st.Family.ID=="mammoth","mammoth riding");
        u.getSkills().update();
        c.eq(u.getCurrentProperties().RangedDefense,14,"mounted champion khan");
        c.eq(M.calcMountFatigueMax("war_mammoth","mammoth_iron_spiked_barding",48,false,true),112,"champion mount stamina");
        c.eq(st.Family.Share,40,"war mammoth riding share");
        foreach (id in M.MammothIDs)
        {
            local share=(id=="war_mammoth" || id=="dread_war_mammoth")?40:35;
            c.eq(M.shareOf("mammoth","normal",id),share,"base share "+id);
            c.eq(M.shareOf("mammoth","ghost",id),share*0.5,"ghost share "+id);
            c.eq(M.shareOf("mammoth","spectral",id),30,"spectral cap "+id);
        }
        c.eq(st.Family.Charge.Ram[3],18,"raw ram");
        c.eq(st.Family.Charge.Ram[4],26,"extended ram");
        c.eq(E.mountSheet(st).Raw[4],E.MountRows.war_mammoth[4]-15,"active plate");
        st.Record.ArmorVal=0;
        c.eq(E.mountSheet(st).Raw[4],E.MountRows.war_mammoth[4],"broken plate");
        local tt=::Const.Tactical.TerrainType, ts=::Const.Tactical.TerrainSubtype;
        local normal=u.getTile().Type, snow="Snow" in ts?ts.Snow:ts.LightSnow;
        c.eq(M.mammothStepAP(u,{Type=normal,Subtype=snow},4),3,"snow bonus");
        c.eq(M.mammothStepAP(u,{Type=normal,Subtype=snow},2),2,"snow minimum");
        c.eq(M.mammothStepAP(u,{Type=tt.Swamp,Subtype=snow},5),5,"swamp");
        local ap=array(100,3);
        c.eq(M.mammothAP(ap)[tt.Swamp],4,"swamp surcharge");
        c.eq(ap[tt.Swamp],3,"base costs immutable");
        M.detach(u);
        c.eq(M.mammothStepAP(u,{Type=normal,Subtype=snow},4),4,"dismount");
    }

local function holy(c)
    {
        c.eq(E.HolyWeapons.len(),26,"full holy arsenal");
        foreach(id,range in E.HolyWeapons)
        {
            local name=id.slice(7), folder=name.find("named_")==0?"named/":range[2]>=7?"legendary/":"";
            local it=::new(weapons+folder+name);
            c.eq(it.getID(),id,"id "+id);
            c.ok(S.isConsecratedItem(it),"consecrated "+id);
            local p=E.fixedChannels(it);
            c.eq(p.len(),1,"single blessing "+id);
            c.ok(p[0].Col==6 && p[0].Lo==range[0] && p[0].Hi==range[1] && p[0].Undead==range[2],"typed holy "+id);
            it.m.IsPaleDesecrated <- true;
            c.eq(E.fixedChannels(it).len(),0,"desecration "+id);
            it.m.IsPaleDesecrated=false;
            c.eq(E.fixedChannels(it).len(),1,"transfer "+id);
            T.logPair("holy_"+name,{low=range[0],high=range[1],undead=range[2]});
        }
        foreach(id in ["blessing","cleanse_ally","flagellate","holy_seal","holy_smite","indictment","inspiration","mercy","redemption","sanctify"])
        {
            local skill=::new("scripts/skills/actives/pale_crusader_"+id+"_skill");
            c.eq(skill.getID(),"actives.pale_crusader_"+id,"skill "+id);
            c.eq(skill.getID() in E.Conversion,id=="sanctify","only sanctify fully converts "+id);
        }
        local old=F.D.Locked.ElementalPhys;
        F.D.Locked.ElementalPhys=false;
        local it=::new(weapons+"pale_crusader_sword");
        c.eq(E.fixedChannels(it).len(),0,"disabled holy channel");
        c.ok(!E.temper(it,"Fire",6,8) && !E.coat(it,1),"no disabled forge");
        F.D.Locked.ElementalPhys=old;
    }
    local function tiers(c)
    {
        local off=[0,0,0,0,0], shop=[0,0,0,0,0];
        for (local i=1;i<=1000;++i) {++off[B.quality(false,i)];++shop[B.quality(true,i)];}
        c.eq(values(off),"760,170,45,15,10","loot 1000 rolls");
        c.eq(values(shop),"800,150,35,10,5","shop 1000 rolls");
        c.eq(B.slots("weapon",4,50),4,"four stats");c.eq(B.slots("weapon",4,51),5,"five stats");
        c.eq(B.slots("shield",4,65),4,"shield 4");c.eq(B.slots("shield",4,66),5,"shield 5");
        local cfg=B.Diablo.MSU, enabled=cfg.EnableBadStats, it=::new(weapons+"arming_sword"), r=B.capture(it,"weapon");
        local neg=0, extras=0;
        foreach(allow in [false,true])
        {
            cfg.EnableBadStats=allow;
            for(local i=0;i<240;++i)
            {
                local s=B.roll(it,r,1+i%4,4), seen={}, n=0;
                foreach(k in s.Keys)
                {
                    c.ok(!(k in seen),"no duplicate "+k);seen[k] <- true;
                    if (s[k]<0) { c.ok(allow,"bad stats off");++neg; }
                    if (k.find("ELEM_")==0) {++n;++extras;}
                }
                c.ok(n<=2,"two element maximum");
            }
        }
        cfg.EnableBadStats=enabled;
        c.ok(neg>0,"negative rolls on");
        T.logPair("bbf_tiers",{negative=neg,elements=extras,loot=values(off),shop=values(shop)});
    }
    local function steel(c)
    {
        local path=weapons+"legendary/pale_fh_skullsplitter_hammer", item=::new(path),bag=::World.Assets.getStash();
        c.ok(bag.add(item),"stash weapon");
        local old=item.m.RegularDamageMax,load=item.m.StaminaModifier;
        c.ok(F.refitIron(item,true),"paid grip");c.ok(!F.refitIron(item,true),"no second grip");
        c.eq(item.m.RegularDamageMax,::Math.max(item.m.RegularDamage,::Math.round(old*0.95).tointeger()),"maximum cost");
        c.eq(item.m.StaminaModifier,::Math.round(load*0.8).tointeger(),"weight");
        c.ok(E.temper(item,"Ice",7,12),"temper");
        c.ok(E.coat(item,0),"oil");
        local copy=lifecycle(item,path);
        c.eq(E.flag(E.storeGetFlags(copy),"BlackIronGrip"),1,"black iron saved");
        c.eq(E.flag(E.storeGetFlags(copy),"PaleOilUses"),5,"oil retained");
        c.eq(E.fixedChannels(copy).len(),2,"oil plus temper");
        c.eq(copy.m.RegularDamageMax,item.m.RegularDamageMax,"saved max");
        c.eq(copy.m.StaminaModifier,item.m.StaminaModifier,"saved load");
        bag.remove(item);
        local p=weapons+"shortsword", ordinary=::new(p), fresh=lifecycle(ordinary,p);
        c.ok(E.fixedChannels(fresh).len()==0 && B.field(fresh,"BBF",null)==null,"empty payload");
        c.eq(fresh.m.ConditionMax,ordinary.m.ConditionMax,"empty stream alignment");
    }
    local function oil(c)
    {
        local a=actor(2,2,"enemies/bandit_thug",player), t=actor(), other=actor(3,1);
        local it=equipped(a,weapons+"arming_sword",::Const.ItemSlot.Mainhand),sk=a.getSkills().getSkillByID("actives.slash");
        c.ok(sk!=null && E.hitWeapon(a,sk)!=null,"attack belongs to main hand");
        c.ok(E.temper(it,"Ice",7,11) && E.coat(it,0),"weapon prepared");
        foreach(i in [1,2,3,4,5])
        {
            local act=E.newAction(t.getID()), first=E.validWeaponParts(a,sk,t,act,true);
            c.eq(first.len(),2,"two channels "+i);
            c.eq(E.validWeaponParts(a,sk,t,act,true).len(),0,"same target only once "+i);
            local splash=E.validWeaponParts(a,sk,other,act,true);
            c.eq(splash.len(),2,"secondary target retains oil");
            c.eq(splash[0].Lo,first[0].Lo/2,"secondary reduced");
            c.eq(E.flag(E.storeGetFlags(it),"PaleOilUses"),5-i,"one charge per action");
            if (i==2)
            {
                local copy=lifecycle(it,weapons+"arming_sword");
                c.eq(E.flag(E.storeGetFlags(copy),"PaleOilUses"),3,"remaining charges survive load");
                a.getItems().unequip(it);a.getItems().equip(copy);it=copy;
                a.getSkills().update();sk=a.getSkills().getSkillByID("actives.slash");
            }
        }
        c.eq(E.fixedChannels(it).len(),1,"spent oil leaves temper");
    }
    local function gear(c)
    {
        local u=actor(), sl=::Const.ItemSlot;
        local it=equipped(u,"scripts/items/armor/coat_of_plates",sl.Body), row=E.sheet(u);
        c.eq(row.Raw[4]-row.Base[4],-15,"heavy armor lightning exposure");
        local up=::new("scripts/items/armor_upgrades/rock_shell_plate_upgrade");
        it.setUpgrade(up);u.getSkills().update();
        c.eq(E.sheet(u).Raw[0]-row.Raw[0],8,"physical attachment");
        u.getItems().unequip(it);u.getSkills().update();
        c.eq(E.sheet(u).Raw[4],row.Base[4],"unequip heavy");
        local shield=equipped(u,"scripts/items/shields/flamewing_wyvern_shield",sl.Offhand);
        c.ok(E.sheet(u).Immune[2],"shield immunity");
        shield.setCondition(0);
        c.ok(!E.sheet(u).Immune[2],"broken shield");
        shield.setCondition(shield.getConditionMax());
        c.ok(E.sheet(u).Immune[2],"repaired shield");
        M.attach(u,M.newRecord("war_boar",{SkipTraits=true}),{Unit="",IsEnemyMount=true});
        local st=M.getState(u);
        c.ok(E.sheet(u).Immune[2] && !E.mountSheet(st).Immune[2],"no shield transfer");
        M.detach(u);
        u.getItems().unequip(shield);
        c.ok(!E.sheet(u).Immune[2],"shield removed");
    }
    local function affix(c)
    {
        c.ok(B.Diablo.MSU.EnableRandomStats && !T.AffixesDisabled,"real affixes enabled");
        foreach(row in [["weapons/arming_sword","weapon"],["armor/coat_of_plates","armor"],["helmets/full_helm","helmet"],["shields/kite_shield","shield"]])
        {
            local path="scripts/items/"+row[0], it=::new(path);
            local s=B.EnsureBakedOnce(it), again=B.EnsureBakedOnce(it);
            c.ok(s!=null && s==again && s.Kind==row[1],"one roll "+row[0]);
            c.ok(it.getTooltip().len()>0,"tooltip "+row[0]);
            if (row[1]=="armor") it.setUpgrade(::new("scripts/items/armor_upgrades/mammoth_fur_upgrade"));
            local max=it.m.ConditionMax;
            it.setCondition(max-5);
            local copy=lifecycle(it,path), r=B.field(copy,"BBF",null);
            c.ok(r!=null && r.Stats.TierID==s.TierID,"tier retained "+row[0]);
            c.eq(copy.m.ConditionMax,max,"max retained "+row[0]);
            c.eq(copy.getCondition(),max-5,"wear preserved "+row[0]);
            c.eq(copy.m.StaminaModifier,it.m.StaminaModifier,"weight retained "+row[0]);
            if (row[1]=="armor") c.ok(B.upgrade(copy)!=null,"attachment retained");
            if (row[1]=="weapon") c.eq(copy.m.RegularDamageMax,it.m.RegularDamageMax,"damage retained");
            foreach(k in s.Keys) c.eq(r.Stats[k],s[k],"saved roll "+k);
        }
        local temp=::new(weapons+"shortsword");
        temp.m.PaleTemporary <- true;c.ok(!B.IsEligible(temp),"temporary excluded");
        local armor=M.makeArmorItem(M.newArmorRecord("mammoth_iron_spiked_barding"));
        c.ok(!B.IsEligible(armor),"mount armor excluded");
    }

local function frontier(c)
    {
        foreach(k,d in F.FrontierSpecies)
        {
            local path=::Const.World.Spawn.Troops[d[0]].Script;
            local u=actor(5,4,path.slice(root.len()));
            c.eq(E.keyOf(u),k,k+" actual identity");
            c.eq(u.getBaseProperties().Hitpoints,d[7][0],k+" health");
            local skill=u.getSkills().getSkillByID("racial."+d[11]);
            c.ok(skill!=null,k+" racial");
            if (d[11]=="rock_unhold" || d[11]=="bog_unhold")
            {
                local rock=d[11]=="rock_unhold";
                c.ok(u.getCurrentProperties().IsImmuneToKnockBackAndGrab,k+" displacement immunity");
                u.setHitpoints(100);skill.m.Recover=-1;
                skill.onTurnStart();skill.onTurnStart();
                c.eq(u.getHitpoints(),100+::Math.floor(u.getHitpointsMax()*(rock?0.05:0.1)),k+" once per round");
                if (rock)
                {
                    E.counter(u,"fh_rock_fracture","rock");
                    u.getSkills().update();
                    c.ok(u.getCurrentProperties().IsImmuneToKnockBackAndGrab,"fractured giant remains immovable");
                }
            }
            if (d[11]=="orc_ironscar_berserk")
            {
                local n=E.sheet(u).Raw[0];
                skill.onDamageReceived(null,24,0);
                c.eq(skill.m.Ire,0,"below threshold");
                for(local i=0;i<6;++i) skill.onDamageReceived(null,25,0);
                c.eq(skill.m.Ire,4,"ire cap");
                c.eq(E.sheet(u).Raw[0],n+8,"ire contribution");
                skill.onCombatFinished();c.eq(E.sheet(u).Raw[0],n,"ire cleared");
            }
            u.assignRandomEquipment();u.getSkills().update();
            emit("active",k,E.sheet(u));
            T.despawnUnit(u);actors.pop();
        }
    }
    local function animalLayers(c)
    {
        foreach (k,art in F.AnimalSkins)
        {
            c.ok(::doesBrushExist("fh_"+k+"_orientation"),"minimap "+k);
            foreach (dead in [false,true])
            {
                local u=actor(4,4,(dead?"bgp_undead/bgp_undead_":"enemies/")+k);
                local stem="fh_unit_"+art[dead?1:0]+(art[3]?"_bound":"");
                local frame=@(id) u.getSprite(id).getBrush().Name;
                local head=u.getSprite("head"), body=u.getSprite("body");
                c.eq(frame("body"),stem,"body "+k);
                c.eq(frame("head"),stem+"_head","head "+k);
                c.ok(head.isFlippedHorizontally() && body.isFlippedHorizontally(),"enemy facing "+k);
                c.ok(!u.getSprite("injury").Visible,"healthy "+k);
                u.setFaction(player);
                c.ok(!body.isFlippedHorizontally() && !head.isFlippedHorizontally(),"released facing "+k);
                u.setHitpoints(u.getHitpointsMax()/2);
                c.ok(u.getSprite("injury").Visible && !u.getSprite("injury").isFlippedHorizontally(),"wound direction "+k);
                c.eq(frame("injury"),stem+"_injured","wound "+k);
                if (art[2]) c.ok(u.getSprite("helmet").Visible && frame("helmet")==stem+"_injured_face","trunk "+k);
                foreach (suffix in ["_dead","_head_dead","_head_dead_bloodpool","_dead_javelin","_dead_arrows"])
                    c.ok(::doesBrushExist(stem+suffix),"corpse "+stem+suffix);
                local part=::Const.BodyPart.Body;
                if (art[3])
                {
                    local full="fh_unit_"+art[0];
                    c.eq(frame("armor"),full+"_chains","chain "+k);
                    E.stripArmor(u,part,(u.getArmorMax(part)+1)/2,u);
                    c.eq(frame("armor"),full+"_worn","broken chain "+k);
                    E.stripArmor(u,part,1000,u);
                    c.ok(!u.getSprite("armor").Visible,"no chain "+k);
                    F.repairHide(u,500);
                    c.eq(frame("armor"),full+"_chains","repaired "+k);
                }
                if (art[0]=="granite_unhold")
                {
                    E.counter(u,"fh_rock_fracture","rock");
                    c.ok(u.getSprite("helmet").Visible && frame("helmet")=="fh_unit_granite_unhold_fractured"+(art[3]?"_chains":""),"cracks "+k);
                    u.getSkills().removeByID("effects.fh_rock_fracture");
                    c.ok(!u.getSprite("helmet").Visible,"clear cracks "+k);
                }
                u.setHitpoints(u.getHitpointsMax());
                c.ok(!u.getSprite("injury").Visible,"clear wound "+k);
                T.logPair("species_"+stem,{head=frame("head"),body=frame("body"),flip=body.isFlippedHorizontally(),size=u.getSprite("socket").Scale});
                T.despawnUnit(u);actors.pop();
            }
        }
    }
    local function ridingLayers(c)
    {
        local v=M.Visuals, u=actor(2,2,"humans/barbarian_chosen");
        foreach (id in M.MammothIDs) for (local i=0;i<4;++i)
        {
            local dead=M.Mounts[id].Undead, armor=dead?"nether_bone_mammoth_barding":id=="tundra_mammoth"?"mammoth_hide_war_harness":"mammoth_iron_spiked_barding";
            local r=M.newRecord(id,{SkipTraits=true,Armor=armor,ArmorVal=M.Armors[armor].Armor,Variant=i});
            r.Variant=i;
            M.attach(u,r,{Unit="",IsEnemyMount=true});
            local state=M.getState(u), profile=S.buildMountPreviewVisual(state.Record);
            local suffix=i?"_v"+i:"";
            c.ok(profile!=null && profile.mountID==id && profile.variant==i,"variant preview "+id+suffix);
            local brush=@(part) u.getSprite("pale_mount_"+part).getBrush().Name;
            foreach (part in ["front","back","saddle"]) c.eq(brush(part),"pale_mount_"+part+"_"+id+suffix,"ride "+part);
            c.eq(brush("armor_front"),"pale_marmor_front_"+armor,"active barding");
            c.ok(::doesBrushExist("pale_mount_wreck_"+id+"_v"+i),"wreck");
            c.ok(!u.getSprite("pale_mount_injury").Visible,"healthy");
            local anchor=u.getSpriteOffset("body");
            state.Record.ArmorVal=M.Armors[armor].Armor/2;state.Record.Dur=state.Record.DurMax/2;
            v.refreshInjuryAndArmor(u);
            local worn=S.buildMountPreviewVisual(state.Record);
            c.ok(worn.armorDamaged && worn.injured,"wear preview");
            c.eq(brush("armor_front"),"pale_marmor_front_"+armor+"_damaged","worn barding");
            c.eq(brush("injury"),"pale_mount_inj_"+id+suffix,"wounded mount");
            c.eq(u.getSpriteOffset("body").Y,anchor.Y,"stable seat");
            state.Record.ArmorVal=0;
            v.refreshInjuryAndArmor(u);
            c.ok(!u.getSprite("pale_mount_armor_front").Visible && !u.getSprite("pale_mount_armor_back").Visible,"gone");
            c.ok(S.buildMountPreviewVisual(state.Record).armorGone,"preview hidden");
            T.logPair("riding_"+id+"_v"+i,{x=anchor.X,y=anchor.Y,size=u.getSprite("pale_mount_front").Scale,socket=u.getSprite("socket").Scale});
            M.detach(u);
        }
        c.ok(S.buildMountPreviewVisual(M.newRecord("warhorse",{SkipTraits=true})).sheetIndex>=0,"legacy sheet addresses");
    }
    local function stacks(c)
    {
        local a=actor(3,3,"enemies/bandit_thug",player);
        foreach(col in [2,3,4,5,6,7])
        {
            local t=actor(4,3,col==6?"enemies/zombie":"enemies/orc_young");
            health(t,1000);
            local body=::Const.BodyPart.Body, act=E.newAction();
            E.stack(t,a,null,col,act,body);E.stack(t,a,null,col,act,body);
            local effect=t.getSkills().getSkillByID("effects."+E.Status[col]);
            c.ok(effect!=null && effect.m.Layers.len()==1,"single application "+col);
            E.stack(t,a,null,col,E.newAction(),body);
            c.eq(effect.m.Layers.len(),2,"two layers "+col);
            local end=E.newAction();
            E.stack(t,a,null,col,end,body);
            c.ok(E.forTarget(end,t).Burst,"burst at three "+col);
            c.ok(!E.valid(effect) || effect.isGarbage() || effect.m.Layers.len()==0,"layers consumed "+col);
            if (col==5) c.ok(t.getSkills().hasSkill("effects.rf_dented_armor"),"native dent");
            T.despawnUnit(t);actors.pop();
        }
    }
    local function singleSchoolAndKeyOf(c)
    {
        local a=actor(2,1,"enemies/bandit_thug",player), t=actor(1,1,"enemies/orc_young");
        health(t,2000);
        // Single-school direct E.deal: 100 Acid vs lindwurm->50, 100 Ice vs unhold_frost->55, 100 Thunder vs goblin_shaman->75.
        foreach (row in [["lindwurm",5,50,5],["unhold_frost",3,55,0],["goblin_shaman",4,75,20]])
        {
            t.getFlags().set("FH_Species",row[0]);
            c.eq(E.innate(row[0])[1],row[3],"pure magic innate "+row[0]);
            c.eq(E.deal(t,a,null,row[1],100,"direct",0,false),row[2],"single school deal "+row[0]);
        }
        // Single-school +45 innate Ice + +30 mammoth fur upgrade clamped at +60 -> 100 Ice deals 40.
        t.getFlags().set("FH_Species","unhold_frost");
        local bodyArmor=equipped(t,"scripts/items/armor/thick_tunic",::Const.ItemSlot.Body);
        bodyArmor.setUpgrade(::new("scripts/items/armor_upgrades/mammoth_fur_upgrade"));
        t.getSkills().update();
        c.eq(E.sheet(t).Values[3],60,"+45 + +30 clamped to +60");
        c.eq(E.deal(t,a,null,3,100,"direct",0,false),40,"clamped +60 deals 40 from 100");
        local peck=::new("scripts/skills/actives/pale_frost_peck");
        a.getSkills().add(peck);
        local forecast=E.preview(a,t,peck,0,0,0,40);
        c.ok(forecast.HP>0 && forecast.HP<=10,"partial frost retained alongside weapon channels");
        local tiny=E.preview(a,t,peck,0,3,120,3);
        c.eq(tiny.Wear,3.0,"fractional conversion leaves the physical remainder intact");
        a.getSkills().remove(peck);
        local originalMinimum=E.minimumDamage;
        E.minimumDamage=@() true;
        c.eq(E.deal(t,a,null,3,1,"direct",0,false),1,"0.4 positive HP rounds to one");
        c.eq(E.deal(t,a,null,3,1,"dot",0,false),1,"periodic minimum");
        c.eq(E.deal(t,a,null,3,1,"direct",100,false),0,"pure armor has no HP minimum");
        local beforePacket=t.getHitpoints();
        S.directDamage(a,null,t,0.25);
        c.eq(t.getHitpoints(),beforePacket-1,"positive independent hit reaches native damage");
        c.eq(E.deal(t,a,null,3,E.packetFloor(0.2),"direct",0,false),1,"positive independent elemental packet");
        c.eq(E.physical(0.3,50),1,"post-armor positive physical");
        c.eq(E.physical(0.0,50),0,"fully absorbed physical");
        local h=clone ::Const.Tactical.HitInfo;
        h.DamageRegular=0.25; h.DamageArmor=0; h.DamageDirect=1.0;
        h.BodyPart=::Const.BodyPart.Body; h.BodyDamageMult=1.0;
        h.FHElem <- E.part("Ice",0.25,0.25,"test",0,false,0);
        h.FHMode <- "direct"; h.FHSplit <- false; h.FHAction <- E.getAction(null);
        local packet=E.record(t,a,null,h);
        packet.Parts.push(E.part("Thunder",0.1,0.1,"test",0,false,0));
        h.MV_PropertiesForBeingHit <- t.getCurrentProperties();
        E.finishCalc(t,null,h);
        c.eq(h.DamageInflictedHitpoints,1,"one combined minimum for two channels");
        local split=M.split({HP=4,Wear=0,Share=35,Durability=20,Saddle=0,Direct=1.0,Kind="normal",LossMult=0.33});
        c.eq(split.DurabilityLoss,1,"positive skeletal mount chip");
        c.eq(split.RiderHP,3,"one point was already allocated to the mount");
        E.minimumDamage=@() false;
        c.eq(E.deal(t,a,null,3,1,"direct",0,false),0,"disabled restores rounding");
        beforePacket=t.getHitpoints();
        S.directDamage(a,null,t,0.25);
        c.eq(t.getHitpoints(),beforePacket,"disabled restores early direct flooring");
        E.minimumDamage=originalMinimum;
        t.getItems().unequip(bodyArmor);t.getFlags().remove("FH_Species");

        // Dynamic E.keyOf across 37+3 backgrounds, Ifrit sizes, Revenant forms, Hollenhund, Lindwurm tail, Conqueror, charred vs archer, sacrifice.
        local bgIds=[
            "pale_necromancer","pale_skeleton","pale_skeleton_archer","pale_tomb_halberdier","pale_bone_blade",
            "pale_crypt_longbow","pale_tomb_arbalest","pale_barrow_skirmisher","pale_grave_guard","pale_nether_bombardier",
            "pale_tomb_blademaster","pale_death_omen","pale_arrow_rain_weaver","pale_skeleton_king","pale_barrow_knight",
            "pale_necropolis_knight","pale_zombie","pale_frenzied_corpse","pale_bloated_corpse","pale_fallen_hero",
            "pale_dread_corpse_lord","pale_corpse_colossus","pale_carnage_fiend","pale_headless_rider","pale_ghost",
            "pale_wailing_wraith","pale_soul_reaver","pale_frost_shade","pale_mourning_banshee","pale_nether_reaper",
            "pale_void_walker","pale_spectral_knight","pale_sb_legion","pale_sb_knight","pale_sb_barrow","pale_sb_hex","pale_sb_blood",
            "goblin_bat_tamer","goblin_beast_scout","goblin_poisoner"
        ];
        local bgChecked=0;
        foreach (bgKey in bgIds)
        {
            c.ok(bgKey in E.Innate,"background registered in E.Innate "+bgKey);
            if (bgKey in E.Innate) { c.eq(E.Innate[bgKey].len(),8,"background innate row "+bgKey); ++bgChecked; }
        }
        c.eq(bgChecked,40,"all 37 pale + 3 court backgrounds registered in E.Innate ("+bgChecked+")");

        local sg=actor(4,1,"enemies/sand_golem");
        sg.m.Size=1;c.eq(E.keyOf(sg),"sand_golem","ifrit size 1");
        sg.m.Size=2;c.eq(E.keyOf(sg),"sand_golem_medium","ifrit size 2");
        sg.m.Size=3;c.eq(E.keyOf(sg),"sand_golem_high","ifrit size 3");
        local zb=actor(5,1,"enemies/zombie_boss"), gk=actor(6,1,"enemies/ghost_knight");
        c.eq(E.keyOf(zb),"zombie_boss","revenant corporeal form");
        c.eq(E.keyOf(gk),"ghost_knight","revenant spectral form");
        c.eq(E.innate("ghost_knight")[0],50,"ghost_knight 50 phys");
        c.eq(E.innate("zombie_boss")[0],5,"zombie_boss 5 phys");
        local hh=actor(7,1,"enemies/rf_hollenhund");
        c.eq(E.keyOf(hh),"rf_hollenhund","hollenhund key");
        c.eq(E.physicalCap("rf_hollenhund"),50,"hollenhund dual-racial cap stays 50");
        local lw=actor(8,1,"enemies/lindwurm");
        local tail=lw.m.Tail, tailObj=(tail!=null && !::MSU.isNull(tail))?(tail instanceof ::WeakTableRef ? tail.get() : tail):null;
        c.ok(tailObj!=null && E.keyOf(tailObj)=="lindwurm","lindwurm tail delegates to body");
        if (tailObj!=null && !::MSU.isNull(tailObj)) T.despawnUnit(tailObj);
        local skb=actor(4,2,"enemies/skeleton_boss");
        c.eq(E.keyOf(skb),"skeleton_boss","vanilla skeleton_boss");
        skb.getFlags().set("FH_AscendedEmperor",true);
        c.eq(E.keyOf(skb),"fh_ascended_emperor","ascended emperor override");
        c.eq(values(E.innate("fh_ascended_emperor")),"30,25,-15,50,15,10,-30,60","ascended emperor 8-col innate");
        // Charred skeletons vs rr_skeleton_archer separation & sacrifice exclusion.
        c.eq(E.innate("rr_skeleton_archer")[2],0,"rr_skeleton_archer has 0 fire resist");
        c.eq(E.innate("rr_skeleton_ash")[2],60,"rr_skeleton_ash has +60 fire resist");
        c.eq(E.innate("rr_skeleton_ancient")[2],25,"rr_skeleton_ancient has +25 fire resist");
        local sac=actor(5,2,"enemies/orc_young");
        sac.ClassName="mod_cultist_sacrifice";
        c.ok(!E.undead(sac) && !E.holyTarget(sac),"cultist sacrifice excluded from undead & holy targets");
    }
    local function holyAndBossChannels(c)
    {
        local a=actor(2,1,"enemies/bandit_thug",player), z=actor(1,1,"enemies/zombie"), lv=actor(1,2,"enemies/bandit_thug");
        health(z,1500);health(lv,1500);
        // Same undead target: ordinary sword vs consecrated sword vs holy spell; living mentor is not undead.
        local ord=equipped(a,weapons+"arming_sword",::Const.ItemSlot.Mainhand);
        local slash=a.getSkills().getSkillByID("actives.slash");
        c.eq(E.validWeaponParts(a,slash,z,E.newAction(z.getID()),false).len(),0,"ordinary sword has no holy channel");
        local consec=equipped(a,weapons+"pale_crusader_sword",::Const.ItemSlot.Mainhand);
        slash=a.getSkills().getSkillByID("actives.slash");
        local hc=E.validWeaponParts(a,slash,z,E.newAction(z.getID()),false);
        c.ok(hc.len()==1 && hc[0].Col==6 && hc[0].Undead>0,"consecrated sword adds holy channel + undead bonus");
        c.eq(E.deal(z,a,null,6,100,"direct",0,false),125,"holy -25% amplifies holy damage on zombie");
        c.eq(E.deal(lv,a,null,6,100,"direct",0,false),100,"living target takes baseline holy");
        // E.support hits undead enemies only, never living targets or sacrifice, respects limit.
        local zBefore=z.getHitpoints(), lvBefore=lv.getHitpoints();
        E.support(a,slash,[a],1,15,15);
        c.ok(z.getHitpoints()<zBefore,"E.support damages undead enemy");
        c.eq(lv.getHitpoints(),lvBefore,"E.support skips living target");
        // Spellbook 6 spells registration & electricBonus cap + hellfire fire-immune/ash-vulture/nonlethal.
        foreach (sb in ["electric","holyspear","firebomb","blackbomb","waterbomb","puri"])
            c.ok(("actives.sb_"+sb+"_skill") in E.BookText,"spellbook tooltip hook "+sb);
        c.eq(E.electricBonus({getFatigue=@() 200}),60,"electricBonus caps at 60");
        c.eq(E.electricBonus({getFatigue=@() 40}),20,"electricBonus 50% of fatigue");
        // RoundWeapons & native boss/unit elemental hooks.
        foreach (k in ["rf_skeleton_legatus","rf_draugr_huskarl","rf_draugr_hero","ghost_knight","rr_skeleton_ash"])
            c.ok(k in E.RoundWeapons,"RoundWeapons entry "+k);
        local ij=actor(4,1,"enemies/orc_young");ij.getFlags().set("FH_Species","ijirok");ij.getFlags().set("FH_IjirokReturn",true);
        local ijParts=[];E.addNative(ij,z,slash,E.newAction(z.getID()),ijParts,true);
        c.ok(ijParts.len()==1 && ijParts[0].Col==3 && !ij.getFlags().has("FH_IjirokReturn"),"ijirok frost jump once");
        // Flaming arrows: fire immunity blocks fire segment only, physical remains.
        local fw=actor(5,1,"enemies/bp_flamewing_wyvern_boss");
        c.ok(E.sheet(fw).Immune[2] && !E.sheet(fw).Immune[0],"flamewing fire immune but vulnerable to physical arrow");
    }
    local function sameHitComboAndLegacy(c)
    {
        local a=actor(2,1,"enemies/bandit_thug",player), t=actor(1,1,"enemies/orc_young"), ally=actor(1,2,"enemies/orc_young");
        health(t,1200);health(ally,1200);
        // 1. Ghost ward blocks physical only, lets elemental channel through.
        local ward=::new("scripts/skills/effects/pale_ghost_ward_effect");
        t.getSkills().add(ward);ward.m.Charges=2;
        local hpBefore=t.getHitpoints();
        E.deal(t,a,null,6,50,"direct",0,false);
        c.eq(hpBefore-t.getHitpoints(),50,"elemental bypasses ghost physical ward");
        c.eq(ward.m.Charges,2,"elemental does not consume ghost physical ward charges");
        t.getSkills().remove(ward);

        // 2. Soul Link transfers 40% to adjacent ally without double mitigation.
        local link=::new("scripts/skills/perks/perk_rf_soul_link");
        t.getSkills().add(link);
        c.ok(link.getLink()!=null && link.getLink().getID()==ally.getID(),"soul link binds adjacent ally");
        local t0=t.getHitpoints(), al0=ally.getHitpoints();
        E.deal(t,a,null,2,100,"direct",0,false);
        c.eq(t0-t.getHitpoints(),60,"soul link keeps 60% on primary target");
        c.eq(al0-ally.getHitpoints(),40,"soul link transfers 40% once to ally");
        t.getSkills().remove(link);

        // 3. Nine Lives survives lethal direct elemental hit.
        local nl=actor(3,1,"enemies/orc_young");
        health(nl,50);
        nl.getSkills().add(::new("scripts/skills/perks/perk_nine_lives"));
        E.deal(nl,a,null,4,200,"direct",0,false);
        c.ok(nl.isAlive() && nl.getHitpoints()>0,"direct elemental hit respects Nine Lives");

        // 4. Mummy miasma aura accumulates actual elemental HP loss.
        local mum=actor(4,1,"enemies/orc_young");
        health(mum,800);
        local miasma=::new("scripts/skills/effects/mummy_miasma_aura_skill");
        mum.getSkills().add(miasma);
        E.deal(mum,a,null,6,120,"direct",0,false);
        E.deal(mum,a,null,6,100,"direct",0,false);
        c.ok(mum.isAlive(),"mummy miasma aura handles 220 elemental HP loss cleanly");

        // 5. Dented armor coexistence: native FHOriginal survives FHExpiry removal.
        local dent=::new("scripts/skills/effects/rf_dented_armor_effect");
        dent.m.FHExpiry <- ::Time.getRound();
        t.getSkills().add(dent);
        local nativeDent=::new("scripts/skills/effects/rf_dented_armor_effect");
        t.getSkills().add(nativeDent);
        c.ok("FHOriginal" in dent.m,"native dent marks FHOriginal on existing temp dent");
        dent.onTurnEnd();
        c.ok(t.getSkills().hasSkill("effects.rf_dented_armor"),"temp dent expiry preserves native dent");

        // 6. Necro blight +10% enemy direct necro on living, 0% on undead; stack min damage >= 4 & nerfed status checks.
        local liv=actor(5,1,"enemies/bandit_thug"), und=actor(5,2,"enemies/zombie");
        health(liv,1000);health(und,1000);
        local nb1=E.counter(liv,"elem_necro_blight","蚀魂",7);nb1.m.Layers.push(2);
        local nb2=E.counter(und,"elem_necro_blight","蚀魂",7);nb2.m.Layers.push(2);
        c.eq(E.bonus(a,liv,7,"direct"),10,"necro blight +10% vs living");
        c.eq(E.bonus(a,und,7,"direct"),0,"necro blight 0% vs undead");
        c.eq(E.StackMinDamage,4,"stack min damage threshold is 4");
        local stVictim=actor(5,3,"enemies/bandit_thug");
        health(stVictim,1000);
        E.deal(stVictim,a,null,2,3,"direct",0,true);
        c.ok(!stVictim.getSkills().hasSkill("effects.elem_burning"),"3 fire dmg does not stack burning (<4)");
        E.deal(stVictim,a,null,2,4,"direct",0,true);
        c.ok(stVictim.getSkills().hasSkill("effects.elem_burning"),"4 fire dmg stacks burning (>=4)");
        stVictim.setHitpoints(500);stVictim.setHitpoints(520);
        c.eq(stVictim.getHitpoints(),513,"burning reduces healing by 35% (500+13)");
        stVictim.getSkills().removeByID("effects.elem_burning");
        local hEff=E.counter(stVictim,"elem_holy_burn","圣焰灼身",6);hEff.m.Layers.push(2);
        stVictim.setHitpoints(500);stVictim.setHitpoints(520);
        c.eq(stVictim.getHitpoints(),510,"1-stack holy burn reduces healing by 50%");
        hEff.m.Layers.push(2);
        stVictim.setHitpoints(500);stVictim.setHitpoints(520);
        c.eq(stVictim.getHitpoints(),500,"2-stack holy burn blocks healing");
        stVictim.getSkills().removeByID("effects.elem_holy_burn");
        local frEff=E.counter(stVictim,"elem_frost","霜寒",3);frEff.m.Layers.push(2);
        stVictim.getSkills().update();
        local baseFrInit=stVictim.getCurrentProperties().Initiative, baseFrMove=stVictim.getCurrentProperties().MovementAPCostAdditional;
        frEff.m.Layers.push(2);
        stVictim.getSkills().update();
        c.eq(baseFrInit-stVictim.getCurrentProperties().Initiative,8,"2nd frost stack lowers initiative by another 8");
        c.eq(stVictim.getCurrentProperties().MovementAPCostAdditional-baseFrMove,1,"movement +1 AP triggers at 2 frost stacks");

        // 7. Undead Curse 3 forms E.keyOf mapping.
        local uc=actor(6,1,"enemies/bandit_thug");
        uc.getSkills().add(::new("scripts/skills/effects/fh_element_status").setup("uc_form","uc",0));
        foreach (pair in [["uc_form_skeleton_effect","uc_skeleton"],["uc_form_mummy_effect","uc_mummy"],["uc_form_necrosavant_effect","uc_vampire"]])
        {
            uc.getFlags().set("uc.Form",pair[0]);
            c.eq(E.keyOf(uc),pair[1],"undead curse form "+pair[1]);
        }

        // 8. Payload v3 (real world-backed UID storeRefresh -> onSerialize -> onDeserialize -> storeResolvePending).
        local wPath=weapons+"arming_sword", wv3=::new(wPath), bagV3=::World.Assets.getStash();
        c.ok(E.temper(wv3,"Thunder",6,10),"temper for v3 stream");
        c.ok(bagV3.add(wv3),"add tempered weapon to stash for real storeRefresh");
        E.storeRefresh();
        local f3=E.storeGetFlags(wv3);
        local uid3=(f3!=null && f3.has("Elem_UID"))?(""+f3.get("Elem_UID")):"";
        local inLive3=(E.StoreLive!=null && uid3!="" && (uid3 in E.StoreLive));
        c.ok(uid3.len()>0 && inLive3,"storeRefresh assigns UID and marks StoreLive (uid="+uid3+", inLive="+inLive3+")");
        local s3=::MSU.Class.SerializationEmulator(::MSU.System.Serialization.SerializationMetaData);
        wv3.onSerialize(s3);
        E.StoreLive=null;
        E.StorePending=[];
        local wv3Copy=::new(wPath);
        wv3Copy.onDeserialize(::MSU.Class.DeserializationEmulator(s3.getMetaData(),s3.getData()));
        local pLen3=E.StorePending.len(), pUid3=pLen3>0?E.StorePending[0].uid:"", preCh3=E.fixedChannels(wv3Copy).len();
        c.ok(pLen3==1 && pUid3==uid3,"v3 UID stream readback (uid="+uid3+", inLive="+inLive3+", pLen="+pLen3+", pUid="+pUid3+", preCh="+preCh3+")");
        E.storeResolvePending();
        local postCh3=E.fixedChannels(wv3Copy);
        c.ok(postCh3.len()==1 && postCh3[0].Col==4 && postCh3[0].Lo==6 && postCh3[0].Hi==10,"v3 storeResolvePending restores Thunder 6-10");
        bagV3.remove(wv3);
        if (uid3!="") E.storeRemoveUID(uid3);
        E.storeRefresh();
        E.StoreLive=null;
        E.StorePending=[];
    }
    local function mammothTraitsAndCharge(c)
    {
        local Tr=M.Traits;
        local six=["siege_tusks","winter_fleece","massive_frame","battle_tried","old_knee","worn_tusks"];
        foreach (k in six) c.ok(k in Tr.Registry && Tr.Registry[k].Pool=="mammoth","mammoth trait defined "+k);
        c.ok(Tr.Excluded.siege_tusks.worn_tusks && Tr.Excluded.worn_tusks.siege_tusks,"siege_tusks <-> worn_tusks symmetric exclusion");

        local u=actor(2,2,"humans/barbarian_chosen");
        local rFleece=M.newRecord("tundra_mammoth",{SkipTraits=true,Traits="winter_fleece"});
        M.attach(u,rFleece,{Unit="",IsEnemyMount=true});
        local st=M.getState(u);
        c.eq(E.mountSheet(st).Raw[3],E.MountRows.tundra_mammoth[3]+15,"winter_fleece +15% ice resist on mountSheet");
        c.ok(u.getSkills().hasSkill("actives.pale_mounted_charge"),"mammoth rider has pale_mounted_charge");
        M.detach(u);

        // Verify unique pet->mount saddle mappings for direwolf/wyvern/mammoth.
        local SR=M.Pets.SaddleRules;
        c.eq(SR.WildTundraMammoth.Base,"tundra_mammoth","live mammoth saddle maps to T3 tundra_mammoth");
        c.eq(SR.WildTundraMammoth.Upgraded,"tundra_mammoth","live mammoth saddle stays T3");
        c.eq(SR.BGP_wild_tundra_mammoth.Base,"undead_mammoth","undead mammoth saddle maps to T3 undead_mammoth");
        c.eq(SR.WildWyvernYoung.Base,"wyvern_young","young wyvern saddle mapping");
    }
    local function flyersSpecial(c)
    {
        local a=actor(2,1,"enemies/bandit_thug",player);
        // 1. Wyvern spit 5 target classes: normal, poison-immune, acid-immune, dual-immune, poisoned (+10%).
        local wyv=actor(3,1,"enemies/wild_wyvern");
        c.ok("actives.pale_wyvern_spit" in E.Conversion && E.Conversion["actives.pale_wyvern_spit"].School=="Acid","wyvern spit converts to Acid");
        local tNorm=actor(4,1,"enemies/orc_young"), tAcidImm=actor(5,1,"enemies/orc_mirefang_boss");
        health(tNorm,800);health(tAcidImm,800);
        c.ok(E.sheet(tAcidImm).Immune[5],"orc_mirefang_boss acid immune");
        c.eq(E.deal(tAcidImm,wyv,null,5,80,"direct",0,false),0,"acid immune takes 0 from wyvern acid");
        c.ok(E.deal(tNorm,wyv,null,5,80,"direct",0,false)>0,"normal target takes wyvern acid");
        tNorm.getSkills().add(::new("scripts/skills/effects/spider_poison_effect"));
        c.ok(S.hasVenom(tNorm),"poisoned target recognized by S.hasVenom");

        // 2. Flamewing Wyvern Boss thresholds (385 stays P1, <=384 triggers P2, 0 clean death) via physical/elemental/DoT.
        foreach (mode in ["direct","dot"])
        {
            local fw=actor(6,1,"enemies/bp_flamewing_wyvern_boss");
            c.eq(fw.getHitpointsMax(),1150,"flamewing max HP 1150");
            c.eq(E.deal(fw,a,null,2,100,"direct",0,false),0,"flamewing fire immune 0 dmg");
            fw.setHitpoints(385);
            c.ok(!fw.getFlags().has("pale_flamewing_phase2"),"flamewing 385 HP stays P1 ("+mode+")");
            E.deal(fw,a,null,3,2,mode,0,false);
            c.ok(fw.getHitpoints()<=384 && fw.getFlags().has("pale_flamewing_phase2"),"flamewing crossing <=384 triggers P2 ("+mode+")");
            c.ok(!S.Flight.isAirborne(fw),"flamewing P2 grounded ("+mode+")");
            c.eq(fw.getCurrentProperties().ActionPoints,10,"flamewing P2 10 AP ("+mode+")");
            T.despawnUnit(fw);actors.pop();
        }

        // 3. Ash Vulture direct Fire +40% (60 dmg) vs burning stack & hellfire immunity.
        local vul=actor(7,1,"enemies/bp_ash_vulture");
        health(vul,500);
        c.eq(E.deal(vul,a,null,2,100,"direct",0,false),60,"ash vulture takes 60 direct fire (+40% resist)");
        E.stack(vul,a,null,2,E.newAction(),::Const.BodyPart.Body);
        c.ok(!vul.getSkills().hasSkill("effects.elem_burning"),"ash vulture immune to burning stack");
        local vHP=vul.getHitpoints();
        E.hellfire(vul.getTile(),vul);
        c.eq(vul.getHitpoints(),vHP,"ash vulture immune to hellfire ground fire");

        // 4. Bone dragon breath Necro channel + undead young wyvern innate overrides.
        c.ok("actives.pale_mount_bone_dragon_breath" in E.Conversion && E.Conversion["actives.pale_mount_bone_dragon_breath"].School=="Necro","bone dragon breath is Necro");
        local uwyv=actor(7,2,"bgp_undead/bgp_undead_wild_wyvern_young");
        local us=E.sheet(uwyv);
        c.ok(us.Base[2]<=-20 && us.Base[6]==-25 && us.Base[7]>=20,"risen young wyvern undead innate overrides");
    }
    local function actorGearChecks(c, affixesOn)
    {
        local tag=affixesOn?"affix_on":"affix_off", sl=::Const.ItemSlot;
        c.eq(B.Diablo.MSU.EnableRandomStats,affixesOn,"affix mode matches "+tag);
        foreach (path in ["helmets/rf_greatsword_helm","helmets/nasal_helmet","armor/mail_shirt"])
        {
            local item=::new("scripts/items/"+path);
            B.EnsureBakedOnce(item);
            foreach (loss in [0,19,0])
            {
                item.setCondition(item.getConditionMax()-loss);
                local bar=null, count=0;
                foreach (r in item.getTooltip())
                    if ("type" in r && r.type=="progressbar") {bar=r;++count;}
                c.eq(count,1,path+" has one armor bar "+tag);
                if (bar!=null)
                {
                    c.eq(bar.value,item.getCondition(),path+" current "+tag);
                    c.eq(bar.valueMax,item.getConditionMax(),path+" maximum "+tag);
                }
            }
        }

        foreach (role, tier in F.ScarTier)
        {
            local id=role=="orc_skullsplitter_boss"?role:"orc_"+role;
            local u=actor(1,3,"enemies/"+(role=="orc_skullsplitter_boss"?"orc_warlord":id));
            foreach (kit in ["dual_axe","dual"])
            {
                local axe=kit=="dual_axe", name=axe?"orc_axe":"orc_cleaver", p=u.getSkills();
                if (role=="warlord" || role=="orc_skullsplitter_boss")
                {
                    foreach (i in [sl.Offhand,sl.Mainhand])
                    {
                        local it=F.slotItem(u.getItems(),i);
                        if (it!=null) u.getItems().unequip(it);
                    }
                    F.clearScarTraining(u);
                    F.scarPair(u,role,kit);
                }
                else F.frontEquipment(u,id,kit);
                local note=role+"/"+kit+"/"+tag;
                foreach (slot in [sl.Mainhand,sl.Offhand])
                {
                    local w=F.slotItem(u.getItems(),slot);
                    c.ok(w!=null && w.ClassName==name && w.getCurrentSlotType()==slot,"paired "+note);
                }
                foreach (k in ["perk.bp_aug.two_weapon_fighter","perk.bp_aug.florentine_stance","effects.bp_aug.two_weapon_stance",axe?"perk.rf_dismantle":"perk.rf_sanguinary"])
                    c.ok(p.hasSkill(k),k+" "+note);
                if (tier>=2) c.ok(p.hasSkill(axe?"perk.mastery.axe":"perk.mastery.cleaver"),"mastery "+note);
                if (tier>=3) c.ok(p.hasSkill(axe?"perk.rf_dismemberment":"perk.rf_mauler"),"finisher "+note);
            }
            clear();
        }
        local wearer=actor(1,3,"enemies/bandit_thug");
        wearer.getFlags().set("PalePermanentUndead",true);
        wearer.getSkills().update();
        local before=E.sheet(wearer).Raw[1], hp=wearer.getHitpointsMax(), stam=wearer.getFatigueMax();
        local shack=equipped(wearer,"scripts/items/accessory/pale_soul_shackle",sl.Accessory);
        c.eq(E.sheet(wearer).Raw[1]-before,20,"shackle magic");
        c.eq(wearer.getHitpointsMax(),hp,"no shackle hp");
        c.eq(wearer.getFatigueMax(),stam,"no shackle stamina");
        c.ok(wearer.getCurrentProperties().IsImmuneToKnockBackAndGrab,"shackle immunity");
        c.eq(F.mammothLine(wearer,wearer,::Tactical.getTileSquare(arena.X+2,arena.Y+3)).Steps,0,"shackle mammoth push");
        wearer.getItems().unequip(shack);wearer.getSkills().update();
        c.eq(E.sheet(wearer).Raw[1],before,"shackle removed");
        c.ok(!wearer.getCurrentProperties().IsImmuneToKnockBackAndGrab,"no stale immunity");
        clear();
        // 1. Dual orc_bone_flayer (actor-gear #32 item 1).
        local fl=actor(1,3,"enemies/orc_bone_flayer");
        F.frontAttributes(fl,"orc_bone_flayer");
        F.frontEquipment(fl,"orc_bone_flayer","dual");
        local bag=fl.getItems(), mh=bag.getItemAtSlot(sl.Mainhand), oh=bag.getItemAtSlot(sl.Offhand);
        c.ok(mh!=null && mh.getID()=="weapon.orc_cleaver" && mh.isDroppedAsLoot(),"flayer mainhand orc_cleaver drops ("+tag+")");
        c.ok(oh!=null && oh.getID()=="weapon.orc_cleaver" && !oh.isDroppedAsLoot(),"flayer offhand cleaver no-drop ("+tag+")");
        c.eq(bag.getAllItemsAtSlot(sl.Bag).len(),0,"flayer bag empty ("+tag+")");
        c.ok(!fl.getSkills().hasSkill("special.double_grip") || !fl.getSkills().getSkillByID("special.double_grip").isUsable(),"double_grip off while dual ("+tag+")");
        c.ok(oh.getTooltip().len()>0,"offhand cleaver tooltip clean ("+tag+")");
        fl.setActionPoints(9);
        c.ok(F.canFlayerRend(fl),"F.canFlayerRend true with dual cleavers ("+tag+")");
        local rend=fl.getSkills().getSkillByID("actives.orc_flayer_rend");
        c.ok(rend!=null && rend.isUsable(),"orc_flayer_rend usable with dual cleavers ("+tag+")");

        // Offhand/mainhand unequip, disarmed, shield/2H/broken swaps.
        bag.unequip(oh);fl.getSkills().update();
        c.ok(!F.canFlayerRend(fl) && !rend.isUsable(),"rend unusable after unequipping offhand ("+tag+")");
        c.eq(fl.getItems().getAppearance().Shield,"","app.Shield cleared on offhand unequip ("+tag+")");
        bag.equip(oh);fl.getSkills().update();
        c.ok(F.canFlayerRend(fl) && rend.isUsable(),"rend restored when offhand re-equipped ("+tag+")");
        local dis=::new("scripts/skills/effects/disarmed_effect");
        fl.getSkills().add(dis);
        c.ok(!rend.isUsable(),"rend unusable while disarmed ("+tag+")");
        fl.getSkills().remove(dis);
        local oldCond=oh.getCondition();oh.setCondition(0);
        c.ok(!rend.isUsable(),"rend unusable with broken offhand ("+tag+")");
        oh.setCondition(oldCond);
        // Execute rend against adjacent target and confirm Secondary resets.
        local dummyTgt=actor(2,3,"enemies/bandit_thug",player);health(dummyTgt,500);
        rend.use(dummyTgt.getTile(),true);
        c.ok(!rend.m.Secondary,"rend Secondary reset after use ("+tag+")");
        // Serialize/deserialize container keeps a real one-handed cleaver in Offhand.
        local ser=::MSU.Class.SerializationEmulator(::MSU.System.Serialization.SerializationMetaData);
        bag.onSerialize(ser);
        local fl2=actor(3,3,"enemies/orc_bone_flayer");
        fl2.getItems().onDeserialize(::MSU.Class.DeserializationEmulator(ser.getMetaData(),ser.getData()));
        local oh2=fl2.getItems().getItemAtSlot(sl.Offhand);
        c.ok(oh2!=null && oh2.getID()=="weapon.orc_cleaver" && oh2.getCurrentSlotType()==sl.Offhand,"offhand cleaver persists in Offhand ("+tag+")");

        // 2. Wildman Skald (actor-gear #32 item 2).
        local sk=actor(4,3,"enemies/wildman_skald");
        F.frontAttributes(sk,"wildman_skald");
        F.frontEquipment(sk,"wildman_skald");
        local skW=sk.getItems().getItemAtSlot(sl.Mainhand), skS=sk.getItems().getItemAtSlot(sl.Offhand);
        c.ok(skW!=null && skW.getID()=="weapon.barbarians_crude_axe" || skW!=null && skW.ClassName=="crude_axe","skald crude_axe ("+tag+")");
        local skStam=(skS!=null && "BBF" in skS.m && skS.m.BBF!=null && "Original" in skS.m.BBF) ? skS.m.BBF.Original.StaminaModifier : (skS!=null ? skS.m.StaminaModifier : 0);
        c.ok(skS!=null && skS.ClassName=="wooden_shield" && skStam==-10 && skS.m.Value==100 && skS.isDroppedAsLoot(),"skald wooden_shield ("+tag+")");
        c.ok(sk.getSkills().hasSkill("actives.shieldwall") && sk.getSkills().hasSkill("actives.knock_back"),"skald shield skills ("+tag+")");
        c.ok(skS.getTooltip().len()>0,"skald shield tooltip ("+tag+")");
        if (affixesOn)
        {
            local skRec=B.EnsureBakedOnce(skS);
            if (skRec!=null) c.ok(!("RES_PHYSICAL" in skRec),"wooden_shield (-10) never rolls RES_PHYSICAL");
        }

        // 3. Frost Eagle Rider base stats & kit (actor-gear #32 item 3).
        local er=actor(5,3,"enemies/barbarian_frost_eagle_rider");
        F.frontAttributes(er,"barbarian_frost_eagle_rider");
        F.frontEquipment(er,"barbarian_frost_eagle_rider");
        local ep=er.getBaseProperties();
        c.eq(ep.Hitpoints,120,"eagle rider HP 120 ("+tag+")");
        c.eq(ep.Stamina,145,"eagle rider Stamina 145 ("+tag+")");
        c.eq(ep.Bravery,78,"eagle rider Bravery 78 ("+tag+")");
        c.eq(ep.Initiative,112,"eagle rider Initiative 112 ("+tag+")");
        c.eq(ep.MeleeSkill,73,"eagle rider MAtk 73 ("+tag+")");
        c.eq(ep.RangedSkill,72,"eagle rider RAtk 72 ("+tag+")");
        c.eq(ep.MeleeDefense,12,"eagle rider MDef 12 ("+tag+")");
        c.eq(ep.RangedDefense,14,"eagle rider RDef 14 ("+tag+")");
        c.eq(ep.ActionPoints,9,"eagle rider AP 9 ("+tag+")");
        local erMH=er.getItems().getItemAtSlot(sl.Mainhand), erBag=er.getItems().getAllItemsAtSlot(sl.Bag);
        c.ok(erMH!=null && erMH.ClassName=="heavy_throwing_axe","eagle rider throwing axe ("+tag+")");
        c.ok(erBag.len()>0 && erBag[0].ClassName=="crude_axe","eagle rider bag crude_axe ("+tag+")");

        // 4. kitArmor no BBFusion leak + 3 armor upgrades StaminaModifier sign & tooltips + F.ironScars (actor-gear #32/#35 items 4-5).
        local erBody=er.getItems().getItemAtSlot(sl.Body);
        c.ok(erBody!=null && !erBody.isDroppedAsLoot() && B.field(erBody,"BBF",null)==null,"kitArmor unbaked & no-drop ("+tag+")");
        local scar=actor(6,3,"enemies/orc_scar_snatcher");
        F.frontAttributes(scar,"orc_scar_snatcher");
        foreach (upSpec in [
            ["mammoth_fur_upgrade",45,2,"冰霜"],
            ["rock_shell_plate_upgrade",60,4,"物理"],
            ["tusk_shoulders_upgrade",55,3,"骑乘时冲撞"]
        ])
        {
            local arm=::new("scripts/items/armor/mail_shirt");
            arm.m.ConditionMax=130;arm.m.Condition=130;arm.m.StaminaModifier=-14;
            if (affixesOn) B.EnsureBakedOnce(arm);
            local cBefore=arm.m.ConditionMax, sBefore=arm.m.StaminaModifier;
            local up=::new("scripts/items/armor_upgrades/"+upSpec[0]);
            c.eq(up.m.StaminaModifier,upSpec[2],"upgrade positive StaminaModifier "+upSpec[0]+" ("+tag+")");
            local utt=up.getTooltip();
            c.ok(utt.len()>2,"upgrade self tooltip populated "+upSpec[0]+" ("+tag+")");
            arm.setUpgrade(up);
            c.eq(arm.m.ConditionMax,cBefore+upSpec[1],"upgrade ConditionMax +"+upSpec[1]+" "+upSpec[0]+" ("+tag+")");
            c.eq(arm.m.StaminaModifier,sBefore-upSpec[2],"upgrade makes armor heavier by -"+upSpec[2]+" "+upSpec[0]+" ("+tag+")");
            local att=arm.getTooltip();
            local foundText=false;
            foreach (row in att) if ("text" in row && row.text.find(upSpec[3])!=null) foundText=true;
            c.ok(foundText,"mounted armor tooltip includes "+upSpec[0]+" effect ("+tag+")");
            local oldB=scar.getItems().getItemAtSlot(sl.Body);
            if (oldB!=null) scar.getItems().unequip(oldB);
            scar.getItems().equip(arm);scar.getSkills().update();
            c.eq(F.tuskPauldrons(scar),upSpec[0]=="tusk_shoulders_upgrade","worn tusk shoulders "+upSpec[0]+" ("+tag+")");
            c.ok(F.ironScars(scar),"ironScars evaluates original -14 base weight despite "+upSpec[0]+" ("+tag+")");
        }

        // 5. B.tooltip tier colors, one affix per row, red values, and no redundant "（词条）" on weapon elemental affixes.
        if (affixesOn)
        {
            local pureRes=::new("scripts/items/armor/mail_shirt");
            local pureRec=B.capture(pureRes,"armor");
            pureRec.Stats={ TierID = 1, Kind = "armor", Keys = ["RES_FIRE"], RES_FIRE = 12 };
            pureRes.m.BBF <- pureRec;
            local ttPure=[], sep=" · ";B.tooltip(pureRes,ttPure);
            c.ok(ttPure.len()>0,"pure RES_ item emits tooltip row");
            local foundResLine=false;
            foreach (row in ttPure)
            {
                if ("id" in row && row.id==6220 && "text" in row)
                {
                    c.ok(row.text.len()<sep.len() || row.text.slice(row.text.len()-sep.len())!=sep,"B.tooltip has no dangling separator: "+row.text);
                    c.eq(row.text,::MSU.Text.color(B.TierColors[1],B.Quality[1]),"magic tier uses green frame hue");
                }
                if ("id" in row && row.id==9102 && "text" in row)
                {
                    foundResLine=true;
                    c.eq(row.text,"火焰抗性 "+::MSU.Text.colorNegative("+12%"),"armor RES_ affix value uses negative red");
                }
            }
            c.eq(foundResLine,true,"pure RES_ item emits colored resistance tooltip row");

            local rareSpear=::new("scripts/items/weapons/militia_spear");
            local rareRec=B.capture(rareSpear,"weapon");
            local rareOrig=rareRec.Original;
            rareRec.Stats={ TierID = 2, Kind = "weapon", Keys = ["DMG","IGN","ELEM_ICE"], DMG = 3, IGN = 1, ELEM_ICE = 4 };
            B.apply(rareSpear,rareRec);
            c.eq(rareSpear.m.RegularDamage,rareOrig.RegularDamage+3,"Version 2 DMG adds flat points to min damage");
            c.eq(rareSpear.m.RegularDamageMax,rareOrig.RegularDamageMax+3,"Version 2 DMG adds flat points to max damage");
            local ttWep=[];B.tooltip(rareSpear,ttWep);
            local foundTier=false, foundDmg=false, foundIgn=false, foundIce=false;
            foreach (row in ttWep)
            {
                if (!("id" in row) || !("text" in row)) continue;
                if (row.id==6220) { foundTier=true; c.eq(row.text,::MSU.Text.color(B.TierColors[2],B.Quality[2]),"rare tier uses blue frame hue"); }
                if (row.id==6221) { foundDmg=true; c.eq(row.text,"伤害 "+::MSU.Text.colorNegative("+3"),"Version 2 DMG affix shows flat red value without %"); }
                if (row.id==6222) { foundIgn=true; c.eq(row.text,"穿甲伤害比例 "+::MSU.Text.colorNegative("+1%"),"IGN affix on its own red-valued row"); }
                if (row.id==9123)
                {
                    foundIce=true;
                    c.eq(row.text,"冰霜附伤 "+::MSU.Text.colorNegative("+4"),"weapon ELEM_ affix drops （词条） and uses red value");
                    c.eq(row.text.find("词条"),null,"weapon ELEM_ affix contains no redundant 词条");
                }
            }
            c.ok(foundTier && foundDmg && foundIgn && foundIce,"rare spear emits tier, separate DMG/IGN rows, and clean ELEM_ICE row");

            // Legacy Version 1 save records keep percentage DMG calculation and "%" suffix.
            local oldSpear=::new("scripts/items/weapons/militia_spear");
            local oldRec=B.capture(oldSpear,"weapon");
            local oldOrig=oldRec.Original;
            oldRec.Version=1;
            oldRec.Stats={ TierID = 2, Kind = "weapon", Keys = ["DMG"], DMG = 3 };
            B.apply(oldSpear,oldRec);
            c.eq(oldSpear.m.RegularDamage,oldOrig.RegularDamage+B.change(oldOrig.RegularDamage,3),"Version 1 DMG keeps legacy percent min");
            c.eq(oldSpear.m.RegularDamageMax,oldOrig.RegularDamageMax+B.change(oldOrig.RegularDamageMax,3),"Version 1 DMG keeps legacy percent max");
            local ttOld=[];B.tooltip(oldSpear,ttOld);
            local foundOldDmg=false;
            foreach (row in ttOld)
                if ("id" in row && row.id==6221 && "text" in row) { foundOldDmg=true; c.eq(row.text,"伤害 "+::MSU.Text.colorNegative("+3%"),"Version 1 DMG tooltip keeps % suffix"); }
            c.eq(foundOldDmg,true,"Version 1 DMG tooltip row verified");

            // Negative flat DMG is clamped to >= 1 for positive-damage weapons.
            local negSpear=::new("scripts/items/weapons/militia_spear");
            local negRec=B.capture(negSpear,"weapon");
            negRec.Stats={ TierID = 1, Kind = "weapon", Keys = ["DMG"], DMG = -99 };
            B.apply(negSpear,negRec);
            c.eq(negSpear.m.RegularDamage,1,"negative flat DMG clamps min damage to 1");
            c.eq(negSpear.m.RegularDamageMax,1,"negative flat DMG clamps max damage to 1");

            // Verify Light vs Heavy DMG bands are wired as configured.
            c.eq(B.Bands.DmgLight[0][0],1,"DmgLight T1 min=1"); c.eq(B.Bands.DmgLight[3][1],7,"DmgLight T4 max=7");
            c.eq(B.Bands.DmgHeavy[0][0],2,"DmgHeavy T1 min=2"); c.eq(B.Bands.DmgHeavy[3][1],10,"DmgHeavy T4 max=10");

            // Faction shop mount exclusions and tier multipliers (keeping def.Value intact).
            local fhShop=::PaleSovereign.FH;
            foreach (banned in ["serpent_mount","carrion_vulture","desert_eagle","golden_eagle"])
                c.eq(fhShop.Catalog.south.find(banned),null,"south catalog excludes "+banned);
            c.eq(fhShop.Catalog.south.find("camel")!=null && fhShop.Catalog.south.find("war_camel")!=null,true,"south catalog keeps camel and war_camel");
            local mkHub=function(kind) { return { Kind=kind, Destroyed=false, Frozen=false, State="", Balance={ WarhorsePool=200, SkyAeriePool=200, CamelSerpentPool=200, EaglePool=200, BatBrood=200, WolfPack=200, SpiderBrood=200 } }; };
            c.eq(fhShop.goodInfo(mkHub("north"),"nag").Price,2450,"north T1 nag 350*7.0=2450");
            c.eq(fhShop.goodInfo(mkHub("north"),"warhorse").Price,4400,"north T2 warhorse 800*5.5=4400");
            c.eq(fhShop.goodInfo(mkHub("north"),"knight_warhorse").Price,6400,"north T3 knight_warhorse 1600*4=6400");
            c.eq(fhShop.goodInfo(mkHub("north"),"royal_gryphon").Price,25200,"north T4 royal_gryphon 6300*4=25200");
            c.eq(fhShop.goodInfo(mkHub("south"),"camel").Price,2660,"south T1 camel 380*7.0=2660");
            c.eq(fhShop.goodInfo(mkHub("south"),"war_camel").Price,4675,"south T2 war_camel 850*5.5=4675");
            c.eq(fhShop.goodInfo(mkHub("court"),"cave_bat").Price,4600,"court cave_bat fixed at 4600 (2x vampiric_bat_mount)");
            c.eq(fhShop.goodInfo(mkHub("court"),"giant_spider").Price,7000,"court T3 giant_spider 1750*4=7000");
            c.eq(::PaleSovereign.Mounts.Mounts.nag.Value,350,"def.Value stays untouched for nag");
            c.eq(::PaleSovereign.Mounts.Mounts.cave_bat.Value,550,"def.Value stays untouched for cave_bat");

            local legWep=::new("scripts/items/weapons/militia_spear");
            local legRec=B.capture(legWep,"weapon");
            legRec.Stats={ TierID = 4, Kind = "weapon", Keys = ["DUR"], DUR = -7 };
            legWep.m.BBF <- legRec;
            local ttLeg=[];B.tooltip(legWep,ttLeg);
            local foundLeg=false, foundDur=false;
            foreach (row in ttLeg)
            {
                if (!("id" in row) || !("text" in row)) continue;
                if (row.id==6220) { foundLeg=true; c.eq(row.text,::MSU.Text.color(B.TierColors[4],B.Quality[4]),"legendary tier uses gold frame hue"); }
                if (row.id==6221) { foundDur=true; c.eq(row.text,"耐久 "+::MSU.Text.colorNegative("-7%"),"negative DUR affix on its own red-valued row"); }
            }
            c.ok(foundLeg && foundDur,"legendary tier and negative affix rows verified");
            c.eq(::MSU.Text.color(B.TierColors[3],B.Quality[3]).find("#8f2cd6")!=null,true,"unique tier uses purple frame hue");
        }
        local obPlate=::new("scripts/items/armor/legendary/pale_ancient_obelisk_plate");
        local skelP=actor(7,3,"enemies/orc_young");
        skelP.getItems().equip(obPlate);skelP.getSkills().update();
        c.ok(E.sheet(skelP).Raw[0]>=10,"pale_ancient_obelisk_plate grants innate +10 phys resist ("+tag+")");
    }
    local function polishA5B3B4(c)
    {
        local a=actor(2,1,"enemies/bandit_thug",player);
        // 1. A5: Rock unhold fracture via hammer 29/30, thunder/acid Wear+HP 24/25, and shock/acid 1->2 stacks (with & without mastery).
        local ham=equipped(a,weapons+"warhammer",::Const.ItemSlot.Mainhand);
        local hSk=a.getSkills().getSkillByID("actives.hammer");
        foreach (rkKey in ["wild_rock_unhold","orc_rock_unhold"])
        {
            local rk=actor(1,1,"enemies/"+rkKey);
            local rec29={Sheet=E.sheet(rk),PhysicalWear=29,PhysicalHP=0,Wear=E.zero(),HP=E.zero()};
            E.afterWear(rk,a,hSk,rec29);
            c.ok(!rk.getSkills().hasSkill("effects.fh_rock_fracture"),"A5 hammer 29 wear does not crack "+rkKey);
            local rec30={Sheet=E.sheet(rk),PhysicalWear=30,PhysicalHP=0,Wear=E.zero(),HP=E.zero()};
            E.afterWear(rk,a,hSk,rec30);
            c.ok(rk.getSkills().hasSkill("effects.fh_rock_fracture"),"A5 hammer 30 wear cracks "+rkKey);
            rk.getSkills().removeByID("effects.fh_rock_fracture");

            foreach (col in [4,5])
            {
                local lowW=E.zero(), lowH=E.zero();lowW[col]=12;lowH[col]=12;
                E.afterWear(rk,a,null,{Sheet=E.sheet(rk),PhysicalWear=0,PhysicalHP=0,Wear=lowW,HP=lowH});
                c.ok(!rk.getSkills().hasSkill("effects.fh_rock_fracture"),"A5 col "+col+" total 24 does not crack "+rkKey);
                local hiW=E.zero(), hiH=E.zero();hiW[col]=10;hiH[col]=15;
                E.afterWear(rk,a,null,{Sheet=E.sheet(rk),PhysicalWear=0,PhysicalHP=0,Wear=hiW,HP=hiH});
                c.ok(rk.getSkills().hasSkill("effects.fh_rock_fracture"),"A5 col "+col+" total 25 cracks "+rkKey);
                rk.getSkills().removeByID("effects.fh_rock_fracture");

                foreach (mastery in [false,true])
                {
                    local mPerk=null;
                    if (mastery) { mPerk=::new("scripts/skills/perks/perk_elem_mastery"); a.getSkills().add(mPerk); }
                    E.stack(rk,a,null,col,E.newAction(),::Const.BodyPart.Body);
                    c.ok(!rk.getSkills().hasSkill("effects.fh_rock_fracture"),"A5 col "+col+" 1 stack does not crack (mastery="+mastery+")");
                    E.stack(rk,a,null,col,E.newAction(),::Const.BodyPart.Body);
                    c.ok(rk.getSkills().hasSkill("effects.fh_rock_fracture"),"A5 col "+col+" 2nd stack cracks (mastery="+mastery+")");
                    rk.getSkills().removeByID("effects.fh_rock_fracture");
                    rk.getSkills().removeByID("effects."+E.Status[col]);
                    if (mPerk!=null) a.getSkills().remove(mPerk);
                }
            }
            T.despawnUnit(rk);actors.pop();
        }

        // 2. B3a: Wyvern egg & high-tier oil x3 blueprints + full-stash onCraft safety.
        local stash=::World.Assets.getStash();
        foreach (bpId in ["blueprint.fh_oil_acid_egg","blueprint.fh_oil_thunder","blueprint.fh_oil_necro","blueprint.fh_oil_holy"])
        {
            local bp=::World.Crafting.getBlueprint(bpId);
            c.ok(bp!=null && bp.getName().find("×3")!=null,"B3a x3 oil blueprint "+bpId);
        }
        local fillers=[], wasRes=stash.isResizable();
        while (stash.hasEmptySlot() && fillers.len()<400)
        {
            local fi=::new("scripts/items/accessory/bandage_item");
            stash.add(fi);fillers.push(fi);
        }
        c.ok(!stash.hasEmptySlot(),"B3a stash filled for x3 craft");
        local countAcid=function()
        {
            local n=0;
            foreach (it in stash.getItems()) if (it!=null && !::MSU.isNull(it) && it.getID()=="misc.fh_oil_acid") ++n;
            return n;
        };
        local beforeAcid=countAcid();
        local eggBp=::World.Crafting.getBlueprint("blueprint.fh_oil_acid_egg");
        eggBp.onCraft(stash);
        c.eq(countAcid(),beforeAcid+3,"B3a full-stash egg blueprint adds 3 acid oils");
        c.eq(stash.isResizable(),wasRes,"B3a stash resizable restored after full-stash craft");
        local removed=0;
        foreach (it in clone stash.getItems())
            if (removed<3 && it!=null && !::MSU.isNull(it) && it.getID()=="misc.fh_oil_acid") { stash.remove(it); ++removed; }
        foreach (fi in fillers) stash.remove(fi);

        // 3. B3b: Three-tribe field mechanism candidates, idempotent install, totem -8/-12 backlash, mushroom 2 AP drink.
        local mire=F.getHub("orc_mirefang"), scar=F.getHub("orc_skullsplitter");
        local oldActive=F.Active;
        local mkLocal=function(hub,siteType,guard)
        {
            local id="g21.loc."+siteType;
            F.D.Front.Camps[id] <- {ID=0,Home=hub.UID,Guard=guard,Members=[]};
            local b=F.battleSession("g21."+siteType,hub,"party",enemy);
            b.LocalID <- id;b.SiteType <- siteType;
            return b;
        };
        local cTent=F.fieldMechanismCandidate(mkLocal(mire,"location.orc_sea_of_tents",true),mire);
        c.ok(cTent!=null && cTent.Key=="totem" && cTent.Chance==65,"B3b mirefang tentCity -> totem 65%");
        local cSett=F.fieldMechanismCandidate(mkLocal(scar,"location.orc_settlement",true),scar);
        c.ok(cSett!=null && cSett.Key=="mushroom" && cSett.Chance==65,"B3b skullsplitter settlement -> mushroom 65%");
        local cCamp=F.fieldMechanismCandidate(mkLocal(scar,"location.orc_camp",true),scar);
        c.eq(cCamp,null,"B3b tier-1 orc_camp -> no mechanism");
        foreach (k in ["g21.loc.location.orc_sea_of_tents","g21.loc.location.orc_settlement","g21.loc.location.orc_camp"])
            if (k in F.D.Front.Camps) delete F.D.Front.Camps[k];

        local bExp=F.battleSession("g21.exp",mire,"party",enemy);
        bExp.Group="g21.party.exp";
        F.D.Parties[bExp.Group] <- {UID=bExp.Group,Source=mire.UID,Kind="expedition",Members=[]};
        local cExp=F.fieldMechanismCandidate(bExp,mire);
        c.ok(cExp!=null && cExp.Key=="totem" && cExp.Chance==45,"B3b expedition -> totem 45%");
        local bPat=F.battleSession("g21.pat",mire,"party",enemy);
        bPat.Group="g21.party.pat";
        F.D.Parties[bPat.Group] <- {UID=bPat.Group,Source=mire.UID,Kind="patrol",Members=[]};
        c.eq(F.fieldMechanismCandidate(bPat,mire),null,"B3b patrol -> no mechanism");
        local guardOrc=actor(3,2,"enemies/orc_young");
        local liveBefore=F.activeCount();
        bExp.Actors.g0 <- ::MSU.asWeakTableRef(guardOrc);
        bExp.ObjectiveRoll <- 99;
        F.installObjectives(bExp);
        c.ok("Objectives" in bExp && bExp.Objectives.len()==0,"B3b ObjectiveRoll=99 yields empty Objectives");
        local bExp2=F.battleSession("g21.exp2",mire,"party",enemy);
        bExp2.Group=bExp.Group;bExp2.ObjectiveRoll <- 1;
        bExp2.Actors.g0 <- ::MSU.asWeakTableRef(guardOrc);
        F.installObjectives(bExp2);
        c.ok("Objectives" in bExp2 && "totem" in bExp2.Objectives,"B3b ObjectiveRoll=1 installs totem objective");
        c.eq(F.activeCount(),liveBefore,"B3b mechanism adds 0 actor entity slots");
        if ("Objectives" in bExp2 && "totem" in bExp2.Objectives) bExp2.Objectives.totem.Tile.removeObject();
        delete F.D.Parties[bExp.Group];delete F.D.Parties[bPat.Group];

        // Totem -8 normal weapon vs -12 + stun enemy shaman (not friendly raised orc) on 2H axe.
        local sham=actor(4,2,"enemies/orc_shaman"), frOrc=actor(4,3,"bgp_undead/bgp_undead_orc_scar_snatcher",player);
        local totTile=::Tactical.getTileSquare(arena.X+3,arena.Y+1);
        local oNorm={Key="totem",Tile=totTile,Broken=false,HP=1,Armor=0};
        equipped(a,weapons+"arming_sword",::Const.ItemSlot.Mainhand);
        c.ok(F.damageMechanism(oNorm,a),"B3b normal weapon breaks totem");
        c.ok(!sham.getSkills().hasSkill("effects.stunned"),"B3b normal weapon does not stun orc_shaman");
        local oHeavy={Key="totem",Tile=totTile,Broken=false,HP=1,Armor=0};
        equipped(a,weapons+"barbarians/heavy_rusty_axe",::Const.ItemSlot.Mainhand);
        c.ok(F.damageMechanism(oHeavy,a),"B3b 2H axe breaks totem");
        c.ok(sham.getSkills().hasSkill("effects.stunned"),"B3b 2H axe stuns enemy orc_shaman");
        c.ok(!frOrc.getSkills().hasSkill("effects.stunned"),"B3b totem backlash spares friendly raised orc");

        // Mushroom barrel drink: AP=1 denied, AP=9 consumes 2 AP -> 7 and grants fh_mushroom.
        local drinker=actor(5,1,"enemies/orc_scar_snatcher");
        F.frontAttributes(drinker,"orc_scar_snatcher");
        local mushTile=::Tactical.getTileSquare(arena.X+5,arena.Y+2);
        local bMush=F.battleSession("g21.mush",scar,"party",enemy);
        bMush.Objectives <- {};
        F.Active=bMush;
        c.ok(F.addObjective(bMush,"mushroom",mushTile,scar),"B3b spawn mushroom barrel");
        drinker.setActionPoints(1);
        c.ok(!F.drinkMushroom(drinker) && !bMush.Objectives.mushroom.Broken,"B3b AP=1 cannot drink mushroom");
        drinker.setActionPoints(9);
        c.ok(F.drinkMushroom(drinker) && bMush.Objectives.mushroom.Broken,"B3b AP=9 drinks mushroom");
        c.eq(drinker.getActionPoints(),7,"B3b mushroom costs 2 AP (9->7)");
        c.ok(drinker.getSkills().hasSkill("effects.fh_mushroom"),"B3b drinker gains fh_mushroom effect");
        F.Active=oldActive;

        // 4. B4: Dual-wield dual-element weapons + 2 bottles of same oil -> exactly 4 ordered non-duplicate skills.
        local bro=actor(6,2,"player",player), sl=::Const.ItemSlot;
        local wMain=equipped(bro,weapons+"arming_sword",sl.Mainhand);
        E.temper(wMain,"Fire",5,8);
        wMain.m.BBF <- { Version = 2, Kind = "weapon", Original = B.capture(wMain,"weapon"), Stats = { TierID = 1, Kind = "weapon", Keys = ["ELEM_ICE"], ELEM_ICE = 6 } };
        local wOff=equipped(bro,weapons+"fh_orc_offhand_cleaver",sl.Offhand);
        E.temper(wOff,"Acid",5,8);
        wOff.m.BBF <- { Version = 2, Kind = "weapon", Original = B.capture(wOff,"weapon"), Stats = { TierID = 1, Kind = "weapon", Keys = ["ELEM_NECRO"], ELEM_NECRO = 6 } };
        local oil1=::new("scripts/items/misc/fh_oil_thunder"), oil2=::new("scripts/items/misc/fh_oil_thunder");
        bro.getItems().addToBag(oil1);bro.getItems().addToBag(oil2);
        bro.getSkills().update();
        local getOilSkills=function()
        {
            local out=[];
            foreach (sk in bro.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
                if (sk.getID().find("actives.fh_apply_oil_thunder_")==0 && !sk.isHidden()) out.push(sk);
            return out;
        };
        local visOil=getOilSkills();
        c.eq(visOil.len(),4,"B4 dual 2-elem + 2 bottles exposes exactly 4 deduplicated oil skills");
        if (visOil.len()==4)
        {
            c.eq(visOil[0].getID(),"actives.fh_apply_oil_thunder_main_fire","B4 slot 0 main_fire");
            c.eq(visOil[1].getID(),"actives.fh_apply_oil_thunder_main_ice","B4 slot 1 main_ice");
            c.eq(visOil[2].getID(),"actives.fh_apply_oil_thunder_off_acid","B4 slot 2 off_acid");
            c.eq(visOil[3].getID(),"actives.fh_apply_oil_thunder_off_necro","B4 slot 3 off_necro");
            local ttText="";
            foreach (row in visOil[0].getTooltip()) if ("text" in row) ttText+=row.text;
            c.ok(ttText.find("主手")!=null && ttText.find("临时覆盖")!=null,"B4 oil tooltip describes hand and override");
            bro.setActionPoints(9);
            c.ok(visOil[0].use(bro.getTile(),true),"B4 apply oil to mainhand replacing fire");
            local afterOil=getOilSkills();
            c.eq(afterOil.len(),3,"B4 2nd bottle seamlessly exposes remaining 3 oil skills");
        }
    }
    local function v60CombatFixesAndFollowers(c, onDone)
    {
        local Fl=S.Flight, origFL=S.followerLevel, mockFL={};
        S.followerLevel=@(k) (k in mockFL)?mockFL[k]:0;
        local cavVictim=null, startTileID=-1, pushCtx=null;
        try
        {

        // 1. V1: 1-durability mount & 1-armor barding with pale_soul_33 or spider fire resist never lock immortal.
        local atk=actor(7,2,"enemies/bandit_raider",player);
        local rider1=actor(2,2,"enemies/bandit_raider",enemy);
        rider1.getBaseProperties().Hitpoints=200;rider1.getSkills().update();rider1.setHitpoints(200);
        equipped(rider1,"scripts/items/armor/linen_tunic",::Const.ItemSlot.Body);
        local soul33=::new("scripts/skills/effects/pale_pet_trait");soul33.configure(33);
        rider1.getSkills().add(soul33);
        local rHorse=M.newRecord("warhorse",{SkipTraits=true,Source="v1",FactoryGiven=true});
        c.ok(M.putArmor(rHorse,M.newArmorRecord("mail_barding",{Source="v1"})),"V1 attach mail_barding");
        rHorse.Dur=1;rHorse.ArmorVal=1;
        local st1=M.attach(rider1,rHorse);
        local h1=clone ::Const.Tactical.HitInfo;
        h1.BodyPart=::Const.BodyPart.Body;h1.DamageRegular=80;h1.DamageArmor=60;h1.DamageDirect=0.25;h1.BodyDamageMult=1.0;h1.Tile=rider1.getTile();
        h1.PaleMountPhysical <- true;
        rider1.onDamageReceived(atk,null,h1);
        c.eq(st1.Record.Dur,0,"V1 1-durability mount with pale_soul_33 dies cleanly");
        c.ok(st1.Destroyed,"V1 destroyed flag true on 1-durability mount");
        c.eq(st1.Record.ArmorVal,0,"V1 1-armor barding with pale_soul_33 breaks cleanly");
        local spSp=M.split({HP=30,Wear=0,Share=35,Durability=1,Saddle=0,Direct=0.0,Kind="normal",LossMult=0.75,SaddleLossMult=1.0});
        c.eq(spSp.DurabilityLoss,1,"V1 1-durability spider under 0.75 mult dies cleanly");
        local spTide=M.split({HP=40,Wear=0,Share=35,Durability=10,Saddle=0,Direct=0.0,Kind="normal",LossMult=1.15,SaddleLossMult=1.0});
        c.eq(spTide.DurabilityLoss,10,"V1 tide crossbow x1.15 clamps cleanly to 10 without overflow");

        // 2. V2: Cross-layer morale isolation (MV_getMoraleCheckSupport / Threat).
        local gBro=actor(5,3,"player",player);
        local airAlly1=actor(5,2,"enemies/frost_eagle",player);
        local airAlly2=actor(6,3,"enemies/frost_eagle",player);
        local airFoe=actor(4,3,"enemies/frost_eagle",enemy);
        local fleeFoe=actor(5,4,"enemies/bandit_thug",enemy);
        Fl.enterAirborne(airAlly1,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="v2"});
        Fl.enterAirborne(airAlly2,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="v2"});
        Fl.enterAirborne(airFoe,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="v2"});
        fleeFoe.setMoraleState(::Const.MoraleState.Fleeing);
        c.eq(gBro.MV_getMoraleCheckSupport(1,0),0,"V2 positive morale check support == 0 even with adjacent airborne allies");
        c.eq(gBro.MV_getMoraleCheckThreat(-1,0),0,"V2 ground morale threat ignores airborne enemy and fleeing ground enemy");

        // 3. V3 & M3: Ground fire uses 75% saddle armor share; dead mount zero phantom reduction; 1-dur overflow returns to rider; Flamewing P2 clears wing injury; null-source FHElem penetrates airborne.
        local fireTarget=actor(8,2,"enemies/bandit_raider",enemy);
        local rArm=M.newRecord("warhorse",{SkipTraits=true,Source="v3",FactoryGiven=true});
        c.ok(M.putArmor(rArm,M.newArmorRecord("mail_barding",{Source="v3"})),"V3 attach mail_barding");
        local stArm=M.attach(fireTarget,rArm);
        local armBefore=stArm.Record.ArmorVal;
        local hSurf=clone ::Const.Tactical.HitInfo;
        hSurf.BodyPart=::Const.BodyPart.Body;hSurf.DamageRegular=50;hSurf.DamageArmor=50;hSurf.DamageDirect=0.1;hSurf.BodyDamageMult=1.0;hSurf.Tile=fireTarget.getTile();
        hSurf.FHSurface <- "fire";
        fireTarget.onDamageReceived(atk,null,hSurf);
        c.ok(stArm.Record.ArmorVal<armBefore,"V3 ground fire hits mount barding armor first (not bypassed)");
        // Dead mount (Dur==0) with share=true gives zero phantom elemental reduction.
        local deadMountRider=actor(8,4,"enemies/bandit_raider",enemy);
        local rDead=M.newRecord("tundra_mammoth",{SkipTraits=true,Source="v3dead",FactoryGiven=true});
        local stDead=M.attach(deadMountRider,rDead);
        stDead.Record.Dur=0;
        local dealtDead=E.deal(deadMountRider,atk,null,4,40,"direct",0,false,null,true);
        c.ok(dealtDead>=38,"V3 dead mount with share=true gives zero phantom elemental reduction (applied="+dealtDead+")");
        // 1-durability mount with share=true dies and returns overflow elemental damage to rider.
        local lowMountRider=actor(2,4,"enemies/bandit_raider",enemy);
        lowMountRider.getBaseProperties().Hitpoints=200;lowMountRider.getSkills().update();lowMountRider.setHitpoints(200);
        local rLow=M.newRecord("tundra_mammoth",{SkipTraits=true,Source="v3low",FactoryGiven=true});
        rLow.Dur=1;
        local stLow=M.attach(lowMountRider,rLow);
        local dealtLow=E.deal(lowMountRider,atk,null,4,60,"direct",0,false,null,true);
        c.eq(stLow.Record.Dur,0,"V3 1-durability mount killed by split elemental hit");
        c.ok(dealtLow>=55,"V3 overflow elemental damage returns to rider (applied="+dealtLow+")");
        // Flamewing Boss P2 clears pale_wing_injury_effect & calcShouldHaveWingInjury skips PermanentGrounded.
        local fw=actor(9,2,"enemies/bp_flamewing_wyvern_boss",enemy);
        fw.getSkills().add(::new("scripts/skills/effects/pale_wing_injury_effect"));
        fw.setHitpoints(::Math.max(1,(fw.getHitpointsMax()*0.25).tointeger()));
        fw.triggerEnragedPhase2();
        c.ok(!fw.getSkills().hasSkill("effects.pale_wing_injury_effect"),"M3 Flamewing P2 removes pale_wing_injury_effect");
        c.ok(!Fl.calcShouldHaveWingInjury(fw),"M3 calcShouldHaveWingInjury skips PermanentGrounded boss at 25% HP");
        // Airborne null-source FHElem damage penetrates while pure cliff fall returns 0.
        local hpAirBefore=airFoe.getHitpoints();
        E.deal(airFoe,null,null,2,25,"direct",0,false);
        c.ok(airFoe.getHitpoints()<hpAirBefore,"M3 airborne null-source FHElem damage penetrates");
        local hpFallBefore=airFoe.getHitpoints();
        airFoe.onDamageReceived(null,null,M.makeHit(30,1.0));
        c.eq(airFoe.getHitpoints(),hpFallBefore,"M3 airborne pure cliff fall still returns 0");

        // Bone binding in camp remains independent of combat resurrection.
        c.eq(M.Content.BoneBindMap.tundra_mammoth,"undead_mammoth","tundra mammoth bone binding");
        c.eq(M.Content.BoneBindMap.war_mammoth,"dread_war_mammoth","war mammoth bone binding");
        local TL=::Const.Companions.TypeList, AC=::AC_PH_Compat, NP=::BGP.NecroPet;
        foreach (lk in ["Direwolf","Snake","Spider","Schrat","Noodle","WildWyvern","WildGiantSpider","WildTundraMammoth","WildRockUnhold","OrcBogUnhold"])
            if (lk in TL) c.ok(!NP.usesUndeadInjuryPool(TL[lk]),"V5 living pet "+lk+" usesUndeadInjuryPool==false");
        if ("BGP_wild_tundra_mammoth" in TL) c.ok(NP.usesUndeadInjuryPool(TL.BGP_wild_tundra_mammoth),"V5 undead mammoth uses undead injury pool");
        local snakeIDs=AC.getValidLivingPermanentInjuries(TL.Snake).map(@(p) p[0]);
        c.ok(snakeIDs.find("injury.missing_eye")!=null,"O5 living snake keeps eye injury");
        foreach (badInj in ["injury.broken_knee","injury.broken_elbow_joint","injury.maimed_foot","injury.missing_finger","injury.missing_ear","injury.missing_nose"])
            c.eq(snakeIDs.find(badInj),null,"O5 living snake excludes "+badInj);
        c.eq(AC.getValidLivingPermanentInjuries(TL.Schrat).len(),3,"O5 living schrat has 3 limb injuries");
        local wyvIDs=AC.getValidLivingPermanentInjuries(TL.WildWyvern).map(@(p) p[0]);
        c.ok(wyvIDs.find("injury.missing_finger")==null && wyvIDs.find("injury.weakened_heart")!=null,"O5 living wyvern excludes finger and keeps weakened_heart");
        local pDummy=actor(3,6,"bgp_pet/bgp_pet_wild_tundra_mammoth",player);
        local alienPaths=[
            "scripts/skills/effects/direwolf_resolve_effect",
            "scripts/skills/actives/pale_flamewing_bite",
            "scripts/skills/actives/pale_flamewing_breath",
            "scripts/skills/actives/pale_flamewing_tail",
            "scripts/skills/actives/pale_bat_tide",
            "scripts/skills/actives/fh_wyvern_howl",
            "scripts/skills/actives/orc_scar_bone_shard",
            "scripts/skills/perks/perk_battle_forged"
        ];
        local removed=[];
        foreach (sp in alienPaths) { local sk=::new(sp); pDummy.getSkills().add(sk); removed.push(sk.getID()); }
        AC.stripEnemySkills(pDummy);
        foreach (id in removed) c.ok(!pDummy.getSkills().hasSkill(id),"foreign or boss skill removed "+id);
        foreach (id in ["racial.tundra_mammoth","actives.mammoth_stomp","actives.mammoth_wild_sweep","actives.mammoth_wild_charge"])
            c.ok(pDummy.getSkills().hasSkill(id),"native mammoth skill "+id);
        local spearman=actor(10,4,"player",player);
        equipped(spearman,weapons+"fighting_spear",::Const.ItemSlot.Mainhand);
        spearman.setActionPoints(9);
        local hoverFoe=actor(10,3,"enemies/frost_eagle",enemy);
        Fl.enterAirborne(hoverFoe,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="m1"});
        c.ok(M.canBrace(spearman,rider1),"M1 ground spearman canBrace ignores adjacent airborne enemy");
        local vult=actor(10,6,"enemies/bp_ash_vulture",player);
        local scavSk=vult.getSkills().getSkillByID("actives.pale_vulture_scavenge");
        if (scavSk!=null && "isValidScavengeCorpseTile" in scavSk)
        {
            local corpseBox={Corpse={IsConsumable=true}};
            local mockTile={
                IsCorpseSpawned=true,
                Properties={ has=@(k) k=="Corpse", get=@(k) corpseBox.Corpse }
            };
            c.ok(scavSk.isValidScavengeCorpseTile(mockTile),"M5 vulture scavenge allows clean consumable corpse");
            foreach (flagKey in ["BGP_Unconscious","BGP_Guard","PaleShot","BGP_Consumed"])
            {
                local fakeCorpse={IsConsumable=true};
                fakeCorpse[flagKey] <- true;
                corpseBox.Corpse=fakeCorpse;
                c.ok(!scavSk.isValidScavengeCorpseTile(mockTile),"M5 vulture scavenge blocks "+flagKey);
            }
        }
        local mamBro=actor(1,1,"player",player);
        M.attach(mamBro,M.newRecord("tundra_mammoth",{SkipTraits=true,Source="m8",FactoryGiven=true}));
        local mRacial=mamBro.getSkills().getSkillByID("racial.pale_mounted");
        local sawMinus5=false;
        if (mRacial!=null) foreach (row in mRacial.getTooltip()) if ("text" in row && row.text.find("远程防御")!=null && row.text.find("-5")!=null) sawMinus5=true;
        c.ok(sawMinus5,"M8 mammoth pale_mounted_racial tooltip shows -5 RangedDefense");
        local flyerGround=actor(8,6,"enemies/frost_eagle",player);
        Fl.landActor(flyerGround,"test",null,0);
        local adj1=actor(7,6,"enemies/bandit_thug",enemy);
        local adj2=actor(9,6,"enemies/bandit_thug",enemy);
        local adj3=actor(8,5,"enemies/bandit_thug",enemy);
        adj3.getSkills().add(::new("scripts/skills/effects/stunned_effect"));
        adj3.getSkills().update();
        c.eq(Fl.getTakeOffBlock(flyerGround),null,"O2 stunned enemy excluded from 3-enemy take-off crowd block");

        // 5. V6 mammothPush cavalry & M4 bog unhold frontier field + V8a Plan A AI arbitration tables.
        local mamPushA=actor(4,6,"enemies/wild_tundra_mammoth",player);
        cavVictim=actor(5,6,"enemies/bandit_raider",enemy);
        M.attach(cavVictim,M.newRecord("warhorse",{SkipTraits=true,Source="v6",FactoryGiven=true}));
        startTileID=cavVictim.getTile().ID;
        pushCtx={Ram={Total=60},Blocked=false};
        F.mammothPush(mamPushA,cavVictim,null,pushCtx);
        c.eq(M.Battle.FreeMove,null,"V6 mammothPush clears FreeMove synchronously");
        local bog=actor(11,5,"enemies/orc_bog_unhold",enemy);
        c.ok(F.hasFrontierActorsOnField(),"M4 hasFrontierActorsOnField detects orc_bog_unhold");
        F.ensurePlayerFrontierField();
        c.ok(gBro.getSkills().hasSkill("effects.fh_frontier_field"),"M4 ensurePlayerFrontierField attaches fh_frontier_field");
        foreach (pm in ["throw_net","rotate_rescue","reequip_main","hazard_step","indomitable"])
            c.ok(pm in M.AI.ProtectedFrontlineModes,"V8a ProtectedFrontlineModes has "+pm);
        foreach (hm in ["rotate_rescue","shieldwall","local_stow_offhand"])
            c.ok(hm in M.AI.HoldModes,"V8a HoldModes has "+hm);
        c.ok(!M.AI.isFrontlineBlocked({m={Mode="rotate_rescue"}},true,100.0),"V8a isFrontlineBlocked never zeros rotate_rescue");

        // 6. Track 1 + Track 3 Followers Combat: Embalmer 1/5, Blood Steward 2, Banshee 1, Wight Captain 4/5, Elemental off gate, mount zero follower resist.
        local zBro=actor(1,5,"player",player);
        zBro.getFlags().set("undead",true);zBro.getFlags().set("PalePermanentUndead",true);
        local ghBro=actor(1,6,"player",player);
        ghBro.getFlags().set("undead",true);ghBro.getFlags().set("PalePermanentUndead",true);ghBro.getFlags().set("PaleGhost",true);
        c.ok(S.isZombieFamily(zBro) && S.isGhostFamily(ghBro),"follower lineage flags recognized for zombie & ghost");
        local zBase=E.sheet(zBro), ghBase=E.sheet(ghBro), livBase=E.sheet(gBro);
        mockFL.embalmer <- 5;mockFL.blood_steward <- 2;mockFL.banshee <- 1;mockFL.wight_captain <- 5;
        local zBuff=E.sheet(zBro), ghBuff=E.sheet(ghBro), livBuff=E.sheet(gBro);
        c.eq(zBuff.Values[2],::Math.min(60,zBase.Values[2]+15),"Embalmer Lv1 zombie Fire resist +15%");
        c.eq(zBuff.Values[0],::Math.min(50,zBase.Values[0]+10),"Embalmer Lv5 zombie Physical resist +10% (cap 50%)");
        c.eq(zBuff.Values[6],::Math.min(60,zBase.Values[6]+10),"Blood Steward Lv2 roster Holy resist +10% (zombie)");
        c.eq(livBuff.Values[6],::Math.min(60,livBase.Values[6]+10),"Blood Steward Lv2 roster Holy resist +10% (living)");
        c.eq(ghBuff.Values[1],ghBase.Values[1]+10,"Banshee Lv1 ghost Magic resist +10%");
        c.eq(E.mountSheet(M.getState(mamBro)).Values[0],0,"Mount receives 0 physical resistance from followers");
        local oldElemLock=F.D.Locked.ElementalPhys;
        F.D.Locked.ElementalPhys=false;
        local zOff=E.sheet(zBro);
        c.eq(zOff.Values[2],0,"ElementalPhys=false safely disables follower Fire resist");
        c.eq(zOff.Values[6],0,"ElementalPhys=false safely disables follower Holy resist");
        F.D.Locked.ElementalPhys=oldElemLock;
        // Embalmer Lv5 no longer applies 0.95 DamageReceivedTotalMult.
        local pfBuff=::new("scripts/skills/effects/pale_follower_buffs_effect");
        zBro.getSkills().add(pfBuff);
        zBro.getSkills().update();
        c.ok(::Math.abs(zBro.getCurrentProperties().DamageReceivedTotalMult-1.0)<0.001,"Embalmer Lv5 removed legacy 0.95 DamageReceivedTotalMult");
        // Wight Captain Lv4: ranged skeleton background tooltip removes stale night immunity + friendly cavalry mass +10%.
        local skBro=actor(1,3,"player",player);
        skBro.setStartValuesEx(["pale_skeleton_archer_background"],false);
        if (skBro.getTalents().len()==0) skBro.getTalents().resize(::Const.Attributes.COUNT,0);
        local skBg=skBro.getBackground();
        c.ok(skBg!=null && skBg.m.PaleRanged,"pale_skeleton_archer_background initialized with PaleRanged=true");
        local sawStaleNight=false;
        if (skBg!=null) foreach (row in skBg.getTooltip()) if ("id" in row && row.id==12 && "text" in row && row.text.find("侍卫长")!=null) sawStaleNight=true;
        c.ok(!sawStaleNight,"Wight Captain Lv4 removed stale night-immunity tooltip from pale_undead_background");
        local stMam=M.getState(mamBro), loadMam=M.getLoadWeight(mamBro);
        local baseMass=M.getEntityMass(mamBro,loadMam);
        c.eq(M.ramInput(mamBro,stMam,2,false,false,0,null).AttackerMass,baseMass*110/100,"Wight Captain Lv4 friendly cavalry charge mass +10%");
        mockFL.wight_captain <- 3;
        c.eq(M.ramInput(mamBro,stMam,2,false,false,0,null).AttackerMass,baseMass,"Wight Captain Lv3 has no charge mass bonus");
        mockFL.wight_captain <- 5;
        local stCavFoe=M.getState(cavVictim), loadFoe=M.getLoadWeight(cavVictim);
        c.eq(M.ramInput(cavVictim,stCavFoe,2,false,false,0,null).AttackerMass,M.getEntityMass(cavVictim,loadFoe),"Wight Captain Lv4 grants no mass bonus to enemy cavalry");
        local khanBoss=actor(11,2,"enemies/barbarian_khan_boss",enemy);
        khanBoss.getFlags().set("FH_Boss",true);
        c.ok(S.isFactionFixedBoss(khanBoss),"Wight Captain Lv5 recognizes FH_Boss fixed leader");
        khanBoss.getFlags().set("FH_PatrolBoss","proxy");
        c.ok(!S.isFactionFixedBoss(khanBoss),"Wight Captain Lv5 excludes FH_PatrolBoss patrol proxy");
        }
        catch (e)
        {
            S.followerLevel=origFL;
            c.ok(false,"v60CombatFixesAndFollowers exception: "+e);
            T.waitUntilIdle(onDone);
            return;
        }
        S.followerLevel=origFL;
        // Wait for mammothPush async navigator slide to settle before asserting tile displacement & clearing actors.
        T.waitUntilIdle(function()
        {
            try
            {
                c.ok(cavVictim!=null && cavVictim.getTile().ID!=startTileID,"V6 mammothPush displaces mounted cavalry 1 tile");
                c.eq(M.Battle.FreeMove,null,"V6 mammothPush FreeMove remains null after settle");
                c.ok(pushCtx!=null && !pushCtx.FH_Moving,"V6 mammothPush clears FH_Moving when settled");
            }
            catch (eSettle) { c.ok(false,"v60CombatFixesAndFollowers settle exception: "+eSettle); }
            onDone();
        });
    }
    local function runPlanABattle(c, onDone)
    {
        local PF=::BGP.Autopilot.Frontline, AI=M.AI;
        c.ok(!("PlanB" in PF) && !("shouldQueryPlanB" in PF),"Plan B completely absent (pure local Plan A)");
        local tsb=::Tactical.TurnSequenceBar, oldSpeed=::Time.getVirtualSpeed();
        local old=::Tactical.Entities.getAllInstancesAsArray();
        local us=[], them=[], dealt=0, taken=0, startRound=::Time.getRound();
        // Spawn 3 AI-controlled player brothers vs 4 V4.6 enemies for a fast 3-4 round local Plan A skirmish.
        local eSpecs=[
            ["orc_bone_flayer","dual"],["orc_ironscar_ravager",""],
            ["barbarian_firstborn",""],["wild_rock_unhold",""]
        ];
        local function readyUnit(u, isPlayerBro)
        {
            u.getSkills().update();
            u.setHitpoints(u.getHitpointsMax());
            u.setActionPoints(u.getActionPointsMax());
            u.setFatigue(0);
            if (isPlayerBro)
            {
                u.m.IsControlledByPlayer=true;
                u.enableAIControl();
            }
            local ag=u.getAIAgent();
            if (ag!=null) { AI.ensureAgentBehavior(ag,true); ag.onTurnStarted(); }
            if (tsb.findEntityByID(tsb.m.AllEntities,u.getID())==null) tsb.addEntity(u);
        }
        for (local i=0;i<3;++i)
        {
            local b=T.spawnUnit("scripts/entity/tactical/player",player,arena.X+2,arena.Y+1+i*2);
            if (b==null) continue;
            // Assign a real background so vanilla player.kill() can read Background.Name if a test brother falls.
            b.setStartValuesEx(["sellsword_background"],false);
            b.getBaseProperties().MeleeSkill=75;b.getBaseProperties().Hitpoints=110;b.getBaseProperties().Stamina=130;
            local off=b.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
            if (off!=null) b.getItems().unequip(off);
            local w=equipped(b,weapons+"arming_sword",::Const.ItemSlot.Mainhand);
            if (i==0) { E.temper(w,"Fire",6,10); b.getSkills().add(::new("scripts/skills/perks/perk_elem_empower")); }
            equipped(b,"scripts/items/armor/mail_hauberk",::Const.ItemSlot.Body);
            equipped(b,"scripts/items/helmets/nasal_helmet",::Const.ItemSlot.Head);
            b.getSkills().onCombatStarted();
            readyUnit(b,true);
            us.push(b);
        }
        foreach (i,sp in eSpecs)
        {
            local fo=T.spawnUnit(root+"enemies/"+sp[0],enemy,arena.X+5,arena.Y+1+i);
            if (fo==null) continue;
            F.frontAttributes(fo,sp[0]);
            if (sp[0]!="wild_rock_unhold") F.frontEquipment(fo,sp[0],sp[1]);
            fo.getSkills().onCombatStarted();
            readyUnit(fo,false);
            them.push(fo);
        }
        // Retire preexisting tactical actors (including manual campaign brothers) and scrub TurnSequenceBar queues.
        local retired={};
        foreach (u in old) if (E.valid(u)) retired[u.getID()] <- true;
        foreach (u in old)
        {
            if (!T.isOnField(u)) continue;
            if ("_autopilot" in u.m) u.cancelAIControl();
            M.detach(u);
            if (tsb.findEntityByID(tsb.m.AllEntities,u.getID())!=null)
            {
                try { tsb.removeEntity(u); } catch (e) {}
            }
            if (T.isOnField(u)) u.removeFromMap();
        }
        foreach (slot in ["AllEntities","CurrentEntities","NextRound"])
        {
            if (!(slot in tsb.m) || tsb.m[slot]==null) continue;
            local arr=tsb.m[slot];
            for (local k=arr.len()-1;k>=0;--k)
            {
                local item=arr[k];
                if (typeof item=="table" && "entity" in item) item=item.entity;
                if (!E.valid(item) || item.getID() in retired) arr.remove(k);
            }
        }
        local initUsHP=0, initThemHP=0;
        foreach (u in us) initUsHP+=u.getHitpoints()+u.getArmor(0)+u.getArmor(1);
        foreach (u in them) initThemHP+=u.getHitpoints()+u.getArmor(0)+u.getArmor(1);
        ::Tactical.Entities.m.IsCombatFinished=false;
        tsb.m.IsLocked=false;tsb.m.IsSkippingRound=false;tsb.m.IsWaitingRound=false;tsb.m.IsOnAI=true;
        T.revealArena(arena.X+4,arena.Y+3,10);
        PF.resetState();
        planAActive=true;
        tsb.initNextRound();
        ::Time.setVirtualSpeed(50.0);
        local ticks=0, watch=null;
        watch=function(_)
        {
            ++ticks;
            ::Time.setVirtualSpeed(50.0);
            local aliveUs=0, aliveThem=0, curUsHP=0, curThemHP=0;
            foreach (u in us) if (E.valid(u) && u.isAlive() && u.isPlacedOnMap()) { ++aliveUs; curUsHP+=u.getHitpoints()+u.getArmor(0)+u.getArmor(1); }
            foreach (u in them) if (E.valid(u) && u.isAlive() && u.isPlacedOnMap()) { ++aliveThem; curThemHP+=u.getHitpoints()+u.getArmor(0)+u.getArmor(1); }
            local elapsed=::Time.getRound()-startRound;
            if (aliveUs>0 && aliveThem>0 && elapsed<4 && ticks<450)
            {
                ::Time.scheduleEvent(::TimeUnit.Real,120,watch,null);
                return;
            }
            planAActive=false;
            tsb.m.IsLocked=true;
            tsb.m.IsOnAI=false;
            ::Time.setVirtualSpeed(oldSpeed);
            dealt=::Math.max(0,initThemHP-curThemHP);
            taken=::Math.max(0,initUsHP-curUsHP);
            c.ok(ticks<450,"V4.6 Plan A battle completed without watchdog stall (ticks="+ticks+")");
            c.ok(elapsed>=1,"V4.6 Plan A advanced real tactical rounds ("+elapsed+")");
            c.ok(dealt+taken>0,"V4.6 Plan A exchanged real combat damage (dealt="+dealt+", taken="+taken+")");
            T.logPair("v46_plan_a_battle",{rounds=elapsed,ticks=ticks,aliveUs=aliveUs,aliveThem=aliveThem,dealt=dealt,taken=taken});
            // Lock & scrub TurnSequenceBar before removing units so removing an active player never triggers C++ activeEntity null crash.
            foreach (u in us)
            {
                if (!E.valid(u)) continue;
                if ("_autopilot" in u.m) try { u.cancelAIControl(); } catch (e) {}
                try { tsb.removeEntity(u); } catch (e) {}
            }
            foreach (u in them) if (E.valid(u)) try { tsb.removeEntity(u); } catch (e) {}
            foreach (slot in ["AllEntities","CurrentEntities","NextRound"])
                if (slot in tsb.m && tsb.m[slot]!=null) tsb.m[slot].clear();
            if ("ActiveEntity" in tsb.m) tsb.m.ActiveEntity=null;
            foreach (u in us) if (T.isOnField(u)) T.despawnUnit(u);
            foreach (u in them) if (T.isOnField(u)) T.despawnUnit(u);
            onDone();
        };
        ::Time.scheduleEvent(::TimeUnit.Real,150,watch,null);
    }
    local function bbfV3DamageIntT2AndUnarmoredDiag(c)
    {
        // 1. BBFusion v3 bands, pools, flat AMMO/SHD/FAT/ACC + tooltips, and v2 legacy percentage compatibility.
        c.eq(values(B.Bands.ARM[0])+";"+values(B.Bands.ARM[1])+";"+values(B.Bands.ARM[2])+";"+values(B.Bands.ARM[3]),"2,4;2,6;4,10;6,16","BBF ARM doubled");
        c.eq(values(B.Bands.ACC[0])+";"+values(B.Bands.ACC[1])+";"+values(B.Bands.ACC[2])+";"+values(B.Bands.ACC[3]),"1,4;2,6;3,8;4,10","BBF ACC flat bands");
        c.eq(values(B.Bands.FAT[0])+";"+values(B.Bands.FAT[1])+";"+values(B.Bands.FAT[2])+";"+values(B.Bands.FAT[3]),"1,1;1,2;1,3;2,4","BBF FAT flat bands");
        c.eq(values(B.Bands.AMMO[0])+";"+values(B.Bands.AMMO[1])+";"+values(B.Bands.AMMO[2])+";"+values(B.Bands.AMMO[3]),"1,1;2,2;3,3;4,5","BBF AMMO flat bands");
        c.eq(values(B.Bands.SHD[0])+";"+values(B.Bands.SHD[1])+";"+values(B.Bands.SHD[2])+";"+values(B.Bands.SHD[3]),"2,5;4,8;6,12;9,14","BBF SHD flat bands");

        local jav=::new(weapons+"javelin"), javRec=B.capture(jav,"weapon");
        c.eq(javRec.Version,3,"new capture is Version 3");
        local javPool=B.rollingPool(jav,javRec,2,{},0), javHasDur=false, javHasAmmo=false;
        foreach(grp in javPool) foreach(it in grp.Items)
        {
            if (it.Key=="DUR") javHasDur=true;
            if (it.Key=="AMMO") javHasAmmo=true;
        }
        c.ok(!javHasDur && javHasAmmo,"weapon pool removes DUR and retains AMMO for throwing");
        local baseAmmo=javRec.Original.AmmoMax;
        javRec.Stats={Kind="weapon",TierName="Rare",TierID=2,Keys=["AMMO"],AMMO=2};
        B.apply(jav,javRec,null,true);
        c.eq(jav.m.AmmoMax,baseAmmo+2,"v3 AMMO adds flat count");
        local javTT=[]; B.tooltip(jav,javTT);
        local javAmmoTxt=""; foreach(row in javTT) if ("text" in row && row.text.find("投掷弹药")!=null) javAmmoTxt=row.text;
        c.ok(javAmmoTxt!="" && javAmmoTxt.find("+2")!=null && javAmmoTxt.find("%")==null,"v3 AMMO tooltip omits %");

        local axe=::new(weapons+"hand_axe"), axeRec=B.capture(axe,"weapon"), baseShd=axeRec.Original.ShieldDamage;
        axeRec.Stats={Kind="weapon",TierName="Rare",TierID=2,Keys=["SHD"],SHD=5};
        B.apply(axe,axeRec,null,true);
        c.eq(axe.m.ShieldDamage,baseShd+5,"v3 SHD adds flat shield damage");
        local axeTT=[]; B.tooltip(axe,axeTT);
        local axeShdTxt=""; foreach(row in axeTT) if ("text" in row && row.text.find("破盾伤害")!=null) axeShdTxt=row.text;
        c.ok(axeShdTxt!="" && axeShdTxt.find("+5")!=null && axeShdTxt.find("%")==null,"v3 SHD tooltip omits %");

        local legAxe=::new(weapons+"hand_axe"), legRec=B.capture(legAxe,"weapon");
        legRec.Version=2;
        legRec.Stats={Kind="weapon",TierName="Rare",TierID=2,Keys=["SHD"],SHD=50};
        B.apply(legAxe,legRec,null,true);
        c.eq(legAxe.m.ShieldDamage,baseShd+B.change(baseShd,50),"v2 SHD preserves legacy percentage math");

        // Flat FAT (skill fatigue cost) and flat ACC (MeleeSkill percentage points) + v2 legacy checks.
        local wf=actor(1,1,"player",player);
        wf.setStartValuesEx(["militia_background"],false);
        local swBase=equipped(wf,weapons+"arming_sword",::Const.ItemSlot.Mainhand);
        swBase.m.BBF <- null;
        local slashBase=wf.getSkills().getSkillByID("actives.slash");
        wf.getSkills().update();
        wf.getCurrentProperties().FatigueOnSkillUse=0; wf.getCurrentProperties().FatigueEffectMult=1.0;
        local baseFat=slashBase.getFatigueCost(), baseMsk=wf.getCurrentProperties().MeleeSkill;
        local swRec=B.capture(swBase,"weapon");
        swRec.Stats={Kind="weapon",TierName="Legendary",TierID=4,Keys=["FAT","ACC"],FAT=3,ACC=7};
        B.apply(swBase,swRec,null,true);
        wf.getSkills().update();
        wf.getCurrentProperties().FatigueOnSkillUse=0; wf.getCurrentProperties().FatigueEffectMult=1.0;
        c.eq(slashBase.getFatigueCost(),::Math.max(0,baseFat-3),"v3 FAT deducts flat skill fatigue cost");
        c.eq(wf.getCurrentProperties().MeleeSkill,baseMsk+7,"v3 ACC adds flat MeleeSkill points");
        local swTT=[]; B.tooltip(swBase,swTT);
        local fatTxt="", accTxt="";
        foreach(row in swTT) if ("text" in row)
        {
            if (row.text.find("疲劳减免")!=null) fatTxt=row.text;
            if (row.text.find("命中修正")!=null) accTxt=row.text;
        }
        c.ok(fatTxt!="" && fatTxt.find("+3")!=null && fatTxt.find("%")==null,"v3 FAT tooltip omits %");
        c.ok(accTxt!="" && accTxt.find("+7")!=null && accTxt.find("%")==null,"v3 ACC tooltip omits %");
        local legSwRec=clone swRec; legSwRec.Version=2;
        legSwRec.Stats={Kind="weapon",TierName="Rare",TierID=2,Keys=["FAT","ACC"],FAT=20,ACC=20};
        B.apply(swBase,legSwRec,null,true);
        wf.getSkills().update();
        wf.getCurrentProperties().FatigueOnSkillUse=0; wf.getCurrentProperties().FatigueEffectMult=1.0;
        c.eq(slashBase.getFatigueCost(),::Math.max(0,baseFat-B.change(baseFat,20)),"v2 FAT preserves legacy percentage math");
        local legAccBase=("AdditionalAccuracy" in legSwRec.Original && legSwRec.Original.AdditionalAccuracy>0)?legSwRec.Original.AdditionalAccuracy:10;
        c.eq(wf.getCurrentProperties().MeleeSkill,baseMsk+B.change(legAccBase,20),"v2 ACC preserves legacy percentage math");

        local sh=::new("scripts/items/shields/kite_shield"), shRec=B.capture(sh,"shield"), shHasDur=false;
        foreach(grp in B.rollingPool(sh,shRec,2,{},0)) foreach(it in grp.Items) if (it.Key=="DUR") shHasDur=true;
        c.ok(shHasDur,"shield pool keeps DUR");

        // 2. Integer armor wear from fractional elemental hit.
        local a=actor(2,1,"enemies/bandit_thug",player), t=actor(3,1,"enemies/bandit_thug",enemy);
        equipped(t,"scripts/items/armor/linen_tunic",::Const.ItemSlot.Body);
        local h=clone ::Const.Tactical.HitInfo;
        h.DamageRegular=7.3; h.DamageArmor=0; h.DamageDirect=1.0; h.BodyPart=::Const.BodyPart.Body; h.BodyDamageMult=1.0;
        h.Injuries=null; h.InjuryThresholdMult=0.0; h.FatalityChanceMult=0.0; h.Tile=t.getTile();
        h.PaleNonPhysical <- true; h.PaleMountPhysical <- false;
        h.FHElem <- E.part("Fire",7.3,7.3,"test",0,false,35);
        h.FHMode <- "direct"; h.FHSplit <- false; h.FHNonlethal <- false; h.FHAction <- E.getAction(null);
        t.onDamageReceived(a,null,h);
        c.ok(typeof h.DamageInflictedArmor=="integer" && typeof h.DamageArmor=="integer","elemental DamageInflictedArmor and DamageArmor are integer");
        c.ok(typeof h.FHHit.ArmorApplied=="integer" && h.FHHit.ArmorApplied==h.DamageInflictedArmor,"ArmorApplied is integer");

        // 3. Hardcoded permanent undead HP (no dynamic frontier_balance x0.9 override).
        local expectedHP={
            grave_guard=72, nether_bombardier=72, bloated_corpse=153, fallen_hero=122,
            skeleton_king=57, barrow_knight=80, necropolis_knight=75, dread_corpse_lord=112,
            corpse_colossus=240, carnage_fiend=129, headless_rider=90
        };
        foreach(k,hp in expectedHP)
        {
            c.eq(S.TierBranches[k].Stats[0],hp,k+" hardcoded HP "+hp);
            c.ok(!((k+".HP") in F.BalanceSources),k+" removed from BalanceSources");
        }
        c.eq(values(S.TierBranches.bloated_corpse.Stats),"153,49,1,0,60,8","bloated_corpse stats");
        c.eq(values(S.TierBranches.fallen_hero.Stats),"122,55,4,0,60,8","fallen_hero stats");
        c.eq(values(S.TierBranches.fallen_hero.StatRanges.MeleeSkill),"52,58","fallen_hero MeleeSkill range");
        c.eq(values(S.TierBranches.fallen_hero.StatRanges.MeleeDefense),"2,6","fallen_hero MeleeDefense range");
        c.eq(values(S.TierBranches.necropolis_knight.StatRanges.Hitpoints),"68,82","necropolis_knight HP range");
        c.eq(values(S.TierBranches.headless_rider.StatRanges.Hitpoints),"83,97","headless_rider HP range");

        // 4. Multi-round save/load durability non-stacking check for gilded undead + BBFusion helmet & upgraded armor.
        local gRoster=::World.getTemporaryRoster();
        local gBro=gRoster.create("scripts/entity/tactical/player");
        gBro.setStartValuesEx(["pale_skeleton_background"]);
        foreach(slot in [::Const.ItemSlot.Body,::Const.ItemSlot.Head])
        {
            local prevIt=gBro.getItems().getItemAtSlot(slot);
            if (prevIt!=null) gBro.getItems().unequip(prevIt);
        }
        gBro.getFlags().set("undead",true); gBro.getFlags().set("PalePermanentUndead",true);
        gBro.getFlags().set("PaleGilded",1); gBro.getFlags().set("PaleGildedTier",1);
        local gArm=::new("scripts/items/armor/reinforced_mail_hauberk"), gHelm=::new("scripts/items/helmets/full_helm");
        local bareArm=gArm.getConditionMax(), bareHelm=gHelm.getConditionMax();
        gArm.getTooltip(); gHelm.getTooltip();
        local aStats=gArm.BBFusionStats, hStats=gHelm.BBFusionStats;
        aStats.ARM <- 22; if (aStats.Keys.find("ARM")==null) aStats.Keys.push("ARM");
        hStats.HEAD <- 19; if (hStats.Keys.find("HEAD")==null) hStats.Keys.push("HEAD");
        B.ApplyFusionArmorItem(gArm,aStats,null); B.ApplyFusionArmorItem(gHelm,hStats,null);
        gArm.setUpgrade(::new("scripts/items/armor_upgrades/metal_pauldrons_upgrade"));
        gBro.getItems().equip(gArm); gBro.getItems().equip(gHelm);
        S.gildArmor(gBro);
        local expGArm=bareArm+40+22+20, expGHelm=bareHelm+19+20;
        gArm.setCondition(expGArm-31); gHelm.setCondition(expGHelm-17);
        local curBro=gBro;
        for (local cycle=0; cycle<6; ++cycle)
        {
            local em=::MSU.Class.SerializationEmulator(::MSU.System.Serialization.SerializationMetaData);
            curBro.onSerialize(em);
            local loadedBro=gRoster.create("scripts/entity/tactical/player");
            loadedBro.setStartValuesEx(["daytaler_background"]);
            // Real game save-load instantiates an empty player before onDeserialize; clear daytaler starter gear first.
            foreach(sl in [::Const.ItemSlot.Body,::Const.ItemSlot.Head])
            {
                local stIt=loadedBro.getItems().getItemAtSlot(sl);
                if (stIt!=null) loadedBro.getItems().unequip(stIt);
            }
            loadedBro.onDeserialize(::MSU.Class.DeserializationEmulator(em.getMetaData(),em.getData()));
            local la=loadedBro.getItems().getItemAtSlot(::Const.ItemSlot.Body);
            local lh=loadedBro.getItems().getItemAtSlot(::Const.ItemSlot.Head);
            local laID=la==null?"null":la.getID(), lhID=lh==null?"null":lh.getID();
            c.eq(laID,"armor.body.reinforced_mail_hauberk","gilded body armor id cycle "+cycle+" ("+laID+")");
            c.eq(lhID,"armor.head.full_helm","gilded helmet id cycle "+cycle+" ("+lhID+")");
            c.eq(la.getConditionMax(),expGArm,"gilded body armor max stable cycle "+cycle+" id="+laID+" base="+B.field(la,"BBF_BaseConditionMax",-1)+" gild="+B.field(la,"PaleGildedBonus",0));
            c.eq(la.getCondition(),expGArm-31,"gilded body armor cur stable cycle "+cycle);
            c.eq(lh.getConditionMax(),expGHelm,"gilded helmet max stable cycle "+cycle+" id="+lhID+" base="+B.field(lh,"BBF_BaseConditionMax",-1)+" gild="+B.field(lh,"PaleGildedBonus",0));
            c.eq(lh.getCondition(),expGHelm-17,"gilded helmet cur stable cycle "+cycle);
            gRoster.remove(curBro);
            curBro=loadedBro;
        }
        gRoster.remove(curBro);

        // 4. EIMO eimoVL field presence on UI item data.
        if ("EIMO" in ::Const && "visibilityLevel" in ::Const.EIMO)
        {
            local prevVL=::Const.EIMO.visibilityLevel;
            ::Const.EIMO.visibilityLevel=1;
            local dh=::new("scripts/ui/global/data_helper");
            local uiData=dh.convertItemToUIData(axe,false,null);
            c.ok(uiData!=null && ("eimoVL" in uiData) && uiData.eimoVL==1,"EIMO data_helper attaches eimoVL");
            ::Const.EIMO.visibilityLevel=prevVL;
        }

        // 5. Diagnostic probe: unarmored units' armor values, BaseProperties, CurrentProperties, items and skills.
        local cases=[
            ["militia_background","player"],
            ["graverobber_background","player"],
            ["peddler_background","player"],
            ["pale_skeleton_background","player"],
            ["pale_zombie_background","player"],
            ["pale_ghost_background","player"],
            ["enemies/bandit_thug","enemy"],
            ["enemies/orc_young","enemy"]
        ];
        local logUnitArmor = function(tag, u)
        {
            local bp=u.getBaseProperties(), cp=u.getCurrentProperties();
            local bodyItem=u.getItems().getItemAtSlot(::Const.ItemSlot.Body);
            local headItem=u.getItems().getItemAtSlot(::Const.ItemSlot.Head);
            local armorSkills="", errs=0;
            foreach(sk in u.getSkills().getAllSkillsOfType(::Const.SkillType.All))
            {
                try {
                    local testP = clone bp;
                    testP.Armor=[0,0]; testP.ArmorMax=[0,0]; testP.ArmorMult=[1.0,1.0];
                    sk.onUpdate(testP);
                    if (testP.Armor[0]!=0 || testP.Armor[1]!=0 || testP.ArmorMax[0]!=0 || testP.ArmorMax[1]!=0)
                        armorSkills += "U:" + sk.getID() + "(" + testP.Armor[0] + "/" + testP.Armor[1] + ") ";
                    testP.Armor=[0,0]; testP.ArmorMax=[0,0]; testP.ArmorMult=[1.0,1.0];
                    sk.onAfterUpdate(testP);
                    if (testP.Armor[0]!=0 || testP.Armor[1]!=0 || testP.ArmorMax[0]!=0 || testP.ArmorMax[1]!=0)
                        armorSkills += "A:" + sk.getID() + "(" + testP.Armor[0] + "/" + testP.Armor[1] + ") ";
                } catch(e) { ++errs; }
            }
            local bgID="none";
            try { local bg=u.getBackground(); if (bg!=null) bgID=bg.getID(); } catch(e) {}
            T.logPair("unarmored_diag_"+tag,{
                bg=bgID,
                ga0=u.getArmor(0), ga1=u.getArmor(1),
                gam0=u.getArmorMax(0), gam1=u.getArmorMax(1),
                bp0=bp.Armor[0], bp1=bp.Armor[1],
                cp0=cp.Armor[0], cp1=cp.Armor[1],
                cm0=cp.ArmorMult[0], cm1=cp.ArmorMult[1],
                body=bodyItem==null?"null":bodyItem.getID(),
                head=headItem==null?"null":headItem.getID(),
                errs=errs,
                skills=armorSkills
            });
        };
        foreach(idx, row in cases)
        {
            local u=row[1]=="player" ? actor(1+idx%4, 4+idx/4, "player", player) : actor(1+idx%4, 4+idx/4, row[0], enemy);
            if (row[1]=="player") u.setStartValuesEx([row[0]], false);
            foreach(slot in [::Const.ItemSlot.Body, ::Const.ItemSlot.Head])
            {
                local it=u.getItems().getItemAtSlot(slot);
                if (it!=null) u.getItems().unequip(it);
            }
            u.getSkills().update();
            logUnitArmor(row[0], u);
        }
        // Also inspect starting roster brothers with armor temporarily removed (and restored).
        local roster=::World.getPlayerRoster().getAll();
        foreach(ri, bro in roster)
        {
            local bIt=bro.getItems().getItemAtSlot(::Const.ItemSlot.Body);
            local hIt=bro.getItems().getItemAtSlot(::Const.ItemSlot.Head);
            if (bIt!=null) bro.getItems().unequip(bIt);
            if (hIt!=null) bro.getItems().unequip(hIt);
            bro.getSkills().update();
            logUnitArmor("roster_"+ri, bro);
            if (bIt!=null) bro.getItems().equip(bIt);
            if (hIt!=null) bro.getItems().equip(hIt);
            bro.getSkills().update();
        }
    }
    T.installBootstrap(mod,{
        Affixes=true,Seed="CAVTESTG15",Scenario="scenario.pale_sovereign",
        OnWorldReady=function(ws)
        {
            T.logGroupStart("g21","V4.6: actors, mount durability, elemental channels and real gear");
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- enemy;dummy.Variant <- 0;
            T.startFlatCombat(ws,"FrontierCombat",[dummy],function(ts)
            {
                arena=T.prepareFlatArena(12,8);
                T.caseRun(2101,"affix_on_item_lifecycle",affix);clear();
                T.caseRun(2120,"actor_gear_and_upgrades_affixes_on",function(c){actorGearChecks(c,true);});clear();
                T.caseRun(2125,"bbf_v3_damage_int_t2_and_unarmored_diag",bbfV3DamageIntT2AndUnarmoredDiag);clear();
                T.setRandomAffixes(false);
                T.caseRun(2102,"ghost_and_fracture_thresholds",resistance);clear();
                T.caseRun(2103,"resistance_lookup_and_all_variants",roster);clear();
                T.caseRun(2104,"typed_direct_and_dot",channels);clear();
                T.caseRun(2105,"mammoth_armor_snow_and_khan",mounts);clear();
                T.caseRun(2106,"holy_weapons_and_skills",holy);clear();
                T.caseRun(2107,"forge_and_empty_stream",steel);clear();
                T.caseRun(2108,"oil_per_action_not_per_hit",oil);clear();
                T.caseRun(2109,"resistance_equipment_and_breakage",gear);clear();
                T.caseRun(2110,"new_troops_regeneration_iron_ire",frontier);clear();
                T.caseRun(2111,"six_status_bursts",stacks);clear();
                T.caseRun(2113,"animals_alive_raised_and_hurt",animalLayers);clear();
                T.caseRun(2114,"mammoth_skin_rider_and_barding",ridingLayers);clear();
                T.caseRun(2115,"single_school_clamp_and_dynamic_keyof",singleSchoolAndKeyOf);clear();
                T.caseRun(2116,"holy_live_cast_and_boss_channels",holyAndBossChannels);clear();
                T.caseRun(2117,"same_hit_combo_survival_and_legacy",sameHitComboAndLegacy);clear();
                T.caseRun(2118,"mammoth_traits_charge_and_saddle_rules",mammothTraitsAndCharge);clear();
                T.caseRun(2119,"flyers_special_wyvern_flamewing_vulture",flyersSpecial);clear();
                T.caseRun(2122,"actor_gear_and_upgrades_affixes_off",function(c){actorGearChecks(c,false);});clear();
                T.caseRun(2123,"polish_a5_b3_b4_combat_checks",polishA5B3B4);clear();
                local c2124=T.newChecker();
                v60CombatFixesAndFollowers(c2124,function()
                {
                    T.finishCase(2124,"v60_combat_fixes_and_follower_buffs",c2124);
                    clear();
                    T.setRandomAffixes(true);
                    T.caseRun(2112,"quality_weights_and_negative_rolls",tiers);clear();
                    local cPlanA=T.newChecker();
                    runPlanABattle(cPlanA,function()
                    {
                        T.finishCase(2121,"v46_plan_a_local_autopilot_battle",cPlanA);
                        clear();
                        T.CombatLockEnd=false;
                        T.logGroupDone("g21");
                    });
                });
            });
        }
    });
},::Hooks.QueueBucket.VeryLate);
