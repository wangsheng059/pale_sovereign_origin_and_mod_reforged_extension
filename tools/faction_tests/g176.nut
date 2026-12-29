// Controlled equipment inspection in the real tactical renderer. No sprite edits in the test.
local study = false; // TACK_STUDY
local mod=::Hooks.register("z_tmp_cavalry_test_g176","1.0.0","Wyvern saddle fit");
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu",">mod_reforged",">mod_pale_sovereign",">mod_conquest",">mod_stronghold"],function()
{
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
    ::include("cavalry_tests/common");
    if(study) ::include("pale_sovereign/field_j_all");
    local T=::CavTest,S=::PaleSovereign,M=S.Mounts,F=S.Flight,FV=F.Visuals;
    local skin="wyvern_hide_saddle",iron="crude_wyvern_barding",bone="bone_wyvern_barding",nether="nether_wyvern_barding";
    local living="wyvern_young",dead="undead_wyvern_young";
    // Five compatible juvenile loadouts. Compare a true enemy to company trial riders.
    local cases=[[living,skin],[living,iron],[dead,skin],[dead,iron],[dead,bone],
        ["wyvern_tamed",iron],["undead_wyvern",bone],["undead_wyvern",iron],
        ["nether_bone_wyvern",bone],["bone_dragon",nether]];
    local pages=["folded","spread","half_air","half_ground","wing","zero","repair"];
    T.registerGroup(mod,"g176",{
        Title="Fitted juvenile wyvern barding",Kind="world",Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG15",Affixes=false,
        OnWorld=function(world,done)
        {
            T.CombatLockEnd=true;
            local enemy=::Const.Faction.Enemy,pc=::Const.Faction.Player;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_176",[dummy],function(ts)
            {
                local c=T.newChecker(),actors=[],step=null,finished=false;
                local function finish()
                {
                    if(finished)return;
                    finished=true;
                    T.finishCase(1760,"test_1760_saddle_fit",c);
                    T.CombatLockEnd=false;
                    step=null;
                    done(ts);
                }
                local function abort(e){c.ok(false,"tack probe "+e);finish();}
                try
                {
                    local ar=T.prepareFlatArena(16,15),cx=ar.X+8,cy=ar.Y+7;
                    local focus=::Tactical.getTileSquare(cx,cy),cam=::Tactical.getCamera();
                    local J=FV.JuvenileTack;
                    FV.isBobAllowed=function(){return false;};
                    // Exercise every registered natural and study brush, including all four finishes.
                    local tested=0;
                    foreach(mid,_ in J.Species)foreach(aid,_host in J.Native)
                    {
                        local nominal={Mount=mid,Armor=aid,ArmorVariant=0};
                        if (!J.fitted(nominal))continue;
                        foreach(stance in ["folded","spread","study"])
                        {
                            if(stance=="study" && !(mid in J.Young))continue;
                            for(local variant=0;variant<4;++variant)foreach(damage in [false,true])
                            {
                                nominal.ArmorVariant=variant;
                                local pair=J.brushes(nominal,damage,stance);
                                c.ok(pair.Back!=null && pair.Front!=null && pair.Back!=pair.Front,"unique fit "+mid+" "+aid+" "+stance);
                                tested+=2;
                            }
                        }
                    }
                    c.eq(tested,528,"registered tack atlas coverage");
                    local function inspect(u,page,air,damage,wing)
                    {
                        local a=u.Actor,s=M.getState(a),idx=u.Index,rec=s.Record;
                        local active=page!="zero",tag=idx+" "+page,art=u.Study?"study":(air?"spread":"folded");
                        c.eq(a.getID(),u.ID,"same actor "+tag);
                        c.eq(rec.Mount,cases[idx][0],"same mount "+tag);
                        c.eq(rec.Armor,cases[idx][1],"same gear "+tag);
                        c.eq(F.isAirborne(a),air,"stance "+tag);
                        c.eq(F.hasWingInjury(a),wing,"wing state "+tag);
                        c.eq(rec.ArmorVal>0,active,"remaining durability "+tag);
                        local function visible(id)
                        {
                            if(!a.hasSprite(id))return "";
                            local sp=a.getSprite(id);
                            return sp.HasBrush && sp.Visible && sp.Alpha>0?sp.getBrush().Name:"";
                        }
                        local rear=visible("pale_mount_armor_back"),near=visible("pale_mount_armor_front");
                        local front=visible("pale_mount_front"),back=visible("pale_mount_back");
                        c.ok(front!="" && back!="" && visible("pale_mount_saddle")!="","host body "+tag);
                        c.eq(visible("pale_mount_tack"),"","no folded head copy "+tag);
                        c.eq(visible("pale_mount_injury"),"","no default head copy "+tag);
                        if(!u.Study)c.eq(back.find("_wingdmg")!=null,wing,"real wing damage "+tag);
                        else c.ok(front.find("ja_")==0,"study silhouette "+tag);
                        if(!active)
                        {
                            c.eq(rear,"","bare rear "+tag);
                            c.eq(near,"","bare front "+tag);
                        }
                        else
                        {
                            if(idx==5 || idx==6)
                            {
                                c.ok(near.find("pale_marmor_front_")==0,"same-host adult front "+tag);
                                c.ok(rear.find("pale_marmor_back_")==0,"same-host adult rear "+tag);
                            }
                            else
                            {
                                local pair=J.brushes(rec,damage,art);
                                c.eq(near,pair.Front,"fitted front "+tag);
                                c.eq(rear,pair.Back,"fitted rear "+tag);
                            }
                            c.eq(near.find("_damaged")!=null,damage,"armor wear "+tag);
                            foreach(id in ["pale_mount_armor_back","pale_mount_armor_front"])
                            {
                                local sp=a.getSprite(id),host=a.getSprite("pale_mount_front");
                                local p=a.getSpriteOffset(id),q=a.getSpriteOffset("pale_mount_front");
                                c.eq(sp.isFlippedHorizontally(),host.isFlippedHorizontally(),"direction "+tag);
                                c.approx(sp.Scale,host.Scale,0.002,"scale "+tag);
                                c.approx(p==null?0:p.X,q==null?0:q.X,0.1,"seat x "+tag);
                                c.approx(p==null?0:p.Y,q==null?0:q.Y,0.1,"seat y "+tag);
                            }
                        }
                        local tile=a.getTile();
                        T.logPair("tack_fit",{page=page,slot=idx,actor=u.ID,mount=rec.Mount,armor=rec.Armor,variant=rec.ArmorVariant,
                            val=rec.ArmorVal,air=air,wing=wing,study=u.Study,back=back,front=front,rear=rear==""?"none":rear,near=near==""?"none":near,
                            screenX=960+(tile.Pos.X-focus.Pos.X)/1.03,screenY=540-(tile.Pos.Y-focus.Pos.Y)/1.03});
                    }
                    foreach(i,row in cases)
                    {
                        local raider=i==1;
                        local path=raider?"scripts/entity/tactical/enemies/orc_sky_raider":"scripts/entity/tactical/player";
                        local a=T.spawnUnit(path,raider?enemy:pc,cx-6+3*(i%5),cy+(i<5?2:-2),false);
                        if(a==null)throw "spawn "+i;
                        if(raider)
                        {
                            local troop=clone dummy;
                            troop.Script <- path;
                            ::Tactical.Entities.setupEntity(a,troop);
                            if(!M.isMounted(a))a.onSpawned();
                        }
                        else
                        {
                            a.setStartValuesEx(["militia_background"],false);
                            T.equipLoadout(a,"scripts/items/weapons/arming_sword",null,
                                "scripts/items/armor/leather_lamellar","scripts/items/helmets/nasal_helmet");
                            S.FH.giveSkill(a,"perks/perk_pale_mounted_combat");
                            local rec=M.newRecord(row[0],{Source="test",Variant=i%4,Champ=false,FactoryGiven=true,SkipTraits=true});
                            if(M.checkArmor(row[0],row[1])!=null || !M.putArmor(rec,M.newArmorRecord(row[1],{Source="test",Variant=i%4})))
                                throw "incompatible gear "+i;
                            M.attach(a,rec);
                        }
                        a.getSkills().update();
                        a.getSkills().onCombatStarted();
                        if(!M.isMounted(a))throw "not mounted "+i;
                        actors.push({Actor=a,Index=i,ID=a.getID(),Study=study && i<5});
                    }
                    ::Tactical.setBlockedTileHighlightsVisibility(false);
                    cam.zoomTo(1.03,2.0);
                    step=function(n)
                    {
                        if(finished)return;
                        try
                        {
                            if(n>=pages.len()){finish();return;}
                            local page=pages[n],wing=page=="wing",air=(n==1||n==2||n==4||n==6);
                            local wear=(n==2||n==3||n==4);
                            foreach(u in actors)
                            {
                                local a=u.Actor,s=M.getState(a),rec=s.Record,maxArmor=M.Armors[rec.Armor].Armor;
                                rec.ArmorVal=page=="zero"?0:(wear?maxArmor/2:maxArmor);
                                rec.Dur=wing?::Math.max(1,rec.DurMax/4):rec.DurMax;
                                if(page=="repair" && u.Index==1)a.setFaction(::Const.Faction.PlayerAnimals);
                                F.refreshWingInjury(a,true);
                                if(air && !F.isAirborne(a))
                                    F.enterAirborne(a,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="battle_start"});
                                if(!air && F.isAirborne(a))F.landActor(a,"reset",null,0);
                                FV.refreshActor(a);
                                if(n==0 && u.Study)S.FieldJAll.apply(a,u.Index==1?"orc_sky_raider":"trial_undead_wyvern_young");
                                T.ensureVisible(a,a.getTile());
                            }
                            T.lightArena();
                            cam.setPos(focus.Pos);
                            ::Tooltip.hide();
                            ::Time.scheduleEvent(::TimeUnit.Real,900,function(_)
                            {
                                try
                                {
                                    foreach(u in actors) inspect(u,page,air,wear,wing);
                                    ::Tooltip.hide();
                                    T.logPair("screen_capture",{page=page});
                                    ::Time.scheduleEvent(::TimeUnit.Real,1650,step,n+1);
                                }
                                catch(e){abort(e);}
                            },null);
                        }
                        catch(e){abort(e);}
                    };
                    ::Time.scheduleEvent(::TimeUnit.Real,12600,step,0);
                }
                catch(e){abort(e);}
            });
        }
    });
},::Hooks.QueueBucket.VeryLate);
