// Candidate-only probes. All campaign flags and equipment are confined to disposable worlds.
local mod=::Hooks.register("z_tmp_cavalry_test_g21","1.0.0","Frontier acceptance 21");
if (!("CavTestFastUIRegistered" in ::getroottable()))
{
    ::CavTestFastUIRegistered <- true;
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
}
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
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
            c.eq(E.finalize(s).Values[0],40,k+" scar cap");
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
                T.setRandomAffixes(true);
                T.caseRun(2112,"quality_weights_and_negative_rolls",tiers);clear();
                T.CombatLockEnd=false;
                T.logGroupDone("g21");
            });
        }
    });
},::Hooks.QueueBucket.VeryLate);
