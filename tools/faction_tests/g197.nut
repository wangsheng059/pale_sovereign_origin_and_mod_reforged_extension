// Companion native skill dispatch. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g197", "1.0.0", "Companion native skill dispatch");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_local_rules", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, F=S.FH, M=S.Mounts, AI=M.AI;
    local N=::BGP.Necro, NP=::BGP.NecroPet, root="scripts/entity/tactical/";
    local player=::Const.Faction.Player, enemy=::Const.Faction.Enemy, pet=::Const.Faction.PlayerAnimals;
    local ids=::Const.AI.Behavior.ID, types=::Const.SkillType;
    local Front=::BGP.Autopilot.Frontline, fly=S.Flight;
    local function route(a,sk)
    {
        local ag=a.getAIAgent(), id=sk.getID(), k=id.slice(8);
        if (id=="actives.darkflight" && ag.getBehavior(ids.PalePetAssault)!=null) return "assault";
        if (id=="actives.rf_en_garde_toggle") return sk.m.IsOn?"stance":"-";
        if (id=="actives.uproot_zoc" || id=="actives.sweep_zoc" || id=="actives.tail_slam_zoc") return "zoc";
        if (ag.getBehavior(ids.PaleMountedCharge)!=null)
        {
            if (id=="actives.pale_pass_under") return "under";
            if (id.find("actives.orc_shaman_")==0) return "shaman";
            if (fly.isSoloFlyer(a))
            {
                if (id==fly.BeastChargeID || id==fly.EagleMarkID || id==fly.ScavengeID || id==fly.WingBuffetID
                    || id==fly.TakeOffID || id==fly.LandID || id==fly.FlyOverID || id=="actives.pale_gargoyle_petrify")return "flight";
                if (sk.isTargeted() && (sk.isRanged() || id in S.FlightAI.NonMeleeHarassSkills))return "air_ranged";
                if (sk.isTargeted() && S.FlightAI.isCloseQuartersMeleeSkill(sk))return "air_melee";
            }
        }
        if (ag.getBehavior(ids.FH_Special)!=null && (k in F.Actions || k=="pale_giant_spider_bite" || k=="pale_giant_spider_web"))
            return "frontier";
        foreach(b in ag.m.Behaviors)
        {
            if(b==null || b.ClassName=="ai_engage_ranged" || b.ClassName=="ai_darkflight") continue;
            try { foreach(v in b.m.PossibleSkills) if(v==id) return b.ClassName; }catch(absent){}
        }
        return "-";
    }
    T.registerGroup(mod,"g197",{
        Title="Companion native skill dispatch",Kind="tactical",Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG3",ArenaW=14,ArenaH=12,Affixes=false,
        OnTactical=function(ts,ar,done)
        {
            T.enableTurbo50(ts);
            local c=T.newChecker(), roster=[], i=0, step=null, seen={}, used={}, total=0;
            local defs={};
            foreach(k,def in NP.TypeDefs){roster.push(k);defs[k] <- def;}
            foreach(k,_ in ::AC_PH_Compat.FlightBoundPetTypes)
                if (!(k in defs))
                {
                    local path=::Const.Companions.Library[k].Script;
                    defs[k] <- {Pet=path,Short=path.slice("scripts/companions/types/companions_pale_".len())};
                    roster.push(k);
                }
            roster.sort();
            local center=::Tactical.getTileSquare(ar.X+5,ar.Y+5);
            local at=function(d,r=1)
            {
                local t=center;
                for (local j=0;j<r;++j)t=t.getNextTile(d);
                return t;
            };
            local foes=[];
            foreach(tile in [at(2),at(3),at(1,3)])
            {
                local t=T.spawnUnit(root+"enemies/bandit_raider",enemy,tile.SquareCoords.X,tile.SquareCoords.Y);
                T.equipLoadout(t,"scripts/items/weapons/two_handed_hammer",null,"scripts/items/armor/mail_shirt",null);
                t.getSkills().update();t.setActionPoints(9);t.setFatigue(0);
                foes.push(t);
            }
            step=function()
            {
                if(i==roster.len())
                {
                    c.ok(total>120 && seen.len()>55,"substantial, non-empty sample");
                    c.ok(used.len()>=15,"actual choices in the live arena");
                    foreach(t in foes)if(T.isOnField(t))T.despawnUnit(t);
                    T.finishCase(1970,"all_undead_companion_native_skills",c);done();return;
                }
                local kind=roster[i++], def=defs[kind], name=def.Short, a=null, it=null;
                try
                {
                    Front.resetState();
                    a=T.spawnUnit(def.Pet,pet,center.SquareCoords.X,center.SquareCoords.Y);
                    it=::new("scripts/items/accessory/wardog_item");
                    it.setType(kind);if(kind in NP.TypeDefs)NP.fillFromEntity(it,a);
                    a.m.IsControlledByPlayer=false;
                    a.setItem(it);a.applyCompanionScaling();
                    a.getSkills().onCombatStarted();a.getSkills().update();
                    a.setActionPoints(a.getActionPointsMax());a.setFatigue(0);
                    local ag=a.getAIAgent();ag.onTurnStarted();
                    local known=ag.getKnownOpponents();known.clear();T.lightArena();
                    foreach(t in foes)
                    {
                        T.ensureVisible(a,t.getTile());
                        known.push({Actor=::MSU.asWeakTableRef(t),Tile=t.getTile(),TTL=6});
                    }
                    local actions="", possible={}, votes="", gap="", status="";
                    foreach(sk in a.getSkills().m.Skills)
                    {
                        if (sk==null || sk.isGarbage() || !sk.isActive() || sk.getItem()!=null)continue;
                        local id=sk.getID();
                        if (id=="actives.hand_to_hand" || id=="actives.pale_pass_under")continue;
                        local k=id.slice(8), path=route(a,sk);
                        seen[k] <- true; ++total;
                        if (path=="-") gap+=k+",";
                        if (path.find("ai_")==0) possible[path] <- true;
                        actions+=k+":"+path+",";
                        if (sk.isHidden() || !sk.isAffordable()) status+=k+":"+(sk.isHidden()?"hidden":"cost")+",";
                    }
                    local record=function(sk)
                    {
                        if (sk==null || ::MSU.isNull(sk)) return;
                        local id=sk.getID().slice(8);
                        if (!(id in seen)) return;
                        votes+=id+",";used[id] <- true;
                    };
                    foreach(b in ag.m.Behaviors)
                    {
                        if (b==null || !(b.ClassName in possible))continue;
                        local ok=false;
                        for(local j=0;j<100 && !ok;++j)ok=b.evaluate(a);
                        c.ok(ok,name+" finite "+b.ClassName);
                        if (b.getScore()<=0) continue;
                        local sk=null;
                        try { sk=b.m.Skill; }catch(absent){}
                        if(sk==null)try { sk=b.m.SelectedSkill; }catch(absent){}
                        record(sk);
                    }
                    local upper=ag.getBehavior(ids.FH_Special);
                    if (upper!=null && upper.onEvaluate(a)>0 && upper.m.Plan!=null)
                        record(upper.m.Plan.Skill);
                    local ride=ag.getBehavior(ids.PaleMountedCharge);
                    if (ride!=null)
                    {
                        local plan=AI.evaluateActor(ride,a,{});
                        if (plan!=null)record(plan.Skill);
                    }
                    c.eq(gap,"",name+" missing "+gap);
                    T.logPair(name,{native=actions+"-",unavailable=status+"-",votes=votes+"-",gap=gap+"-",
                        ap=a.getActionPointsMax(),agent=ag.ClassName});
                }
                catch(err)
                {
                    ::logInfo("[CAV_TEST][CASE_ERROR] "+name+" "+err);
                    c.ok(false,name+" "+err);
                }
                if (it!=null) it.setEntity(null);
                if (T.isOnField(a)) T.despawnUnit(a);
                T.waitUntilIdle(step,70);
            };
            step();
        }
    });
},::Hooks.QueueBucket.VeryLate);
