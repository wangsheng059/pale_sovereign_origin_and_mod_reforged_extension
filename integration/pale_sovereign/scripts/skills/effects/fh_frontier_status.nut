this.fh_frontier_status <- ::inherit("scripts/skills/skill",{
    m={Key="",Until=0,Start=0,Spent=false,Count=1,Secondary=0},
    function create()
    {
        this.m.Type=::Const.SkillType.StatusEffect;
        this.m.Order=::Const.SkillOrder.Last;
        this.m.IsActive=false;
        this.m.IsStacking=false;
        this.m.IsRemovedAfterBattle=true;
        this.m.IsSerialized=false;
    }
    function configure(key,turns)
    {
        local row=::PaleSovereign.FH.FrontStatuses[key];
        this.m.ID="effects.fh_"+key;
        this.m.Key=key;
        this.m.Name=row[0];
        this.m.Icon="skills/fh_"+row[1]+".png";
        this.m.Description=row[2];
        this.m.Start=::Time.getRound();
        this.m.Until=this.m.Start+turns;
        return this;
    }
    function getName() { return this.m.Name+(this.m.Count>1?" ×"+this.m.Count:""); }
    function getTooltip()
    {
        local ret=this.getDefaultTooltip();
        if (this.m.Until<9999) ret.push({id=7,type="text",icon="ui/icons/turns.png",text="剩余 "+::Math.max(0,this.m.Until-::Time.getRound())+" 回合"});
        return ret;
    }
    function onRoundStart()
    {
        if (::Time.getRound()>=this.m.Until) this.removeSelf();
        else if (this.m.Secondary>0 && ::Time.getRound()>=this.m.Secondary) {this.m.Count=1;this.m.Secondary=0;}
    }
    function onUpdate(p)
    {
        if (::Time.getRound()>=this.m.Until) return;
        local first=::Time.getRound()==this.m.Start;
        switch (this.m.Key)
        {
            case "song": p.Bravery+=8;break;
            case "howl": if (!first) p.Initiative+=10;break;
            case "warcry": if (!first) p.Initiative+=35;break;
            case "adrenaline": if (!first) p.Initiative+=2000;break;
            case "pain": p.Initiative+=8*this.m.Count;p.MeleeDamageMult*=1.0+0.08*this.m.Count;break;
            case "blood_roar": p.DamageArmorMult*=1.20;p.IsImmuneToKnockBackAndGrab=true;break;
            case "wyvern_howl": p.Initiative+=15;break;
            case "boiling_blood": p.MeleeDamageMult*=1.15;p.IsAffectedByFreshInjuries=false;break;
            case "edict": p.DamageArmorMult*=1.15;p.IsImmuneToKnockBackAndGrab=true;break;
            case "hooked": p.MeleeDefense-=8;break;
            case "mud": p.MeleeDefense-=8;break;
            case "trophy": p.MeleeSkill+=8;p.Bravery+=10;break;
            case "mushroom": p.MeleeDamageMult*=1.2;p.MeleeDefense-=15;break;
            case "shaken": p.MeleeDefense-=5;p.Initiative-=15;break;
            case "ambush": p.Initiative-=25;break;
            case "red_eye": p.MeleeDefense-=10;break;
        }
    }
    function onAfterUpdate(p)
    {
        if (this.m.Key=="warcry" && this.m.Start==::Time.getRound()) p.FatigueEffectMult*=0.8;
    }
});
