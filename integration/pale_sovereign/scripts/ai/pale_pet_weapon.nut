// Specialized vanilla and Reforged behaviors handle arcs, nets, movement,
// ranged volleys and shield work. Compare legal weapon actions
// here as well: an agent may never consider a weapon's second attack.
this.pale_pet_weapon <- ::inherit("scripts/ai/tactical/behavior", {
    m = { Skill=null, TargetTile=null, TargetID=-1, Origin=-1, Rejected=null,
        Round=-1, Attempts=0, Edge=0.0, Unique=false },

    function create()
    {
        this.m.ID=::Const.AI.Behavior.ID.PalePetWeapon;
        this.m.Order=::Const.AI.Behavior.Order.PalePetWeapon;
        this.behavior.create();
    }

    function resetChoice()
    {
        this.m.Skill=null;
        this.m.TargetTile=null;
        this.m.TargetID=-1;
        this.m.Origin=-1;
        this.m.Edge=0.0;
        this.m.Unique=false;
    }

    function onTurnStarted()
    {
        this.resetChoice();
        this.m.Rejected={};
        this.m.Round=::Time.getRound();
        this.m.Attempts=0;
    }

    function ready(a,sk)
    {
        if (sk==null || ::MSU.isNull(sk) || sk.isGarbage() || !sk.isActive() || sk.isHidden()) return false;
        local id=sk.getID();
        if (!this.isDrum(id) && id!="actives.pale_dark_swarm" && id!="actives.ph_spin_to_win"
            && (!sk.isAttack() || !sk.isTargeted() || sk.isRanged() || sk.m.IsAOE)) return false;
        local sc=sk.getContainer();
        if (sc==null || ::MSU.isNull(sc) || !::MSU.isEqual(sc.getActor(),a)) return false;
        local weapon=a.getMainhandItem();
        if (weapon==null || sk.getItem()==null || !::MSU.isEqual(sk.getItem(),weapon)) return false;
        return sk.isUsable() && sk.isAffordable() && ::PaleSovereign.Mounts.getSkillBlock(sk)==null;
    }

    function isDrum(id)
    {
        return id=="actives.drums_of_war" || id=="actives.nem_barbarian_drum";
    }

    function drumBenefit(a,id)
    {
        local v=0, f=::BGP.Autopilot.Frontline;
        foreach (u in ::Tactical.Entities.getInstancesOfFaction(a.getFaction()))
        {
            if (!f.isLivePlacedActor(u) || u.getID()==a.getID()) continue;
            if (id=="actives.drums_of_war" && u.getSkills().hasSkill("effects.drums_of_war")) continue;
            v+=::Math.min(10,u.getFatigue())+(id=="actives.drums_of_war" && !u.isTurnDone()?4:0);
        }
        return v;
    }

    function spinTargets(a)
    {
        local n=0, f=::BGP.Autopilot.Frontline;
        foreach(t in ::std.Tile.iterAdjacent(a.getTile()))
        {
            if (!t.IsOccupiedByActor || !t.IsVisibleForPlayer) continue;
            local u=t.getEntity();
            if (!f.isLivePlacedActor(u)) continue;
            if (u.isAlliedWith(a)) return 0;
            if (!u.isHiddenToPlayer() && u.isAttackable() && !u.isNonCombatant()) ++n;
        }
        return n;
    }

    function legal(a,sk,e)
    {
        local id=sk.getID();
        if (this.isDrum(id)) return e!=null && e.getID()==a.getID() && this.drumBenefit(a,id)>=6;
        if (!::BGP.Autopilot.Frontline.isLivePlacedActor(e) || e.isAlliedWith(a) || e.isHiddenToPlayer()
            || !e.isAttackable() || e.isNonCombatant() || !e.getTile().IsVisibleForPlayer) return false;
        local t=e.getTile(), d=a.getTile().getDistanceTo(t);
        if (d<sk.getMinRange() || d>sk.getMaxRange() || !sk.isUsableOn(t)) return false;
        if (id=="actives.ph_spin_to_win") return this.spinTargets(a)>=2;
        if (id=="actives.pale_dark_swarm") return !::PaleSovereign.isUndeadTarget(e)
            && !e.getSkills().hasSkill("effects.pale_arch_swarm");
        if (id=="actives.disarm" && (!e.isArmedWithMeleeWeapon() && !e.isArmedWithRangedWeapon()
            || e.isDisarmed() || e.getCurrentProperties().IsImmuneToDisarm)) return false;
        if ((id=="actives.knock_out" || id=="actives.strike_down" || id=="actives.knock_over")
            && (e.getCurrentProperties().IsStunned || e.getCurrentProperties().IsImmuneToStun)) return false;
        return true;
    }

    function value(a,sk,e)
    {
        local f=::BGP.Autopilot.Frontline, id=sk.getID();
        if (id=="actives.pale_dark_swarm")
        {
            local score=e.isTurnDone()?9:22;
            foreach (t in ::std.Tile.iterAdjacent(e.getTile()))
            {
                if (!t.IsOccupiedByActor || !t.IsVisibleForPlayer) continue;
                local u=t.getEntity();
                if (!f.isLivePlacedActor(u) || u.isAlliedWith(a) || u.isHiddenToPlayer()
                    || ::PaleSovereign.isUndeadTarget(u) || u.getSkills().hasSkill("effects.pale_arch_swarm")) continue;
                score+=u.isTurnDone()?8:21;
            }
            return score;
        }
        local v=f.computeSkillExpectedDamage(a,sk,e);
        local hp=e.getHitpoints(), body=e.getArmor(::Const.BodyPart.Body), head=e.getArmor(::Const.BodyPart.Head);
        local intact=body>=90, acted=e.isTurnDone(), cp=e.getCurrentProperties();
        local live=!acted && !cp.IsStunned && e.getMoraleState()!=::Const.MoraleState.Fleeing;
        local gain=v.ExpVal+v.PKill*(live?45.0:28.0);
        local h=v.HitF;
        if (id=="actives.ph_spin_to_win") gain*=this.spinTargets(a)*0.91;
        else if (id=="actives.disarm")
        {
            if (!live || e.getActionPoints()<3) return 0.0;
            local w=e.getMainhandItem();
            local dangerous=w!=null && w.isItemType(::Const.Items.ItemType.TwoHanded);
            gain=h*(dangerous?68.0:39.0);
        }
        else if (id=="actives.knock_out" || id=="actives.strike_down" || id=="actives.knock_over")
        {
            if (cp.IsStunned || cp.IsImmuneToStun) return 0.0;
            local chance=a.getCurrentProperties().IsSpecializedInMaces?1.0:0.75;
            local threat=live && e.getActionPoints()>=3?46:15;
            // Strike Down disables two turns. Prioritize the extra turn
            // against durable two-handed threats, not a nearly dead target.
            local w=e.getMainhandItem();
            local heavy=w!=null && w.isItemType(::Const.Items.ItemType.TwoHanded);
            if (live && heavy && hp>=45 && e.getActionPoints()>=5) threat+=17;
            if (id=="actives.strike_down" && hp>=55) threat+=heavy?47:37;
            gain+=h*chance*(1.0-v.PKill)*threat;
        }
        else if (id=="actives.crush_armor" || id=="actives.demolish_armor")
        {
            if (body<55 && head<55) return 0.0;
            gain+=h*::Math.minf(35.0,(body*0.75+head*0.25)*0.17)*(hp<26?0.25:1.0);
        }
        else if (id=="actives.lash" || id=="actives.hail" || id=="actives.rf_lash_pole")
        {
            if (head<45 && body>head+40 && !e.getSkills().hasSkill("perk.steel_brow")) gain+=h*25;
        }
        else if (id=="actives.puncture" && intact) gain+=h*::Math.minf(30.0,body*0.14);
        else if (id=="actives.decapitate" || id=="actives.exesword_decapitate")
        {
            if (e.getHitpointsPct()>0.75 && hp>40) gain*=0.67;
            else gain+=h*::Math.minf(26.0,(1-e.getHitpointsPct())*31);
        }
        else if (id=="actives.deathblow" && (cp.IsStunned || e.getSkills().hasSkill("effects.dazed")
            || e.getSkills().hasSkill("effects.net"))) gain+=h*24;
        else if (id=="actives.gash" || id=="actives.rf_gouge")
        {
            if (!cp.IsAffectedByInjuries || e.getFlags().has("undead")) gain*=0.66;
            else if (body<=65 && hp>40) gain+=h*9;
        }
        else if (id=="actives.ph_vivisect") gain*=body>50?0.4:1.25;
        if (e.getMoraleState()==::Const.MoraleState.Fleeing) gain*=0.63;
        local fat=sk.getFatigueCost(), room=a.getFatigueMax()-a.getFatigue();
        gain-=fat*(room-fat<10?0.52:0.14);
        return ::Math.maxf(0.0,gain);
    }

    function onEvaluate(a)
    {
        if (this.m.Round!=::Time.getRound() || this.m.Rejected==null) this.onTurnStarted();
        this.resetChoice();
        local s=::PaleSovereign, f=::BGP.Autopilot.Frontline;
        if (this.m.Attempts>=5 || !s.isChampionWeaponAI(a) || !f.isLivePlacedActor(a)
            || ::Tactical.State.isAutoRetreat() || a.getMoraleState()==::Const.MoraleState.Fleeing
            || a.getCurrentProperties().IsStunned || a.isDisarmed() || a.getMainhandItem()==null) return 0;
        local opts=[], hasChoice=false;
        foreach (sk in a.getSkills().m.Skills)
        {
            if (sk==null || sk.isGarbage()) continue;
            local id=sk.getID();
            if (!(id in s.PetWeaponIDs) || !this.ready(a,sk)) continue;
            local mode=s.PetWeaponIDs[id];
            if (this.isDrum(id))
            {
                if ((id+"/"+a.getID()) in this.m.Rejected || !this.legal(a,sk,a)) continue;
                this.m.Skill=sk;
                this.m.TargetTile=a.getTile();
                this.m.Origin=a.getTile().ID;
                this.m.TargetID=a.getID();
                return ::Math.min(550,60+9*this.drumBenefit(a,id));
            }
            if (mode!=0) hasChoice=true;
            opts.push({Skill=sk,Mode=mode});
        }
        if (!hasChoice) return 0;
        local ap=a.getActionPoints(), room=a.getFatigueMax()-a.getFatigue();
        local best=0.0, usual=0.0;
        foreach (e in f.collectEnemies(a,this.getAgent()))
        {
            local d=a.getTile().getDistanceTo(e.getTile());
            if (d>4) continue;
            local priority=s.undeadTargetPriority(a,e,s.isChampionAI(a));
            local weight=1.0+::Math.minf(1.5,priority)*0.48;
            foreach (it in opts)
            {
                local sk=it.Skill, id=sk.getID();
                if (!this.legal(a,sk,e) || (id+"/"+e.getID()) in this.m.Rejected) continue;
                local v=this.value(a,sk,e)*weight;
                if (v<=0.0) continue;
                local repeat=ap>=2*sk.getActionPointCost() && room>=2*sk.getFatigueCost();
                if (!repeat && it.Mode!=0)
                    foreach (b in opts)
                        if (b.Mode==0 && ap>=sk.getActionPointCost()+b.Skill.getActionPointCost()
                            && room>=sk.getFatigueCost()+b.Skill.getFatigueCost() && this.legal(a,b.Skill,e))
                        { repeat=true; break; }
                if (repeat) v*=1.27;
                if (it.Mode==0) { usual=::Math.maxf(usual,v);continue; }
                if (v<=best) continue;
                best=v;
                this.m.Skill=sk;
                this.m.TargetID=e.getID();
                this.m.TargetTile=e.getTile();
                this.m.Origin=a.getTile().ID;
                this.m.Unique=it.Mode==2 && id!="actives.knock_over" && id!="actives.pale_dark_swarm";
            }
        }
        if (best<=0.0 || best<usual*1.08+1.0 && !this.m.Unique) {this.resetChoice();return 0;}
        this.m.Edge=best/::Math.maxf(1.0,usual);
        return ::Math.minf(825.0,85+best*4.0);
    }

    function onExecute(a)
    {
        local sk=this.m.Skill,t=this.m.TargetTile;
        local valid=::BGP.Autopilot.Frontline.isLivePlacedActor(a) && ::PaleSovereign.isChampionWeaponAI(a)
            && !::Tactical.State.isAutoRetreat() && !a.getCurrentProperties().IsStunned
            && a.getMoraleState()!=::Const.MoraleState.Fleeing && !a.isDisarmed()
            && a.getTile().ID==this.m.Origin && t!=null && t.IsOccupiedByActor
            && t.getEntity().getID()==this.m.TargetID && this.ready(a,sk) && this.legal(a,sk,t.getEntity());
        if (valid && this.m.IsFirstExecuted)
        {
            this.m.IsFirstExecuted=false;
            this.getAgent().adjustCameraToTarget(t);
            return false;
        }
        ++this.m.Attempts;
        local key=sk!=null && !::MSU.isNull(sk)?sk.getID()+"/"+this.m.TargetID:null;
        this.resetChoice();
        if (key!=null) this.m.Rejected[key] <- true;
        if (!valid) return true;
        local ap=a.getActionPoints(), fat=a.getFatigue();
        local used=sk.use(t);
        if (!::BGP.Autopilot.Frontline.isLivePlacedActor(a)) return true;
        if (used || a.getActionPoints()<ap || a.getFatigue()>fat)
        {
            if (a.getActionPoints()<ap && key!=null) delete this.m.Rejected[key];
            this.getAgent().declareAction();
            if (sk!=null && !::MSU.isNull(sk) && !sk.isGarbage() && sk.getDelay()>0)
                this.getAgent().declareEvaluationDelay(sk.getDelay());
        }
        return true;
    }
});
