// Vampire flight and follow-up. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g196", "1.0.0", "Vampire flight and follow-up");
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
    local Front=::BGP.Autopilot.Frontline;
    T.registerGroup(mod,"g196",{
        Title="Vampire land-and-strike", Kind="tactical", Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG3", ArenaW=16, ArenaH=14, Affixes=false,
        OnTactical=function(ts,ar,done)
        {
            T.enableTurbo50(ts);
            local c=T.newChecker(), step=null, i=0, center=::Tactical.getTileSquare(ar.X+4,ar.Y+4);
            local cases=["lord","vampire","adjacent","short","rooted","mounted","blocked","ally","swap","unsafe"];
            local at=function(d,r=1)
            {
                local t=center;
                for (local j=0;j<r;++j)t=t.getNextTile(d);
                return t;
            };
            step=function()
            {
                if (i==cases.len())
                {
                    T.finishCase(1960,"vampire_flight_and_followup",c);done();return;
                }
                Front.resetState();
                local mode=cases[i++], key=mode=="vampire"?"vampire":"rf_vampire_lord";
                local units=[], spots=[], marked=[], it=null, a=null, e=null, record={jump=0,follow=0};
                local spawn=function(path,tile,side)
                {
                    local u=T.spawnUnit(root+path,side,tile.SquareCoords.X,tile.SquareCoords.Y);
                    units.push(u);spots.push(tile);
                    return u;
                };
                local finish=function()
                {
                    T.logPair(mode,record);
                    T.waitUntilIdle(function(){
                        foreach(t in marked) t.Properties.IsMarkedForImpact=false;
                        if(it!=null) it.setEntity(null);
                        foreach(u in units) if(T.isOnField(u)) T.despawnUnit(u);
                        foreach(t in spots) if(t.IsEmpty)T.clearTile(t);
                        T.waitUntilIdle(step,80);
                    },240);
                };
                try
                {
                    local path=root+"bgp_undead/bgp_undead_"+key;
                    a=spawn("bgp_pet/bgp_pet_"+key,center,pet);
                    it=::new("scripts/items/accessory/wardog_item");
                    it.setType(NP.Types[path]);NP.fillFromEntity(it,a);
                    a.m.IsControlledByPlayer=false;a.setItem(it);a.applyCompanionScaling();
                    local weapon=key=="vampire"?"arming_sword":"greatsword";
                    T.equipLoadout(a,"scripts/items/weapons/"+weapon,null,"scripts/items/armor/mail_shirt",null);
                    a.getBaseProperties().MeleeSkill=100;
                    if(mode=="mounted")M.attach(a,M.newRecord("bone_warhorse",{SkipTraits=true}));
                    if(mode=="rooted")a.getSkills().add(::new("scripts/skills/effects/net_effect"));
                    a.getSkills().onCombatStarted();a.getSkills().update();a.setActionPoints(9);a.setFatigue(0);
                    local tile=at(2,mode=="adjacent"?1:4);
                    e=spawn("enemies/bandit_raider",tile,enemy);
                    T.equipLoadout(e,"scripts/items/weapons/war_bow","scripts/items/ammo/quiver_of_arrows",
                        "scripts/items/armor/mail_shirt","scripts/items/helmets/aketon_cap");
                    e.getSkills().update();e.setHitpoints(e.getHitpointsMax());e.setActionPoints(9);
                    if(mode=="unsafe")
                        foreach(t in ::std.Tile.iterAdjacent(tile)) { t.Properties.IsMarkedForImpact=true;marked.push(t); }
                    local ag=a.getAIAgent();AI.ensureAgentBehavior(ag,true);ag.onTurnStarted();
                    T.lightArena();T.ensureVisible(a,tile);
                    local known=ag.getKnownOpponents();known.clear();known.push({Actor=::MSU.asWeakTableRef(e),Tile=tile,TTL=6});
                    local b=ag.getBehavior(ids.PalePetAssault), old=ag.getBehavior(ids.Darkflight);
                    local flight=a.getSkills().getSkillByID("actives.darkflight");
                    local hit=a.getSkills().getSkillByID(key=="vampire"?"actives.slash":"actives.overhead_strike");
                    record.attack <- hit.getActionPointCost();record.cost <- flight.getActionPointCost();
                    if(mode=="short")a.setActionPoints(record.cost+record.attack-1);
                    local ap=a.getActionPoints();
                    c.ok(b!=null && old!=null,mode+" keep both agent hooks");
                    c.ok(old.evaluate(a) && old.getScore()==0,mode+" no unbudgeted flight");
                    c.ok(b.evaluate(a),mode+" finite evaluation");
                    local plan=b.m.Plan;
                    record.score <- b.getScore();
                    record.air <- flight.isUsable()?1:0;
                    record.strike <- hit.isUsable()?1:0;
                    if(mode=="short" || mode=="adjacent" || mode=="mounted" || mode=="unsafe" || mode=="rooted")
                    {
                        c.ok(plan==null && b.getScore()==0,mode+" no jump");
                        finish();return;
                    }
                    c.ok(plan!=null && b.getScore()>0,mode+" a safe attack is available");
                    if(plan==null) { finish();return; }
                    spots.push(plan.End);
                    c.eq(plan.Enemy,e.getID(),mode+" actual foe");
                    c.ok(plan.End.getDistanceTo(tile)==1 && plan.End.IsEmpty,mode+" valid endpoint");
                    if(mode=="blocked")spawn("enemies/bandit_raider",plan.End,pet);
                    if(mode=="ally")
                    {
                        T.despawnUnit(e);spawn("enemies/bandit_raider",tile,pet);
                    }
                    b.m.IsFirstExecuted=false;
                    b.onExecute(a);
                    record.jump=ap-a.getActionPoints();
                    if(mode=="blocked" || mode=="ally")
                    {
                        c.eq(record.jump,0,mode+" cancelled before spending AP");finish();return;
                    }
                    T.waitUntilIdle(function()
                    {
                        try
                        {
                            c.ok(a.getTile().ID==plan.End.ID && record.jump>0,mode+" landed");
                            c.ok(a.getActionPoints()>=record.attack,mode+" AP reserved");
                            T.lightArena();T.ensureVisible(a,tile);
                            local remaining=a.getActionPoints();
                            record.remain <- remaining;
                            record.reserved <- b.m.FollowAP;
                            record.spent <- b.m.Spent?1:0;
                            record.ready <- b.ready(a,plan.Hit)?1:0;
                            record.control <- b.inControl(a)?1:0;
                            record.legal <- b.reaches(a,plan.Hit,tile,plan.End)?1:0;
                            if(mode=="swap")
                            {
                                T.despawnUnit(e);spawn("enemies/bandit_raider",tile,pet);
                            }
                            b.evaluate(a);
                            if(mode=="swap") c.eq(b.getScore(),0,mode+" no strike on replacement");
                            else
                            {
                                c.ok(b.getScore()>0 && b.m.Follow!=null,mode+" follow-up armed");
                                b.m.IsFirstExecuted=false;b.onExecute(a);
                                record.follow=remaining-a.getActionPoints();
                                c.ok(record.follow>0,mode+" follow-up paid");
                            }
                            a.setActionPoints(9);ag.onTurnStarted();
                            c.ok(b.evaluate(a) && b.getScore()==0,mode+" wait cannot reset the jump");
                            c.ok(old.evaluate(a) && old.getScore()==0,mode+" no native double jump");
                        }catch(err){c.ok(false,mode+" follow-up "+err);}
                        finish();
                    },250);
                }catch(err)
                {
                    ::logInfo("[CAV_TEST][CASE_ERROR] "+mode+" "+err);
                    c.ok(false,mode+" "+err);finish();
                }
            };
            step();
        }
    });
},::Hooks.QueueBucket.VeryLate);
