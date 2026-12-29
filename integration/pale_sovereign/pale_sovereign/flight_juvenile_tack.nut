// The original wyvern sheets repeat the complete folded foreground as tack and the
// unhurt variant-0 foreground as injury. They are not injury or equipment overlays.
// The actual wing wounds live on the body brushes ending in _wingdmg.
local S=::PaleSovereign, M=S.Mounts, F=S.Flight, V=M.Visuals, FV=F.Visuals;
local T={
    Young={wyvern_young=true,undead_wyvern_young=true},
    Species={wyvern_young=true,undead_wyvern_young=true,wyvern_tamed=true,
        undead_wyvern=true,nether_bone_wyvern=true,bone_dragon=true},
    Native={
        wyvern_hide_saddle="wyvern_tamed",
        crude_wyvern_barding="wyvern_tamed",
        bone_wyvern_barding="undead_wyvern",
        nether_wyvern_barding="nether_bone_wyvern"
    }
};
FV.JuvenileTack <- T;

local function creature(st)
{
    if (st==null || !st.Riding || st.Record==null || !(st.Record.Mount in T.Species)) return null;
    return st.Record;
}

// If the original helmet and wings match their intended species, leave them untouched.
T.fitted <- function(rec)
{
    return rec!=null && rec.Mount in this.Species && rec.Armor in this.Native
        && this.Native[rec.Armor]!=rec.Mount && M.checkArmor(rec.Mount,rec.Armor)==null;
};
T.brushes <- function(rec,damaged,stance)
{
    local variant=("ArmorVariant" in rec && typeof rec.ArmorVariant=="integer"
        && rec.ArmorVariant>=0 && rec.ArmorVariant<=3)?rec.ArmorVariant:0;
    local stem="wt_"+rec.Mount+"_"+rec.Armor+"_";
    local suffix="_v"+variant+(damaged?"_damaged":"")+"_"+stance;
    local rear=stem+"back"+suffix, near=stem+"front"+suffix;
    // Never fall back to an adult head if the optional equipment atlas is incomplete.
    return {Back=::doesBrushExist(rear)?rear:null,Front=::doesBrushExist(near)?near:null};
};
local function dropCopies(a,rec)
{
    if(a instanceof ::WeakTableRef) a=a.get();
    if (a==null || ::MSU.isNull(a)) return;
    foreach(id,prefix in {pale_mount_tack="pale_tack_",pale_mount_injury="pale_mount_inj_"})
    {
        if(!a.hasSprite(id))continue;
        local sp=a.getSprite(id);
        if (!sp.Visible || !sp.HasBrush)continue;
        local name=sp.getBrush().Name,stem=prefix+rec.Mount;
        if(name==stem || name==stem+"_air" || name==stem+"_v1" || name==stem+"_v2" || name==stem+"_v3")
            sp.Visible=false;
    }
}

// Supply a call-local resolver. The shared visual tables and all mount records remain
// unchanged, including when the flying path calls the grounded renderer recursively.
local ground=V.applyMounted, flight=FV.applyActor;
V.applyMounted=function(actor,st,dirty=true)
{
    local rec=creature(st);
    if (rec==null) return ground.call(this,actor,st,dirty);
    local scope=this;
    if(T.fitted(rec))
    {
        scope={resolveArmorBrushes=function(armor,damaged,family="")
        {
            return T.brushes(rec,damaged,"folded");
        }};
        scope.setdelegate(this);
    }
    local ok=ground.call(scope,actor,st,dirty);
    if(ok) dropCopies(actor,rec);
    return ok;
};
FV.applyActor=function(actor,animate=false,dirty=true)
{
    local rec=creature(M.getState(actor));
    if (rec==null) return flight.call(this,actor,animate,dirty);
    local scope=this;
    if(T.fitted(rec))
    {
        scope={resolveFlyingArmorBrushes=function(armor,variant,damaged,family,air)
        {
            return T.brushes(rec,damaged,air?"spread":"folded");
        }};
        scope.setdelegate(this);
    }
    local ok=flight.call(scope,actor,animate,dirty);
    if(ok) dropCopies(actor,rec);
    return ok;
};

// The fixed study rig has its own silhouette and scale. Do not reuse its art in the
// native refresh path. Follow the actual sprite flip, pose, offsets and tint.
T.study <- function(a)
{
    local rec=creature(M.getState(a));
    if (rec==null || !(rec.Mount in this.Young) || !a.hasSprite("pale_mount_front")) return false;
    local host=a.getSprite("pale_mount_front");
    if (!host.HasBrush || host.getBrush().Name.find("ja_")!=0) return false;
    local active=rec.ArmorVal>0 && this.fitted(rec);
    local names=active?this.brushes(rec,rec.ArmorVal*2<=M.Armors[rec.Armor].Armor,"study"):{Back=null,Front=null};
    local off=a.getSpriteOffset("pale_mount_front"), changed=false;
    foreach(id,name in {pale_mount_armor_back=names.Back,pale_mount_armor_front=names.Front})
    {
        if (!a.hasSprite(id)) continue;
        local sp=a.getSprite(id);
        if(sp.Visible!=(name!=null)) { sp.Visible=name!=null; changed=true; }
        if(name==null)continue;
        if(FV.setBrushIfChanged(sp,name))changed=true;
        local prior=a.getSpriteOffset(id);
        if(!changed && sp.isFlippedHorizontally()==host.isFlippedHorizontally() && sp.Scale==host.Scale &&
            prior!=null && off!=null && prior.X==off.X && prior.Y==off.Y)continue;
        changed=true;
        sp.setHorizontalFlipping(host.isFlippedHorizontally());
        sp.Scale=host.Scale;
        sp.Color=host.Color;
        sp.Saturation=host.Saturation;
        sp.Alpha=host.Alpha;
        a.setSpriteOffset(id,off==null?::createVec(0,0):off);
    }
    return changed;
};
