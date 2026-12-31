// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63sight", "1.0.0", "AI parity: sight");
::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, M = S.Mounts;
    // Do not call the harness spawn, arena or visibility helpers. The observer
    // must get its own real turn with native perception and no injected contacts.
    local AI = M.AI, F = S.Flight;
    local probe = { observer = null, target = null, other = null, data = null, active = false, seen = false };
    local function hasActor(agent, target)
    {
        foreach (op in agent.getKnownOpponents())
        {
            local obj = AI.unwrap(op.Actor);
            if (obj != null && !::MSU.isNull(obj) && obj.getID() == target.getID()) return true;
        }
        return false;
    }
    local function inspect(agent)
    {
        local a = probe.observer, t = probe.target, d = probe.data;
        if (!T.isOnField(a) || !T.isOnField(t)) return;
        local tile = t.getTile();
        local seen = hasActor(agent, t);
        if (d.samples == 0)
        {
            d.known = seen ? 1 : 0;
            d.entityVisible = tile.IsVisibleForEntity ? 1 : 0;
            d.playerVisible = tile.IsVisibleForPlayer ? 1 : 0;
            d.hiddenToPlayer = t.isHiddenToPlayer() ? 1 : 0;
            d.distance = a.getTile().getDistanceTo(tile);
            d.vision = a.getCurrentProperties().getVision();
            d.conceal = tile.IsHidingEntity ? 1 : 0;
            d.validTile = AI.isTileVisibleForAI(a,tile) ? 1 : 0;
            d.air = F.isAirborne(a) ? 1 : 0;
            d.faction = a.getFaction();
            d.turnID = ::Tactical.TurnSequenceBar.getActiveEntity().getID() == a.getID() ? 1 : 0;
            foreach (id in ["actives.shoot_bolt", "actives.quick_shot", "actives.orc_shaman_totem_gaze", "actives.pale_mounted_charge", "actives.insects"])
            {
                local sk = a.getSkills().getSkillByID(id);
                if (sk == null) continue;
                d.skill = id;
                d.range = sk.getMaxRange();
                d.ready = sk.isUsable() ? 1 : 0;
                d.usable = sk.isUsableOn(tile) ? 1 : 0;
                break;
            }
            local top = 0.0;
            foreach (b in agent.m.Behaviors)
                if (b != null && b.m.Score > top) { top = b.m.Score; d.top = b.ClassName; }
        }
        if (seen) d.everKnown = 1;
        ++d.samples;
    }

    mod.hook("scripts/ai/tactical/agent", function(q)
    {
        q.sortBehaviors = @(__original) function()
        {
            local result = __original();
            if (probe.active)
            {
                local a = AI.unwrap(this.getActor());
                if (a != null && !::MSU.isNull(a) && a.getID() == probe.observer.getID()) inspect(this);
            }
            return result;
        };
    });
    mod.hook("scripts/skills/skill", function(q)
    {
        q.use = @(__original) function( _targetTile, _forFree = false )
        {
            if (!probe.active || _forFree || this.getContainer()==null)
                return __original(_targetTile, _forFree);
            local a = AI.unwrap(this.getContainer().getActor());
            if (!T.isOnField(a) || a.getID()!=probe.observer.getID())
                return __original(_targetTile, _forFree);
            local id=this.getID(), ap=a.getActionPoints(), role="other";
            if (_targetTile!=null && _targetTile.IsOccupiedByActor)
            {
                local unit = _targetTile.getEntity();
                if (unit.getID()==probe.target.getID()) role="target";
                if (unit.getID()==a.getID()) role="self";
            }
            local result=__original(_targetTile,_forFree);
            if (result || T.isOnField(a) && a.getActionPoints()<ap)
            {
                probe.data.paid += id+":"+role+",";
                if (role=="target")
                {
                    ++probe.data.targeted;
                    if (probe.data.origin<0 && T.isOnField(a)) probe.data.origin = a.getTile().getDistanceTo(::Tactical.getTileSquare(probe.data.sx,probe.data.sy));
                }
            }
            return result;
        };
    });

    mod.hook("scripts/entity/tactical/tactical_entity_manager", function(q)
    {
        q.checkCombatFinished = @(__original) function( _forceFinish = false )
        {
            if (T.CombatActive && T.CombatLockEnd)
            {
                this.m.IsCombatFinished = false;
                return false;
            }
            return __original(_forceFinish);
        };
        if ("isCombatFinished" in q)
            q.isCombatFinished = @(__original) function()
            {
                return T.CombatActive && T.CombatLockEnd ? false : __original();
            };
    });
    local function spawn(path, faction, x, y, init, human=false)
    {
        local tile=::Tactical.getTileSquare(x,y);
        local u=::Tactical.spawnEntity("scripts/entity/tactical/"+path, tile.Coords.X, tile.Coords.Y);
        u.VSE_removeSpriteIfExists <- function( id, delay = true, dirty = false )
        {
            if (!::MSU.isNull(this) && this.isPlacedOnMap() && this.hasSprite(id))
            {
                this.removeSprite(id);
                if (dirty) this.setDirty(true);
            }
            if ("VSE_SpriteIDs" in this)
            {
                local ix=this.VSE_SpriteIDs.find(id);
                if (ix!=null) this.VSE_SpriteIDs.remove(ix);
            }
        };
        local fac=::World.FactionManager.getFactionOfType(::Const.FactionType.NobleHouse).getID();
        u.setFaction(human ? faction : fac);
        if (human)
        {
            u.setStartValuesEx(["farmhand_background"],false);
            u.m.IsControlledByPlayer = true;
            T.equipLoadout(u,"scripts/items/weapons/fighting_spear");
        }
        else
        {
            u.assignRandomEquipment();
            u.setFaction(faction);
            u.onSpawned();
            u.getSkills().onCombatStarted();
        }
        local bp = u.getBaseProperties();
        bp.Hitpoints=220;
        bp.Initiative=init;
        u.getSkills().update();
        u.setHitpoints(u.getHitpointsMax());
        u.setFatigue(0);
        u.setActionPoints(u.getActionPointsMax());
        local bar=::Tactical.TurnSequenceBar;
        if (bar.findEntityByID(bar.m.AllEntities,u.getID())==null) bar.addEntity(u);
        return u;
    }

    local function retire(old,bar)
    {
        local retired = {};
        foreach (u in old)
            if (u != null && !::MSU.isNull(u)) retired[u.getID()] <- true;
        foreach (u in old)
        {
            if (!T.isOnField(u)) continue;
            if ("_autopilot" in u.m) u.cancelAIControl();
            M.detach(u);
            if (bar.findEntityByID(bar.m.AllEntities, u.getID()) != null)
            {
                try { bar.removeEntity(u); }
                catch (error) { if (error != "idx out of range") throw error; }
            }
            if (T.isOnField(u)) u.removeFromMap();
        }
        foreach (slot in ["AllEntities", "CurrentEntities", "NextRound"])
        {
            if (!(slot in bar.m) || bar.m[slot]==null) continue;
            local arr=bar.m[slot];
            for (local k=arr.len()-1;k>=0;--k)
            {
                local u=arr[k];
                if (typeof u=="table" && "entity" in u) u=u.entity;
                if (u==null || ::MSU.isNull(u) || u.getID() in retired) arr.remove(k);
            }
        }
    }
    local function run(ts, done)
    {
        local c=T.newChecker(),bar=::Tactical.TurnSequenceBar;
        local player=::Const.Faction.Player, enemy=::Const.Faction.Enemy;
        local jobs = [
            ["native","humans/noble_arbalester",5,true],
            ["nativeContact","humans/noble_arbalester",5,true],
            ["open","humans/noble_arbalester",5,false],
            ["V01","enemies/bandit_raider",10,true],
            ["V02","humans/noble_arbalester",5,true],
            ["V03","humans/noble_arbalester",5,true],
            ["V04","enemies/bandit_raider",15,false],
            ["V05","humans/noble_arbalester",6,true],
            ["V06","humans/noble_arbalester",5,false],
            ["V07","humans/noble_arbalester",5,true],
            ["V08","enemies/goblin_sky_hunter",3,true],
            ["V09","enemies/orc_shaman",4,true],
            ["contact","humans/noble_arbalester",5,true],
            ["adjacent","enemies/bandit_raider",1,true],
            ["shared","humans/noble_arbalester",5,true],
            ["contactMelee","enemies/bandit_raider",5,true],
            ["neverSeen","enemies/bandit_raider",10,true],
            ["wall","humans/noble_arbalester",5,false],
            ["openBow","enemies/bandit_marksman",5,false],
            ["ringCrossbow1","humans/noble_arbalester",5,false],
            ["ringBow1","enemies/bandit_marksman",5,false],
            ["ringBow2","enemies/bandit_marksman",5,false],
            ["ringBow3","enemies/bandit_marksman",5,false],
            ["ringCrossbow2","humans/noble_arbalester",5,false],
            ["tree","humans/noble_arbalester",5,false],
            ["allyInLine","humans/noble_arbalester",5,false],
            ["lowVisionOpen","humans/noble_arbalester",5,false],
            ["scoutFirst","humans/noble_arbalester",5,true],
            ["V10","wardog",5,true],
            ["V11","player",5,true]
        ];
        local size=::Tactical.getMapSize(), native=null;
        for (local i=3;i<size.X-3;++i)
            for (local j=6;j<size.Y-1;++j)
            {
                local cell=::Tactical.getTileSquare(i,j);
                if (cell!=null && cell.IsEmpty && cell.IsHidingEntity) native=cell;
            }
        c.ok(native!=null,"the forest supplied a native hiding tile");
        if (native==null) {jobs.remove(0);jobs.remove(0);}
        local function trial(job,next)
        {
            local key=job[0],far=job[2],ally=key=="V10" || key=="V11";
            local natural=key=="native" || key=="nativeContact";
            local entered=key=="contact" || key=="nativeContact" || key=="contactMelee" || key=="neverSeen";
            local x=natural ? native.SquareCoords.X : size.X/2;
            local y=natural ? native.SquareCoords.Y-far : size.Y/2-7;
            if (key.find("ring")==0) y=size.Y/2-2;
            local old=[];
            foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
                if (T.isOnField(u)) old.push(u);
            T.beginMirrorLeg();
            retire(old,bar);
            F.resetBattleState();
            M.Battle=M.newBattle();
            M.Coffins.BattleStates={};
            ::BGP.Autopilot.Frontline.resetState();
            ::Math.seedRandom(630840);
            for (local dx=-4;dx<=4;++dx)
                for (local dy=-3;dy<=17;++dy)
                {
                    if (x+dx<0 || y+dy<0 || x+dx>=size.X || y+dy>=size.Y) continue;
                    if (natural && dx==0 && dy==far) continue;
                    local tile=::Tactical.getTileSquare(x+dx,y+dy);
                    if (tile==null || tile.IsOccupiedByActor) continue;
                    T.clearTile(tile);
                    tile.Level=0;
                    tile.Type=::Const.Tactical.TerrainType.FlatGround;
                    tile.IsBadTerrain=false;
                    tile.IsHidingEntity=false;
                }
            if (key.find("ring")==0)
            {
                local src=::Tactical.getTileSquare(x,y);
                for (local i=-3;i<=3;++i)
                    for (local j=-3;j<=3;++j)
                    {
                        local tile=::Tactical.getTileSquare(x+i,y+j);
                        if (tile.getDistanceTo(src)==2) tile.Level=key.slice(-1).tointeger();
                    }
            }
            if (key=="tree")
            {
                local tile=::Tactical.getTileSquare(x,y+2);
                ::Tactical.spawnEntity("scripts/entity/tactical/objects/tree_lush",tile.Coords.X,tile.Coords.Y);
            }
            if (key=="allyInLine") spawn("enemies/bandit_thug",enemy,x,y+2,5);
            if (key=="wall")
                for (local i=-3;i<=3;++i)
                    ::Tactical.getTileSquare(x+i,y+2).Level=3;
            if (key=="V06") ::Tactical.getTileSquare(x,y+2).Level=3;
            local goal=::Tactical.getTileSquare(x,y+far);
            if (!natural) goal.IsHidingEntity=job[3];
            // Create the target and its concealment before the fresh observer joins.
            local t=ally ? spawn("enemies/bandit_thug",enemy,x,y+far,5)
                         : spawn("player",player,x,y+far-(entered?1:0),5,true);
            if (ally) spawn("player",player,x-3,y+1,90,true);
            if (key=="scoutFirst")
            {
                local scout=spawn("enemies/bandit_thug",enemy,x,y+far+1,380);
                scout.updateVisibilityForFaction();
            }
            if (key=="shared") spawn("enemies/bandit_raider",enemy,x,y+far+1,4);
            local alternative=null;
            if (key=="V07")
            {
                t.setHitpoints(15);
                T.equipLoadout(t,"scripts/items/weapons/hunting_bow");
                alternative=spawn("player",player,x+2,y+4,4,true);
                T.equipLoadout(alternative,"scripts/items/weapons/fighting_spear","scripts/items/shields/heater_shield","scripts/items/armor/coat_of_plates");
            }
            local a=spawn(job[1],ally ? (key=="V10" ? ::Const.Faction.PlayerAnimals : player) : enemy,x,y,245,key=="V11");
            if (key.find("ringBow")==0 || key=="openBow")
            {
                local oldAmmo=a.getItems().getItemAtSlot(::Const.ItemSlot.Ammo);
                if (oldAmmo!=null && oldAmmo!=-1) a.getItems().unequip(oldAmmo);
                T.equipLoadout(a,"scripts/items/weapons/hunting_bow","scripts/items/ammo/quiver_of_arrows","scripts/items/armor/linen_tunic",null);
                a.setActionPoints(a.getActionPointsMax());
                a.setFatigue(0);
            }
            if (entered)
            {
                a.updateVisibilityForFaction();
                ::Tactical.getNavigator().teleport(t,goal,null,null,false,0.0);
            }
            if (key=="V03" || key=="lowVisionOpen") a.getBaseProperties().Vision=3;
            if (key=="V05") a.getSkills().add(::new("scripts/skills/special/night_effect"));
            if (key=="V08")
            {
                if (!M.isMounted(a)) M.Enemies.activateActor(a);
                F.grantFlightSkills(a);
                F.enterAirborne(a,{ Instant=true, IsTakeOff=false, CooldownTurns=0, Reason="battle_start" });
            }
            if (key=="V11") a.enableAIControl();
            a.getSkills().update();
            if (!natural) goal.IsHidingEntity=job[3];
            local d={
                known=-1, entityVisible=-1, playerVisible=-1, hiddenToPlayer=-1, validTile=-1, distance=-1, vision=-1,
                conceal=-1, air=-1, faction=-1, turnID=-1, skill="-", range=-1, usable=-1, top="-", paid=".",
                ready=-1, origin=-1, sx=x, sy=y, targeted=0, everKnown=0, samples=0, start=far, finish=-1, steps=0, init=a.getInitiative()
            };
            probe.observer=a;
            probe.target=t;
            probe.other=alternative;
            probe.data=d;
            probe.active=true;
            ::Tactical.Entities.m.IsCombatFinished=false;
            bar.m.IsLocked=false;
            bar.m.IsSkippingRound=false;
            bar.m.IsWaitingRound=false;
            bar.m.IsOnAI=true;
            bar.initNextRound();
            local n=0,watch=null;
            watch=function(tag)
            {
                ++n;
                local current=bar.getActiveEntity();
                local stopped=d.samples>0 && T.isOnField(current) && current.getID()!=a.getID();
                if (!stopped && n<100 && T.isOnField(a) && T.isOnField(t))
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,90,watch,null);
                    return;
                }
                bar.m.IsOnAI=false;
                probe.active=false;
                if (T.isOnField(a))
                {
                    d.finish=a.getTile().getDistanceTo(goal);
                    d.steps=a.getTile().getDistanceTo(::Tactical.getTileSquare(x,y));
                }
                T.logPair(key,d);
                c.ok(d.samples>0 && d.turnID==1,key+" observed the actual active entity");
                c.eq(d.distance,far,key+" fresh observer at intended distance");
                c.eq(d.conceal,job[3]?1:0,key+" terrain flag maintained");
                if (key=="open") c.ok(d.known==1 && d.usable==1 && d.targeted>0,"unconcealed shot");
                if (key=="V04") c.ok(d.known==1 && d.vision<d.distance && d.finish<d.start,"pursuit outside vision");
                if (key=="V06") c.ok(d.known==1 && d.entityVisible==0 && d.usable==0,"ridge separates tracking from firing");
                if (key=="adjacent") c.ok(d.known==1 && d.targeted>0,"adjacent detection");
                if (key=="V08") c.eq(d.air,1,"sky hunter is airborne");
                if (key=="native" || key=="V01" || key=="V02" || key=="V03" || key=="V05" || key=="V07" || key=="V08" || key=="V09" || ally)
                    c.ok(d.known==0 && d.targeted==0,key+" initial concealment");
                if (key=="tree" || key=="V06") c.ok(d.known==1 && d.usable==0 && (d.targeted==0 || d.origin>0),key+" bypass obstacle before shooting");
                if (key=="allyInLine") c.ok(d.usable==1 && d.targeted>0,"ordinary body in line is not solid terrain");
                if (key=="ringCrossbow2" || key=="ringBow2" || key=="ringBow3") c.ok(d.known==1 && d.entityVisible==0 && d.targeted==0,key+" enclosed by ridge");
                if (key=="wall" || key=="lowVisionOpen") c.ok(d.known==1 && d.usable==0 && d.targeted==0,key+" no direct shot");
                if (key=="shared") c.eq(d.known,0,"mere placement of an inactive scout is not a reveal");
                if (key=="scoutFirst") c.ok(d.known==1 && d.usable==1 && d.targeted>0,"reveal shared after the scout acts");
                if (key=="neverSeen") c.eq(d.known,0,"entry outside vision before first contact");
                if (entered && key!="neverSeen") c.ok(d.known==1 && d.entityVisible==0,key+" contact persists behind concealment");
                T.waitUntilIdle(function(){::Time.scheduleEvent(::TimeUnit.Real,180,function(_){next();},null);});
            };
            ::Time.scheduleEvent(::TimeUnit.Real,90,watch,null);
        }
        local function one(job) {return function(next){trial(job,next);};}
        local steps=[];
        foreach (job in jobs) steps.push(one(job));
        T.enableTurbo50(ts);
        T.runSeq(steps,function(){
            T.disableTurbo50(ts);
            T.finishCase(632,"native_sight",c);
            T.CombatLockEnd=false;
            done(ts);
        });
    }
    T.registerGroup(mod, "g63sight", {
        Title = "AI parity: sight",
        Kind = "world",
        Scenario = "scenario.pale_sovereign",
        Seed = "AIVSIXTREE",
        Affixes = /*AFFIXES*/false,
        ArenaW = 12,
        ArenaH = 10,
        OnWorld = function( _ws, _done )
        {
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(_ws,"V63Sight",[dummy],function(ts){run(ts,_done);},null,"tactical.forest");
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
