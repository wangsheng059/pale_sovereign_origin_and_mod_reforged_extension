// Only the new creature classes use these right-facing layers. Keep the
// engine's sockets, corpse mechanics, blood, loot and faction state intact.
local S=::PaleSovereign, F=S.FH, M=S.Mounts;
F.AnimalSkins <- {
    wild_tundra_mammoth=["wild_tundra_mammoth","wild_undead_mammoth",true,false],
    barbarian_tundra_mammoth=["barbarian_tundra_mammoth","barbarian_undead_mammoth",true,false],
    wild_rock_unhold=["granite_unhold","granite_unhold_undead",false,false],
    orc_rock_unhold=["granite_unhold","granite_unhold_undead",false,true],
    orc_bog_unhold=["mire_unhold","mire_unhold_undead",false,true]
};
F.frontierRaised <- function(a)
{
    local id=a.ClassName, f=a.getFlags();
    return f.has("bgp_necro_minion") || f.get("FH_Raised")==true || id.find("bgp_undead_")==0 || id.find("bgp_pet_")==0;
};
F.frontPart <- function(a,id,brush,flip,show=true)
{
    if (!a.hasSprite(id)) return null;
    local layer=a.getSprite(id);
    if (brush==null || brush=="") {layer.Visible=false;return layer;}
    if (!layer.HasBrush || layer.getBrush().Name!=brush) layer.setBrush(brush);
    layer.setHorizontalFlipping(flip);
    layer.Color=::createColor("#ffffff");
    layer.Saturation=1.0;
    layer.Visible=show;
    return layer;
};
F.paintBeast <- function(a,crackOverride=null)
{
    if (a==null || ::MSU.isNull(a) || !a.hasSprite("head") || !a.hasSprite("body")) return false;
    local f=a.getFlags(), species=f.get("FH_Species");
    if (typeof species!="string" || !(species in this.AnimalSkins)) return false;
    local line=this.AnimalSkins[species], mammoth=line[2], raised=this.frontierRaised(a);
    local part=::Const.BodyPart.Body, armor=a.getArmor(part), capacity=a.getArmorMax(part);
    local chained=line[3] && armor>0, close=armor*2<=capacity;
    local skin=line[raised?1:0], key="fh_unit_"+skin+(chained?"_bound":"");
    local flip=!a.isAlliedWithPlayer(), hurt=a.getHitpointsPct()<=0.5;
    local split=line[0]=="granite_unhold" && (armor<=0 || a.getArmor(::Const.BodyPart.Head)<=0 ||
        (crackOverride==null?a.getSkills().hasSkill("effects.fh_rock_fracture"):crackOverride));
    // The head and body are a matched pair. The native death handler derives
    // its decal names from these two brushes, including decapitation.
    foreach (id,tag in {body="",head="_head",injury="_injured"})
    {
        local layer=this.frontPart(a,id,key+tag,flip,id!="injury" || hurt);
        if (layer!=null) layer.Scale=1.0;
    }
    local chains=chained?"fh_unit_"+line[0]+(close?"_worn":"_chains"):"";
    local coat=this.frontPart(a,"armor",chains,flip);
    if (coat!=null) coat.Scale=1.0;
    local mark=split?"fh_unit_granite_unhold_fractured"+(chained?(close?"_worn":"_chains"):""):"";
    if (mammoth && hurt) mark=key+"_injured_face";
    local shell=this.frontPart(a,"helmet",mark,flip);
    if (shell!=null) shell.Scale=1.0;
    if (a.hasSprite("socket"))
    {
        local socket=a.getSprite("socket");
        if (!raised && !a.isAlliedWithPlayer())
        {
            local baseName=species=="barbarian_tundra_mammoth"?"bust_base_wildmen_01":line[3]?"bust_base_orcs":"bust_base_beasts";
            if (!socket.HasBrush || socket.getBrush().Name!=baseName) socket.setBrush(baseName);
        }
        socket.Scale=mammoth?1.32:1.10;
        a.setSpriteOffset("socket",::createVec(0,mammoth?4:1));
    }
    a.setDirty(true);
    return true;
};
foreach (name,_ in F.AnimalSkins)
{
    S.Mod.hook("scripts/entity/tactical/enemies/"+name,function(q)
    {
        q.onFactionChanged = @(__original) function()
        {
            local r=__original();F.paintBeast(this);return r;
        }
        q.onAppearanceChanged = @(__original) function(_appearance,_setDirty=true)
        {
            local r=__original(_appearance,_setDirty);F.paintBeast(this);return r;
        }
        q.onUpdateInjuryLayer = @(__original) function()
        {
            local r=__original();F.paintBeast(this);return r;
        }
        q.onDeath = @(__original) function(_killer,_skill,_tile,_fatalityType)
        {
            local title=this.getName();
            F.paintBeast(this);
            local r=__original(_killer,_skill,_tile,_fatalityType);
            if (_tile!=null && _tile.Properties.has("Corpse") && _tile.Properties.Corpse!=null)
                _tile.Properties.Corpse.CorpseName=title;
            return r;
        }
    });
}
