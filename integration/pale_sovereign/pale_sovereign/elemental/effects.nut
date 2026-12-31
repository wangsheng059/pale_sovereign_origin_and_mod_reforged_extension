local E=::Elemental;
E.StatusNames <- ["","","燃烧","霜寒","感电","酸蚀","圣焰灼身","蚀魂"];
E.BurstNames <- ["","","烈焰爆燃","极寒冻结","连锁雷击","甲壳崩解","圣裁爆发","枯骨凋零"];
E.BurstRolls <- [null,null,[12,18],[8,14],[10,16],[0,0],[14,22],[12,18]];
E.StackMinDamage <- 4;
E.counter <- function(t,key,label,c=0,strength=0,turns=2)
{
    local sk=t.getSkills(), old=sk.getSkillByID("effects."+key);
    if (this.valid(old) && !old.isGarbage())
    {
        old.m.Duration=turns;
        old.m.Strength=::Math.max(strength,old.m.Strength);
        old.m.StartRound=::Time.getRound();
        return old;
    }
    local add=::new("scripts/skills/effects/fh_element_status").setup(key,label,c,strength,turns);
    sk.add(add);
    return add;
};
E.stripArmor <- function(t,part,n,a)
{
    if (!this.valid(t) || !t.isAlive() || n<=0) return 0;
    local before=t.getArmor(part), loss=::Math.min(before,n);
    if (loss>0)
    {
        local b=t.getBaseProperties();
        local intrinsic=::Math.min(loss,b.Armor[part]);
        b.Armor[part]-=intrinsic;
        if (loss>intrinsic)
            t.getItems().onDamageReceived(loss-intrinsic,::Const.FatalityType.None,part==::Const.BodyPart.Head ? ::Const.ItemSlot.Head : ::Const.ItemSlot.Body,a);
        t.getSkills().update();
        if (t.getFlags().has("FH_Species")) ::PaleSovereign.FH.paintBeast(t);
        t.setDirty(true);
    }
    return before-t.getArmor(part);
};
E.statusResistance <- function(a,s)
{
    local sk=a.getSkills(), crack=sk.getSkillByID("effects.fh_fracture"), acid=sk.getSkillByID("effects.elem_acid");
    foreach (it in [crack,acid])
    {
        if (!this.valid(it) || it.isGarbage()) continue;
        local v=it==crack ? it.m.Strength : it.m.Layers.len()*3;
        s.Break+=v;
        s.Sources.push({Name=it.getName(),Col=0,Value=-v});
    }
    if (sk.hasSkill("effects.pale_coldfire") || sk.hasSkill("effects.pale_coldfire_fumigation"))
    {
        s.Immune[2]=true; s.Immune[5]=true;
    }
    local rage=sk.getSkillByID("racial.orc_ironscar_berserk");
    if (this.valid(rage)) this.add(s,"铁怒",0,::Math.min(4,rage.m.Ire)*2);
};
E.fracture <- function(wear,mastered)
{
    return wear >= (mastered ? 20 : 30) ? (mastered ? 12 : 8) : 0;
};
E.isRockUnhold <- function(t, key=null)
{
    if (!this.valid(t)) return false;
    local k = key != null ? key : this.keyOf(t);
    return k == "wild_rock_unhold" || k == "orc_rock_unhold";
};
E.crackRockShell <- function(t)
{
    if (!this.valid(t) || !t.isAlive() || t.isDying()) return;
    local old = t.getSkills().getSkillByID("effects.fh_rock_fracture");
    local freshFX = !this.valid(old) || old.isGarbage() || old.m.StartRound != ::Time.getRound();
    this.counter(t,"fh_rock_fracture","岩壳震裂");
    if (freshFX && t.isPlacedOnMap())
    {
        local F=::PaleSovereign.FH;
        F.frontFX(t.getTile(),"rock",0.82,3,-4);
        F.frontFX(t.getTile(),"crack",0.69,-5,7);
    }
};
E.afterWear <- function(t,a,sk,rec)
{
    if (!this.valid(t) || !t.isAlive() || t.isDying()) return;
    local hammer=false, crack=0;
    if (this.valid(a) && this.valid(sk))
    {
        local it=this.hitWeapon(a,sk);
        hammer=it!=null && it.isWeaponType(::Const.Items.WeaponType.Hammer);
        crack=hammer ? this.fracture(rec.PhysicalWear,this.has(a,"perk.mastery.hammer")) : 0;
        if (rec.PhysicalHP+rec.PhysicalWear>0)
        {
            if (sk.getID()=="actives.orc_ironscar_slam") crack=::Math.max(crack,10);
            if (it!=null && it.getID()=="weapon.pale_fh_skullsplitter_hammer") crack=12;
        }
    }
    if (crack) this.counter(t,"fh_fracture","武器震裂",0,crack);
    if (this.isRockUnhold(t,rec.Sheet.Key)
        && ((hammer && rec.PhysicalWear>=30) || (rec.Wear[4]+rec.HP[4])>=24.999 || (rec.Wear[5]+rec.HP[5])>=24.999))
    {
        this.crackRockShell(t);
    }
};
E.candidates <- function(a,t,radius,foes=true,holy=false)
{
    local out=[];
    if (!this.valid(t) || !t.isAlive() || !t.isPlacedOnMap()) return out;
    local tile=t.getTile(), air=::PaleSovereign.Flight.isAirborne(t);
    foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
    {
        if (!this.valid(u) || !u.isAlive() || u.isDying() || !u.isPlacedOnMap() || u.getID()==t.getID()) continue;
        if (foes && (!this.valid(a) || u.isAlliedWith(a))) continue;
        if (holy && !this.undead(u)) continue;
        if (::PaleSovereign.Flight.isAirborne(u)!=air || tile.getDistanceTo(u.getTile())>radius || ::Math.abs(tile.Level-u.getTile().Level)>1) continue;
        out.push(u);
    }
    out.sort(function(x,y)
    {
        local dx=tile.getDistanceTo(x.getTile()),dy=tile.getDistanceTo(y.getTile());
        if (dx!=dy) return dx<=>dy;
        local diff=x.getHitpointsPct()<=>y.getHitpointsPct();
        return diff!=0 ? diff : x.getID()<=>y.getID();
    });
    return out;
};
E.stack <- function(t,a,sk,col,action,body)
{
    if (!this.valid(t) || !t.isAlive() || t.isDying() || col<2 || !t.isPlacedOnMap()) return;
    local row=this.forTarget(action,t);
    if (col in row.Stacked) return;
    row.Stacked[col] <- true;
    if (col==6 && !this.holyTarget(t)) return;
    if (col==2 && this.keyOf(t)=="bp_ash_vulture") return;
    if (col==3 && (this.has(t,"effects.rf_warmth_potion") || this.has(t,"effects.warmth_potion"))) return;
    local turns=2;
    if (col==3)
    {
        local armor=this.equipped(t,::Const.ItemSlot.Body), up=armor!=null ? ::BBFusion.upgrade(armor) : null;
        if (this.valid(up) && up.getID()=="armor_upgrade.frost_eagle_cloak") turns=1;
    }
    local effect=this.counter(t,this.Status[col],this.StatusNames[col],col);
    if (this.valid(a)) effect.m.Source=::MSU.asWeakTableRef(a);
    if (effect.m.Layers.len()<3) effect.m.Layers.push(turns);
    if ((col==4 || col==5) && effect.m.Layers.len()>=2 && this.isRockUnhold(t))
        this.crackRockShell(t);
    local master=this.has(a,"perk.elem_mastery");
    if (row.Burst || effect.m.Layers.len()<(master ? 2 : 3)) return;
    row.Burst=true;
    effect.m.Layers.clear();
    effect.removeSelf();
    if (master && action.Restored<4)
    {
        local n=::Math.min(4-action.Restored,a.getFatigue());
        a.setFatigue(a.getFatigue()-n);
        action.Restored+=n;
    }
    this.burst(t,a,sk,col,action,body);
};
E.burst <- function(t,a,sk,c,action,body)
{
    local range=this.BurstRolls[c], n=::Math.rand(range[0],range[1]);
    local icon=["","","fh_fire_burst","fh_fh_frozen","fh_thunder_burst","fh_acid_burst","fh_holy_burst","fh_necro_burst"][c];
    if (t.getTile().IsVisibleForPlayer && ::PaleSovereign.Flight.isFXEnabled() && ::doesBrushExist(icon))
        ::Tactical.spawnSpriteEffect(icon,::createColor("ffffff"),t.getTile(),0,24,0.45,0.80,0,105,245);
    if ((c==4 || c==5) && this.isRockUnhold(t)) this.crackRockShell(t);
    if (c==5)
    {
        this.stripArmor(t,body,::Math.min(35,::Math.floor(t.getArmor(body)*0.15).tointeger()),a);
        this.dent(t);
        return;
    }
    local victims=c==2 || c==4 ? this.candidates(a,t,c==2 ? 1 : 2,c!=2) : [];
    local lost=this.deal(t,a,sk,c,n,"burst",c==6 || c==7 ? 0 : -1,false,action);
    if (c==7 && this.valid(a) && a.isAlive())
    {
        local heal=::Math.min(10-action.Drain,::Math.floor(lost*0.3).tointeger());
        if (heal>0) { action.Drain+=heal; a.setHitpoints(::Math.min(a.getHitpointsMax(),a.getHitpoints()+heal)); }
    }
    if (c==2 || c==4)
    {
        foreach (idx,u in victims)
        {
            if (c==4 && idx>=2) break;
            this.deal(u,a,sk,c,n*(c==2 ? 0.4 : 0.5),"burst",-1,false,action);
        }
    }
    if (!this.valid(t) || !t.isAlive() || t.isDying()) return;
    if (c==3)
    {
        local boss=t.getFlags().has("FH_Boss"), id=t.getID()+".freeze";
        if (boss && id in this.RoundUses && ::Time.getRound()-this.RoundUses[id]<2) return;
        this.RoundUses[id] <- ::Time.getRound();
        this.counter(t,"fh_frozen","极寒冻结",0,boss ? 1 : 2,1);
    }
    if (c==6)
    {
        t.checkMorale(-1,-8,::Const.MoraleCheckType.MentalAttack);
        foreach (id in ["effects.rage","effects.adrenaline","effects.fh_boiling_blood","effects.indomitable","effects.shieldwall"])
            if (this.has(t,id)) { t.getSkills().removeByID(id); break; }
    }
};
E.dent <- function(t)
{
    local old=t.getSkills().getSkillByID("effects.rf_dented_armor");
    if (this.valid(old) && !old.isGarbage())
    {
        if (!("FHExpiry" in old.m)) old.m.FHOriginal <- true;
        old.m.FHExpiry <- ::Time.getRound()+2;
        return;
    }
    local dent=::new("scripts/skills/effects/rf_dented_armor_effect");
    dent.m.FHExpiry <- ::Time.getRound()+2;
    t.getSkills().add(dent);
};
E.reset <- function()
{
    foreach (it in this.Oiled) if (this.valid(it)) this.clearOil(it);
    this.Oiled.clear();
    foreach (sk in this.UsedSkills) if (this.valid(sk) && "FHAction" in sk.m) sk.m.FHAction=null;
    this.UsedSkills.clear();
    this.SurfaceContext=null;
    this.VialContext=null;
    this.RoundUses.clear();
    this.Active=null;
    this.ActionID=0;
};
E.HooksMod.hook("scripts/entity/tactical/actor",function(q)
{
    q.setHitpoints = @(__original) function(hp)
    {
        if (hp>0 && ::Tactical.isActive() && this.isAlive() && !this.isDying() && this.isPlacedOnMap() && E.enabled())
        {
            local current=this.getHitpoints();
            if (current>0 && hp>current && !("FHRestore" in this.m && this.m.FHRestore))
            {
                local holyEff=E.has(this,"effects.elem_holy_burn") ? this.getSkills().getSkillByID("effects.elem_holy_burn") : null;
                if (holyEff!=null && holyEff.m.Layers.len()>=2) hp=current;
                else if (holyEff!=null && holyEff.m.Layers.len()>=1) hp=current+::Math.round((hp-current)*0.5);
                else if (E.has(this,"effects.elem_burning")) hp=current+::Math.round((hp-current)*0.65);
            }
        }
        return __original(hp);
    };
});
