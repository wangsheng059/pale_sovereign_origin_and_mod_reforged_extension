// Opt-in J artwork profiles. The gallery explicitly binds a profile to its actor.
// No changes to game data, loadouts or save values.
local S = ::PaleSovereign;
S.FieldStudyJ <- {
    SocketBrush = ["military","military","military","military","orcs","goblins","beasts","military"],
    SocketScale = [1.26,1.30,1.16,1.16,1.15,1.08,1.18,1.00],
    // Preserve the original pedestal size and expose its front rim below each bust.
    SocketY = [-6,-6,-1,4,-2,4,-1,-2],
    Scale = 0.94
};
::include("pale_sovereign/field_study_j_slots");
local H = S.FieldStudyJ;
H.slots <- function( _index )
{
    return this.Rows[_index].Slots;
};

H.release <- function( _actor )
{
    local v = S.Mounts.Visuals.getVis(_actor);
    if (v != null && "StudyJ" in v) delete v.StudyJ;
    local key=_actor.getID();
    if(key in this.Rigs)
    {
        foreach (id,snap in this.Rigs[key].Original)
            if (_actor.hasSprite(id)) S.Mounts.Visuals.restoreSpriteSnap(_actor,_actor.getSprite(id),snap);
        delete this.Rigs[key];
    }
};

H.apply <- function( _actor, _index, _zoom = 1.0, _useItems = false, _cameraX = 0, _cameraY = 0, _control = false )
{
    local row = this.Rows[_index];
    local flip = !_actor.isAlliedWithPlayer(), sign = flip ? -1 : 1;
    local prefix = "j7_0" + (_index+1) + "_";
    local visual = S.Mounts.Visuals;
    local white = ::createColor("#ffffff");
    local socketName = "bust_base_" + this.SocketBrush[_index];
    local ready = [];
    // Validate every brush before changing the first visible layer.
    foreach (id in row.Slots)
    {
        local item = _useItems && (id=="arms_icon" || id=="shield_icon");
        local name = prefix + id + (_useItems && _index<6 ? "_free" : (_control && _index<=6 ? "_control" : ""));
        if (item)
        {
            if (!_actor.hasSprite(id) || !_actor.getSprite(id).HasBrush)
                throw "Missing equipped brush for " + id;
            name = _actor.getSprite(id).getBrush().Name;
            if (name.find("j7_")==0) throw "Appearance not updated after equip " + id;
        }
        if (!::doesBrushExist(name)) throw "Missing J brush " + name;
        ready.push({Slot=id,Name=name,Item=item});
    }
    if (!::doesBrushExist(socketName)) throw "Missing game base " + socketName;
    local state = visual.getVis(_actor);
    if (state != null && state.Active)
        state.StudyJ <- true;
    foreach (group in [visual.RiderBodyLayers,visual.AllMountSpriteIDs,visual.ArmsLayers,visual.ShieldLayers,
        ["background","pale_fly_shadow","pale_fly_canvas","pale_mount_canvas","body_detail","rf_helmet_adornment","head_detail"]])
    {
        foreach (id in group)
            if (_actor.hasSprite(id)) _actor.getSprite(id).Visible = false;
    }
    local socket = _actor.getSprite("socket");
    socket.setBrush(socketName);
    socket.Scale = this.SocketScale[_index] * _zoom;
    socket.Color = white;
    socket.Saturation = 1.0;
    socket.Visible = true;
    _actor.setSpriteOffset("socket",::createVec(_cameraX,_cameraY+this.SocketY[_index]*_zoom));
    // The marshal's skull is a separate engine sprite on the front of the socket.
    if (_index==7 && _actor.hasSprite("miniboss"))
    {
        _actor.getSprite("miniboss").Scale = socket.Scale;
        _actor.setSpriteOffset("miniboss",_actor.getSpriteOffset("socket"));
    }
    foreach (slot in ready)
    {
        local id=slot.Slot;
        local spr = _actor.hasSprite(id) ? _actor.getSprite(id) : _actor.addSprite(id);
        spr.setBrush(slot.Name);
        spr.setHorizontalFlipping(flip);
        spr.Color = white;
        spr.Saturation = 1.0;
        spr.Scale = this.Scale * _zoom;
        local x = _control ? row.OldX : row.X;
        local y = _control ? row.OldY : row.Y;
        if (slot.Item)
        {
            local shield = id=="shield_icon";
            x = shield ? -3 : -5;
            y = [24,28,36,40,42,31][_index] + (shield?-3:0);
        }
        _actor.setSpriteOffset(id,::createVec(x*sign*_zoom+_cameraX,y*_zoom+_cameraY));
        spr.Visible = true;
    }
    // Record the scale actually installed on this rig. The normal mounted-dirty
    // handler would otherwise detect a scale change and restore the default mount.
    if (state != null && state.Active)
        state.AppliedBodyScale = visual.getBodyScale(_actor);
    _actor.setDirty(true);
};

// Late spawn callbacks may otherwise re-install the ordinary mount between frames.
// The gallery alone opts into these bindings, and releases them before any re-equip.
local MV = S.Mounts.Visuals, FV = S.Flight.Visuals;
local originalGround = MV.applyMounted;
local originalFlight = FV.applyActor;
MV.applyMounted = function( _actor, _state, _setDirty = true )
{
    local v = MV.getVis(_actor);
    if (v != null && "StudyJ" in v && _state != null && _state.Riding) return true;
    return originalGround.call(this,_actor,_state,_setDirty);
};
FV.applyActor = function( _actor, _animate = false, _setDirty = true )
{
    local v = MV.getVis(_actor);
    if (v != null && "StudyJ" in v) return true;
    return originalFlight.call(this,_actor,_animate,_setDirty);
};

// Bind the actor's own skin, installed gear and stance to a clean rider-free mount.
// Offsets are always derived from one unmodified client pose, including flight and species offsets.
H.Rigs <- {};
H.Seats <- {
    knight_warhorse = {Index=1,X=-19,Y=25},
    royal_gryphon = {Index=3,X=-19,Y=53},
    wyvern_tamed = {Index=4,X=-19,Y=43}
};
H.rider <- function(a, zoom = 1.0, ox = 0, oy = 0, useJ = false)
{
    local key=a.getID(), state=S.Mounts.getState(a), v=MV.getVis(a);
    local riding=state!=null && state.Riding && state.Record!=null;
    local mid=riding ? state.Record.Mount : "";
    if(useJ && (!(mid in this.Seats) || !riding || v==null || !v.Active))
        throw "Missing equipped J mount for "+key+" / "+mid;
    if (!(key in this.Rigs))
    {
        local original={}, mountIDs={};
        foreach (id in MV.AllMountSpriteIDs) mountIDs[id] <- true;
        foreach (id in ["pale_fly_shadow","pale_fly_canvas","pale_mount_canvas"]) mountIDs[id] <- true;
        foreach (group in [MV.RiderBodyLayers,MV.ArmsLayers,MV.ShieldLayers,MV.AllMountSpriteIDs,
            ["socket","background","miniboss","pale_fly_shadow","pale_fly_canvas","pale_mount_canvas"]])
        {
            foreach(id in group)
            {
                if(id in original || !a.hasSprite(id)) continue;
                local snap=MV.snapshotSprite(a,id);
                if(snap==null) continue;
                if(snap.Offset==null) snap.Offset={X=0,Y=0};
                original[id] <- snap;
            }
        }
        local delta=v!=null && v.Active ? v.RiderDelta : null;
        this.Rigs[key] <- { Original=original, MountIDs=mountIDs, Mount=mid,
            RX=delta!=null ? delta.X : 0, RY=delta!=null ? delta.Y : 0 };
    }
    local rig=this.Rigs[key];
    if(rig.Mount!=mid)throw "Mounted actor changed between poses";
    if (v!=null && v.Active) v.StudyJ <- true;
    local flip=!a.isAlliedWithPlayer(), sign=flip ? -1 : 1;
    local spec=useJ?this.Seats[mid]:null, index=spec!=null?spec.Index:-1;
    local dx=useJ ? spec.X*sign-rig.RX : 0;
    local dy=useJ ? spec.Y-rig.RY : 0;
    local visible=0, bodyX=0.0, bodyY=0.0;
    foreach(id,snap in rig.Original)
    {
        local spr=a.getSprite(id), socket=id=="socket" || id=="background" || id=="miniboss";
        local mount=id in rig.MountIDs;
        if(useJ && mount)
        {
            spr.Visible=false;
            continue;
        }
        if(snap.Brush=="" || !snap.Visible)continue;
        local ratio=socket ? 1.0 : this.Scale;
        local x=(snap.Offset.X+(mount || socket ? 0 : dx))*ratio;
        local y=(snap.Offset.Y+(mount || socket ? 0 : dy))*ratio;
        local scale=snap.Scale*ratio;
        if(useJ && socket)
        {
            if(id=="background"){ spr.Visible=false; continue; }
            x=0;
            y=this.SocketY[index];
            scale=this.SocketScale[index];
        }
        spr.Scale=scale*zoom;
        a.setSpriteOffset(id,::createVec(x*zoom+ox,y*zoom+oy));
        if(id=="body"){bodyX=x;bodyY=y;}
        ++visible;
    }
    if(useJ)
    {
        local row=this.Rows[index], white=::createColor("#ffffff");
        foreach (part in ["back","saddle","front"])
        {
            local id="pale_mount_"+part;
            local name="j7_0"+(index+1)+"_seat_"+part;
            if (!a.hasSprite(id) || !::doesBrushExist(name)) throw "Rider-free mount layer missing "+name;
            local spr=a.getSprite(id);
            spr.setBrush(name);
            spr.setHorizontalFlipping(flip);
            spr.Color=white;
            spr.Saturation=1.0;
            spr.Alpha=255;
            spr.Scale=this.Scale*zoom;
            spr.Visible=true;
            a.setSpriteOffset(id,::createVec(row.X*sign*zoom+ox,row.Y*zoom+oy));
            ++visible;
        }
    }
    if (v!=null && v.Active) v.AppliedBodyScale=MV.getBodyScale(a);
    a.setDirty(true);
    return {X=bodyX,Y=bodyY,DX=dx,DY=dy,Profile=index,Count=visible};
};
