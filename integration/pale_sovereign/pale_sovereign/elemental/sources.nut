// Convert only original damage callbacks. Terrain and delayed effects keep an explicit owner.
local E=::Elemental;
E.SurfaceContext <- null;
E.VialContext <- null;
E.alive <- function(u)
{
    return this.valid(u) && u.isAlive() && !u.isDying() && u.isPlacedOnMap();
};
E.annotate <- function(h,col,mode,armor=-1,stack=false,share=false)
{
    local value=armor==100?h.DamageArmor:h.DamageRegular;
    h.FHElem <- this.part(this.Keys[col],value,value,this.Names[col],0,stack,armor);
    h.FHMode <- mode; h.FHSplit <- share; h.FHNonlethal <- false;
    h.PaleNonPhysical <- true; h.PaleMountPhysical <- false;
    if (mode!="direct") h.FHNoGuard <- true;
};
E.identifySource <- function(t,a,sk,h)
{
    local src={Attacker=a,Skill=sk};
    if ("FHElem" in h) return src;
    if ("FHSurface" in h) { if (a==t) src.Attacker=null;return src; }
    local id=this.skillID(sk);
    local scope=this.SurfaceContext;
    if (sk==null && scope!=null && !scope.Handled && t.getID()==scope.Target)
    {
        scope.Handled=true;
        h.FHSurface <- scope.Mode;
        src.Attacker=this.alive(scope.Owner)?scope.Owner:null;
        return src;
    }
    if (id=="effects.acid" || id=="effects.lindwurm_acid" || id=="effects.holy_water")
    {
        local v="FHVial" in sk.m?sk.m.FHVial:this.VialContext;
        if (this.valid(v) && this.alive(v.Owner)) src.Attacker=v.Owner;
        else if (a==t) src.Attacker=null;
        local holy=id=="effects.holy_water";
        this.annotate(h,holy?6:5,"periodic",holy?-1:100,false,id!="effects.lindwurm_acid");
    }
    if (id=="actives.slash_lightning" && h.DamageDirect>=1.0 && h.DamageArmor==0 &&
        (!("MV_PropertiesForUse" in h) || h.MV_PropertiesForUse==null))
    {
        local act=this.getAction(sk,h), first=!("Lightning" in act.Extras);
        act.Extras.Lightning <- true;
        this.annotate(h,4,first?"direct":"echo",-1,first);
    }
    if (id=="actives.rf_ethereal_bite" && this.valid(a) && !this.has(a,"racial.ghost"))
        h.FHCorporeal <- true;
    return src;
};
E.surfaceHook <- function(old,mode)
{
    return function(tile,target)
    {
        if (!E.enabled()) return old.call(this,tile,target);
        if (!E.alive(target) || ::PaleSovereign.Flight.isAirborne(target)) return;
        local before=E.SurfaceContext, owner=null, eff=tile.Properties.Effect;
        if (eff!=null && "FHOwner" in eff) owner=eff.FHOwner;
        E.SurfaceContext={Mode=mode,Target=target.getID(),Owner=owner,Handled=false};
        local ret=null,caught=null;
        try {ret=old.call(this,tile,target);} catch (err) {caught=err;}
        E.SurfaceContext=before;
        if (caught!=null) throw caught;
        return ret;
    };
};
E.installSurfaces <- function()
{
    local c=::Const.Tactical.Common;
    c.onApplyFire=this.surfaceHook(c.onApplyFire,"fire");
    c.onApplyMiasma=this.surfaceHook(c.onApplyMiasma,"miasma");
};
E.trackVial <- function(sk,t,old,id)
{
    if (!this.enabled()) return old(t);
    local a=null;
    try {a=sk.getContainer().getActor();} catch (ignored) {}
    local prev=this.VialContext, ctx={Owner=this.valid(a)?a.weakref():null}, caught=null, ret=null;
    this.VialContext=ctx;
    try
    {
        ret=old(t);
        if (this.alive(t))
        {
            local eff=t.getSkills().getSkillByID(id);
            if (this.valid(eff)) eff.m.FHVial <- ctx;
        }
    }
    catch (err) {caught=err;}
    this.VialContext=prev;
    if (caught!=null) throw caught;
    return ret;
};
E.HooksMod.hook("scripts/skills/actives/throw_acid_flask",function(q)
{
    q.applyAcid = @(__original) function(t) {return E.trackVial(this,t,__original.bindenv(this),"effects.acid");};
});
E.HooksMod.hook("scripts/skills/actives/throw_holy_water",function(q)
{
    q.applyEffect = @(__original) function(t) {return E.trackVial(this,t,__original.bindenv(this),"effects.holy_water");};
});
E.HooksMod.hook("scripts/skills/effects/rf_frostbound_effect",function(q)
{
    q.onEnemyTurnEnd = @(__original) function(t)
    {
        if (!E.enabled()) return __original(t);
        local a=this.getContainer().getActor();
        if (!E.alive(t) || !E.alive(a)) return;
        if (!t.isHiddenToPlayer()) this.spawnIcon(this.m.Overlay,t.getTile());
        local n=::Math.round(t.getHitpointsMax()*this.m.HitpointsTransferPct*this.m.EffectMult);
        local loss=E.deal(t,a,this,3,n,"periodic",0,false);
        if (loss>0 && E.alive(a))
        {
            a.setHitpoints(::Math.min(a.getHitpointsMax(),a.getHitpoints()+E.round(loss*this.m.HealingMult)));
            a.setDirty(true);
        }
    };
});
E.HooksMod.hook("scripts/skills/effects/rf_sanguine_curse_effect",function(q)
{
    q.onTurnEnd = @(__original) function()
    {
        if (!E.enabled()) return __original();
        local a=this.m.Caster, t=this.getContainer().getActor();
        if (E.alive(a) && E.alive(t))
        {
            this.spawnIcon("rf_sanguine_curse_effect",t.getTile());
            if (this.m.SoundOnUse.len()) ::Sound.play(::MSU.Array.rand(this.m.SoundOnUse),::Const.Sound.Volume.RacialEffect,t.getPos());
            local loss=E.deal(t,a,this,7,this.m.Damage,"periodic",0,false);
            if (loss>0 && E.alive(a)) a.setHitpoints(::Math.min(a.getHitpointsMax(),a.getHitpoints()+loss));
        }
        if (--this.m.TurnsLeft<=0) this.removeSelf();
    };
});
E.nearEnemies <- function(a,tile,radius,living=true)
{
    local out=[];
    if (!this.alive(a) || tile==null) return out;
    foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
    {
        if (!this.alive(u) || u.isAlliedWith(a) || u.ClassName=="mod_cultist_sacrifice" || living && this.undead(u)) continue;
        if (tile.getDistanceTo(u.getTile())>radius || ::PaleSovereign.Flight.isAirborne(u)) continue;
        out.push(u);
    }
    out.sort(function(x,y)
    {
        local d=tile.getDistanceTo(x.getTile())<=>tile.getDistanceTo(y.getTile());
        return d==0?x.getID()<=>y.getID():d;
    });
    return out;
};
E.HooksMod.hook("scripts/skills/actives/insects_skill",function(q)
{
    q.onUse = @(__original) function(a,tile)
    {
        local t=tile.getEntity(), ok=__original(a,tile);
        if (ok && E.enabled() && E.alive(t) && E.keyOf(a)=="goblin_shaman" && E.has(t,"effects.insect_swarm") && E.once(a,"insects",true))
            E.deal(t,a,this,4,::Math.rand(4,6),"echo",-1,false);
        return ok;
    };
});
E.HooksMod.hook("scripts/skills/actives/teleport_skill",function(q)
{
    q.onUse = @(__original) function(a,tile)
    {
        local ok=__original(a,tile);
        if (ok && E.enabled() && E.alive(a) && E.keyOf(a)=="ijirok") a.getFlags().set("FH_IjirokReturn",true);
        return ok;
    };
});
E.HooksMod.hook("scripts/skills/actives/rf_ancestral_summons_skill",function(q)
{
    q.spawnUndead = @(__original) function(a,tile)
    {
        local empty=tile.IsEmpty;
        local ret=__original(a,tile);
        if (E.enabled() && empty && tile.IsOccupiedByActor && E.alive(a) && tile.getEntity().isAlliedWith(a))
        {
            local list=E.nearEnemies(a,tile,1);
            if (list.len()) E.deal(list[0],a,this,3,::Math.rand(6,9),"echo",-1,false);
        }
        return ret;
    };
});
E.HooksMod.hook("scripts/skills/actives/rf_wail_skill",function(q)
{
    q.onUse = @(__original) function(a,tile)
    {
        if (!E.enabled()) return __original(a,tile);
        local list=E.nearEnemies(a,a.getTile(),this.getMaxRange(),false), morale={};
        foreach (t in list) morale[t.getID()] <- t.getMoraleState();
        local ok=__original(a,tile), n=0;
        foreach (t in list)
            if (E.alive(t) && t.getMoraleState()<morale[t.getID()])
            {
                E.deal(t,a,this,7,::Math.rand(4,6),"echo",-1,false);
                if (++n>=2) break;
            }
        return ok;
    };
});
E.HooksMod.hook("scripts/skills/actives/miasma_skill",function(q)
{
    q.onUse = @(__original) function(a,tile)
    {
        local before=tile.Properties.Effect, fresh=before==null || before.Type!="miasma";
        local ok=__original(a,tile);
        if (!E.enabled() || !ok) return ok;
        local eff=tile.Properties.Effect;
        if (eff!=null && eff.Type=="miasma" && E.alive(a))
        {
            eff.FHOwner <- a.weakref();
            if (fresh && tile.IsOccupiedByActor && E.keyOf(a)=="skeleton_priest")
            {
                local t=tile.getEntity();
                if (E.alive(t) && !a.isAlliedWith(t) && !E.undead(t) && !::PaleSovereign.Flight.isAirborne(t))
                    E.deal(t,a,this,7,::Math.rand(6,9),"echo",-1,false);
            }
        }
        return ok;
    };
});

E.tagSource <- function(t,a,id)
{
    if (!this.alive(t) || !this.valid(a)) return;
    local status=t.getSkills().getSkillByID(id);
    if (this.valid(status)) status.m.FHSource <- a.weakref();
};
E.spearAllies <- function(a)
{
    if (!this.alive(a)) return 0;
    local count=0;
    foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
    {
        if (!this.alive(u) || a.getID()==u.getID() || !a.isAlliedWith(u)) continue;
        if (a.getTile().getDistanceTo(u.getTile())<=3 && this.has(u,"actives.sb_holyspear_skill") && ++count==3) break;
    }
    return count;
};
E.electricBonus <- @(t) ::Math.min(60,::Math.floor(0.5*t.getFatigue()).tointeger());
E.nonlethalSpell <- function(t,a,sk,col,n)
{
    if (!this.alive(t) || n<=0) return;
    local prior=t.getHitpoints();
    this.deal(t,a,sk,col,n,"ground",0,false,null,false,true);
    if (this.alive(t) && prior>1 && t.getHitpoints()==1)
    {
        t.getSkills().add(::new("scripts/skills/effects/ai_stun_effect"));
        t.getSkills().add(::new("scripts/skills/effects/ai_mortalwound_effect"));
    }
};
E.hellfire <- function(tile,t)
{
    if (!this.alive(t) || ::PaleSovereign.Flight.isAirborne(t) || t.getCurrentProperties().DamageReceivedTotalMult<=0) return;
    local s=this.sheet(t);
    if (s.Immune[2] || s.Key=="bp_ash_vulture") return;
    local fx=tile.Properties.Effect, a=fx!=null && "FHOwner" in fx?fx.FHOwner:null;
    if (!this.valid(a)) a=null;
    local loss=this.round(::Math.rand(20,40)*(100-this.percent(s,2))*0.01);
    foreach (part in [::Const.BodyPart.Head,::Const.BodyPart.Body]) this.stripArmor(t,part,loss,a);
    this.nonlethalSpell(t,a,null,2,::Math.rand(1,40));
};

E.HooksMod.hook("scripts/skills/actives/sb_acidbomb_skill",function(q)
{
    q.onApplyMagicDamage = @(__original) function(tile,t)
    {
        if (!E.enabled()) return __original(tile,t);
        if (!E.alive(t) || ::PaleSovereign.Flight.isAirborne(t)) return;
        local s=E.sheet(t);
        if (s.Immune[5]) return;
        local loss=E.round(::Math.rand(30,90)*(100-E.percent(s,5))*0.01);
        foreach (part in [::Const.BodyPart.Head,::Const.BodyPart.Body]) E.stripArmor(t,part,loss,null);
    };
});
E.HooksMod.hook("scripts/skills/actives/rf_throw_grave_chill_bomb_skill",function(q)
{
    q.onUse = @(__original) function(a,tile)
    {
        this.m.FHOwner <- a.weakref();
        return __original(a,tile);
    };
    q.onApply = @(__original) function(data)
    {
        if (!data.TargetTile.IsOccupiedByActor) return;
        local t=data.TargetTile.getEntity(), a="FHOwner" in this.m?this.m.FHOwner:null;
        local hit=E.enabled() && E.alive(t) && this.isActorValid(t) && !E.undead(t);
        local ret=__original(data);
        if (hit && E.alive(t)) E.deal(t,a,this,3,::Math.rand(4,6),"echo",-1,false);
        return ret;
    };
});
E.BookText <- {
    ["actives.sb_electric_skill"]=[6,"造成 40–70 点雷电伤害，另加目标已用疲劳的一半，额外最多 60 点。"],
    ["actives.sb_holyspear_skill"]=[6,"造成 45–65 点圣光伤害。3 格内每名掌握神圣之矛的其他友军增加 20 点，最多计算 3 人。"],
    ["actives.sb_firebomb_skill"]=[5,"地狱火持续 3 回合，每次腐蚀头甲和身甲各 20–40 点，另造成 1–40 点非致死火焰伤害。"],
    ["actives.sb_blackbomb_skill"]=[5,"随机施加负面状态。抽中伤害时造成 10–30 点非致死魔法直伤。"],
    ["actives.sb_waterbomb_skill"]=[5,"洪水把地面变成沼泽，冲击使目标损失 10–15 点生命，至少保留 1 点。"],
    ["actives.sb_puri_skill"]=[5,"有 70% 几率对敌方亡灵造成 20–50 点圣光直伤。"]
};
foreach (n in ["electric","holyspear","firebomb","blackbomb","waterbomb","puri"])
    E.HooksMod.hook("scripts/skills/actives/sb_"+n+"_skill",function(q)
    {
        q.getTooltip = @(__original) function()
        {
            local tt=__original();
            if (!E.enabled() || !(this.getID() in E.BookText)) return tt;
            local entry=E.BookText[this.getID()];
            foreach (row in tt) if ("id" in row && row.id==entry[0] && "text" in row) row.text=entry[1];
            return tt;
        };
    });
