this.pale_fh_order <- ::inherit("scripts/skills/skill",{
    m={North=false,Until=-1},
    function create()
    {
        this.m.Type=::Const.SkillType.Active;
        this.m.Order=::Const.SkillOrder.UtilityTargeted;
        this.m.IsActive=true;
        this.m.IsTargeted=false;
        this.m.IsAttack=false;
        this.m.IsAOE=true;
        this.m.IsUsingHitchance=false;
        this.m.IsVisibleTileNeeded=false;
        this.m.MinRange=0; this.m.MaxRange=0;
        this.m.IsSerialized=false;
    }
    function configure(north)
    {
        local key=north?"pale_fh_marshal_rally":"pale_fh_vizier_decree";
        this.m.North=north;
        this.m.ID="actives."+key;
        this.m.Name=north?"纹章督阵":"镀金号令";
        this.m.Description=north?"3 格内北方友军近战防御 +6，持续 1 回合，并进行决心 +15 的士气提振检定。":"4 格内城邦友军主动值 +20、近战技能 +6，持续 2 回合。";
        this.m.Icon="skills/"+key+".png";this.m.IconDisabled="skills/"+key+"_sw.png";this.m.Overlay=key;
        this.m.ActionPointCost=north?5:4;
        this.m.FatigueCost=north?25:22;
    }
    function getTooltip()
    {
        local ret=this.getDefaultUtilityTooltip();
        ret.push({id=15,type="text",icon="ui/icons/special.png",text="冷却 3 回合。"});
        return ret;
    }
    function onCombatStarted(){this.m.Until=-1;}
    function isUsable(){return ::Time.getRound()>=this.m.Until && this.skill.isUsable();}
    function onVerifyTarget(origin,tile){return tile!=null && tile.ID==origin.ID;}
    function allies(a)
    {
        local result=[], kind=this.m.North?"north":"south";
        foreach(t in ::Tactical.Entities.getInstancesOfFaction(a.getFaction()))
        {
            if(t==null || ::MSU.isNull(t) || !t.isAlive() || t.isDying() || t.getID()==a.getID() || !t.isPlacedOnMap() ||
                t.getTile().getDistanceTo(a.getTile())>(this.m.North?3:4) || ::PaleSovereign.isUndeadTarget(t)) continue;
            local flags=t.getFlags();
            if(flags.has("FH_Kind") && flags.get("FH_Kind")!=kind) continue;
            if(!flags.has("FH_Kind"))
            {
                local path=::PaleSovereign.Mounts.Enemies.baseScriptOf(t);
                if(path.find("humans/")==null && path.find("noble_")==null && path.find("southern_")==null) continue;
                if(path.find("crusader")!=null) continue;
                local south=path.find("southern_")!=null;
                foreach(key in ["conscript","gunner","officer","engineer","assassin","mortar","slave"])
                    if(path.find("/"+key)!=null) south=true;
                if(south==this.m.North) continue;
            }
            result.push(t);
        }
        return result;
    }
    function onUse(a,tile)
    {
        if(::Time.getRound()<this.m.Until) return false;
        local list=this.allies(a), S=::PaleSovereign, north=this.m.North;
        if(list.len()==0) return false;
        this.m.Until=::Time.getRound()+4;
        S.playBalanceFX(north?"marshal":"decree",a.getTile());
        foreach(t in list)
        {
            S.applyBriefEffect(t,north?"fh_marshal_rally":"fh_vizier_decree");
            if(north && t.getMoraleState()!=::Const.MoraleState.Ignore) t.checkMorale(1,15);
            S.playBalanceFX(north?"rally":"haste",t.getTile());
        }
        return true;
    }
});
