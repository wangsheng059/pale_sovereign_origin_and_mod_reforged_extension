// Loaded only with the opt-in J combat artwork. The stock wyvern injury brushes contain
// a second complete head. They cannot be used as decals on a differently registered body.
local S=::PaleSovereign, A=S.FieldJAll, M=S.Mounts, V=M.Visuals, F=S.Flight, FV=F.Visuals;
local place=A.apply, refresh=FV.applyActor;
local solos=["wild_wyvern","wild_wyvern_young","bp_flamewing_wyvern_boss"];
local mounts=["wyvern_young","wyvern_tamed","undead_wyvern_young","undead_wyvern","nether_bone_wyvern","bone_dragon"];
local function mounted(a)
{
    local st=M.getState(a);
    return st!=null && st.Riding && st.Record!=null?st.Record.Mount:"";
}
local function activeBrush(a,id)
{
    if(!a.hasSprite(id))return "";
    local sprite=a.getSprite(id);
    return sprite.Visible && sprite.HasBrush?sprite.getBrush().Name:"";
}
local function second(a)
{
    return a.getFlags().has("pale_flamewing_phase2");
}
local function setPose(a,air,targets)
{
    local vis=FV.getVis(a);
    if(vis==null || !vis.Active)return;
    // Replace the pre-registration animation targets. Otherwise the first render callback
    // rewrites the new seat with the previous body's offsets even at a constant altitude.
    if(targets!=null)vis.TargetOffsets=targets;
    if(!air && vis.Airborne && ::fabs(vis.LastBobY)>0.001)
    {
        foreach(id,offset in vis.TargetOffsets)
            if(a.hasSprite(id))a.setSpriteOffset(id,::createVec(offset.X,offset.Y));
    }
    vis.Anim=null;
    vis.Airborne=air;
    vis.WingInjured=F.hasWingInjury(a);
    vis.VisualState=air?(vis.WingInjured?"airborne_wing_injured":"airborne"):(vis.WingInjured?"wing_injured":"grounded");
    vis.LastBobY=0.0;
}

A.apply=function(a,key)
{
    place.call(this,a,key);
    local row=this.Rows[key],id=a.getID(),mid=mounted(a);
    local solo=mid=="" && solos.find(row.ID)!=null;
    if(!solo && mounts.find(mid)==null)
    {
        if("Wyvern" in this.Shape[id])delete this.Shape[id].Wyvern;
        return;
    }
    local phase=solo && second(a);
    if(phase)
    {
        local p=this.Beasts.bp_flamewing_wyvern_boss_p2;
        this.put(a,"body",p.Name+"_body",!a.isAlliedWithPlayer(),0,0,this.Scale,row.Kind=="raised");
        this.rim(a,p.Socket,-1);
    }
    if(!solo && "JuvenileTack" in FV)FV.JuvenileTack.study(a);
    local targets={};
    foreach(group in [V.RiderBodyLayers,V.AllMountSpriteIDs,V.ArmsLayers,V.ShieldLayers])
        foreach(slot in group)
        {
            if(activeBrush(a,slot)=="")continue;
            local d=a.getSpriteOffset(slot);
            if(d!=null)targets[slot] <- {X=d.X,Y=d.Y};
        }
    local air=F.isAirborne(a);
    setPose(a,air,targets);
    this.Shape[id].Wyvern <- {Key=key,Mount=mid,Phase=phase,Ally=a.isAlliedWithPlayer(),
        Body=activeBrush(a,"body"),Head=activeBrush(a,"head"),Front=activeBrush(a,"pale_mount_front"),Air=air};
};

FV.applyActor=function(a,animate=false,dirty=true)
{
    if(a==null || !(a.getID() in A.Fixed) || !a.isAlive() || a.isDying() ||
        !(a.getID() in A.Shape) || !("Wyvern" in A.Shape[a.getID()]))
        return refresh.call(this,a,animate,dirty);
    local id=a.getID(),w=A.Shape[id].Wyvern;
    if(mounted(a)!=w.Mount)
    {
        // Release the opt-in binding if this actor lost or changed its mount.
        local v=V.getVis(a);
        if(v!=null && "StudyJ" in v)delete v.StudyJ;
        delete A.Fixed[id];
        delete A.Shape[id];
        return refresh.call(this,a,animate,dirty);
    }
    if(w.Ally!=a.isAlliedWithPlayer() || w.Phase!=second(a) || w.Body!=activeBrush(a,"body") ||
        w.Head!=activeBrush(a,"head") || w.Front!=activeBrush(a,"pale_mount_front"))
    {
        A.apply(a,w.Key);
        return true;
    }
    local changed=false;
    foreach(slot in ["injury","injury_body","pale_mount_injury","pale_mount_tack"])
    {
        local name=activeBrush(a,slot);
        if(name=="" || name.find("ja_")==0 || name.find("j7_")==0)continue;
        a.getSprite(slot).Visible=false;
        changed=true;
    }
    local air=F.isAirborne(a);
    if(w.Air!=air)
    {
        setPose(a,air,null);
        w.Air=air;
        changed=true;
    }
    if(w.Mount!="" && "JuvenileTack" in FV && FV.JuvenileTack.study(a))
    {
        // A repaired piece may become visible well after initial registration.
        local vis=FV.getVis(a);
        if(vis!=null && "pale_mount_front" in vis.TargetOffsets)
            foreach(id in ["pale_mount_armor_back","pale_mount_armor_front"])
                if(activeBrush(a,id)!="")vis.TargetOffsets[id] <- clone vis.TargetOffsets.pale_mount_front;
        changed=true;
    }
    if(changed && dirty)a.setDirty(true);
    return true;
};
