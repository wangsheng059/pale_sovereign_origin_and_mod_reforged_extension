// Controlled gameplay contact sheets, without touching player settings or saves.
local mod = ::Hooks.register("z_tmp_cavalry_test_g169","1.0.0","V6 mount gallery");
mod.hook("scripts/states/world_state", function(q) {
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu",">mod_reforged",">mod_pale_sovereign",">mod_conquest",">mod_stronghold"], function() {
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, M=S.Mounts, F=S.Flight;
    T.registerGroup(mod,"g169",{
        Title="Mount appearance audit", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done) {
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_169",[dummy],function(ts) {
                local ar=T.prepareFlatArena(14,9),x=ar.X+2,y=ar.Y+2;
                local c=T.newChecker(),cam=::Tactical.getCamera(),center=::Tactical.getTileSquare(x+4,y+2);
                local units=[],pages=[],render=null;
                local ground=[],air=[],armor=[];
                foreach(id,def in M.Mounts) {
                    if(F.isFlyingMount(id)) air.push(id); else ground.push(id);
                }
                foreach(id,def in M.Armors) armor.push(id);
                ground.sort();air.sort();armor.sort();
                c.eq(ground.len(),39,"all ground mounts");c.eq(air.len(),27,"all flight mounts");
                foreach(n,ids in [ground,air]) {
                    local limit=n==0?13:14;
                    for(local k=0;k<ids.len();k+=limit) {
                        local sub=ids.slice(k,::Math.min(k+limit,ids.len()));
                        foreach(mode in (n==0?["bare","armor","damage","variant"]:["air","land"])) {
                            pages.push({Name=mode+"_"+k,Mode=mode,IDs=sub,Start=k});
                        }
                    }
                }
                pages.push({Name="beasts",Mode="beasts",IDs=["wild_giant_spider","wild_wyvern_young","wild_wyvern","bp_flamewing_wyvern_boss","wild_gryphon","wild_eagle","frost_eagle","bp_ash_vulture","vampiric_bat","bp_gargoyle","pale_barrow_crows","rf_draugr_frost_raven"]});
                local function finish() {
                    T.finishCase(1690,"test_1690_mount_gallery",c);
                    T.CombatLockEnd=false;render=null;done(ts);
                }
                render=function(idx) {
                    try {
                        foreach(a in units){if(M.isMounted(a)) M.detach(a);T.despawnUnit(a);}
                        units.clear();
                        if(idx>=pages.len()){finish();return;}
                        local page=pages[idx],mode=page.Mode;
                        foreach(i,id in page.IDs) {
                            local px=x+1+2*(i%5),py=y+4-2*(i/5);
                            local tile=::Tactical.getTileSquare(px,py);
                            if(mode=="beasts"){
                                local a=T.spawnUnit("scripts/entity/tactical/enemies/"+id,::Const.Faction.Enemy,px,py,false);
                                units.push(a);T.ensureVisible(a,tile);
                                T.logPair("roster",{page=page.Name,slot=i,id=id,gear="none",variant=0});
                                continue;
                            }
                            local a=T.spawnUnit("scripts/entity/tactical/player",::Const.Faction.Player,px,py,false);
                            units.push(a);
                            a.setStartValuesEx(["militia_background"],false);
                            S.FH.giveSkill(a,"perks/perk_pale_mounted_combat");
                            T.equipLoadout(a,"scripts/items/weapons/arming_sword",null,"scripts/items/armor/leather_lamellar","scripts/items/helmets/nasal_helmet");
                            T.ensureVisible(a,tile);
                            local v=mode=="bare" || mode=="air"?0:mode=="variant"?3:mode=="damage"?2:1;
                            local rec=M.newRecord(id,{Source="test",Variant=v,Champ=false,FactoryGiven=true,SkipTraits=true});
                            local aid="none";
                            if(mode=="armor" || mode=="damage" || mode=="land"){
                                local fits=[];
                                foreach(key in armor) if(M.checkArmor(id,key)==null)fits.push(key);
                                if(fits.len()>0){
                                    aid=id=="knight_warhorse"?"knight_barding":id=="warhorse"?"mail_barding":fits[(page.Start+i)%fits.len()];
                                    c.ok(M.putArmor(rec,M.newArmorRecord(aid,{Source="test"})),"armor "+id);
                                }
                            }
                            local st=M.attach(a,rec);
                            c.ok(st!=null && st.Riding,"rider "+id);
                            if(mode=="damage"){
                                rec.Dur=::Math.max(1,rec.DurMax/3);
                                rec.ArmorVal=::Math.max(0,rec.ArmorVal/3);
                            }
                            a.getSkills().update();
                            if(mode=="air" || mode=="land"){
                                F.grantFlightSkills(a);
                                if(mode=="air" && !F.isAirborne(a))F.enterAirborne(a,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="battle_start"});
                                if(mode=="land" && F.isAirborne(a))F.landActor(a,"active",null,0);
                                F.Visuals.refreshActor(a);
                                c.eq(F.isAirborne(a),mode=="air","stance "+id);
                            }else M.Visuals.refreshActor(a);
                            local back=a.getSprite("pale_mount_back"),front=a.getSprite("pale_mount_front");
                            c.ok(back.Visible && back.HasBrush && front.Visible && front.HasBrush,"visible body "+id);
                            local shell=a.getSprite("pale_mount_armor_front");
                            if(aid=="giant_spider_chitin_armor" && rec.ArmorVal>0){
                                // These spiders bake armor and injury into the three body sprites.
                                local skin=(id=="giant_spider"?0:4)+v;
                                local label="fh_sp_"+skin+"_"+(mode=="damage"?4:1)+"_";
                                c.eq(front.getBrush().Name,label+"front","integrated front "+id);
                                c.eq(back.getBrush().Name,label+"back","integrated back "+id);
                                c.eq(a.getSprite("pale_mount_saddle").getBrush().Name,label+"saddle","integrated saddle "+id);
                                c.ok(!shell.Visible,"no duplicate shell "+id);
                            }
                            else if(aid!="none" && rec.ArmorVal>0)c.ok(shell.Visible && shell.HasBrush,"barding rendered "+id);
                            T.logPair("roster",{page=page.Name,slot=i,id=id,gear=aid,variant=v,front=front.HasBrush?front.getBrush().Name:"none",plate=shell.Visible && shell.HasBrush?shell.getBrush().Name:"none"});
                        }
                        T.lightArena();cam.zoomTo(1.03,2.0);cam.setPos(center.Pos);
                        ::Time.scheduleEvent(::TimeUnit.Real,1300,function(_){
                            cam.setPos(center.Pos);T.logPair("screen_capture",{page=page.Name});
                            ::Time.scheduleEvent(::TimeUnit.Real,2300,render,idx+1);
                        },null);
                    }catch(e){c.ok(false,"gallery "+idx+" "+e);finish();}
                };
                ::Time.scheduleEvent(::TimeUnit.Real,1200,render,0);
            });
        }
    });
},::Hooks.QueueBucket.VeryLate);
