// Permanent progress is recorded on each character. Story cooldowns stay on their own event instances.
local S = ::PaleSovereign;
S.EventGrowth <- { TraitCap=3, Points=6, Interval=8, MountInterval=10, FallbackXP=180 };
local G=S.EventGrowth;
G.baseTraits <- ["trait.huge","trait.tough","trait.strong","trait.sure_footing","trait.brute","trait.dexterous","trait.quick"];
G.special <- ["gem_eyes","former_comrade","soul_scar","acclimated","death_indenture","fallen_saint"];
G.doubleEdged <- ["tall_frame","zombie_crooked_neck","skel_tight_rein","archer_heavy_draw"];
G.undead <- function(bro)
{
    if (bro==null || ::MSU.isNull(bro)) return false;
    local f=bro.getFlags();
    return f.has("PalePermanentUndead") || f.has("PaleSoulbound") || f.has("PaleGhost") || f.has("PaleUndeadKind");
};
G.day <- @() ::World.getTime().Days.tointeger();
G.key <- function(ev)
{
    local id=ev.getID();
    return id.find("event.pale_")==0 ? id.slice(11) : id;
};
G.cost <- @(attr) ["MeleeSkill","RangedSkill","MeleeDefense","RangedDefense"].find(attr)!=null?2:1;
G.points <- @(bro) bro.getFlags().getAsInt("PaleEvt.StatPts");
S.isCountedPositiveUndeadTrait <- function(id)
{
    if (id==null || id.find("trait.pale_")!=0) return false;
    local key=id.slice(11);
    return (key in this.UndeadTraits) && G.special.find(key)==null && G.doubleEdged.find(key)==null && !this.isNegativeUndeadTrait(id);
};
S.uevtPositiveTraitCount <- function(bro)
{
    if (bro==null || ::MSU.isNull(bro)) return 0;
    local total=0;
    foreach (sk in bro.getSkills().query(::Const.SkillType.Trait))
    {
        if (sk.isGarbage()) continue;
        if (this.isCountedPositiveUndeadTrait(sk.getID())) ++total;
    }
    return total;
};
S.uevtCanGrow <- function(bro,eventKey)
{
    if (bro==null || ::MSU.isNull(bro) || !bro.isAlive() || this.uevtCount(bro,eventKey)!=0) return false;
    local f=bro.getFlags();
    return !f.has("PaleEvt.LastGrowDay") || G.day()-f.getAsInt("PaleEvt.LastGrowDay")>=G.Interval;
};
G.canUnitGrow <- function(bro,eventKey)
{
    if (!S.uevtCanGrow(bro,eventKey)) return false;
    return this.points(bro)<this.Points || S.uevtPositiveTraitCount(bro)<this.TraitCap;
};
G.allFull <- function(units,eventKey=null)
{
    if (units.len()==0) return false;
    foreach (a in units)
    {
        if (eventKey!=null) { if (this.canUnitGrow(a,eventKey)) return false; }
        else if (this.points(a)<this.Points || S.uevtPositiveTraitCount(a)<this.TraitCap) return false;
    }
    return true;
};
G.negativeMatches <- function(units,keys)
{
    local candidates=[];
    foreach(b in units)
        foreach(id in keys)
            if (S.isNegativeUndeadTrait(id) && b.getSkills().hasSkill(id))
            {
                candidates.push(b);
                break;
            }
    return candidates;
};
G.weight <- function(ev,units,score,keys,origins=null)
{
    ev.m.Candidates=units;
    if (!units.len()) return 0;
    local key=this.key(ev);
    local neg=keys!=null?this.negativeMatches(units,keys):[];
    if (neg.len())
    {
        ev.m.Candidates=neg;
        return score*1.5;
    }
    local grow=units.filter(@(_,a) G.canUnitGrow(a,key));
    if (grow.len())
    {
        local byOrigin=origins!=null?grow.filter(@(_,a) S.uevtHasOrigin(a,origins)):[];
        if (byOrigin.len())
        {
            ev.m.Candidates=byOrigin;
            return score*1.15;
        }
        ev.m.Candidates=grow;
        return score;
    }
    local byOrigin=origins!=null?units.filter(@(_,a) S.uevtHasOrigin(a,origins)):[];
    if (byOrigin.len()) ev.m.Candidates=byOrigin;
    return score*0.5;
};

// Keep per-choice bookkeeping local. The result screen may contain several actors,
// and choices that only grant supplies still count as participation.
G.begin <- function(ev)
{
    ev.m.PaleGrowth <- {};
};
G.entry <- function(ev,a)
{
    if (!("PaleGrowth" in ev.m) || ev.m.PaleGrowth==null) return null;
    local id=a.getID(), entries=ev.m.PaleGrowth;
    if (!(id in entries))
        entries[id] <- { Bro=a, Attempted=false, Awarded=false, Paid=false, Pending=null, Marked=false };
    return entries[id];
};
G.mark <- function(ev,bro,key)
{
    local e=this.entry(ev,bro);
    if (e!=null && e.Marked) return;
    S.uevtMark(bro,key);
    if (e!=null) e.Marked=true;
};
G.bind <- function(ev,bro,key)
{
    local e=this.entry(ev,bro);
    if (e!=null) e.Awarded=true;
    bro.getFlags().set("PaleEvt.LastGrowDay",this.day());
    this.mark(ev,bro,key);
};
G.fallback <- function(ev,bro)
{
    local e=this.entry(ev,bro);
    if (e!=null && (e.Paid || e.Awarded)) return false;
    if (e!=null) e.Paid=true;
    S.uevtXP(ev,bro,this.FallbackXP);
    return false;
};
G.finish <- function(ev)
{
    local key=this.key(ev);
    foreach (field in ["Target","Living","Bro1","Bro2"])
    {
        local a=null;
        try { a=ev.m[field]; } catch(e) {}
        if (a!=null && !::MSU.isNull(a) && a.isAlive()) this.entry(ev,a);
    }
    if ("Roles" in ev.m && ev.m.Roles!=null)
        foreach (role,a in ev.m.Roles) if (a!=null && !::MSU.isNull(a) && a.isAlive()) this.entry(ev,a);
    foreach (id,e in ev.m.PaleGrowth)
    {
        local a=e.Bro;
        if (a==null || ::MSU.isNull(a) || !a.isAlive()) continue;
        if (e.Pending!=null && !e.Awarded && !e.Paid)
            S.uevtStatCapped(ev,a,e.Pending.Key,e.Pending.Value,key);
    }
    ev.m.PaleGrowth=null;
};
G.resolve <- function(ev,action)
{
    this.begin(ev);
    local outcome=null;
    try
    {
        outcome=action(ev);
        this.finish(ev);
    }
    catch(ex) { ev.m.PaleGrowth=null; throw ex; }
    return outcome;
};
G.stat <- function(ev,bro,key,value)
{
    bro.getBaseProperties()[key]+=value;
    bro.getSkills().update();
    local color=value>=0?::Const.UI.Color.PositiveEventValue: ::Const.UI.Color.NegativeEventValue;
    ev.m.Effects.push({id=16,icon="ui/icons/"+S.AttributeIcons[key]+".png",
        text=bro.getName()+" "+S.AttributeNames[key]+" [color="+color+"]"+(value>=0?"+":"")+value+"[/color]"});
};
S.uevtStatCapped <- function(ev,bro,key,value,eventKey=null)
{
    if (bro==null || ::MSU.isNull(bro) || !bro.isAlive() || value==0) return false;
    if (eventKey==null) eventKey=G.key(ev);
    if (value<0) { G.stat(ev,bro,key,value); return true; }
    local e=G.entry(ev,bro);
    if (e!=null && (e.Awarded || e.Paid)) return false;
    local limited=G.undead(bro) || eventKey=="evt_gryphon_nest_pride";
    local weight=G.cost(key), special=eventKey=="living_black_stitch";
    local max=special?(weight==2?2:6):(weight==2?1:3);
    local amount=::Math.min(value,max), points=amount*weight;
    if ((limited && (!this.uevtCanGrow(bro,eventKey) || G.points(bro)+points>G.Points)) ||
        (!limited && this.uevtCount(bro,eventKey)!=0)) return G.fallback(ev,bro);
    G.stat(ev,bro,key,amount);
    if (limited)
    {
        bro.getFlags().set("PaleEvt.StatPts",G.points(bro)+points);
        G.bind(ev,bro,eventKey);
    }
    else
    {
        G.mark(ev,bro,eventKey);
        if (e!=null) e.Awarded=true;
    }
    return true;
};
S.uevtStat <- function(ev,bro,key,value)
{
    if (bro==null || ::MSU.isNull(bro) || !bro.isAlive() || value==0) return;
    local e=G.entry(ev,bro);
    if (e==null || value<0) { this.uevtStatCapped(ev,bro,key,value); return; }
    if (e.Pending==null) e.Pending={Key=key,Value=value};
};
G.roll <- @(chance) ::Math.rand(1,100)<=chance;
G.rollUndead <- @(chance) this.roll(::Math.min(65,::Math.max(45,chance)));
G.rollMount <- @(chance) this.roll(::Math.min(60,::Math.max(40,chance)));
S.uevtGiveTrait <- function(ev,bro,keys,chance=55,onMiss=null)
{
    if (bro==null || ::MSU.isNull(bro) || !bro.isAlive()) return false;
    local e=G.entry(ev,bro), eventKey=G.key(ev);
    if (e!=null && (e.Attempted || e.Awarded || e.Paid)) return false;
    if (e!=null) e.Attempted=true;
    if (!G.undead(bro) || this.uevtPositiveTraitCount(bro)>=G.TraitCap || !this.uevtCanGrow(bro,eventKey))
        return G.fallback(ev,bro);
    local sks=bro.getSkills(), options=[];
    foreach (key in (typeof keys=="array"?keys:[keys]))
    {
        local id="trait.pale_"+key;
        if (!(key in this.UndeadTraits) || G.special.find(key)!=null || sks.hasSkill(id) || this.isNegativeUndeadTrait(id)) continue;
        local trait=::new(this.uevtTraitScript(key)), valid=true;
        foreach (other in sks.query(::Const.SkillType.Trait))
            if (!other.isGarbage() && (this.traitExcludes(other,id) || this.traitExcludes(trait,other.getID())))
            {valid=false;break;}
        if (valid) options.push(trait);
    }
    if (!options.len()) return G.fallback(ev,bro);
    if (!G.rollUndead(chance))
    {
        if (onMiss!=null) this.uevtStatCapped(ev,bro,onMiss[0],onMiss[1],eventKey);
        else G.fallback(ev,bro);
        return false;
    }
    local trait=::MSU.Array.rand(options);
    sks.add(trait);
    sks.update();
    if (!sks.hasSkill(trait.getID())) return G.fallback(ev,bro);
    G.bind(ev,bro,eventKey);
    ev.m.Effects.push({id=10,icon=trait.getIcon(),text=bro.getName()+" 获得了【"+trait.getName()+"】"});
    return true;
};
S.uevtCleanseOrTeach <- function(ev,bro,remove,keys,chance)
{
    if (bro==null || ::MSU.isNull(bro) || !bro.isAlive()) return false;
    G.entry(ev,bro);
    local ids=[];
    foreach (k in remove) ids.push("trait.pale_"+k);
    if (ids.len() && this.uevtRemoveOne(ev,bro,ids)) return true;
    return keys.len()>0 && this.uevtGiveTrait(ev,bro,keys,chance);
};
S.uevtHolyCure <- function(ev,chance=55)
{
    local ids=["trait.pale_zombie_holy_dread","trait.pale_ghost_sanctum_burn","trait.pale_sb_soul_burn"];
    local units=G.negativeMatches(this.undead(),ids);
    if (!units.len() || !G.rollUndead(chance)) return false;
    local a=::MSU.Array.rand(units);
    G.entry(ev,a);
    return this.uevtRemoveOne(ev,a,ids);
};
S.uevtSignature <- function(bro)
{
    local cls=bro.getFlags().get("PaleSoulbound");
    local map={legion="sb_legion_anti_cav",knight="sb_knight_old_steed",barrow="sb_barrow_giant_bane",
        hex="sb_hex_blight_gaze",blood="sb_blood_night_wing"};
    return cls!=null && cls in map?map[cls]:null;
};
