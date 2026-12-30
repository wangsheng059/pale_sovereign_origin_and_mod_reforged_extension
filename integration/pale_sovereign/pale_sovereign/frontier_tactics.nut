local S=::PaleSovereign,F=S.FH,M=S.Mounts;
if ("SharedRewardItems" in S)
    foreach (oilKey in ["fire","ice","thunder","acid","holy","necro"])
    {
        local oilPath="misc/fh_oil_"+oilKey;
        if (S.SharedRewardItems.find(oilPath)==null) S.SharedRewardItems.push(oilPath);
    }
F.frontFX <- function(tile,brush,scale=1.0,dx=0,dy=0)
{
    if (!::Tactical.isActive() || tile==null || !tile.IsVisibleForPlayer || !S.Flight.isFXEnabled() || !::doesBrushExist("fh_fx_"+brush)) return;
    ::Tactical.spawnSpriteEffect("fh_fx_"+brush,::createColor("ffffff"),tile,dx,dy,0.28,scale,0,65,240);
};
F.frontierObjectives <- function(h)
{
    if (h.Kind=="orc_mirefang" && this.operating(h,2)) return ["totem"];
    if (h.Kind=="orc_skullsplitter" && this.operating(h,0)) return ["mushroom"];
    return [];
};
F.ObjectiveDefs.totem <- ["巫骨图腾桩","60 护甲、110 生命，惧火。四格内绿皮魔抗 +10%，决心 +6。任意方式摧毁触发反噬（敌方绿皮进行决心 −8 士气检定）；双手斧或腾空单位摧毁升级为强反噬（决心 −12 士气检定且兽人萨满眩晕）。","fh_totem"];
F.ObjectiveDefs.mushroom <- ["发酵狂战赤菇桶","相邻赤疤战士会消耗 2 行动点踢开痛饮（2 回合近战伤害 +20%，近战防御 −15）。抢先用弓弩射爆，可令周围绿皮陷入红眼错乱。","fh_mushroom"];
F.totemBuff <- function(a)
{
    local b=this.Active;
    if (b==null || b.Completed || !("Objectives" in b) || !("totem" in b.Objectives) || b.Objectives.totem.Broken || !this.frontLive(a)) return false;
    return a.getFaction()==b.Team && a.getTile().getDistanceTo(b.Objectives.totem.Tile)<=4
        && (a.getFlags().has("greenskin") || a.ClassName.find("orc_")!=null || a.ClassName.find("goblin_")!=null);
};
F.canSabotage <- function(a,from,to)
{
    if (from==null || to==null) return false;
    local o=this.objectiveAt(to), n=from.getDistanceTo(to);
    if (o==null) return false;
    if (n==1 && ::Math.abs(from.Level-to.Level)<=1) return true;
    if (o.Key=="totem" && S.Flight.isAirborne(a) && n<=2) return true;
    if (o.Key!="mushroom" && o.Key!="totem") return false;
    local w=::Elemental.equipped(a,::Const.ItemSlot.Mainhand), types=::Const.Items.WeaponType;
    if (w==null || !(w.isWeaponType(types.Bow) || w.isWeaponType(types.Crossbow))) return false;
    local ammo=::Elemental.equipped(a,::Const.ItemSlot.Ammo);
    return n>=2 && n<=6 && ammo!=null && ammo.getAmmo()>0 && !a.isEngagedInMelee() && to.IsVisibleForPlayer;
};
F.damageMechanism <- function(o,actor)
{
    local tile=o.Tile, ranged=actor.getTile().getDistanceTo(tile)>1 && !S.Flight.isAirborne(actor), w=::Elemental.equipped(actor,::Const.ItemSlot.Mainhand);
    if (ranged)
    {
        local ammo=::Elemental.equipped(actor,::Const.ItemSlot.Ammo);
        if (ammo==null || ammo.getAmmo()<=0) return false;
        ammo.consumeAmmo();
    }
    if (o.Key=="mushroom")
    {
        if (ranged)
        {
            this.frontFX(tile,"mushroom_burst",0.8);
            this.frontFX(tile,"spores",1.1);
            foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
            {
                if (!this.frontLive(u) || u.getTile().getDistanceTo(tile)>1 || !u.getFlags().has("FH_Tribe")) continue;
                if (::Math.rand(1,100)>u.getCurrentProperties().Bravery)
                {
                    this.frontStatus(u,"red_eye",1);
                    this.wildSwing(u);
                }
            }
        }
        return true;
    }
    if (o.Key!="totem") return true;
    local heavy=w!=null && w.isWeaponType(::Const.Items.WeaponType.Axe) && w.isItemType(::Const.Items.ItemType.TwoHanded);
    local raw=w==null?24 : ::Math.rand(w.m.RegularDamage,w.m.RegularDamageMax);
    if (w!=null && ::Elemental.enabled()) foreach (v in ::Elemental.fixedChannels(w,actor))
        if (v.School=="Fire") raw+=::Math.round(::Math.rand(v.Lo,v.Hi)*1.40);
    if (S.Flight.isAirborne(actor)) raw+=45;
    local guard=::Math.min(raw,o.Armor);
    o.Armor-=guard;
    o.HP-=raw-guard;
    if (o.HP>0)
    {
        if (!tile.IsEmpty && !tile.IsOccupiedByActor) tile.getEntity().configure("巫骨图腾桩","剩余护甲 "+o.Armor+"，生命 "+o.HP+"。任意摧毁反噬决心 −8，双手斧或腾空单位摧毁强反噬决心 −12 并晕萨满。","fh_totem_damaged");
        ::Tactical.EventLog.log("巫骨图腾桩还剩 "+o.HP+" 生命、"+o.Armor+" 护甲。");
        return false;
    }
    local strong=heavy || S.Flight.isAirborne(actor);
    local penalty=strong ? -12 : -8, stunned=0;
    foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
    {
        if (!this.frontLive(u) || u.isAlliedWith(actor)) continue;
        local fl=u.getFlags();
        if (!fl.has("FH_Tribe") && !fl.has("greenskin") && !fl.has("orc")) continue;
        u.checkMorale(-1,penalty,::Const.MoraleCheckType.Default);
        if (strong && u.ClassName=="orc_shaman" && !u.getCurrentProperties().IsImmuneToStun)
        {
            u.getSkills().add(::new("scripts/skills/effects/stunned_effect"));
            ++stunned;
        }
    }
    this.frontFX(tile,"crack",0.85);
    if (strong)
        ::Tactical.EventLog.log("巫骨图腾桩被"+(S.Flight.isAirborne(actor)?"腾空单位":"双手斧")+"粉碎，引发强反噬（敌方绿皮决心 −12 士气检定"+(stunned>0?"，"+stunned+" 名兽人萨满眩晕":"")+"）！");
    else
        ::Tactical.EventLog.log("巫骨图腾桩倒塌并触发反噬，敌方绿皮承受决心 −8 士气检定。");
    return true;
};
F.wildSwing <- function(a)
{
    local pool=this.nearbyActors(a,1,true), enemy=this.nearbyActors(a,1,false), targets=[];
    pool.extend(enemy);
    foreach (u in pool) if (u.getID()!=a.getID() && !S.Flight.isAirborne(u)) targets.push(u);
    if (!targets.len()) return;
    local target=targets[::Math.rand(0,targets.len()-1)];
    foreach (sk in a.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
        if (sk.isAttack() && !sk.isRanged() && sk.m.IsWeaponSkill && sk.getMaxRange()>=1)
        {sk.attackEntity(a,target);break;}
};
F.drinkMushroom <- function(a)
{
    local b=this.Active;
    if (b==null || !("Objectives" in b) || !("mushroom" in b.Objectives) || !this.frontLive(a) || !a.getSkills().hasSkill("racial.orc_scarhide")) return false;
    if (a.getCurrentProperties().IsStunned || a.getSkills().hasSkill("effects.fh_mushroom") || a.getActionPoints()<2) return false;
    local o=b.Objectives.mushroom;
    if (o.Broken || o.Tile.getDistanceTo(a.getTile())>1 || a.getFaction()!=b.Team) return false;
    o.Broken=true;
    o.Tile.removeObject();
    this.objectiveDebris(o);
    this.frontFX(o.Tile,"spores",0.95);
    this.frontFX(a.getTile(),"spores",0.85,0,-4);
    a.setActionPoints(::Math.max(0,a.getActionPoints()-2));
    this.frontStatus(a,"mushroom",2);
    ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(a)+" 消耗 2 行动点踢开"+this.ObjectiveDefs.mushroom[0]+"痛饮，获得 2 回合【狂战赤菇】（近战伤害 +20%，近战防御 −15）！");
    return true;
};
F.checkEmperor <- function(a)
{
    if (!this.frontLive(a) || !a.getFlags().has("FH_AscendedEmperor")) return;
    local flags=a.getFlags();
    if (flags.getAsInt("FH_EmperorPhase")==2 || flags.has("FH_PhaseBusy")) return;
    local st=M.getState(a);
    if (st!=null && st.Riding && st.Record.Dur>0) return;
    local fallen=flags.get("FH_EmperorMounted")==true && st!=null && st.Record.Dur<=0;
    if (!fallen && a.getHitpointsPct()>0.60) return;
    flags.set("FH_PhaseBusy",true);
    flags.set("FH_EmperorPhase",2);
    local ap=a.getActionPoints();
    a.getSkills().update();
    a.setActionPoints(ap);
    local sk=a.getSkills().getSkillByID("racial.conqueror_imperium");
    this.frontFX(a.getTile(),"rune",1.03,0,7);
    this.frontFX(a.getTile(),"edict_ring",1.5);
    this.frontFX(a.getTile(),"soul_flame",0.8,0,13);
    foreach (u in this.nearbyActors(a,2,false))
    {
        if (!this.frontLive(a)) break;
        if (::Elemental.enabled()) ::Elemental.deal(u,a,sk,7,::Math.rand(18,26),"echo",-1,false);
        else this.frontRaw(a,u,sk,::Math.rand(18,26));
        if (this.frontLive(u) && this.bodySize(u)<=5) this.frontPush(a,u,sk);
    }
    flags.remove("FH_PhaseBusy");
    ::Tactical.EventLog.log("梦魇消散，征服者唤醒了永夜帝威。");
};
F.guardCorpses <- function(a)
{
    local result=[];
    foreach (t in ::Tactical.Entities.getCorpses())
    {
        if (t==null || !t.Properties.has("Corpse") || a.getTile().getDistanceTo(t)>3) continue;
        local c=t.Properties.get("Corpse");
        if (c==null || !("Type" in c) || c.Type==null || c.Type.find("skeleton")==null || c.Type.find("boss")!=null
            || c.Type.find("heavy")==null && c.Type.find("elite")==null && c.Type.find("centurion")==null && c.Type.find("decanus")==null) continue;
        if (("IsHeadAttached" in c && !c.IsHeadAttached) || "PaleNoResurrection" in c && c.PaleNoResurrection || "FH_Reserved" in c
            || "BGP_Consumed" in c && c.BGP_Consumed || "UC_Consumed" in c && c.UC_Consumed || "PaleShot" in c && c.PaleShot
            || ::BGP.Necro.isPendingResurrection(c)) continue;
        result.push(t);
    }
    return result;
};
F.guardPlan <- function(a)
{
    if (!this.frontLive(a) || a.getFlags().getAsInt("FH_EmperorPhase")!=2 || this.Active==null) return null;
    local hub=this.getHub("undead"), times=this.operating(hub,0)?2:1;
    if (a.getFlags().getAsInt("FH_EmperorWakes")>=times) return null;
    local corpses=this.guardCorpses(a);
    if (corpses.len()<2) return null;
    if (this.activeCount()>=54 || !this.optionalSeat(2)) return [];
    local free=[];
    foreach (t in corpses) if (this.openTile(t)) free.push(t);
    if (free.len()<2) return null;
    return free.len()==2?free:this.rankReserves(a,free,false).slice(0,2);
};
F.canAwaken <- @(a) F.guardPlan(a)!=null;
F.awaken <- function(a,sk)
{
    local group=this.guardPlan(a), b=this.Active;
    if (group==null) return false;
    if (!group.len())
    {
        foreach (s in [::Const.ItemSlot.Body,::Const.ItemSlot.Head])
        {
            local item=::Elemental.equipped(a,s);
            if (item!=null) item.setCondition(::Math.min(item.getConditionMax(),item.getCondition()+40));
        }
        a.setHitpoints(::Math.min(a.getHitpointsMax(),a.getHitpoints()+30));
    }
    else
    {
        foreach (t in group)
        {
            b.Reserved[t.ID] <- true;
            if (t.Properties.has("Corpse"))
            {
                local c=t.Properties.get("Corpse");
                if (c!=null) c.FH_Reserved <- true;
            }
        }
        local fresh=[], failure=null;
        try
        {
            foreach (t in group)
            {
                local def=clone ::Const.World.Spawn.Troops.RF_SkeletonHeavyElite;
                def.PaleMountDecided <- true;def.Faction <- a.getFaction();def.Variant <- 0;def.Name <- "苏生的帝陵禁卫";
                local u=::Tactical.spawnEntity(def.Script,t.Coords.X,t.Coords.Y);
                if (u==null) throw "occupied resurrection tile";
                fresh.push(u);
                foreach (k in ["FH_NoCredit","PaleNoResurrection","FH_NoCapture","FH_Summoned"]) u.getFlags().set(k,true);
                ::Tactical.Entities.setupEntity(u,def);
                u.getSkills().onCombatStarted();
                u.setActionPoints(0);
            }
        }
        catch(e) {failure=e;}
        foreach (tile in group)
        {
            delete b.Reserved[tile.ID];
            if (tile.Properties.has("Corpse"))
            {
                local c=tile.Properties.get("Corpse");
                if (c!=null && "FH_Reserved" in c) delete c.FH_Reserved;
            }
            if (failure==null) ::BGP.Necro.removeCorpse(tile);
        }
        if (failure!=null)
        {
            foreach (u in fresh) if (this.frontLive(u)) u.removeFromMap();
            ::logWarning("[Frontier] guard admission failed: "+failure);return false;
        }
    }
    a.getFlags().set("FH_EmperorWakes",a.getFlags().getAsInt("FH_EmperorWakes")+1);
    return true;
};
F.emperorSnapshot <- function(a)
{
    local f=a.getFlags(), home=this.getHub("undead");
    if (home==null || !f.has("FH_AscendedEmperor")) return;
    local u=this.findUnit(home.UID,f.get("FH_UnitUID"));
    if (u==null) return;
    u.EmperorPhase <- f.getAsInt("FH_EmperorPhase");
    u.EmperorWakes <- f.getAsInt("FH_EmperorWakes");
    u.EmperorCooldowns <- {};
    foreach (sk in a.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
        if (sk.getID().find("actives.pale_conqueror_")==0) u.EmperorCooldowns[sk.getID()] <- ::Math.max(0,sk.m.Until-::Time.getRound());
};
M.on("rider.dismounting",function(c)
{
    if (c.Actor.getFlags().has("FH_AscendedEmperor") && c.Reason=="pulled") c.Cancel=true;
});
M.on("rider.dismounted",function(c)
{
    if (c.Actor.getFlags().has("FH_AscendedEmperor")) F.checkEmperor(c.Actor);
});

F.isFrontierActor <- function(a)
{
    if (a==null || ::MSU.isNull(a)) return false;
    local fl=a.getFlags();
    return fl.has("FH_Species") || fl.has("FH_Tribe") || a.getSkills().hasSkill("racial.bog_unhold") || a.ClassName=="orc_bog_unhold";
};
F.hasFrontierActorsOnField <- function()
{
    if (!("Tactical" in ::getroottable()) || ::Tactical==null || !::Tactical.isActive() || !("Entities" in ::Tactical) || ::Tactical.Entities==null)
        return false;
    foreach (fac, list in ::Tactical.Entities.getAllInstances())
    {
        if (list==null) continue;
        foreach (u in list)
            if (u!=null && !::MSU.isNull(u) && u.isAlive() && this.isFrontierActor(u)) return true;
    }
    return false;
};
F.ensurePlayerFrontierField <- function()
{
    if (!("Tactical" in ::getroottable()) || ::Tactical==null || !::Tactical.isActive() || !("Entities" in ::Tactical) || ::Tactical.Entities==null)
        return;
    foreach (fac in [::Const.Faction.Player, ::Const.Faction.PlayerAnimals])
    {
        local list=::Tactical.Entities.getInstancesOfFaction(fac);
        if (list==null) continue;
        foreach (u in list)
            if (u!=null && !::MSU.isNull(u) && u.isAlive() && !u.getSkills().hasSkill("effects.fh_frontier_field"))
                u.getSkills().add(::new("scripts/skills/effects/fh_frontier_field"));
    }
};

S.Mod.hook("scripts/skills/skill_container",function(q)
{
    q.onCombatStarted = @(__original) function()
    {
        local a=this.getActor();
        if (F.Enabled && a!=null && !::MSU.isNull(a))
        {
            local isFront=F.isFrontierActor(a);
            if (!this.hasSkill("effects.fh_frontier_field") && (F.Active!=null || isFront || S.isActive() || F.hasFrontierActorsOnField()))
                this.add(::new("scripts/skills/effects/fh_frontier_field"));
            if (isFront) F.ensurePlayerFrontierField();
            if (this.hasSkill("racial.orc_scarhide")) this.removeByID("special.rf_naked");
            if (this.hasSkill("racial.tundra_mammoth")) a.m.ActionPointCosts=M.mammothAP(a.m.ActionPointCosts);
            if (this.hasSkill("racial.bog_unhold"))
            {
                a.m.ActionPointCosts=clone a.m.ActionPointCosts;
                local tt=::Const.Tactical.TerrainType;
                a.m.ActionPointCosts[tt.Swamp]=a.m.ActionPointCosts[tt.FlatGround];
            }
            if ("frontContact" in F) F.frontContact(a);
            if ("primeImperial" in F) F.primeImperial(a);
        }
        local result=__original();
        if (a!=null && !::MSU.isNull(a) && a.getFlags().has("FH_AscendedEmperor"))
        {
            local u=F.findUnit("undead",a.getFlags().get("FH_UnitUID"));
            if (u!=null && "EmperorCooldowns" in u) foreach (key,delay in u.EmperorCooldowns)
            {
                local sk=this.getSkillByID(key);
                if (sk!=null) sk.m.Until=::Time.getRound()+delay;
            }
        }
        return result;
    }
});
S.Mod.hook("scripts/entity/tactical/actor",function(q)
{
    q.setMoraleState = @(__original) function(_m)
    {
        local before=this.m.MoraleState, r=__original(_m);
        if (this.m.MoraleState>=before || this.m.MoraleState==::Const.MoraleState.Fleeing || !F.frontLive(this)) return r;
        local s=this.getSkills().getSkillByID("racial.barbarian_ancestor");
        if (s!=null && !s.m.Defied && this.getCurrentProperties().MoraleEffectMult>0)
        {
            s.m.Defied=true; __original(this.m.MoraleState+1);
        }
        return r;
    }
});
S.Mod.hook("scripts/skills/effects/bleeding_effect",function(q)
{
    q.onAdded = @(__original) function()
    {
        local r=__original();
        if (this.getContainer()!=null && this.getContainer().hasSkill("racial.orc_scarhide"))
            this.m.TurnsLeft=::Math.max(1,this.m.TurnsLeft-1);
        return r;
    }
});

F.mammothState <- function(a)
{
    local st=M.getState(a);
    return st!=null && st.Riding && st.Family.ID=="mammoth"?st:null;
};
F.mammothTrait <- @(st,key) st!=null && M.Traits.hasTrait(st.Record,key);
F.bodySize <- function(a)
{
    if (M.isMounted(a)) return S.Flight.getMountSizeValue(M.getState(a).Mount.ID);
    local f=a.getFlags(), sk=a.getSkills(), id=a.ClassName;
    if (f.has("FH_Size")) return f.getAsInt("FH_Size");
    if (sk.hasSkill("racial.tundra_mammoth") || sk.hasSkill("racial.rock_unhold") || sk.hasSkill("racial.bog_unhold")) return 9;
    if (id.find("lindwurm")!=null || id.find("gryphon")!=null || id.find("wyvern")!=null && id.find("young")==null && id.find("rider")==null) return 9;
    if (S.Flight.isSoloFlyer(a)) return S.Flight.getSizeValue(a);
    foreach (type in ["unhold","giant_spider","schrat","kraken","dire_bear","camel","serpent","nachzehrer_large","ghoul_high"])
        if (id.find(type)!=null) return 7;
    if (id.find("goblin")!=null || id.find("wolf")!=null || id.find("dog")!=null || id.find("spider")!=null) return 3;
    return 5;
};
F.pushDistance <- @(size,mounted,air,rooted,hard) air || size>=9 || rooted || hard ? 0 : size>5 || mounted ? 1 : 3;
F.mammothLine <- function(a,t,from,preview=false,remaining=null,lockDir=null)
{
    local start=t.getTile(), here=start, dir=lockDir==null?from.getDirectionTo(start):lockDir;
    local p=t.getCurrentProperties(), sz=this.bodySize(t), air=S.Flight.isAirborne(t), root=p.IsRooted, hard=p.IsImmuneToKnockBackAndGrab;
    local max=remaining==null?this.pushDistance(sz,M.hasPhysicalMount(t),air,root,hard):remaining;
    local out={From=start,End=start,Steps=0,Left=max,Dir=dir,Mode="free",Other=null,Fall=0,Unknown=false};
    if (air || sz>=9) {out.Mode="giant";return out;}
    if (root) {out.Mode="rooted";return out;}
    if (hard) {out.Mode="resist";return out;}
    local tt=::Const.Tactical.TerrainType, descent=0;
    for (local i=0;i<max;++i)
    {
        if (!here.hasNextTile(dir)) {out.Mode="wall";break;}
        local next=here.getNextTile(dir);
        if (preview && (a.isPlayerControlled()?!next.IsVisibleForPlayer:!M.AI.isTileVisibleForAI(a,next)))
        {out.Unknown=true;break;}
        if (next.Level-here.Level>=2 || next.Type==tt.Impassable || next.Type==tt.DeepWater) {out.Mode="wall";break;}
        descent+=::Math.max(0,here.Level-next.Level-1);
        if (!next.IsEmpty || next.IsOccupiedByActor)
        {
            if (!next.IsOccupiedByActor) {out.Mode="wall";break;}
            local other=next.getEntity();
            if (!this.frontLive(other)) break;
            if (S.Flight.isAirborne(other))
            {
                if (i+1>=max) break;
                here=next;
                continue;
            }
            if (other.getTile().Level==out.End.Level) {out.Mode="actor";out.Other=other;}
            else out.Mode="wall";
            break;
        }
        here=next;out.End=next;out.Steps=i+1;out.Left=max-i-1;out.Fall=descent;
    }
    return out;
};
F.crushHit <- function(a,t,sk,n,stun=false)
{
    if (!this.frontLive(t) || this.bodySize(t)>=9 || S.Flight.isAirborne(t) || t.getFlags().has("FH_Indestructible")) return;
    local hit=M.makeHit(n,0.45);
    t.onDamageReceived(a,sk,hit);
    if (!this.frontLive(t)) return;
    if (stun && !t.getCurrentProperties().IsImmuneToStun) t.getSkills().add(::new("scripts/skills/effects/stunned_effect"));
    else t.getSkills().add(::new("scripts/skills/effects/staggered_effect"));
};
F.mammothPush <- function(a,t,sk,c,remaining=null,locked=null)
{
    if (!this.frontLive(a) || !this.frontLive(t)) return;
    local plan=this.mammothLine(a,t,a.getTile(),false,remaining,locked);
    if (plan.Mode=="giant" || plan.Mode=="rooted") return;
    local power=c!=null && c.Ram!=null?c.Ram.Total:50;
    if (plan.Mode=="resist") { this.crushHit(a,t,sk,::Math.max(1,::Math.round(power*0.15)));return; }
    local settled=false, prevFreeMove=null, freeOwned=false;
    local clearFree=function()
    {
        if (freeOwned && M.Battle!=null && M.Battle.FreeMove==t.getID())
            M.Battle.FreeMove=prevFreeMove;
        freeOwned=false;
    };
    local done=function()
    {
        clearFree();
        if (c!=null) c.FH_Moving <- false;
    };
    local collide=function(moved,tag)
    {
        if (settled) return;
        settled=true;
        if (!F.frontLive(t) || t.getTile().ID!=plan.End.ID) {done();return;}
        if (plan.Fall>0)
        {
            t.onDamageReceived(a,sk,M.makeHit(plan.Fall*::Const.Combat.FallingDamage,1.0));
            if (!F.frontLive(t)) {done();return;}
        }
        if (plan.Mode=="wall")
        {
            if (c!=null) c.Blocked=true;
            F.crushHit(a,t,sk,20+10*plan.Left,true);
        }
        if (plan.Mode!="actor") {done();return;}
        local b=plan.Other, tile=t.getTile();
        if (!F.frontLive(b) || !tile.hasNextTile(plan.Dir) || b.getTile().ID!=tile.getNextTile(plan.Dir).ID || S.Flight.isAirborne(b))
        {
            done();
            F.mammothPush(a,t,sk,c,plan.Left,plan.Dir);
            return;
        }
        if (tile.Level!=b.getTile().Level) {done();return;}
        local dmg=18+8*plan.Left;
        F.crushHit(a,t,sk,dmg);
        if (!F.frontLive(b) || F.bodySize(b)>=9 || b.getFlags().has("FH_Indestructible")) {done();return;}
        local prop=b.getCurrentProperties();
        if (prop.IsImmuneToKnockBackAndGrab && !prop.IsRooted) F.crushHit(a,b,sk,::Math.max(1,::Math.round(power*0.15)));
        else F.crushHit(a,b,sk,dmg);
        if (F.frontLive(b) && !prop.IsRooted && !prop.IsImmuneToKnockBackAndGrab && !M.hasPhysicalMount(b) && M.getEntityMass(b)<=60)
        {
            local at=b.getTile();
            if (at.hasNextTile(plan.Dir) && at.getNextTile(plan.Dir).Level==at.Level && F.openTile(at.getNextTile(plan.Dir)))
            {
                b.setCurrentMovementType(::Const.Tactical.MovementType.Involuntary);
                ::Tactical.getNavigator().teleport(b,at.getNextTile(plan.Dir),function(u,x){done();},null,true);
                return;
            }
        }
        done();
    };
    if (c!=null) c.FH_Moving <- true;
    if (plan.Steps==0) {collide(t,null);return;}
    foreach (id in ["effects.spearwall","effects.shieldwall","effects.riposte"]) t.getSkills().removeByID(id);
    t.setCurrentMovementType(::Const.Tactical.MovementType.Involuntary);
    if (M.Battle!=null && M.hasPhysicalMount(t))
    {
        prevFreeMove=M.Battle.FreeMove;
        M.Battle.FreeMove=t.getID();
        freeOwned=true;
    }
    try
    {
        ::Tactical.getNavigator().teleport(t,plan.End,collide,null,true);
    }
    catch (e)
    {
        done();
        throw e;
    }
    clearFree();
    if (!settled && !::Tactical.getNavigator().IsTravelling) done();
};
F.mammothPreview <- function(a,t,landing)
{
    local p=this.mammothLine(a,t,landing,true);
    if (p.Unknown) return "击退方向超出视野";
    if (p.Mode=="wall") return "撞上障碍，将额外承受 "+(20+10*p.Left)+" 点撞伤";
    if (p.Mode=="actor") return "可能撞到"+(p.Other.isAlliedWith(a)?"友军":"另一名敌人")+"，碰撞伤害 "+(18+8*p.Left);
    if (p.Mode=="resist") return "目标免推，改为挤压与踉跄";
    return p.Steps>0?"预计沿直线击退 "+p.Steps+" 格":"目标不能移动";
};

F.mammothAdrenaline <- function(a,foes)
{
    local st=this.mammothState(a);
    if (st==null || a.isEngagedInMelee() || a.getCurrentProperties().IsRooted || a.getSkills().hasSkill("effects.disarmed")
        || a.getSkills().hasSkill("effects.fh_adrenaline") || a.getSkills().hasSkill("effects.adrenaline")) return null;
    local sk=a.getSkills().getSkillByID("actives.adrenaline");
    if (sk==null || !sk.isUsable() || !sk.isAffordable() || M.getChargeAttack(a)==null) return null;
    local cost=M.chargeCost(st,a);
    if (cost==null || cost.AP>a.getActionPointsMax() || cost.MountFatigue>M.getMountFatigueAvailable(a)+M.getMountFatigueRec(a)
        || a.getFatigue()+sk.getFatigueCost()+cost.RiderFatigue>a.getFatigueMax()+a.getCurrentProperties().FatigueRecoveryRate) return null;
    if (a.getActionPoints()>=cost.AP && M.getChargeBlock(a)==null) return null;
    foreach (foe in foes)
    {
        if (!foe.Danger || S.Flight.isAirborne(foe.Actor)) continue;
        foreach (plan in M.planCharge(a,foe.Tile))
        {
            if (plan.Brace || plan.Hazard>0 || plan.Ram.Total<20 || M.countSpearwalls(a,plan.Landing)>0) continue;
            local path=this.mammothLine(a,foe.Actor,plan.Landing,true);
            if (path.Unknown || path.Other!=null && path.Other.isAlliedWith(a)) continue;
            return {Score=139.0,Skill=sk,Target=a.getTile(),TargetID=a.getID()};
        }
    }
    return null;
};
