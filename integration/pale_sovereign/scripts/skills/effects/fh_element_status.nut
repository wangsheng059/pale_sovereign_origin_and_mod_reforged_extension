// Each layer has an independent lifetime. Waiting never causes a second tick.
this.fh_element_status <- ::inherit("scripts/skills/skill", {
    m = { Channel=0, Layers=null, Source=null, TickRound=-1, Strength=0, StartRound=-1, Duration=0 },
    function create()
    {
        this.m.ID="effects.fh_element_status";
        this.m.Name="元素异常";
        this.m.Type=::Const.SkillType.StatusEffect;
        this.m.Order=::Const.SkillOrder.Last;
        this.m.IsActive=false;
        this.m.IsStacking=false;
        this.m.IsRemovedAfterBattle=true;
        this.m.Layers=[];
    }
    function setup(key,name,col,value=0,turns=2)
    {
        this.m.ID="effects."+key;
        this.m.Name=name;
        this.m.Channel=col;
        this.m.Strength=value;
        this.m.Duration=turns;
        this.m.StartRound=::Time.getRound();
        this.m.Icon="skills/fh_"+key+".png";
        if (col==2 || col==5 || col==6) this.m.Type=this.m.Type | ::Const.SkillType.DamageOverTime;
        return this;
    }
    function getName()
    {
        return this.m.Name+(this.m.Layers.len() ? " ×"+this.m.Layers.len() : "");
    }
    function getDamage()
    {
        local n=this.m.Layers.len();
        return this.m.Channel==2 ? 7*n : (this.m.Channel==6 ? 10*n : 0);
    }
    function getTooltip()
    {
        local n=this.m.Layers.len(), c=this.m.Channel, turns=this.m.Duration;
        if (n) { turns=0; foreach (v in this.m.Layers) turns=::Math.max(turns,v); }
        local desc="剩余 "+turns+" 回合。";
        if (c==2) desc+="每回合 "+(6*n)+"–"+(8*n)+" 火焰伤害，治疗和再生减少 60%。";
        if (c==3) desc+="主动值 −"+(n*12)+"，普通移动每格多用 1 行动点。";
        if (c==4) desc+="近战和远程技能 −"+(n*6)+"，每次行动多消耗 4 疲劳。";
        if (c==5) desc+="每回合头甲、身甲各损失 "+(n*12)+" 耐久，物理抗性 −"+(n*5)+"%。";
        if (c==6) desc+="禁疗，每回合 "+(n*8)+"–"+(n*12)+" 圣光伤害。";
        if (c==7) desc+="决心 −"+(n*8)+"，伤害 −"+(n*6)+"%。非亡灵承受敌方死灵直接伤害 +15%。";
        if (this.m.ID=="effects.fh_fracture") desc+="物理抗性 −"+this.m.Strength+"%。";
        if (this.m.ID=="effects.fh_rock_fracture") desc+="岩壳的先天物理抗性从 25% 降至 10%，仍免疫击退。";
        if (this.m.ID=="effects.fh_frozen") desc+="下一回合行动点上限 −"+this.m.Strength+"。";
        return [{id=1,type="title",text=this.getName()},{id=2,type="description",text=desc}];
    }
    function onUpdate(p)
    {
        local n=this.m.Layers.len(), c=this.m.Channel;
        if (c==3 && n)
        {
            local a=this.getContainer().getActor();
            p.Initiative-=12*n;
            if (!::PaleSovereign.Flight.isAirborne(a)) p.MovementAPCostAdditional+=1;
        }
        if (c==4) { p.MeleeSkill-=6*n; p.RangedSkill-=6*n; }
        if (c==7) { p.Bravery-=8*n; p.DamageTotalMult*=1.0-0.06*n; }
        if (this.m.ID=="effects.fh_frozen" && ::Time.getRound()>this.m.StartRound) p.ActionPoints-=this.m.Strength;
    }
    function onAdded()
    {
        if (this.m.ID=="effects.fh_rock_fracture") ::PaleSovereign.FH.paintBeast(this.getContainer().getActor(),true);
    }
    function onRemoved()
    {
        if (this.m.ID=="effects.fh_rock_fracture") ::PaleSovereign.FH.paintBeast(this.getContainer().getActor(),false);
    }
    function tick()
    {
        if (this.m.TickRound==::Time.getRound()) return;
        local t=this.getContainer().getActor(), E=::Elemental, c=this.m.Channel;
        if (!E.valid(t) || !t.isAlive() || !t.isPlacedOnMap()) return;
        this.m.TickRound=::Time.getRound();
        if (!c)
        {
            if (this.m.ID=="effects.fh_frozen" && this.m.TickRound==this.m.StartRound) return;
            if (--this.m.Duration<=0) this.removeSelf();
            return;
        }
        local n=this.m.Layers.len(), src=this.m.Source;
        if (!E.valid(src) || !src.isAlive()) src=null;
        if (n && (c==2 || c==6))
        {
            local amount=0;
            for(local i=0;i<n;++i) amount+=c==2 ? ::Math.rand(6,8) : ::Math.rand(8,12);
            if (c==2 || E.holyTarget(t)) E.deal(t,src,this,c,amount,"periodic",-1,false);
        }
        if (c==5 && n)
            foreach (part in [::Const.BodyPart.Head,::Const.BodyPart.Body]) E.stripArmor(t,part,n*12,src);
        if (!E.valid(t) || !t.isAlive() || t.isDying()) return;
        for (local i=n-1; i>=0; --i)
            if (--this.m.Layers[i]<=0) this.m.Layers.remove(i);
        if (!this.m.Layers.len()) this.removeSelf();
    }
    function onTurnEnd() { this.tick(); }
    function onWaitTurn() { this.tick(); }
});
