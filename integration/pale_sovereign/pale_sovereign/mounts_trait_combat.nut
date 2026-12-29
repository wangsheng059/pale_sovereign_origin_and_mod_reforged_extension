// Runtime calculations and context checks shared by skills, previews and the planner.
local S=::PaleSovereign, M=S.Mounts, T=M.Traits;
T.active <- function(actor)
{
    local st=actor==null?null:M.getState(actor);
    return st!=null && st.Riding ? st.Record : null;
};
T.of <- function(actor,key) { return this.hasTrait(this.active(actor),key); };
T.recordOf <- function(state) { return state!=null && "Record" in state ? state.Record : null; };
T.previewRecord <- function(arg,actor,mid=null)
{
    if (typeof arg=="table" && "traitRecord" in arg) return arg.traitRecord;
    if (actor==null) return null;
    local record=this.active(actor);
    if (record==null) record=M.getBoundRecord(actor);
    return record!=null && (mid==null || mid==record.Mount) ? record:null;
};
T.at <- function(a) { return a!=null && a.isPlacedOnMap()?a.getTile():null; };
T.cold <- function(tile)
{
    if (S.Flight.isNightBattle()) return true;
    if (tile==null) return false;
    local t=::Const.Tactical.TerrainSubtype;
    return tile.Subtype==t.Snow || tile.Subtype==t.LightSnow || tile.Subtype==t.Tundra;
};
T.wood <- function(tile) { return tile!=null && (tile.Type==::Const.Tactical.TerrainType.Forest || tile.Subtype==::Const.Tactical.TerrainSubtype.Forest); };
T.dry <- function(tile)
{
    local t=::Const.Tactical.TerrainSubtype;
    return tile!=null && (tile.Type==::Const.Tactical.TerrainType.Sand || tile.Subtype==t.Desert || tile.Subtype==t.DrySteppe);
};
T.corpses <- function(near=null,minimum=1)
{
    if (::Tactical==null || !::Tactical.isActive()) return false;
    local n=0;
    foreach (t in ::Tactical.Entities.getCorpses())
        if (t!=null && t.Properties.has("Corpse") && (near==null || near.getDistanceTo(t)<=2) && ++n>=minimum) return true;
    return false;
};
T.bleeding <- function(target) { return target!=null && target.getSkills().hasSkill("effects.bleeding"); };
T.bloodNearby <- function(actor)
{
    local tile=this.at(actor);
    if (tile==null) return false;
    if (this.corpses(tile)) return true;
    for (local i=0;i<6;i++) if (tile.hasNextTile(i))
    {
        local t=tile.getNextTile(i);
        for (local j=0;j<6;j++) if (t.hasNextTile(j))
        {
            local u=t.getNextTile(j);
            if (u.IsOccupiedByActor && !actor.isAlliedWith(u.getEntity()) && this.bleeding(u.getEntity())) return true;
        }
    }
    return false;
};
T.withPack <- function(actor)
{
    local tile=this.at(actor);
    if (tile==null) return false;
    for (local i=0;i<6;i++) if (tile.hasNextTile(i))
    {
        local t=tile.getNextTile(i);
        if (!t.IsOccupiedByActor) continue;
        local other=t.getEntity();
        if (!other.isAlliedWith(actor) || !other.isAlive() || other.isDying()) continue;
        local r=this.active(other);
        if (r!=null && (M.Mounts[r.Mount].Family=="wolf" || M.Mounts[r.Mount].Family=="hellhound")) return true;
        local name=::IO.scriptFilenameByHash(other.ClassNameHash);
        if (name!=null && (name.find("wolf")!=null || name.find("wolfs")!=null || name.find("werewolf")!=null)) return true;
    }
    return false;
};
T.weightCoeff <- function(rec,dead)
{
    return (dead?M.MountFatWeightCoeffUndead:M.MountFatWeightCoeffLiving)+this.sumStat(rec,"Load")*0.01;
};
T.armorRelief <- function(rec,armorID,n)
{
    if (n<=0 || armorID==null || !(armorID in M.Armors) || M.Armors[armorID].Class=="light" || !this.hasTrait(rec,"gryphon_armor_bearer")) return 0;
    return n/4;
};
T.initiative <- function(rec,armor=null)
{
    local delta=this.sumStat(rec,"Ini");
    if (armor!=null) delta+=this.armorRelief(rec,armor.ID,-armor.Initiative);
    if (rec!=null && "Dur" in rec && rec.Dur*2<rec.DurMax && (this.hasTrait(rec,"living_skittish") || this.hasTrait(rec,"vulture_timid"))) delta-=6;
    return delta;
};
T.recovery <- function(rec,actor=null)
{
    local delta=this.sumStat(rec,"Rec");
    if (actor==null) return delta;
    if (this.hasTrait(rec,"camel_desert_born") && this.dry(this.at(actor))) ++delta;
    if (this.hasTrait(rec,"serpent_cold_blooded") && this.cold(this.at(actor))) --delta;
    if (this.hasTrait(rec,"vulture_thermal") && !S.Flight.isAirborne(actor) && this.corpses(null,2)) ++delta;
    return delta;
};
T.jolt <- function(rec,fam,moved,air=false)
{
    local orig=!moved?M.StillJolt:(air && fam.ID=="raptor"?-15:fam.Jolt);
    return orig+this.sumStat(rec,"Jolt")+(moved?this.sumStat(rec,"MovedJolt"):0);
};
T.rider <- function(actor,st,p,armor)
{
    this.musk(actor,st,p);
    local rec=st.Record, tags=this.index(rec).Has;
    if (tags.len()==0) return;
    p.Initiative+=this.initiative(rec,armor);
    p.MeleeDefense+=this.sumStat(rec,"Def");
    p.RangedDefense+=this.sumStat(rec,"RangeDef");
    p.Bravery+=this.sumStat(rec,"Resolve");
    p.Vision+=this.sumStat(rec,"Sight");
    if ("horse_steady_ranks" in tags && st.Turn.Charged) p.MeleeDefense+=2;
    if ("boar_reckless" in tags && st.Turn.Charged && st.Enemies>=2) { p.MeleeDefense-=2; p.RangedDefense-=3; }
    if ("wolf_pack_bond" in tags && this.withPack(actor)) p.MeleeSkill+=2;
    if ("wolf_wood_runner" in tags && (S.Flight.isNightBattle() || this.wood(this.at(actor)))) p.Initiative+=6;
    if ("wolf_loner" in tags && st.Enemies>=2) { p.Bravery-=3; p.Initiative-=5; }
    if ("hyena_blood_laugh" in tags && this.bloodNearby(actor)) { p.MeleeSkill+=2; p.Initiative+=6; }
    if ("serpent_cold_blooded" in tags && this.cold(this.at(actor))) p.Initiative-=8;
    if ("pegasus_ward_wing" in tags && !st.Mount.Undead) p.Bravery+=4;
    if ("bat_day_blind" in tags && !S.Flight.isNightBattle()) { p.Initiative-=6; p.MeleeSkill-=2; p.RangedSkill-=2; }
    if ("wyvern_savage" in tags && p.Bravery<60) p.Initiative-=4;
    if (!(st.Mount.Family in this.Flying)) return;
    if (S.Flight.isAirborne(actor))
    {
        if ("fly_tailwind" in tags) p.Initiative+=6;
        if ("bat_sharp_ears" in tags) p.MeleeDefense+=2;
        if ("raptor_keen_eye" in tags) p.Vision+=1;
    }
    else if ("raptor_ground_shy" in tags) p.MeleeDefense-=2;
};
T.hoverDelta <- function(rec,night)
{
    local v=this.sumStat(rec,"Hover");
    if (night && this.hasTrait(rec,"bat_silent_wings")) --v;
    if (this.hasTrait(rec,"vulture_thermal") && this.corpses(null,2)) --v;
    return v;
};
T.wingPct <- function(rec) { return 35+this.sumStat(rec,"Wing"); };
T.ramPct <- function(rec,mode,turned,targetHP=0.0)
{
    if (rec==null) return 100;
    local pct=100+this.sumStat(rec,"Ram");
    if (!turned) pct+=this.sumStat(rec,"Straight");
    if (mode!="ground") pct+=this.sumStat(rec,"AirRam");
    if (mode=="dive")
    {
        pct+=this.sumStat(rec,"Dive");
        if (this.hasTrait(rec,"vulture_timid") && rec.Dur*2<rec.DurMax) pct-=8;
        if (this.hasTrait(rec,"vulture_carrion_nose") && targetHP>0 && targetHP<0.5) pct+=6;
    }
    if (targetHP>=0.8 && this.hasTrait(rec,"hyena_bully")) pct-=8;
    return pct;
};
T.step <- function(actor,st,tile,cost,output=null)
{
    if (st==null || !st.Riding || cost<=0) return cost;
    local rec=st.Record, mod=this.sumStat(rec,"Move");
    if (st.Family.ID=="mammoth")
    {
        local cold=M.mammothSnow(tile);
        if (cold && this.hasTrait(rec,"winter_fleece")) cost=::Math.max(0,cost-2);
        if (!cold && this.hasTrait(rec,"old_knee")) cost+=2;
        if (!cost) return 0;
    }
    if (this.hasTrait(rec,"wolf_wood_runner") && this.wood(tile)) mod-=15;
    if (this.hasTrait(rec,"raptor_ground_shy") && !S.Flight.isAirborne(actor)) mod+=15;
    if (mod==0) return cost;
    // Carry fractional steps across the battle so -8% also applies on cheap tiles.
    local prev="StepRemainder" in st ? st.StepRemainder : 50;
    local raw=cost*(100+mod)+prev;
    if (output!=null) { output.Prev <- prev; output.Next <- raw%100; }
    return ::Math.max(1,raw/100);
};
T.costDelta <- function(a,key) { return this.sumStat(this.active(a),key); };

T.charging <- function(a)
{
    local charge=M.Battle==null ? null : M.Battle.Charge;
    return charge!=null && charge.Rider!=null && ::MSU.isEqual(charge.Rider,a) ? charge : null;
};
T.armorLow <- function(a)
{
    local max=a.getArmorMax(::Const.BodyPart.Body)+a.getArmorMax(::Const.BodyPart.Head);
    return max>0 && (a.getArmor(::Const.BodyPart.Body)+a.getArmor(::Const.BodyPart.Head))*10<max*3;
};
T.attack <- function(actor,st,skill,target,attack,p)
{
    local keys=this.index(st.Record).Has;
    if (!keys.len()) return;
    local charge=this.charging(actor), weapon=charge!=null && (charge.Phase=="weapon" || charge.Phase=="spectral_weapon");
    local dive=weapon && M.isDiveCharge(charge);
    if ("hyena_bone_jaw" in keys && attack.Melee)
    {
        p.DamageArmorMult*=1.06;
        if (this.armorLow(target)) p.DamageTotalMult*=1.05;
    }
    if ("boar_tusk_breaker" in keys && weapon) p.DamageArmorMult*=1.10;
    if ("spider_cliff_crawler" in keys && actor.isPlacedOnMap() && target.isPlacedOnMap() &&
        actor.getTile().Level>target.getTile().Level) M.addHitChance(p,3,attack.Ranged);
    if ("hound_soul_scorch" in keys && !target.getFlags().has("undead")) p.DamageTotalMult*=1.04;
    if ("serpent_coiled" in keys && "TraitOpportunity" in st && st.TraitOpportunity==target.getID()) M.addHitChance(p,5,false);
    if ("bat_silent_wings" in keys && dive && S.Flight.isNightBattle()) M.addHitChance(p,4,false);
    if ("vulture_carrion_nose" in keys && dive && target.getHitpointsPct()<0.5) p.DamageTotalMult*=1.06;
    if ("vulture_feast_frenzy" in keys && (attack.Melee || dive) && actor.isPlacedOnMap() && this.corpses(actor.getTile())) p.DamageTotalMult*=1.06;
    if ("raptor_hook_talons" in keys && target.getSkills().hasSkill("effects.pale_eagle_marked"))
    {
        p.DamageTotalMult*=1.05;
        p.HitChance[::Const.BodyPart.Head]+=5;
    }
    if ("pegasus_sky_lance" in keys && weapon && (dive || (attack.Weapon!=null && M.isLance(attack.Weapon)))) p.DamageTotalMult*=1.06;
    if ("gryphon_giant_slayer" in keys && S.Flight.getSizeValue(target)>=7) p.DamageTotalMult*=1.06;
    if ("wyvern_savage" in keys && dive) p.DamageArmorMult*=1.08;
};
T.onHit <- function(actor,skill,target)
{
    local rec=this.active(actor);
    if (!this.hasTrait(rec,"bat_blood_membrane") || skill==null || skill.isRanged() || !skill.isAttack() ||
        target==null || ::MSU.isNull(target) || target.getFlags().has("undead")) return;
    local charge=this.charging(actor);
    if ((charge!=null && M.isDiveCharge(charge)) || (S.Flight.isAirborne(actor) && S.Flight.isAirborne(target)))
    {
        rec.Dur=::Math.min(rec.DurMax,rec.Dur+3);
        S.Flight.refreshWingInjury(actor);
        actor.setDirty(true);
    }
};
T.damageMult <- function(rec,physical,fire,hit,kind)
{
    local pct=fire?this.sumStat(rec,"Fire"):0;
    if (physical)
    {
        pct+=this.sumStat(rec,"Physical");
        if (hit.DamageType==::Const.Damage.DamageType.Piercing || hit.DamageType==::Const.Damage.DamageType.Cutting) pct+=this.sumStat(rec,"Slash");
        if (kind=="spearwall" || kind=="brace" || kind=="dive_brace" || kind=="dive_spearwall") pct+=this.sumStat(rec,"Intercept");
    }
    return 1.0+pct*0.01;
};
T.afterSplit <- function(rec,fire,result)
{
    if (this.hasTrait(rec,"serpent_old_scales"))
    {
        result.SaddleBlock=M.floor(result.SaddleBlock*0.92).tointeger();
        result.SaddleShare=M.floor(result.SaddleShare*0.92).tointeger();
    }
    if (this.hasTrait(rec,"pegasus_delicate") && result.Pierce>0)
        result.DurabilityLoss+=::Math.round(result.Pierce*0.06).tointeger();
    result.DurabilityLoss=::Math.min(rec.Dur,result.DurabilityLoss);
};
T.fatigue <- function(actor,amount)
{
    if (actor==null || ::MSU.isNull(actor) || actor.isDying() || !actor.isAlive()) return;
    actor.setFatigue(::Math.min(actor.getFatigueMax(),::Math.max(0,actor.getFatigue()+amount)));
};
T.statusDamage <- function(rec,skill,p)
{
    if (skill==null || !this.hasTrait(rec,"wyvern_old_scales")) return;
    local id=skill.getID();
    if (id.find("poison")!=null || id.find("acid")!=null || id.find("venom")!=null) p.DamageReceivedTotalMult*=0.8;
};
T.aura <- function(rec)
{
    return this.hasTrait(rec,"undead_miasma") || (this.hasTrait(rec,"pegasus_ward_wing") && M.Mounts[rec.Mount].Undead);
};
T.presence <- function(a,p)
{
    if (M.Battle==null || !("TraitAura" in M.Battle) || !a.isPlacedOnMap() || a.getFlags().has("undead")) return;
    local tile=a.getTile(), foul=false, wind=false;
    for (local i=0;i<6;i++) if (tile.hasNextTile(i))
    {
        local near=tile.getNextTile(i);
        if (!near.IsOccupiedByActor) continue;
        local b=near.getEntity(), r=this.active(b);
        if (r==null || a.isAlliedWith(b) || !b.isAlive() || b.isDying()) continue;
        if (this.hasTrait(r,"undead_miasma")) foul=true;
        if (this.hasTrait(r,"pegasus_ward_wing") && M.Mounts[r.Mount].Undead) wind=true;
    }
    if (foul) p.Bravery-=2;
    if (wind) p.Bravery-=2;
};
T.refreshAura <- function(a,st)
{
    if (!this.aura(st.Record)) return;
    M.Battle.TraitAura <- true;
    local now=st.Riding && a.isAlive() && !a.isDying() ? this.at(a) : null;
    local before="AuraTile" in st ? st.AuraTile : null;
    if (before==now) return;
    st.AuraTile <- now;
    local seen={};
    foreach (tile in [before,now]) if (tile!=null)
        for (local i=0;i<6;i++) if (tile.hasNextTile(i))
        {
            local near=tile.getNextTile(i);
            if (!near.IsOccupiedByActor) continue;
            local b=near.getEntity();
            if (b.getID() in seen || a.isAlliedWith(b) || !b.isAlive() || b.isDying() || b.getFlags().has("undead")) continue;
            seen[b.getID()] <- true;
            b.getSkills().update();
        }
};
T.musk <- function(actor,st,p)
{
    if (!st.Family.IsHorse || M.Battle==null || !M.Battle.HasStartler || !actor.isPlacedOnMap()) return;
    local ally=false,hostile=false;
    foreach (b in M.Battle.Riders)
    {
        if (b==null || ::MSU.isNull(b) || !b.isAlive() || b.isDying() || !b.isPlacedOnMap() || !this.of(b,"camel_musk")) continue;
        local dist=b.getTile().getDistanceTo(actor.getTile());
        if (actor.isAlliedWith(b)) { if (dist==1) ally=true; }
        else if (dist<=2) hostile=true;
    }
    if (ally) p.Initiative-=3;
    if (hostile && !(st.Turn.Charged && this.hasTrait(st.Record,"horse_steady_ranks"))) { p.Initiative-=5; p.MeleeSkill-=2; }
};

T.arrival <- function(c,index)
{
    local a=c.Rider,r=c.State.Record, keys=this.index(r).Has;
    if ("hound_ghost_trail" in keys && c.ChargeMode=="ground")
    {
        if (!("TrailSeen" in c)) c.TrailSeen <- {};
        for (local j=c.Next==0?1:c.Stops[c.Next-1]+1; j<=index && j<c.Tiles.len()-1; ++j)
        {
            local tile=c.Tiles[j];
            for (local i=0;i<6;i++) if (tile.hasNextTile(i))
            {
                local t=tile.getNextTile(i);
                if (!t.IsOccupiedByActor) continue;
                local other=t.getEntity();
                if (other.getID() in c.TrailSeen || a.isAlliedWith(other) || !other.isExertingZoneOfControl()) continue;
                c.TrailSeen[other.getID()] <- true;
                this.fatigue(other,3);
                other.checkMorale(-1,-2);
            }
        }
    }
    if ("gryphon_king_aura" in keys && c.ChargeMode=="dive" && index==c.Tiles.len()-1 && !("TraitRoar" in c))
    {
        c.TraitRoar <- true;
        foreach (other in M.hostilesAt(a)) if (!other.getFlags().has("undead")) other.checkMorale(-1,-2);
    }
};
T.impact <- function(c,hit)
{
    local r=c.State.Record, t=c.Target;
    if (c.State.Family.ID=="mammoth")
    {
        hit.DamageArmor*=1.40;
        if (this.hasTrait(r,"siege_tusks")) hit.DamageArmor*=1.15;
        if (r.Armor=="mammoth_iron_spiked_barding" && r.ArmorVal>0 && !("SpikesApplied" in c))
        {
            c.SpikesApplied <- true;
            ::Elemental.stripArmor(t,::Const.BodyPart.Body,20,c.Rider);
        }
        local point=t.getTile(), here=c.Rider.getTile();
        local dx=point.Pos.X<here.Pos.X?-12:point.Pos.X>here.Pos.X?12:0;
        local dy=point.Pos.Y<here.Pos.Y?-5:5;
        S.FH.frontFX(point,"SpikesApplied" in c?"rivets":M.mammothSnow(point)?"snow":"granite",0.90,dx,dy);
    }
    if (this.hasTrait(r,"hyena_bone_jaw"))
    {
        hit.DamageArmor*=1.06;
        if (this.armorLow(t)) { hit.DamageRegular*=1.05; hit.DamageArmor*=1.05; }
    }
    if (this.hasTrait(r,"boar_tusk_breaker"))
    {
        hit.DamageArmor*=1.10;
        local shield=t.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
        if (shield!=null && shield.isItemType(::Const.Items.ItemType.Shield))
            shield.applyShieldDamage(::Math.max(1,::Math.round(c.Ram.Total*0.1).tointeger()));
    }
    if (this.hasTrait(r,"hound_soul_scorch")) this.fatigue(t,4);
    if (this.hasTrait(r,"vulture_feast_frenzy") && c.ChargeMode=="dive" && this.corpses(c.Rider.getTile()))
    { hit.DamageRegular*=1.06; hit.DamageArmor*=1.06; }
};
T.finishCharge <- function(c)
{
    local a=c.Rider, st=c.State;
    if (a==null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !st.Riding) return;
    if (this.hasTrait(st.Record,"hound_soul_scorch"))
    {
        local cost=::Math.min(3,st.Record.Dur);
        st.Record.Dur-=cost;
        M.reportDamage(a,st,cost,0);
        if (st.Record.Dur<=0) { st.Destroyed=true; M.dismount(a,"destroyed"); }
    }
};
