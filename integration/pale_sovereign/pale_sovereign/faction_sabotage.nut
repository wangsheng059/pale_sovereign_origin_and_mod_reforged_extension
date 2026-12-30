local S=::PaleSovereign,F=S.FH,M=S.Mounts;
F.Tricks <- { scout=["暗洞蝠群侦察",300,3], toxin=["毒坊渗透",1200,10], saddle=["割断鞍带",1200,10], both=["王庭联合暗算",2000,15] };
F.trickTarget <- function( p )
{
    if (p==null || ::MSU.isNull(p) || !p.isAlive() || !p.isDiscovered() || p.getFaction()<=2 || p.isAlliedWithPlayer() || p.isInCombat()) return false;
    local h=this.of(p);
    if (h!=null) return !h.Frozen && h.Kind!="court" && (h.Kind!="holy" || this.holyAlive() && S.crusaderStage()==1);
    return (p.isParty() || p.isLocation()) && p.isAttackable() && p.getTroops().len()>0;
};
F.trickBlock <- function( p, key )
{
    if (!this.canCourt("market") || !(key in this.Tricks)) return "需有效的暗夜密约和黑市资格。";
    if (!this.trickTarget(p)) return "目标尚未定位、正在交战或已经失效。";
    local c=this.D.Court, k=key=="scout"?"Scout":"Ambush";
    if (k in c.Cooldown && c.Cooldown[k]>this.D.Day) return "下次可用为第 "+c.Cooldown[k]+" 天。";
    if (key!="scout" && c.Ambush!=null && !c.Ambush.Used && c.Ambush.Until>this.D.Day) return "斥候正在执行上一份差事。";
    if (this.Tricks[key][1]>::World.Assets.getMoney()) return "战团的克朗不足。";
    return "";
};
F.inspectSquad <- function( p )
{
    local h=this.of(p), total=0,mounted=0,wings=0,elite=0;
    if (h!=null)
    {
        foreach (u in h.Roster)
        {
            if (!this.present(h,u)) continue;
            ++total;
            if (u.Mount!="" && u.Mount in M.Mounts)
            {
                ++mounted;
                if (S.Flight.isFlyingMount(u.Mount)) ++wings;
            }
            if (u.Champion) ++elite;
        }
    }
    else foreach (t in p.getTroops())
    {
        ++total;
        local id="";
        if ("FH_Profile" in t) id=t.FH_Profile.Mount;
        else if ("Script" in t)
        {
            local info=M.Enemies.getMountedMeta(t.Script);
            if (info!=null) id=info.Mount;
        }
        if (id!="" && id in M.Mounts)
        {
            ++mounted;
            if (S.Flight.isFlyingMount(id)) ++wings;
        }
        if (M.Enemies.isTroopChampion(t)) ++elite;
    }
    return { Total=total, Mounted=mounted, Flight=wings, Champions=elite };
};
F.payTrick <- function( p, key )
{
    if (this.trickBlock(p,key)!="") return false;
    local c=this.D.Court, def=this.Tricks[key], h=this.of(p);
    local r={ UID=this.next("scheme"), Target=p.getID(), Name=p.getName(), Owner=p.getFaction(), Kind=key, Price=def[1], Day=this.D.Day,
        Until=this.D.Day+(key=="scout"?3:5), Used=false, Refunded=false, Seed=::Math.rand(1,999999), Applied={}, Hold="", Seen=0 };
    this.stamp(r,"Home",h);
    if (key=="scout")
    {
        r.Data <- this.inspectSquad(p);
        if (p.getFlags().has("FH_Group")) r.ScoutedGroup <- p.getFlags().get("FH_Group");
        c.Intel["p"+p.getID()] <- r;
    }
    else c.Ambush=r;
    c.Cooldown[key=="scout"?"Scout":"Ambush"] <- this.D.Day+def[2];
    ::World.Assets.addMoney(-r.Price);
    if (key=="scout" && this.on("OrcHub"))
    {
        local z=this.frontierState();
        if (!("Scout" in z)) z.Scout <- {};
        z.Scout["s"+r.Target] <- r.Until;
    }
    this.notice(def[0]+"已受理，目标为"+r.Name+"。有效至第 "+r.Until+" 天，花费 "+r.Price+" 克朗。",r.UID);
    return true;
};
F.validTrick <- function( r )
{
    local p=this.entity(r.Target);
    return p!=null && p.getFaction()==r.Owner && (r.Home=="" || this.stillOwned(r,"Home"));
};
F.returnTrick <- function()
{
    if (!this.signed() || !("Ambush" in this.D.Court)) return false;
    local r=this.D.Court.Ambush;
    if (r==null || r.Used || r.Refunded) return false;
    if (this.D.Day>=r.Until) { this.D.Court.Ambush=null;return false; }
    if (this.validTrick(r)) return false;
    r.Refunded=true;
    local n=r.Price*3/4;
    ::World.Assets.addMoney(n);
    this.notice(r.Name+"已被第三方击破，斥候退回 "+n+" 克朗。",r.UID);
    this.D.Court.Ambush=null;
    return true;
};
F.beginTrick <- function( props )
{
    if (!this.Enabled || !this.signed() || props==null || props.IsArenaMode) return false;
    local c=this.D.Court,r=c.Ambush;
    if (r==null || r.Used || r.Refunded || r.Until<=this.D.Day || !this.validTrick(r)) return false;
    local b=this.D.Encounter, match=false;
    if (b!=null && b.Temp) return false;
    if (b!=null && "FH_Encounter" in props && b.UID==props.FH_Encounter) match=b.Target==r.Target;
    if (this.Active!=null && this.Active.Hub==r.Home && r.Home!="") match=true;
    foreach (p in props.Parties) if (p!=null && !::MSU.isNull(p) && p.getID()==r.Target) match=true;
    if (!match) return false;
    props.FH_Ambush <- r.UID;
    r.Used=true;
    r.Hold=this.Active!=null?this.Active.UID:b!=null?b.UID:this.next("field");
    r.Seen=0;
    return true;
};
F.trickRoll <- function( r, stamp )
{
    local roll=r.Seed%100003;
    for (local i=0;i<stamp.len();++i) roll=(roll*131+stamp[i])%100003;
    return (roll*173+71)%100;
};
F.applyAmbush <- function( a )
{
    if (!this.Enabled || !this.signed() || !::Tactical.isActive() || a==null || ::MSU.isNull(a) || !a.isAlive() || a.isAlliedWithPlayer()) return false;
    local r=this.D.Court.Ambush, flags=a.getFlags(), p=::Tactical.State.getStrategicProperties();
    if (r==null || !r.Used || p==null || !("FH_Ambush" in p) || p.FH_Ambush!=r.UID || flags.has("FH_Ambushed")) return false;
    if (flags.has("FH_Summoned") || flags.has("PaleSummoned") || flags.has("FH_Contestant")) return false;
    if (a.getFaction()!=r.Owner && a.getFaction()!=::Const.Faction.Enemy && this.Active==null && this.D.Encounter==null) return false;
    local key=flags.get("FH_UnitUID");
    if (key==null) key=flags.get("FH_TaskUnit");
    if (key==null) key="r"+(++r.Seen);
    if (key in r.Applied) return false;
    local roll=this.trickRoll(r,key), boss=flags.has("FH_Boss") || flags.has("FH_PatrolBoss") || flags.has("PaleLegendaryChampion");
    local outcome={ Roll=roll, Poison=false, Penalty=0 };
    r.Applied[key] <- outcome;
    flags.set("FH_Ambushed",r.UID);
    if ((r.Kind=="both" || r.Kind=="toxin") && roll<30 && !boss && !S.isUndeadTarget(a) && !a.getCurrentProperties().IsImmuneToPoison)
    {
        local poison=::new("scripts/skills/effects/goblin_poison_effect");
        a.getSkills().add(poison);
        local effect=a.getSkills().getSkillByID("effects.goblin_poison");
        if (effect!=null) { effect.m.TurnsLeft=2; a.getSkills().update(); }
        outcome.Poison=true;
    }
    local st=M.getState(a);
    if ((r.Kind=="both" || r.Kind=="saddle") && st!=null && st.Riding && st.Record!=null)
    {
        local rec=st.Record, amount=boss?10:20;
        outcome.Penalty=amount;
        rec.Dur=::Math.min(rec.Dur,::Math.max(1,rec.DurMax*(100-amount)/100));
        if (rec.Armor in M.Armors)
            rec.ArmorVal=::Math.min(rec.ArmorVal,M.Armors[rec.Armor].Armor*(100-amount)/100);
    }
    return true;
};
F.Hooks.Update.push(function()
{
    if (F.Enabled && F.signed() && !::Tactical.isActive() && ::Time.getFrame()%25==0) F.returnTrick();
});
