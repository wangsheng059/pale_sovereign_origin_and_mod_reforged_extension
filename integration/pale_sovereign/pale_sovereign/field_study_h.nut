// Opt-in H artwork profiles. The gallery explicitly binds a profile to its actor.
// No changes to game data, loadouts, save values or the ordinary appearance hooks.
local S = ::PaleSovereign;
S.FieldStudyH <- {
    SocketBrush = ["military","military","military","military","orcs","goblins","beasts","military"],
    SocketScale = [1.26,1.30,1.16,1.16,1.15,1.08,1.18,1.00],
    Scale = 0.94
};
::include("pale_sovereign/field_study_h_slots");
local H = S.FieldStudyH;
H.slots <- function( _index )
{
    return this.Rows[_index].Slots;
};

H.apply <- function( _actor, _index, _zoom = 1.0, _useItems = false )
{
    local row = this.Rows[_index];
    local flip = !_actor.isAlliedWithPlayer(), sign = flip ? -1 : 1;
    local prefix = "h5_0" + (_index+1) + "_";
    local translateY = -126 * (_zoom-1.0);
    local visual = S.Mounts.Visuals;
    local white = ::createColor("#ffffff");
    local socketName = "bust_base_" + this.SocketBrush[_index];
    local ready = [];
    // Validate every brush before changing the first visible layer.
    foreach (id in row.Slots)
    {
        local item = _useItems && (id=="arms_icon" || id=="shield_icon");
        local name = prefix + id + (_useItems && _index<6 ? "_free" : "");
        if (item)
        {
            if (!_actor.hasSprite(id) || !_actor.getSprite(id).HasBrush)
                throw "Missing equipped brush for " + id;
            name = _actor.getSprite(id).getBrush().Name;
            if (name.find("h5_")==0) throw "Appearance not updated after equip " + id;
        }
        if (!::doesBrushExist(name)) throw "Missing H brush " + name;
        ready.push({Slot=id,Name=name,Item=item});
    }
    if (!::doesBrushExist(socketName)) throw "Missing game base " + socketName;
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
    _actor.setSpriteOffset("socket",::createVec(0,translateY+(_index==7?0:4)*_zoom));
    foreach (slot in ready)
    {
        local id=slot.Slot;
        local spr = _actor.hasSprite(id) ? _actor.getSprite(id) : _actor.addSprite(id);
        spr.setBrush(slot.Name);
        spr.setHorizontalFlipping(flip);
        spr.Color = white;
        spr.Saturation = 1.0;
        spr.Scale = this.Scale * _zoom;
        local x = row.X, y = row.Y;
        if (slot.Item)
        {
            local shield = id=="shield_icon";
            x = shield ? -3 : -5;
            y = [24,28,36,40,42,31][_index] + (shield?-3:0);
        }
        _actor.setSpriteOffset(id,::createVec(x*sign*_zoom,y*_zoom+translateY));
        spr.Visible = true;
    }
    // Record the scale actually installed on this rig. The normal mounted-dirty
    // handler would otherwise detect a scale change and restore the default mount.
    local state = visual.getVis(_actor);
    if (state != null && state.Active)
        state.AppliedBodyScale = visual.getBodyScale(_actor);
    _actor.setDirty(true);
};
