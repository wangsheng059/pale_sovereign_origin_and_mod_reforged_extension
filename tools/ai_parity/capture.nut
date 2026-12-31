// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63capture", "1.0.0", "AI parity: capture");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, M = S.Mounts;
    /*OFFLINE_SERIALIZERS*/
    local PF=::BGP.Autopilot.Frontline, E=::Elemental, enemy=::Const.Faction.Enemy, player=::Const.Faction.Player;
    local emit=null;
    local function dump(c,name,a)
    {
        local wire=PF.serializePublicLiveJsonStr(a,a.getAIAgent(),false,63);
        c.ok(wire!=null && wire.len()>0,name+" produced an offline board");
        if (wire==null) return;
        emit(name,wire);
    }
    emit=function(name,wire)
    {
        local chunk="", index=0;
        for (local i=0;i<wire.len();++i)
        {
            local ch=wire.slice(i,i+1);
            chunk += ch==" " ? "%20" : ch=="%" ? "%25" : ch;
            if (chunk.len()>=350 || i+1==wire.len())
            {
                T.logPair(name,{seq=index++,wire=chunk});
                chunk="";
            }
        }
    };
    local function ready(u,hero=false)
    {
        u.getSkills().onCombatStarted();
        u.getSkills().update();
        u.setHitpoints(u.getHitpointsMax());
        u.setActionPoints(u.getActionPointsMax());
        u.setFatigue(0);
        if (hero)
        {
            u.m.IsControlledByPlayer=true;
            u.enableAIControl();
        }
        local ag=u.getAIAgent();
        if (ag!=null) { M.AI.ensureAgentBehavior(ag,true); ag.onTurnStarted(); }
    }
    local function channelCases(c,x,y)
    {
        local a=T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug",player,x,y);
        T.equipLoadout(a,"scripts/items/weapons/arming_sword");
        local blade=a.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
        local slash=a.getSkills().getSkillByID("actives.slash");
        c.ok(slash!=null && E.temper(blade,"Fire",8,8),"fixed elemental edge");
        local body=::Const.BodyPart.Body, head=::Const.BodyPart.Head;
        local sizes=[0,0,75,35,25,85,30,20], rows=[];
        local function sample(key,path,col,amount,pct,helm=false,gear=false,mount="",low=false)
        {
            local t=T.spawnUnit("scripts/entity/tactical/"+path,enemy,x+2,y);
            t.getBaseProperties().Hitpoints=1000;
            if (gear) T.equipLoadout(t,"scripts/items/weapons/arming_sword",null,"scripts/items/armor/mail_hauberk","scripts/items/helmets/nasal_helmet");
            local st=null;
            if (mount!="")
            {
                local rec=M.newRecord(mount,{SkipTraits=true});
                if (mount=="war_mammoth") {rec.Armor="mammoth_iron_spiked_barding";rec.ArmorVal=165;}
                M.attach(t,rec,{Unit="",IsEnemyMount=true});
                st=M.getState(t);
                c.ok(st!=null && st.Riding,key+" mounted target");
                if (low) st.Record.Dur=1;
            }
            t.getSkills().update();
            t.setHitpoints(t.getHitpointsMax());
            local function values()
            {
                local sk=t.getSkills().getSkillByID("effects."+E.Status[col]);
                local n=E.valid(sk) && !sk.isGarbage()?sk.m.Layers.len():0;
                return "["+t.getHitpoints()+","+t.getArmor(body)+","+t.getArmor(head)+","+(st==null?0:st.Record.Dur)
                    +","+(st==null?0:st.Record.ArmorVal)+","+n+"]";
            }
            local function info(u,idx,side)
            {
                return "{\"id\":"+idx+",\"side\":"+side+",\"x\":"+idx+",\"y\":4,\"hp\":"+u.getHitpoints()+",\"hpMax\":"+u.getHitpointsMax()
                    +",\"bArm\":"+u.getArmor(body)+",\"hArm\":"+u.getArmor(head)
                    +PF.damagePropertiesJson(u,u.getCurrentProperties())
                    +(u.getSkills().hasSkill("perk.battle_forged")?",\"hasBF\":true":"")
                    +(u.getSkills().hasSkill("perk.rf_man_of_steel")?",\"hasMoS\":true":"")
                    +PF.channelSnapshotJson(u)+PF.serializeMountJson(u,u.getSkills(),u.getCurrentProperties(),null)+"}";
            }
            local before=values(),actors="["+info(a,1,0)+","+info(t,2,1)+"]";
            local details="";
            if (key.find("mix")==0)
            {
                local h=M.makeHit(amount,pct*0.01);
                delete h.PaleMountFixed;
                h.FHAction <- E.newAction(t.getID());
                h.BodyPart=helm?head:body;
                h.BodyDamageMult=helm?1.5:1.0;
                h.Tile=t.getTile();
                h.DamageFatigue=0;
                h.Injuries=null;
                t.onDamageReceived(a,slash,h);
                c.ok("FHHit" in h && h.FHHit.Parts.len()>0,key+" mixed attack");
                local recv=h.MV_PropertiesForBeingHit;
                details=",\"damageMultipliers\":["+recv.DamageReceivedArmorMult+","+recv.DamageReceivedTotalMult+","+recv.DamageReceivedMeleeMult+","+recv.DamageReceivedDirectMult+"],\"rawHP\":"+h.RawPostArmorHP+",\"physical\":"+h.FHHit.PhysicalHP+",\"wear\":"+h.FHHit.PhysicalWear;
            }
            else E.deal(t,a,null,col,amount,"direct",pct,true,E.newAction(t.getID()),true,false,helm?head:body);
            local after=values();
            c.ok(t.isAlive() && t.getHitpoints()>0,key+" survived");
            rows.push("{\"key\":\""+key+"\",\"actors\":"+actors+",\"col\":"+col+",\"in\":"+amount+
                ",\"pct\":"+pct+",\"head\":"+(helm?1:0)+",\"before\":"+before+",\"after\":"+after+details+"}");
            if (M.getState(t)!=null) M.detach(t);
            T.despawnUnit(t);
        }
        foreach(col in [2,3,4,5,6,7])
        {
            local key=E.Keys[col];
            sample(key+"_light","enemies/bandit_thug",col,20,sizes[col]);
            sample(key+"_armor","enemies/bandit_thug",col,20,sizes[col],false,true);
            sample(key+"_helmet","enemies/bandit_thug",col,20,sizes[col],true,true);
            sample(key+"_rock","enemies/wild_rock_unhold",col,31,sizes[col],false);
            sample(key+"_undead","enemies/zombie",col,32,sizes[col]);
            sample(key+"_mounted","humans/barbarian_chosen",col,44,sizes[col],false,true,"war_mammoth");
        }
        sample("three","enemies/bandit_thug",2,3,0);
        sample("four","enemies/bandit_thug",2,4,0);
        sample("immune","enemies/bp_flamewing_wyvern_boss",2,40,0);
        sample("overflow","humans/barbarian_chosen",4,60,0,false,false,"warhorse",true);
        sample("pureWear","enemies/bandit_thug",5,85,100,false,true);
        sample("fraction","enemies/bandit_thug",2,0.25,0);
        sample("mixBare","enemies/bandit_thug",2,40,25);
        sample("mixArmor","enemies/bandit_thug",2,40,25,false,true);
        sample("mixHelmet","enemies/bandit_thug",2,40,25,true,true);
        sample("mixRock","enemies/wild_rock_unhold",2,80,50);
        sample("mixMounted","humans/barbarian_chosen",2,40,25,false,true,"war_mammoth");
        sample("mixMountedHead","humans/barbarian_chosen",2,40,25,true,true,"war_mammoth");
        sample("mixOverflow","humans/barbarian_chosen",2,40,25,false,false,"warhorse",true);
        local wire="{\"probes\":[";
        foreach(i,row in rows) wire+=(i?",":"")+row;
        emit("channels",wire+"]}");
        T.despawnUnit(a);
    }
    T.registerGroup(mod, "g63capture", {
        Title = "AI parity: capture",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "AIVSIXTREE",
        Affixes = /*AFFIXES*/false,
        ArenaW = 12,
        ArenaH = 10,
        OnTactical = function( _ts, _arena, _done )
        {
            local x=_arena.X+2, y=_arena.Y+3, c=T.newChecker(), units=[];
            local hero=T.spawnUnit("scripts/entity/tactical/player",player,x,y);
            units.push(hero);
            hero.setStartValuesEx(["sellsword_background"],false);
            T.equipLoadout(hero,"scripts/items/weapons/arming_sword",null,"scripts/items/armor/mail_hauberk","scripts/items/helmets/nasal_helmet");
            local weapon=hero.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
            E.temper(weapon,"Fire",6,10);
            hero.getSkills().add(::new("scripts/skills/perks/perk_elem_empower"));
            ready(hero,true);
            foreach (i,id in ["wild_rock_unhold","orc_bone_flayer","orc_shaman"])
            {
                local u=T.spawnUnit("scripts/entity/tactical/enemies/"+id,enemy,x+1+i,y+i);
                units.push(u);
                S.FH.frontAttributes(u,id);
                if (i!=0) S.FH.frontEquipment(u,id,i==1?"dual":"");
                ready(u);
            }
            dump(c,"base",hero);
            hero.cancelAIControl();
            foreach (u in units) T.despawnUnit(u);
            channelCases(c,x,y);
            T.finishCase(633,"offline_capture",c);
            _done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
