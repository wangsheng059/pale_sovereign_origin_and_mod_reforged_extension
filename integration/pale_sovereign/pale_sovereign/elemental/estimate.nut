// Read-only scoring shared by ordinary enemies, mounted heuristics and the local client.
local E=::Elemental;
E.previewAction <- function(t)
{
    return {Serial=0,Primary=t.getID(),Targets={},Oil=null,OilParts=null,Spent=false,Drain=0,Restored=0,Extras={},Shock=false};
};
E.spellMean <- function(a,t,sk,fallback)
{
    local id=sk.getID();
    if (id=="actives.sb_electric_skill") return 55+this.electricBonus(t);
    if (id=="actives.sb_holyspear_skill") return 55+this.spearAllies(a)*20;
    if (id=="actives.pale_crusader_sanctify")
    {
        local mult=sk.m.ExtraDamageMult*a.getCurrentProperties().DamageTotalMult;
        local aura=a.getSkills().getSkillByID("effects.pale_crusader_aura_receiver");
        if (this.valid(aura) && this.undead(t) && aura.m.ActiveTier>=3 && !aura.isAltarLost())
            mult*=aura.m.ActiveTier==4?1.08:1.05;
        return (sk.m.IsHighPriest?32.5:28.5)*mult;
    }
    if (id=="actives.pale_mount_wyvern_spit" || id=="actives.pale_mount_bone_dragon_breath")
    {
        local mean=50.0;
        if (id=="actives.pale_mount_wyvern_spit")
        {
            local r=sk.getDamageBounds();
            mean=(r.Min+r.Max)*0.5;
        }
        return mean*(::PaleSovereign.Mounts.Traits.of(a,"wyvern_boiler_gland")?1.05:1.0);
    }
    if (id=="actives.pale_flamewing_breath") return 62.0;
    if (id=="actives.pale_wyvern_spit") return (this.keyOf(a)=="wild_wyvern_young"?30.0:42.0)*(::PaleSovereign.hasVenom(t)?1.10:1.0);
    if (id=="actives.pale_mount_vulture_ember") return 30.0;
    if (id=="actives.pale_vulture_ember") return 30.0*(t.getHitpointsPct()<0.5 || this.has(t,"effects.bleeding")?1.10:1.0);
    if (id=="actives.pale_weaken") return 16.0;
    if (id=="actives.pale_ghost_touch" || id=="actives.rf_ethereal_bite") return 20.0;
    return fallback;
};
E.hasLinkCandidate <- function(t)
{
    if (!this.has(t,"perk.rf_soul_link") || !t.isPlacedOnMap()) return false;
    local here=t.getTile();
    for (local dir=0;dir<6;++dir)
    {
        if (!here.hasNextTile(dir) || !here.getNextTile(dir).IsOccupiedByActor) continue;
        local other=here.getNextTile(dir).getEntity();
        if (this.alive(other) && t.isAlliedWith(other) && !this.has(other,"perk.rf_soul_link")) return true;
    }
    return false;
};
// Estimate secondary HP and armor on the remaining body armor. The initial
// strike is the only part that can set an immediate physical kill threshold.
E.previewBurst <- function(a,t,col,remaining,head,sheet)
{
    if (col==5) return ::Math.minf(35.0,::Math.floor(remaining*0.15))*0.60;
    local pair=this.BurstRolls[col], mean=(pair[0]+pair[1])*0.5;
    local function value(u,s,amt,armor)
    {
        if (s.Immune[col]) return {HP=0.0,Weight=0.0};
        local v=amt*(1.0+E.bonus(a,u,col,"burst")*0.01)*(100-E.percent(s,col))*0.01;
        if (E.has(u,"perk.pale_ud_undying_flesh")) v*=0.90;
        if (E.has(u,"effects.pale_crusader_light_shield")) v*=0.85;
        if (E.has(u,"effects.pale_gargoyle_petrified")) v*=0.75;
        local d=E.distribute(v,armor,col==6||col==7?0:E.ArmorShare[col]);
        local hp=::Math.minf(d.HP,u.getHitpoints());
        return {HP=hp,Weight=hp+d.Wear*0.35};
    }
    local first=value(t,sheet,mean,head?t.getArmor(::Const.BodyPart.Body):remaining);
    local result=first.Weight;
    if (col==7)
    {
        local reduced=this.has(a,"effects.elem_burning")?0.65:1.0;
        local holy=a.getSkills().getSkillByID("effects.elem_holy_burn");
        if (this.valid(holy) && !holy.isGarbage()) reduced=holy.m.Layers.len()>=2?0.0:0.5;
        result+=reduced*::Math.minf(a.getHitpointsMax()-a.getHitpoints(),::Math.minf(10.0,::Math.floor(0.3*first.HP)));
    }
    if (col==2 || col==4)
    {
        local n=0, allied=a.isAlliedWithPlayer();
        foreach (u in this.candidates(a,t,col==2?1:2,col!=2))
        {
            if (allied && !u.isAlliedWith(a) && (u.isHiddenToPlayer() || !u.getTile().IsVisibleForPlayer)) continue;
            if (col==4 && n>=2) break;
            local hit=value(u,this.sheet(u),mean*(col==2?0.4:0.5),u.getArmor(::Const.BodyPart.Body));
            result+=u.isAlliedWith(a)?-hit.Weight:hit.Weight;
            ++n;
        }
    }
    return result;
};
E.preview <- function(a,t,sk,hp,wear,armor,raw,head=false,prepared=null,secondary=false)
{
    local out={HP=hp,Wear=wear,Extra=0.0,Mount=0.0};
    if (!this.enabled() || !this.valid(t) || !this.valid(a) || !this.valid(sk)) return out;
    local id=sk.getID(), sheet=prepared==null?this.sheet(t):prepared, action=this.previewAction(t);
    if (this.has(t,"effects.pale_guard_shield") && sk.isAttack()) return {HP=0.0,Wear=0.0,Extra=0.0,Mount=0.0};
    local parts=[], ward=t.getSkills().getSkillByID("effects.pale_ghost_ward");
    local M=::PaleSovereign.Mounts, mount=M.getState(t), share=0, ms=null, projected=null;
    if (!head && mount!=null && mount.Riding && mount.Record.Dur>0)
    {
        share=::PaleSovereign.Mounts.shareOf(mount.Family.ID,mount.Rider,mount.Record.Mount,mount.Record);
        ms=this.mountSheet(mount);
        // mountChannel mutates its supplied state. Only pass a private copy.
        local shadow=clone mount;
        shadow.Record=clone mount.Record;
        projected={State=shadow,MountSheet=ms,MountHP=0,MountArmor=0,Shell=M.giantShellIntact(mount)};
    }
    local full=id in this.Conversion;
    if (full)
    {
        local conv=this.Conversion[id], value=this.spellMean(a,t,sk,raw);
        parts.push(this.part(conv.School,value,value,id,0,conv.Armor!=100,conv.Armor));
        hp=0.0;wear=0.0;
    }
    else
    {
        if (id in this.Partial && !(id=="actives.rf_vampire_bite" && this.keyOf(a)=="vampire_low"))
        {
            local x=this.Partial[id], n=::Math.floor(raw*x[1]*0.01);
            // The damage dispatcher removes only the integer amount converted.
            // A sub-point conversion must not weaken the physical remainder.
            if (n>0)
            {
                local remaining=1.0-n/raw.tofloat();
                hp*=remaining; wear*=remaining;
                parts.push(this.part(x[0],n,n,id));
            }
        }
        if (this.valid(ward) && ward.m.Charges>0 || !head && this.has(t,"effects.rf_bone_platings") && sk.m.DirectDamageMult<1.0)
        {
            hp=0.0;wear=0.0;
        }
        if (share)
        {
            local direct=0.0;
            try {direct=sk.m.DirectDamageMult;} catch(ignore){}
            local ranged=sk.isRanged();
            local rec=projected.State.Record;
            local split=M.split({HP=hp,Wear=wear,Share=share,Durability=rec.Dur,Saddle=rec.ArmorVal,Direct=direct,
                Kind=M.getHitKind(sk,t),LossMult=ranged?mount.Mount.RangedLossMult:1.0,
                AirborneProjectile=ranged && ::PaleSovereign.Flight.isAirborne(t)?raw:null});
            hp=split.RiderHP;wear=split.RiderWear;
            rec.Dur-=split.DurabilityLoss;
            rec.ArmorVal-=split.SaddleShare+split.SaddleBlock;
            out.Mount+=split.DurabilityLoss+split.SaddleShare+split.SaddleBlock;
        }
        hp*=1.0-this.percent(sheet,0,this.effectiveWeaponPierce(a,sk))*0.01;
        if (!secondary) parts.extend(this.validWeaponParts(a,sk,t,action,false));
        if (!secondary) this.addNative(a,t,sk,action,parts,false);
        if (id=="actives.pale_crusader_holy_smite") parts.push(this.part("Holy",16,16,id,0,true,0));
        if (id=="actives.pale_soul_strike")
        {
            local n=::Math.floor(::BGP.Necro.getWill(a)*0.2);
            parts.push(this.part("Necro",n,n,id,0,true,0));
        }
    }
    armor=::Math.maxf(0.0,armor-wear);
    local burst=false, stacked=0, threshold=this.has(a,"perk.elem_mastery")?2:3;
    parts.sort(@(x,y) x.Col<=>y.Col);
    foreach (p in parts)
    {
        local col=p.Col, n=(p.Lo+p.Hi)*0.5, pct=p.Armor<0?this.ArmorShare[col]:p.Armor;
        local piece=0,add=0;
        local bonus=1.0+this.bonus(a,t,col,"direct")*0.01;
        if (share && projected.State.Record.Dur>0)
        {
            piece=::Math.floor(n*share*0.01);add=::Math.floor(p.Undead*share*0.01);
            local loss=this.mountChannel(t,projected,p,piece*bonus,add*bonus,pct,sk,true);
            if (loss.OverflowRatio>0.0)
            {
                piece-=::Math.floor(piece*loss.OverflowRatio);
                add-=::Math.floor(add*loss.OverflowRatio);
            }
        }
        if (sheet.Immune[col]) continue;
        n=n-piece+(this.undead(t)?p.Undead-add:0);
        local pierce=full && (col==3 || col==7) && this.has(a,"perk.bgp_necro_grandmaster")?15:0;
        local amount=n*bonus*(1.0-this.percent(sheet,col,pierce)*0.01);
        if (this.has(t,"perk.pale_ud_undying_flesh")) amount*=0.90;
        if (this.has(t,"effects.pale_crusader_light_shield")) amount*=0.85;
        if (this.has(t,"effects.pale_gargoyle_petrified")) amount*=0.75;
        local x=this.distribute(amount,armor,pct,pct==100);
        wear+=x.Wear;armor-=x.Wear;hp+=x.HP;
        if (col<2 || !p.Stack || x.HP+x.Wear<this.StackMinDamage-0.001 || col==6 && !this.holyTarget(t)
            || col==2 && sheet.Key=="bp_ash_vulture" || col==3 && (this.has(t,"effects.rf_warmth_potion") || this.has(t,"effects.warmth_potion"))) continue;
        if ((stacked & (1<<col))!=0 || hp>=t.getHitpoints()) continue;
        stacked=stacked | (1<<col);
        local status=t.getSkills().getSkillByID("effects."+this.Status[col]);
        local layers=this.valid(status)?status.m.Layers.len():0;
        if (!burst && layers>=threshold-1)
        {
            burst=true;
            out.Extra+=this.previewBurst(a,t,col,armor,head,sheet);
        }
        else out.Extra+=[0,0,4,3,3,4,6,3][col];
    }
    if (projected!=null) out.Mount+=projected.MountHP+projected.MountArmor;
    if (hp>0 && this.hasLinkCandidate(t)) {out.Extra+=hp*0.25;hp*=0.6;}
    out.HP=hp>0 && hp<1 && this.minimumDamage()?1.0:hp; out.Wear=wear;
    return out;
};
E.scoreBlow <- function(a,t,sk,hp,wear)
{
    local raw=hp+wear;
    if (sk.getID() in this.Conversion || sk.getID() in this.Partial)
    {
        local props=a.getSkills().buildPropertiesForUse(sk,t);
        raw=(props.DamageRegularMin+props.DamageRegularMax)*0.5*props.DamageRegularMult*props.DamageTotalMult;
    }
    return this.preview(a,t,sk,hp,wear,t.getArmor(::Const.BodyPart.Body),raw);
};
E.previewValue <- @(v,t) ::Math.minf(v.HP,t.getHitpoints())+v.Wear*0.35+v.Mount*0.45+v.Extra;
