// The original U8-length string map remains the only captive serialization stream.
local H=::HumanSlaveCapture;
H.front <- function()
{
    if (!("PaleSovereign" in ::getroottable()) || !("FH" in ::PaleSovereign)) return null;
    local f=::PaleSovereign.FH;
    return "Enabled" in f && f.Enabled && f.D!=null && "frontierState" in f?f:null;
};
H.isPale <- function()
{
    return "PaleSovereign" in ::getroottable() && ::PaleSovereign.isActive();
};
H.isPlayerAvatar <- function(bro)
{
    return bro!=null && (this.safeHasSkill(bro,"trait.player") || this.safeHasSkill(bro,"trait.player_character")
        || bro.getFlags().has("IsPlayerCharacter") || this.isPale() && ::PaleSovereign.isChief(bro));
};
H.isHumanCandidate <- function(bro,allowUndead=false)
{
    if (bro==null || ::MSU.isNull(bro) || !bro.isAlive() || this.isPlayerAvatar(bro)) return false;
    local f=bro.getFlags(), bg=this.getBrotherSkillID(bro);
    if (f.has("PaleSoulbound") || f.has("goblin") || f.has("PaleGoblin") || f.has("FH_Goblin") || f.has("greenskin") ||
        bg.find("goblin")!=null || bg.find("orc_")!=null || f.has("FH_DuelMirror")) return false;
    if (f.has("PalePermanentUndead")) return allowUndead && this.isPale();
    if (f.has("undead") || f.has("bgp_necro_minion") || f.has("PaleRaised")) return false;
    try { if (bro.getCurrentProperties().IsUndead) return false; } catch(e) {}
    return true;
};
H.getLivingHumanCandidates <- function(conscience=false)
{
    local ret=[];
    foreach (a in this.getAliveBrothers())
    {
        if (!this.isHumanCandidate(a)) continue;
        local bg=this.getBrotherSkillID(a);
        if (conscience && (bg.find("cultist")!=null || bg.find("davkul")!=null || bg.find("necromancer")!=null ||
            this.safeHasSkill(a,"trait.evil") || this.safeHasSkill(a,"trait.bloodthirsty") || this.safeHasSkill(a,"trait.mad") ||
            this.safeHasSkill(a,"trait.cultist") || this.safeHasSkill(a,"trait.cannibal") || this.safeHasSkill(a,"trait.hsc_flesh_tearer"))) continue;
        ret.push(a);
    }
    return ret;
};
H.prisonerMeta <- function(item)
{
    if (item==null || ::MSU.isNull(item)) return {};
    local d=item.m.HSC_Brushes;
    return typeof d=="table"?d:{};
};
H.captiveField <- function(item,key,otherwise="")
{
    local d=this.prisonerMeta(item), tag="__"+key;
    return tag in d?d[tag]:otherwise;
};
H.recordOrigin <- function(a)
{
    if (a==null || ::MSU.isNull(a)) return;
    local flags=a.getFlags(), t=null, p=null, troop=null, src=0, role="", cid="", faction="", tribe="", f=this.front(), world=null;
    try {t=a.getWorldTroop();} catch(e) {}
    if (t!=null)
    {
        if ("Party" in t && t.Party!=null && typeof t.Party!="integer" && !::MSU.isNull(t.Party)) p=t.Party;
        if ("FH_Profile" in t) troop=t.FH_Profile;
        if ("FH_QuestID" in t) cid=t.FH_QuestID;
        if ("FH_FrontContract" in t) cid=t.FH_FrontContract;
    }
    if (p!=null)
    {
        src=p.getFaction();
        if (p.getFlags().has("FH_Tribe")) tribe=p.getFlags().get("FH_Tribe");
        if (cid=="" && p.getFlags().has("FH_Group")) cid=p.getFlags().get("FH_Group");
        flags.set("HSC_FromParty",p.getID());
    }
    if (troop!=null)
    {
        if ("Origin" in troop) src=troop.Origin;
        if ("Role" in troop) role=troop.Role;
    }
    if (flags.has("FH_Mother")) src=flags.get("FH_Mother");
    if (flags.has("FH_Tribe")) tribe=flags.get("FH_Tribe");
    if (flags.has("FH_OriginRole")) role=flags.get("FH_OriginRole");
    if (flags.has("FH_OriginUID")) flags.set("HSC_OriginUID",flags.get("FH_OriginUID").tostring());
    if (src==0 && !flags.has("HSC_Mother") && a.getFaction()>2 && a.getFaction()!=::Const.Faction.Enemy && a.getFaction()!=::Const.Faction.PlayerAnimals)
        src=a.getFaction();
    if (src!=null && typeof src=="integer" && src>0 && src!=::Const.Faction.Enemy)
        try {world=::World.FactionManager.getFaction(src);} catch(e) {}
    if (world!=null && !::MSU.isNull(world))
    {
        local type=world.getType(), T=::Const.FactionType;
        if (type==T.NobleHouse) faction="north";
        else if (type==T.OrientalCityState) faction="south";
        else if (type==T.Barbarians) faction="barbarian";
        else if (type==T.Bandits) faction="bandit";
        else if (type==T.OrientalBandits) faction="nomad";
        if (f!=null && f.getHub("holy")!=null && f.getHub("holy").Original==src) faction="holy";
        flags.set("HSC_Mother",src);
    }
    local key=a.ClassName;
    if (faction=="" && (key.find("barbarian_")==0 || key.find("rr_barbarian_")==0 || key=="wildman_skald")) faction="barbarian";
    if (key.find("pale_crusader_")==0) faction="holy";
    if (faction=="" && (key.find("noble_")==0 || key=="knight" || key=="sergeant")) faction="north";
    if (faction=="" && (key=="engineer" || key=="conscript" || key=="officer" || key=="gunner")) faction="south";
    if (faction!="") flags.set("HSC_FromFaction",faction);
    if (tribe!="") flags.set("HSC_FromTribe",tribe);
    if (cid!="") flags.set("HSC_FromTask",cid.tostring());
    if (role!="") flags.set("HSC_FromRole",role);
    if (!flags.has("HSC_OriginUID"))
    {
        local n=::World.Flags.getAsInt("HSC.FrontSerial")+1;
        ::World.Flags.set("HSC.FrontSerial",n);flags.set("HSC_OriginUID","hsc."+n);
    }
};
H.captureOrigin <- function(a,entry)
{
    this.recordOrigin(a);
    if (typeof entry.Brushes!="table") entry.Brushes={};
    local f=a.getFlags(), data=entry.Brushes;
    data.__origin_script <- a.ClassName;
    data.__origin_role <- f.has("HSC_FromRole")?f.get("HSC_FromRole"):a.ClassName;
    data.__origin_faction <- f.has("HSC_FromFaction")?f.get("HSC_FromFaction"):"unknown";
    data.__origin_uid <- f.get("HSC_OriginUID").tostring();
    data.__captured_day <- this.getDayCount().tostring();
    foreach (k,name in {__origin_party="HSC_FromParty",__origin_tribe="HSC_FromTribe",__origin_house="HSC_Mother",
        __origin_task="HSC_FromTask",__wound_cause="HSC_InjurySource"}) if (f.has(name)) data[k] <- f.get(name).tostring();
};
H.restoreOrigin <- function(actor,entry)
{
    if (!("Brushes" in entry) || typeof entry.Brushes!="table") return;
    foreach (k,v in entry.Brushes) if (k.find("__")==0 && typeof v=="string") actor.getFlags().set("HSC"+k,v);
};
H.frontPrisoner <- function(uid)
{
    if (uid==null || uid=="") return null;
    foreach (item in this.getStashCaptives()) if (this.captiveField(item,"origin_uid")==uid) return item;
    return null;
};
H.consumeExact <- function(items)
{
    local stash=::World.Assets.getStash(), seen=[];
    if (stash==null || !items.len()) return false;
    foreach (it in items)
    {
        if (it==null || ::MSU.isNull(it) || it.m.HSC_Used || it.getID()!="misc.hsc_captive" || seen.find(it)!=null || stash.getItems().find(it)==null) return false;
        seen.push(it);
    }
    foreach (item in seen) {item.m.HSC_Used=true;stash.remove(item);}
    return true;
};
H.recordHurt <- function(actor,attacker,sk,hit)
{
    if (actor==null || ::MSU.isNull(actor) || hit==null || !("BodyPart" in hit) || hit.BodyPart!=::Const.BodyPart.Head) return;
    local key=sk==null || ::MSU.isNull(sk)?"":sk.getID(), from=attacker==null || ::MSU.isNull(attacker)?"":attacker.ClassName;
    local element=("FHElem" in hit || "Elem_Hit" in hit || "FH_Element" in hit || "HSC_Element" in hit || key.find("elem_")!=null);
    local reason=from.find("cultist")!=null || key.find("davkul")!=null?"davkul":
        from.find("necromancer")!=null || key.find("necro")!=null || key.find("pale_soul")!=null?"necro":element?"elemental":"mundane";
    actor.getFlags().set("HSC_InjurySource",reason);
};
