// The stock solo wyvern and its injury pose both contain the complete figure.
// Register them together under the overhead bar and above the pedestal at rest.
local F=::PaleSovereign.Flight,FV=F.Visuals;
local previous=FV.applyActor;
local profiles=[
    {Prefix="bust_wild_wyvern_young",Scale=1.0,Rest=9,Air=34},
    {Prefix="bust_wild_wyvern",Scale=0.94,Rest=10,Air=21},
    {Prefix="bust_bp_flamewing_wyvern_boss",Scale=0.94,Rest=12,Air=18}
];

FV.applyActor=function(a,animate=false,dirty=true)
{
    local result=previous.call(this,a,animate,dirty);
    if(!result || a==null)return result;
    local vis=this.getVis(a);
    if(vis==null || !vis.Active || !vis.IsSolo || !a.hasSprite("body"))return result;
    local body=a.getSprite("body");
    if(!body.HasBrush)return result;
    local name=body.getBrush().Name,profile=null;
    foreach(p in profiles)
        if(name.find(p.Prefix)==0){profile=p;break}
    if(profile==null)return result;

    // Leave all rider, mount, socket and UI offsets alone. Animation interpolates
    // to the adjusted targets using the normal per-actor flight state.
    local lift=vis.Airborne?profile.Air:profile.Rest;
    foreach(id in ["body","injury","body_blood"])
    {
        if(!(id in vis.SavedSoloOffsets) || !(id in vis.TargetOffsets) || !a.hasSprite(id))continue;
        local sp=a.getSprite(id),target=vis.TargetOffsets[id];
        sp.Scale=profile.Scale;
        target.Y=vis.SavedSoloOffsets[id].Y+lift;
        if(id=="injury")
        {
            sp.Saturation=body.Saturation;
            sp.Color=body.Color;
            if(sp.isFlippedHorizontally()!=body.isFlippedHorizontally())
                sp.setHorizontalFlipping(body.isFlippedHorizontally());
        }
        if(vis.Anim==null)a.setSpriteOffset(id,::createVec(target.X,target.Y));
    }
    if(!vis.Airborne)a.setAlwaysApplySpriteOffset(true);
    if(dirty)a.setDirty(true);
    return result;
};
