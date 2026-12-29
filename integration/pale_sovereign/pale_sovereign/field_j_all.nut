// Explicit tactical art candidate. The encounter harness supplies an exact role key.
// Do not alter the recruit, inventory, mount record, progression or combat properties.
local S=::PaleSovereign, M=S.Mounts, MV=M.Visuals, F=S.Flight, FV=F.Visuals;
if (!("FieldStudyJ" in S)) ::include("pale_sovereign/field_study_j");
local J=S.FieldStudyJ;
S.FieldJAll <- { Fixed={}, Shape={}, Scale=0.94 };
::include("pale_sovereign/field_j_all_slots");
local A=S.FieldJAll;
local refresh=FV.applyActor;
FV.applyActor=function(a,animate=false,dirty=true)
{
    if(a!=null && a.getID() in A.Fixed && a.isAlive() && !a.isDying()) return true;
    return refresh.call(this,a,animate,dirty);
};
A.put <- function(a,id,name,flip,x,y,k,dead=false)
{
    if (!::doesBrushExist(name)) throw "Missing unit brush "+name;
    local sp=a.hasSprite(id)?a.getSprite(id):a.addSprite(id);
    sp.setBrush(name);
    sp.setHorizontalFlipping(flip);
    sp.Scale=k;
    sp.Color=::createColor(dead?"#b4ccd8":"#ffffff");
    sp.Saturation=dead?0.35:1.0;
    sp.Alpha=255;
    sp.Visible=true;
    a.setSpriteOffset(id,::createVec(flip?-x:x,y));
};
A.rim <- function(a,amount,y)
{
    foreach(id in ["socket","miniboss"])
    {
        if(!a.hasSprite(id))continue;
        local sp=a.getSprite(id);
        if (!sp.HasBrush) continue;
        sp.Scale=amount;
        a.setSpriteOffset(id,::createVec(0,y));
    }
};
// Keep the engine's shield-return and weapon-reset anchors registered to the new seat.
// Preserve the actor's own saved offsets and existing steady shield pose.
A.anchorHand <- function(a,v,id)
{
    if(v==null || !v.Active || !a.hasSprite(id) || !a.getSprite(id).HasBrush || !a.getSprite(id).Visible) return;
    local cur=a.getSpriteOffset(id), saved=id in v.SavedOffsets?v.SavedOffsets[id]:{X=0,Y=0};
    if(cur==null || saved==null) return;
    if (id=="shield_icon")
    {
        local raised=MV.getShieldPose(a);
        // The authored hand position is the resting anchor. The engine adds
        // RaiseShieldOffset on animation completion, including the mounted marshal.
        v.ShieldDelta={X=cur.X-saved.X,Y=cur.Y-saved.Y};
        a.setSpriteOffset(id,::createVec(cur.X+raised.X,cur.Y+raised.Y));
    }
    else v.ArmsDelta={X=cur.X-saved.X,Y=cur.Y-saved.Y};
};
A.apply <- function(a,key)
{
    if(!(key in this.Rows)) throw "Unregistered J role "+key;
    local row=this.Rows[key], role=row.ID, k=this.Scale, flip=!a.isAlliedWithPlayer();
    local st=M.getState(a), v=MV.getVis(a), idx=a.getID(), dead=row.Kind=="raised";
    local mid=st!=null && st.Riding && st.Record!=null?st.Record.Mount:"";
    local profile=mid in this.Seats?this.Seats[mid]:null;
    local special=mid=="royal_gryphon"?3:(mid=="wyvern_tamed"?4:-1);
    local ground=mid!="" && profile==null && special<0;
    if(!(idx in this.Shape))
    {
        local arms=[],layers=[];
        foreach(id in ["arms_icon","shield_icon"])
        {
            if (!a.hasSprite(id)) continue;
            local sp=a.getSprite(id);
            if (!sp.HasBrush || !sp.Visible) continue;
            arms.push({ID=id,Name=sp.getBrush().Name,K=sp.Scale});
        }
        if (ground) foreach(id in MV.AllMountSpriteIDs)
        {
            if (!a.hasSprite(id)) continue;
            local sp=a.getSprite(id);
            if (!sp.HasBrush || !sp.Visible) continue;
            local p=a.getSpriteOffset(id);
            layers.push({ID=id,K=sp.Scale,X=p.X,Y=p.Y});
        }
        this.Shape[idx] <- {Arms=arms,Layers=layers};
    }
    local rig=this.Shape[idx];
    this.Fixed[idx] <- true;
    if (v!=null && v.Active) v.StudyJ <- true;
    // The approved four named profiles keep their own hand, ink, and socket registrations.
    local stock=key=="noble_gryphon_knight"?3:key=="orc_wyvern_rider"?4:key=="wild_giant_spider"?6:
        key=="noble_citadel_marshal_boss"?7:-1;
    if(stock>=0)
    {
        J.apply(a,stock);
        foreach(id in ["arms_icon","shield_icon"])this.anchorHand(a,v,id);
        return;
    }
    local groups=[MV.RiderBodyLayers,["background","pale_fly_shadow","pale_fly_canvas","pale_mount_canvas",
        "hair_back","wing","wings","tail","detail"]];
    if(!ground) groups.push(MV.AllMountSpriteIDs);
    foreach(group in groups)foreach(id in group)
        if(a.hasSprite(id))a.getSprite(id).Visible=false;
    // Only mounted wrapper instances use the extra kit. Their infantry parents are untouched.
    if (role in this.Beasts)
    {
        if(dead && role=="wild_giant_spider")role="undead_spider";
        local spec=this.Beasts[role];
        this.put(a,"body",spec.Name+"_body",flip,0,0,k,dead);
        this.rim(a,spec.Socket,-1);
    }
    else
    {
        local rx=0,ry=0;
        if (profile!=null || special>=0)
        {
            local nx=0.0,ny=0.0,stem="";
            if (special>=0)
            {
                local prior=J.Rows[special],seat=J.Seats[mid];
                stem="j7_0"+(special+1)+"_seat_";
                rx=seat.X;ry=seat.Y;nx=prior.X;ny=prior.Y;
                this.rim(a,J.SocketScale[special],J.SocketY[special]);
            }
            else
            {
                stem=profile.Name+"_";rx=profile.RX;ry=profile.RY;
                this.rim(a,profile.Socket,-1);
            }
            foreach(part in ["back","saddle","front"])
                this.put(a,"pale_mount_"+part,stem+part,flip,nx,ny,k);
        }
        else if(ground)
        {
            // Preserve all pre-existing ground brushes, including tack, armour and wounds.
            foreach(t in rig.Layers)
            {
                a.getSprite(t.ID).Scale=t.K*k;
                a.setSpriteOffset(t.ID,::createVec(t.X*k,t.Y*k));
            }
            rx=-8;ry=mid=="serpent_mount"?35:32;
        }
        else this.rim(a,1.0,-2);
        if (role=="noble_citadel_marshal_boss")
        {
            if (mid=="royal_gryphon") ry-=8;
            foreach(id in J.Rows[7].Slots)this.put(a,id,"j7_08_"+id,flip,rx*k,ry*k,k,dead);
        }
        else
        {
            // A trial mount uses the same generic infantry profile across the six trials.
            local actor=this.Actors[role=="militia"?"pale_siege_rf_man_at_arms":role];
            if(mid!="" && actor.H>107) ry-=6;
            if(mid!="" && actor.H<100) ry+=5;
            if(mid!="" && (role=="knight" || role=="rf_draugr_hero"))ry-=4;
            // Leave the far eye clear of the bat ear. Move the rider, collar and hands
            // together because the jaw extends across the head and armour masks.
            if((mid=="sky_hunter_bat" || mid=="cave_bat") && role.find("goblin_")==0)
                rx-=role=="goblin_arch_shaman_boss"?7:6;
            foreach(id in ["body","armor","head"])
                this.put(a,id,actor.Name+"_"+id,flip,rx*k,ry*k,k,dead);
        }
        foreach(t in rig.Arms)
        {
            local shield=t.ID=="shield_icon";
            local gripScale=t.K*k;
            local bow=t.Name.find("bow")!=null || t.Name.find("sling")!=null;
            local pole=t.Name.find("lance")!=null || t.Name.find("halberd")!=null ||
                t.Name.find("pike")!=null || t.Name.find("staff")!=null || t.Name.find("spear")!=null;
            local x=rx+(mid==""?0:(ground?-2:3))+(shield?-1:pole?5:0);
            local y=ry-(mid==""?(bow?11:9):(shield?15:pole?24:bow?15:10));
            if (role=="goblin_infantry_sapper") y-=5;
            if (role=="goblin_marshal_boss" && mid=="" && bow) y-=8;
            if(mid!="" && !shield)
            {
                local lance=t.Name.find("lance")!=null;
                if(lance || t.Name.find("halberd")!=null)
                {
                    x-=4;
                    y-=mid=="royal_gryphon" || mid=="sanctum_gryphon" ? 21 : 17;
                    if(mid=="knight_warhorse")
                    {
                        // The marshal's pennant projects behind the lance point, over the chamfron.
                        if(t.Name=="icon_named_pale_heavy_lance"){x-=21;y+=9;}
                        else y-=7;
                    }
                }
                // Run the long blades between the rider's jaw and the mount's near eye.
                if(t.Name=="icon_pc_dawnstar_sword"){x-=20;y-=10;}
                if(t.Name=="icon_pc_great_hammer"){x-=20;y-=23;}
                if(t.Name=="icon_pc_greatsword"){x-=19;y-=9;}
                if(t.Name=="icon_pc_sword" || t.Name=="icon_rf_draugr_sword_01"){x-=6;y-=10;}
                if(t.Name=="icon_qatal_dagger" || t.Name.find("icon_dagger")==0){x-=9;y-=7;}
                if(t.Name=="icon_pale_nether_lance")y-=7;
                if(t.Name=="icon_pale_fh_bat_staff")
                {
                    if(mid=="sky_hunter_bat"){x-=18;y+=3;}
                    else {x-=7;y-=15;}
                }
                // The wide blades extend toward the left neighbour. Keep the tip under its eyes.
                if(t.Name=="icon_gatssword_01" || t.Name=="icon_gatssword_02")
                {
                    // The alternate blade pokes past the previous tile's eye even at
                    // the lowered grip. Contract only these two blades about the hand.
                    x+=12;y-=36;
                    gripScale*=0.86;
                }
                if(mid=="ash_vulture" && bow){x-=2;y-=6;}
                if(t.Name=="icon_pale_fh_gilded_scimitar"){x-=22;y-=2;}
                if(t.Name=="icon_pale_fh_sun_bow"){x-=9;y-=8;}
                if(t.Name=="icon_pale_fh_tide_crossbow")y-=5;
            }
            if(ground && shield)x-=6;
            // Preserve the right-hand native icon. Only the facing is mirrored.
            this.put(a,t.ID,t.Name,flip,x*k,y*k,gripScale);
            this.anchorHand(a,v,t.ID);
        }
    }
    if(v!=null && v.Active)v.AppliedBodyScale=MV.getBodyScale(a);
    a.setDirty(true);
};
::include("pale_sovereign/field_wyvern");
