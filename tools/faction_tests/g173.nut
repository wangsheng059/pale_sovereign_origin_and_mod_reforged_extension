// Compare real roster and coffin riders on the installed mounts and the J rig.
// The scenario is disposable. No campaign, settings or live assets are written.
local mod = ::Hooks.register("z_tmp_cavalry_test_g173", "1.0.0", "Allied rider seats");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
// Use the same clear-weather lighting as the unit study.
mod.hook("scripts/entity/tactical/tactical_entity_manager",function(q)
{
    q.setupAmbience = @(__original) function(_worldTile)
    {
        local t=::World.getTime().TimeOfDay;
        local weather=::Tactical.getWeather();
        weather.setAmbientLightingColor(::createColor(::Const.Tactical.AmbientLightingColor.Time[t]));
        weather.setAmbientLightingSaturation(::Const.Tactical.AmbientLightingSaturation.Time[t]);
    };
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
    ::include("cavalry_tests/common");
    ::include("pale_sovereign/field_study_j");
    local T=::CavTest, S=::PaleSovereign, M=S.Mounts, F=S.Flight, J=S.FieldStudyJ;
    T.registerGroup(mod,"g173",{
        Title="Allied player and coffin seats", Kind="world", Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local c=T.newChecker(), roster=::World.getPlayerRoster(), chief=S.chief(), pet=S.mainPet();
            local actors=[], original=[], candidate=[], rows=[];
            local ids=["squire","mentor","noble","hedge_knight","barrow_knight","headless_rider","soulbound_knight","lich_king"];
            local mounts=["knight_warhorse","knight_warhorse","royal_gryphon","wyvern_tamed",
                "bone_warhorse","rotten_warhorse","bone_warhorse","bone_warhorse"];
            local function requireOK(ok,msg)
            {
                if (!ok) throw msg;
                c.ok(true,msg);
            }
            local function recruit(bg)
            {
                // Use the first naturally rolled riding group. No hero flags are manufactured.
                for (local n=0;n<24;n++)
                {
                    local bro=S.spawnBrother(bg+"_background",null,-1,false);
                    if (M.Content.hasHorsemanshipGroup(bro)) return bro;
                    roster.remove(bro);
                }
                throw "could not recruit a natural rider "+bg;
            }
            local function knight(kind,branch,upgrade)
            {
                local bro=S.createUndead(kind,null,false,true,branch);
                bro.m.Level=7;
                bro.m.XP=::Const.LevelXP[6];
                requireOK(S.tierCanPromote(bro,upgrade),"promotion eligible "+upgrade);
                S.tierPromote(bro,upgrade);
                requireOK(S.isUndead(bro) && S.getUndeadTier(bro)==3 && bro.getBackground().getID()=="background.pale_"+upgrade,"promoted "+upgrade);
                requireOK(M.Content.hasHorsemanshipGroup(bro),"innate riding "+upgrade);
                return bro;
            }
            local function soulbound()
            {
                local pending=S.soulboundPending(), known={};
                foreach (a in roster.getAll()) known[a.getID()] <- true;
                pending.push({ Class="knight", Name="Seat check", Stats=[92,67,10,9,99,111,36,95],
                    Legacy="", LegacyName="", Items=["scripts/items/weapons/arming_sword","scripts/items/shields/heater_shield",
                    "scripts/items/armor/mail_hauberk","scripts/items/helmets/nasal_helmet"] });
                S.saveSoulboundPending(pending);
                S.recruitSoulbound(pending.len()-1);
                foreach (a in roster.getAll())
                    if (!(a.getID() in known) && S.isSoulbound(a)) return a;
                throw "soulbound recruitment failed";
            }
            local function record(id)
            {
                return M.newRecord(id,{Source="test",Variant=0,Champ=false,FactoryGiven=true,SkipTraits=true});
            }
            try
            {
                world.setPause(true);
                S.set("IntroPending",0);
                S.set("PendingSoul",0);
                requireOK(chief!=null && pet!=null && M.isMentor(chief),"actual mentor and guard");
                actors.push(recruit("squire"));
                actors.push(chief);
                actors.push(recruit("adventurous_noble"));
                actors.push(recruit("hedge_knight"));
                T.equipLoadout(actors[0],"scripts/items/weapons/arming_sword","scripts/items/shields/kite_shield",
                    "scripts/items/armor/mail_hauberk","scripts/items/helmets/nasal_helmet");
                T.equipLoadout(actors[2],"scripts/items/weapons/fighting_spear","scripts/items/shields/heater_shield",
                    "scripts/items/armor/leather_lamellar","scripts/items/helmets/nasal_helmet");
                T.equipLoadout(actors[3],"scripts/items/weapons/longaxe",null,"scripts/items/armor/mail_hauberk",null);

                // Hold both oath-specific examples in this isolated gallery only.
                S.set("Oath",S.Oath.Champion);
                S.SuppressPromoAnim=true;
                S.FreeTier=false;
                ::World.Assets.addMoney(8000);
                S.set("Reserve",90);
                S.addMaterials("jade",6);
                requireOK(S.countItems("misc.pale_jade")>=6,"promotion materials");
                actors.push(knight("skeleton","grave_guard","barrow_knight"));
                actors.push(knight("zombie","fallen_hero","headless_rider"));
                requireOK(!M.Coffins.checkCoffinMount(pet,record("bone_warhorse")).OK,"starter guard cannot ride");
                S.set("GuardWins",S.GuardWinsNeeded);
                S.removeMaterial("jade");
                S.removeMaterial("jade");
                S.promoteGuard(pet);
                requireOK(S.isLich(pet) && M.Coffins.getCoffinPrototype(pet).Role=="rider","promoted coffin eligibility");
                requireOK(!M.Coffins.checkCoffinMount(pet,record("knight_warhorse")).OK,"no living horse for coffin");
                local attach=M.Coffins.equipMount(pet,record("bone_warhorse"),{FromRecord=true});
                requireOK(attach.OK,"coffin mount "+attach.Reason);
                S.set("Oath",S.Oath.Scourge);
                actors.push(soulbound());
                foreach (i,a in actors)
                {
                    if (i>=4) requireOK(!M.checkRide(a,"knight_warhorse").OK,"undead reject living mount "+ids[i]);
                    local result=M.checkRide(a,mounts[i]);
                    requireOK(result.OK,"rider eligibility "+ids[i]+" "+result.Reason);
                    local rec=M.getBoundRecord(a);
                    if (i==4 || i==5) requireOK(rec!=null && rec.Mount==mounts[i],"promotion gift "+ids[i]);
                    else
                    {
                        if (rec!=null) M.unbind(a);
                        local item=record(mounts[i]);
                        if (i<2) requireOK(M.putArmor(item,M.newArmorRecord("knight_barding",{Source="test"})),"plate barding");
                        requireOK(M.bind(a,item),"roster bind "+ids[i]);
                    }
                    requireOK(M.getBoundRecord(a).Mount==mounts[i],"bound "+ids[i]);
                }
                ::World.Assets.updateFormation(true);
            }
            catch(e)
            {
                c.ok(false,"allied setup "+e);
                T.finishCase(1730,"test_1730_allied_seats",c);
                done();
                return;
            }

            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_173",[dummy],function(ts)
            {
                local view=::Settings.getTempGameplaySettings();
                view.HighlightBlockedTiles=false;
                view.HideTrees=false;
                ::Tactical.setBlockedTileHighlightsVisibility(false);
                local ar=T.prepareFlatArena(16,15), x=ar.X+8, y=ar.Y+7;
                local cam=::Tactical.getCamera(),render=null;
                local pages=["original","native94","normal","grid","detail","double_01_02","double_03_04","double_05_06","double_07_08"];
                F.Visuals.isBobAllowed=function(){return false;};
                local function finish()
                {
                    foreach(a in actors) if(a!=null && !::MSU.isNull(a)) J.release(a);
                    T.finishCase(1730,"test_1730_allied_seats",c);
                    render=null;
                    T.CombatLockEnd=false;
                    done(ts);
                }
                local function show(a,px,py)
                {
                    local tile=T.placeAt(a,px,py);
                    requireOK(tile!=null && a.isPlacedOnMap() && a.getTile().ID==tile.ID,"placement "+px+" "+py);
                    T.ensureVisible(a,tile);
                }
                local function prepare()
                {
                    show(chief,x,y);
                    local dst=::Tactical.getTileSquare(x+1,y);
                    local skill=chief.getSkills().getSkillByID("actives.unleash_companion");
                    requireOK(skill!=null && dst.IsEmpty,"coffin release tile");
                    chief.setActionPoints(9);chief.setFatigue(0);
                    skill.onUse(chief,dst);
                    requireOK(dst.IsOccupiedByActor,"coffin release");
                    local guard=dst.getEntity();
                    actors.push(guard);
                    requireOK(S.isDeployed(pet,guard) && guard.isAlliedWith(chief),"real allied coffin companion");
                }
                local function arrange()
                {
                    foreach(i,a in actors)
                    {
                        show(a,x+3*(i%4)-5,y+2-4*(i/4));
                        local st=M.getState(a);
                        requireOK(st!=null && st.Riding && st.Record.Mount==mounts[i],"riding "+ids[i]);
                        if (i==7) requireOK(st.IsCoffinPet,"coffin rider context");
                        if (i==2 || i==3)
                        {
                            if (!F.isAirborne(a)) F.enterAirborne(a,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="battle_start"});
                            F.Visuals.refreshActor(a);
                            requireOK(F.isAirborne(a),"airborne "+ids[i]);
                        }
                        else M.Visuals.refreshActor(a);
                    }
                }
                local function brush(a,key)
                {
                    if (!a.hasSprite(key)) return "none";
                    local v=a.getSprite(key);
                    return v.Visible && v.HasBrush ? v.getBrush().Name : "none";
                }
                local function inspect(i,p,zoom)
                {
                    local a=actors[i], st=M.getState(a);
                    local body=a.getSprite("body"), anchor=a.getSpriteOffset("body");
                    local socket=a.getSprite("socket"), fixed=socket.Scale;
                    local front=brush(a,"pale_mount_front"), back=brush(a,"pale_mount_back");
                    local head=brush(a,"head"), gear=brush(a,"armor"), label=ids[i];
                    local profile=-1,dx=0,dy=0;
                    c.ok(st!=null && st.Riding && st.Record.Mount==mounts[i],"unchanged mount "+label);
                    c.ok(a.isAlive() && a.isAlliedWithPlayer(),"real ally "+label);
                    c.ok(body.HasBrush && body.Visible && socket.Visible && socket.HasBrush,"body and base "+label);
                    c.ok(front!="none" && back!="none","visible mount "+label);
                    if (p==0)
                    {
                        original.push({Head=head,Armor=gear,Body=brush(a,"body"),Scale=body.Scale,Socket=fixed,Front=front,Back=back,Weapon=brush(a,"arms_icon"),Shield=brush(a,"shield_icon")});
                    }
                    else
                    {
                        local ctrl=original[i], d=rows[i];
                        profile=d.Profile;
                        dx=d.DX; dy=d.DY;
                        c.eq(profile,p==1?-1:(i==0 || i==1?1:i==2?3:i==3?4:-1),"profile "+label);
                        c.eq(head,ctrl.Head,"native head "+label);
                        c.eq(gear,ctrl.Armor,"native armor "+label);
                        c.eq(brush(a,"body"),ctrl.Body,"native body "+label);
                        c.eq(brush(a,"arms_icon"),ctrl.Weapon,"native weapon "+label);
                        c.eq(brush(a,"shield_icon"),ctrl.Shield,"native shield "+label);
                        c.approx(body.Scale,ctrl.Scale*0.94*zoom,0.002,"native body ratio "+label);
                        c.approx(fixed,(profile>=0?J.SocketScale[profile]:ctrl.Socket)*zoom,0.002,"pedestal ratio "+label);
                        if (profile>=0)
                        {
                            local prefix="j7_0"+(profile+1)+"_seat_";
                            c.ok(front.find(prefix)==0 && back.find(prefix)==0,"J mount only "+label);
                        }
                        else
                        {
                            c.eq(front,ctrl.Front,"native mount front "+label);
                            c.eq(back,ctrl.Back,"native mount back "+label);
                        }
                        if (p==2) candidate.push({Body=body.Scale,X=d.X,Y=d.Y,Front=front,Back=back});
                        if (p>=5)
                        {
                            c.approx(body.Scale,candidate[i].Body*2.0,0.002,"double scale "+label);
                            c.eq(front,candidate[i].Front,"double front "+label);
                            c.eq(back,candidate[i].Back,"double back "+label);
                        }
                    }
                    T.logPair("allied_seat",{page=pages[p],slot=i,id=label,mount=mounts[i],actor=a.getID(),profile=profile,
                        rider=M.getRiderKind(a),coffin=i==7?1:0,air=F.isAirborne(a)?1:0,zoom=zoom,
                        body=brush(a,"body"),head=head,armor=gear,helmet=brush(a,"helmet"),weapon=brush(a,"arms_icon"),
                        shield=brush(a,"shield_icon"),front=front,back=back,saddle=brush(a,"pale_mount_saddle"),
                        bodyScale=body.Scale,socketScale=fixed,x=anchor.X,y=anchor.Y,dx=dx,dy=dy});
                }
                local highlights={};
                render=function(p)
                {
                    try
                    {
                        if (p>=pages.len()) {finish();return;}
                        foreach (id,t in highlights) t.clear(::Const.Tactical.DetailFlag.SpecialOverlay);
                        highlights.clear();
                        if (pages[p]=="grid")
                        {
                            foreach(a in actors)
                            {
                                local t=a.getTile();
                                for(local d=0;d<6;d++)
                                {
                                    local n=t.getNextTile(d);
                                    if(n.ID in highlights) continue;
                                    n.spawnDetail("zone_selection_overlay",::Const.Tactical.DetailFlag.SpecialOverlay,false,true);
                                    highlights[n.ID] <- n;
                                }
                            }
                        }
                        local first=0;
                        local count=8;
                        local zoom=1.0;
                        local focus=::Tactical.getTileSquare(x,p>=4?y+3:y);
                        if (p>=5)
                        {
                            first=2*(p-5);
                            count=2;
                            zoom=2.0;
                            foreach(i,a in actors)
                                if (i<first || i>=first+count)
                                {
                                    show(a,x-6+3*(i%4),y-7-(i/4));
                                    J.rider(a,1.0,0,-460,i<4);
                                }
                            for(local j=0;j<2;++j) show(actors[first+j],x+2*j-1,y);
                        }
                        if (p==0) cam.zoomTo(1.03,2.0);
                        T.lightArena();
                        cam.setPos(focus.Pos);
                        ::Time.scheduleEvent(::TimeUnit.Real,850,function(_)
                        {
                            try
                            {
                                if (p>0)
                                {
                                    rows.resize(8);
                                    for(local j=0;j<count;++j)
                                    {
                                        local i=first+j;
                                        local ox=p>=5?(j==0?-325:325):0;
                                        local oy=p>=4?208:0;
                                        rows[i]=J.rider(actors[i],zoom,ox,oy,p>1 && i<4);
                                    }
                                }
                                cam.setPos(focus.Pos);
                                // The turn bar can leave a hover card over the centre after arranging the roster.
                                ::Tooltip.hide();
                                ::Time.scheduleEvent(::TimeUnit.Real,1350,function(_)
                                {
                                    try
                                    {
                                        for (local j=0;j<count;++j) inspect(first+j,p,zoom);
                                        cam.setPos(focus.Pos);
                                        T.logPair("screen_capture",{page=pages[p]});
                                        ::Time.scheduleEvent(::TimeUnit.Real,2400,render,p+1);
                                    }catch(e){c.ok(false,"seat check "+p+" "+e);finish();}
                                },null);
                            }catch(e){c.ok(false,"seat pose "+p+" "+e);finish();}
                        },null);
                    }catch(e){c.ok(false,"seat page "+p+" "+e);finish();}
                };
                try
                {
                    prepare();
                    ::Time.scheduleEvent(::TimeUnit.Real,2400,function(_)
                    {
                        try {arrange();render(0);}
                        catch(e){c.ok(false,"seat arrangement "+e);finish();}
                    },null);
                }catch(e){c.ok(false,"pet release "+e);finish();}
            });
        }
    });
},::Hooks.QueueBucket.VeryLate);
