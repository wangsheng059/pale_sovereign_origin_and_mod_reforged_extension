local mod = ::Hooks.register("z_tmp_cavalry_test_g112", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.hook("scripts/states/tactical_state",function(q)
{
    q.tactical_combat_result_screen_onLeavePressed = @(__original) function()
    {
        local ts=this;
        ::Time.scheduleEvent(::TimeUnit.Real,1800,function(_){ __original.call(ts); },null);
    };
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g112",{
        Title="Faction world 112", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local hc=::HumanSlaveCapture, N=::BGP.Necro, P=::BGP.NecroPet, Q=::AC.Acquire;
            local enemy=::Const.Faction.Enemy, pc=::Const.Faction.Player, slot=::Const.ItemSlot.Accessory;
            local specs=[["south","eagle","desert_eagle",false],["north","scout","pegasus",false],["north","pegasus","royal_pegasus",false],["north","gryphon","royal_gryphon",false]], together=false, owners=[], rows=[], captured=[], orig=hc.getCfg;
            S.set("IntroPending",0);world.setPause(true);
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- enemy;
            dummy.Variant <- 0;
            foreach(i,row in specs)
            {
                local b=::World.getPlayerRoster().create("scripts/entity/tactical/player");
                b.setStartValuesEx(["bgp_necromancer_background"],false);
                local old=b.getItems().getItemAtSlot(slot);
                if (old!=null) b.getItems().unequip(old);
                local skills=b.getSkills();
                if (!N.canRaiseAll(b)) skills.add(::new("scripts/skills/backgrounds/bgp_necromancer_background"));
                if (!skills.hasSkill("perk.bgp_necro_grandmaster")) skills.add(::new("scripts/skills/perks/perk_bgp_necro_grandmaster"));
                if (!skills.hasSkill("actives.bgp_necro_bind")) skills.add(::new("scripts/skills/actives/bgp_necro_bind_skill"));
                if (!skills.hasSkill("actives.companions_tame")) skills.add(::new("scripts/companions/player/companions_tame"));
                owners.push(b);
            }
            ::World.Assets.updateFormation(true);
            local function report()
            {
                ::Time.scheduleEvent(::TimeUnit.Real,450,function(_){
                    T.caseRun(1124,"test_1124_retained",function(c){
                        foreach(r in captured)
                        {
                            local it=r.Bro.getItems().getItemAtSlot(slot);
                            c.ok(it!=null && it.getType()==r.Type && P.isOwnItem(it),"returned "+r.Key);
                        }
                    });
                    done();
                },null);
            }
            local function second()
            {
                hc.getCfg=orig;
                ::Time.scheduleEvent(::TimeUnit.Real,1300,function(_)
                {
                    T.caseRun(1122,"test_1122_no_captive",function(c){
                        c.eq(hc.getStashCaptives().len(),0,"victory settlement duplicate");
                        foreach(r in captured)
                        {
                            local pet=r.Bro.getItems().getItemAtSlot(slot);
                            c.ok(pet!=null && pet.getType()==r.Type && pet.getTooltip().len()>0,"retained "+r.Key);
                        }
                    });
                    if(captured.len()==0){done();return;}
                    T.startFlatCombat(world,"Redeploy_112",[dummy],function(ts){
                        local ar=T.prepareFlatArena(16,10);
                        foreach(i,r in captured) T.caseRun(11230+i,"test_"+(11230+i)+"_redeploy",function(c)
                        {
                            local owner=r.Bro, x=ar.X+2+(i%4)*3,y=ar.Y+2+(i/4)*3;
                            T.placeAt(owner,x,y);
                            local item=owner.getItems().getItemAtSlot(slot),dest=::Tactical.getTileSquare(x+1,y);
                            if (!dest.IsEmpty) T.clearTile(dest);
                            local unleash=owner.getSkills().getSkillByID("actives.unleash_companion");
                            c.ok(unleash!=null,"has release "+r.Key);
                            if (unleash==null) return;
                            owner.setActionPoints(9);owner.setFatigue(0);
                            local ok=unleash.onUse(owner,dest);
                            c.ok(dest.IsOccupiedByActor,"released "+r.Key);
                            if (!dest.IsOccupiedByActor) return;
                            local pet=dest.getEntity(), st=M.getState(pet), s=pet.getSkills();
                            local path=S.scriptBase(::IO.scriptFilenameByHash(pet.ClassNameHash));
                            c.ok(pet.isAlive() && pet.isAlliedWith(owner) && pet.getFlags().has("undead"),"real undead");
                            c.ok(st==null || !st.Riding,"no copied temporary mount");
                            local weapon=pet.getMainhandItem();
                            T.logPair("release",{role=r.Key,template=path,mount=st==null?"none":st.Record.Mount,gear=weapon!=null?weapon.getID():"none",shoot=s.hasSkill("actives.aimed_shot") || s.hasSkill("actives.quick_shot")?1:0,archery=s.hasSkill("perk.pale_mounted_archery")?1:0,skills=s.getSkillsByFunction(@(k) k.isType(::Const.SkillType.Active)).len()});
                        });
                        T.finishCombatAndContinue(ts);
                    },report);
                },null);
            }
            T.startFlatCombat(world,"Raise_112",[dummy],function(ts)
            {
                local ar=T.prepareFlatArena(16,10);
                hc.getCfg=function(key,val) { return key=="NetCaptureChance"?100:key=="CaptureChance"?0:orig.call(this,key,val); };
                foreach(i,row in specs) T.caseRun(11210+i,"test_"+(11210+i)+"_raise",function(c)
                {
                    local owner=owners[i], x=ar.X+2+(i%4)*3,y=ar.Y+2+(i/4)*3;
                    T.placeAt(owner,x,y);
                    local role=row[1], id=role+"_"+i, t=null;
                    if(row[0]!="raw")
                    {
                        local h=F.hubs(row[0])[0];
                        t=F.troop(h,F.unit(h,role,row[2],row[3]),enemy);
                    }
                    else
                    {
                        t=clone ::Const.World.Spawn.Troops.BanditThug;
                        t.Script <- "scripts/entity/tactical/enemies/"+role; t.Variant <- 0;t.Faction <- enemy;
                    }
                    local v=T.spawnUnit(t.Script,enemy,x+1,y,false);
                    ::Tactical.Entities.setupEntity(v,t);
                    if (row[0]=="raw" && "attachFlightMountIfNeeded" in v) v.attachFlightMountIfNeeded();
                    local tile=v.getTile(), uid=v.getID(), st=M.getState(v), ride=st!=null && st.Riding;
                    local beforeGear=v.getMainhandItem()!=null?v.getMainhandItem().getID():"none";
                    local mid=ride?st.Record.Mount:"none";
                    if (together && ride)
                    {
                        st.Destroyed=true; st.Record.Dur=0; st.PendingDismount="destroyed";
                    }
                    local before=hc.Pending.len(),can=hc.isCapturable(v,owner);
                    if (can) v.getSkills().add(::new("scripts/skills/effects/net_effect"));
                    v.kill(owner,null,::Const.FatalityType.None,true);
                    local corpse=N.getCorpse(tile), pending=hc.Pending.len()-before;
                    local blocked=corpse!=null && N.blocksResurrection(corpse);
                    local plan=corpse==null?null:N.getRaisePlan(owner,corpse);
                    local prev=plan==null?null:M.Raise.previewRaise(owner,tile), raised=plan==null?null:N.raise(owner,tile);
                    local rs=raised!=null?M.getState(raised):null;
                    local kind=raised!=null?P.getTypeForEntity(raised,false):null;
                    local name=kind!=null && kind in P.TypeDefs ? P.TypeDefs[kind].Short : "none";
                    T.logPair("raise",{role=id,source=mid,weapon=beforeGear,armed=raised!=null && raised.getMainhandItem()!=null?raised.getMainhandItem().getID():"none",human=can?1:0,pending=pending,corpse=corpse==null?0:1,blocked=blocked?1:0,plan=plan==null?"none":S.scriptBase(plan.Script),raised=raised==null?"none":S.scriptBase(::IO.scriptFilenameByHash(raised.ClassNameHash)),pet=name,ride=rs==null?"none":rs.Record.Mount,after=hc.Pending.len()-before});
                    c.ok(!can || pending==1,"net candidate");
                    if (role=="sapper") { c.ok(!can && plan==null && raised==null,"no human or unregistered creature"); return; }
                    c.ok(raised!=null,"raised "+role);
                    if(raised==null) return;
                    if (together && ride)
                    {
                        c.ok(rs!=null && rs.Temporary && rs.Riding,"paired revival");
                        if(rs!=null) c.eq(rs.Record.Traits,st.Record.Traits,"joint death copies traits");
                    }
                    c.eq(hc.Pending.len(),before,"cancel same body "+id);
                    c.ok(!Q.eligible(owner,raised,"tame"),"friendly not tameable");
                    rows.push({Bro=owner,Minion=raised,Tile=tile,Key=id,Type=kind,Script=name,Orig=uid});
                });
                local spins=0,bindAll=null;
                bindAll=function(_)
                {
                    if (spins++<80) foreach (r in rows) if (!r.Minion.isAttackable())
                    {
                        ::Time.scheduleEvent(::TimeUnit.Real,140,bindAll,null);
                        return;
                    }
                    foreach(i,r in rows) T.caseRun(11250+i,"test_"+(11250+i)+"_bind",function(c){
                        local a=r.Bro, target=r.Minion, gear=a.getItems();
                        local sk=a.getSkills().getSkillByID("actives.bgp_necro_bind");
                        a.setActionPoints(9);a.setFatigue(0);
                        local realTile=target.getTile();
                        local oldVisible=r.Tile.IsVisibleForPlayer;
                        T.ensureVisible(a,realTile);
                        T.logPair("bindcheck",{id=r.Key,dest=Q.destination(a,"bind"),range=a.getTile().getDistanceTo(realTile),user=a.getID(),skillUser=sk.getContainer().getActor().getID(),verified=sk.onVerifyTarget(a.getTile(),r.Tile)?1:0,same=r.Tile.ID==realTile.ID?1:0,atk=target.isAttackable()?1:0,vis=oldVisible?1:0});
                        local allowed=sk!=null && sk.canCommand(a,target), ok=allowed && sk.onUse(a,r.Tile);
                        local item=gear.getItemAtSlot(slot);
                        local coffin=item!=null && P.isOwnItem(item), rec=coffin?M.Raise.getCoffinMount(item):null;
                        T.logPair("binding",{role=r.Key,pet=r.Script,allowed=allowed?1:0,success=ok?1:0,coffin=coffin?1:0,temporary=rec!=null?1:0,loot=hc.Pending.len()});
                        if (r.Key.find("bp_flamewing_wyvern_boss")==0)
                        {
                            c.ok(!ok && !coffin && r.Type==null,"unique V5 creature has no companion prototype");
                            return;
                        }
                        c.ok(ok && coffin && item.getType()==r.Type,"bound "+r.Key);
                        c.ok(rec==null,"no mirror");
                        if (ok && coffin) captured.push(r);
                    });
                    T.finishCombatAndContinue(ts);
                };
                ::Time.scheduleEvent(::TimeUnit.Real,400,bindAll,null);
            },second);

        }
    });
}, ::Hooks.QueueBucket.VeryLate);
