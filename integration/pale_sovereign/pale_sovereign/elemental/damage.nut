// The engine still owns the single armor, hitpoint, injury, survival and death dispatch.
local E=::Elemental;
E.round <- @(v) ::Math.floor(v+0.5).tointeger();
// Only round up a positive loss at its final destination. Never turn armor wear,
// an immune packet or a rounded-off allocation into another damage source.
E.minimumDamage <- @() this.Mod.ModSettings.getSetting("ElementalPhys_MinimumDamage").getValue();
E.keepPositive <- @(raw,n) n==0 && raw>0 && this.minimumDamage() ? 1 : n;
E.hpLoss <- @(raw) this.keepPositive(raw,this.round(raw));
// Preserve the fraction for a standalone packet that would disappear before
// mitigation. Armor, immunity, sharing and the final HP floor still run once.
E.packetFloor <- @(raw) raw>0 && raw<1 && this.minimumDamage() ? raw : ::Math.floor(raw);
E.physical <- function(raw,resist,minimum=0)
{
    return ::Math.max(minimum,this.hpLoss(raw*(100-resist)*0.01));
};
E.nativeRaw <- function(sk,h)
{
    local p=h.MV_PropertiesForBeingHit, z=p.DamageReceivedTotalMult;
    if (sk!=null) z*=sk.isRanged() ? p.DamageReceivedRangedMult : p.DamageReceivedMeleeMult;
    local regular=(h.DamageRegular-p.DamageRegularReduction)*p.DamageReceivedRegularMult*z;
    local pierce=h.DamageDirect*p.DamageReceivedDirectMult;
    local hp=::Math.maxf(0.0,regular*pierce-h.MV_ArmorRemaining*::Const.Combat.ArmorDirectDamageMitigationMult);
    if (h.MV_ArmorRemaining<=0 || h.DamageDirect>=1.0)
        hp+=::Math.maxf(0.0,regular*::Math.maxf(0.0,1.0-pierce)-h.DamageInflictedArmor);
    return hp*h.BodyDamageMult;
};
E.distribute <- function(amount,armor,pct,pure=false)
{
    local wear=::Math.minf(armor.tofloat(),amount*pct*0.01);
    return {Wear=::Math.maxf(0.0,wear),HP=pure ? 0.0 : ::Math.maxf(0.0,amount-wear)};
};
E.record <- function(t,a,sk,h)
{
    if (!this.enabled() || !t.isAlive() || !t.isPlacedOnMap() || (h.DamageRegular<=0 && h.DamageArmor<=0)) return null;
    local S=::PaleSovereign, M=S.Mounts, id=this.skillID(sk), action=this.getAction(sk,h);
    local direct="FHElem" in h, fixed="PaleMountFixed" in h;
    local kind=direct ? h.FHMode : "direct";
    local surface="FHSurface" in h ? h.FHSurface : "";
    local phys=!direct && (M.isPhysicalHit(sk,h) || S.Flight.isGhostWardPhysicalHit(a,sk,h));
    local full=direct || id in this.Conversion && !("FHCorporeal" in h) || surface!="";
    if (id=="actives.pale_soul_strike" && !direct && !("PaleNonPhysical" in h)) phys=true;
    if (fixed) phys=true;
    if ("PaleMountPhysical" in h && !h.PaleMountPhysical) phys=false;
    if (id=="actives.rf_flaming_arrows" || "FHCorporeal" in h) phys=true;
    if (full) phys=false;
    if (!phys && !full && !(id in this.Partial)) return null;
    local sheet=this.sheet(t), st=M.getState(t), part=h.BodyPart;
    local mount=st!=null && st.Riding && st.Record.Dur>0 && part==::Const.BodyPart.Body;
    local r={Action=action,Attacker=a,Skill=id,Sheet=sheet,Body=part,Mode=kind,Physical=phys,Full=full,Parts=[],
        AttackerKey=this.valid(a)?this.keyOf(a):"", PhysicalHP=0,PhysicalWear=0,OldHP=t.getHitpoints(),OldArmor=t.getArmor(part),
        Wear=this.zero(),HP=this.zero(),Stacks=[],State=mount?st:null,Share=0,MountSheet=null,MountHP=0,MountArmor=0,
        Link=null,Transfer=0,Initial=h.DamageRegular,Mitigation=1.0,Block=false,Flat=0,Minimum=0,Settled=false,
        RawArmor=h.DamageArmor,Surface=surface,ArmorApplied=0,Absorbed=false,BlockedPhysical=false,OriginalDirect=h.DamageDirect,
        Nonlethal="FHNonlethal" in h && h.FHNonlethal, Applied=0,Overkill=0,Source=sk};
    h.FHHit <- r;
    local ward=t.getSkills().getSkillByID("effects.pale_ghost_ward");
    if (phys && this.valid(ward) && ward.m.Charges>0 && (ward.m.LastBlockedUseSeq!=S.Flight.SkillUseSeq || S.Flight.SkillUseSeq==0))
        h.FHWardReady <- true;
    if (mount && (kind=="direct" && !direct || direct && h.FHSplit || surface=="fire" || surface=="coldfire"))
    {
        r.MountSheet=this.mountSheet(st);
        r.Share=M.shareOf(st.Family.ID,st.Rider,st.Record.Mount,st.Record);
        r.Shell <- M.giantShellIntact(st);
        r.BoneArmor <- st.Record.Armor=="nether_bone_mammoth_barding" && st.Record.ArmorVal>0;
    }
    if (kind=="transfer") return r;
    if (surface!="")
    {
        r.Mode="ground";
        h.PaleNonPhysical <- true;
        h.PaleMountPhysical <- false;
        h.FHNoGuard <- true;
    }
    else if (full)
    {
        local x=direct ? h.FHElem : this.Conversion[id];
        local val=x.Armor==100 ? ::Math.maxf(h.DamageArmor,h.DamageRegular) : h.DamageRegular;
        local p=this.part(x.School,val,val,id,0,direct ? x.Stack : x.Armor!=100,x.Armor);
        r.Parts.push(p);
        h.PaleNonPhysical <- true;
        h.PaleMountPhysical <- false;
        h.DamageDirect=1.0;
        h.DamageArmor=0;
        h.DamageRegular=::Math.maxf(0.001,val);
        if (kind!="direct" || sheet.Immune[p.Col] || x.Armor==100 && r.OldArmor<=0) h.FHNoGuard <- true;
    }
    else
    {
        local conv=id in this.Partial ? this.Partial[id] : null;
        if (id=="actives.rf_vampire_bite" && r.AttackerKey=="vampire_low") conv=null;
        if (id=="actives.throw_golem" || id=="actives.throw_ifrit")
        {
            local rate=r.AttackerKey=="sand_golem_high" ? 25 : (r.AttackerKey=="sand_golem_medium" ? 15 : 0);
            if (rate && !("Ifrit" in action.Extras)) { action.Extras.Ifrit <- true; conv=["Fire",rate]; }
        }
        if (conv!=null && h.DamageRegular>0)
        {
            local v=::Math.floor(h.DamageRegular*conv[1]*0.01);
            h.DamageArmor*=1.0-v/h.DamageRegular;
            h.DamageRegular-=v;
            r.Parts.push(this.part(conv[0],v,v,id));
        }
        if (phys && this.valid(a) && this.valid(sk) && kind=="direct" && h.DamageRegular>0)
        {
            local push=("FH_Ram" in h && h.FH_Ram) || !fixed && ["actives.knock_back","actives.shield_bash","actives.push","actives.rock_unhold_smash","actives.mammoth_wild_charge"].find(id)!=null;
            if ("FH_HolyRam" in h && h.FH_HolyRam && this.once(a,"holy_impact",true))
                r.Parts.push(this.part("Holy",6,10,"圣辉冲锋"));
            if (push && this.has(a,"trait.pale_soul_36"))
            {
                local frost=::Math.floor(h.DamageRegular*0.15);
                if (frost>0) r.Parts.push(this.part("Ice",frost,frost,"猛犸王之魂",0,false,0));
                r.FrostPush <- true;
            }
            if (!fixed && sk.isAttack() && this.hitWeapon(a,sk)!=null)
            {
                local rate=this.has(a,"trait.pale_soul_38")?12:S.isActive() && S.hasEnchant("imperial") && (S.isUndead(a) || S.isSoulbound(a))?10:0;
                local amount=::Math.floor(h.DamageRegular*rate*0.01);
                if (amount>0) r.Parts.push(this.part("Necro",amount,amount,rate==12?"征服者之魂":"古帝镇魂诏",0,false,0));
            }
        }
        if (!fixed && this.valid(a) && this.valid(sk) && t.ClassName!="training_dummy")
        {
            r.Parts.extend(this.validWeaponParts(a,sk,t,action,true));
            this.addNative(a,t,sk,action,r.Parts,true);
            if (id=="actives.pale_crusader_holy_smite") r.Parts.push(this.part("Holy",16,16,"圣光裁决",0,true,0));
            if (id=="actives.pale_soul_strike")
            {
                local value=::Math.floor(::BGP.Necro.getWill(a)*0.2);
                r.Parts.push(this.part("Necro",value,value,"魂火敲击",0,true,0));
            }
        }
    }
    if (this.has(t,"perk.pale_ud_undying_flesh")) r.Mitigation*=0.90;
    if (this.has(t,"effects.pale_crusader_light_shield")) r.Mitigation*=0.85;
    if (this.has(t,"effects.pale_gargoyle_petrified")) r.Mitigation*=0.75;
    if (kind=="periodic" && this.has(t,"perk.hold_out")) r.Mitigation*=0.85;
    if (this.has(t,"effects.pale_guard_shield") && kind=="direct" && this.valid(sk) && sk.isAttack() && !("FHNoGuard" in h))
        r.Block=true;
    return r;
};
E.effectiveWeaponPierce <- function(a,sk)
{
    if (!this.has(a,"perk.sundering_strikes")) return 0;
    local it=this.hitWeapon(a,sk);
    if (it==null) return 0;
    local w=::Const.Items.WeaponType;
    return it.isWeaponType(w.Hammer) || it.isWeaponType(w.Mace) || it.isWeaponType(w.Flail) ? 8 : 0;
};
E.mountChannel <- function(t,r,p,amount,vs,pct,sk=null,preview=false)
{
    local st=r.State, m=r.MountSheet, c=p.Col;
    if (m==null || m.Immune[c] || st.Record.Dur<=0) return {OverflowRatio=0.0};
    local raw=amount+(st.Mount.Undead ? vs : 0);
    if (raw<=0) return {OverflowRatio=0.0};
    // E.mountSheet already folds M.Traits.sumStat(r, "Fire") into col 2 resistance; do not double-count fire traits here.
    local v=raw*(100-this.percent(m,c))*0.01;
    if (c==2 && r.Shell) v*=0.75;
    local S=::PaleSovereign, M=S.Mounts, flight=S.Flight.getState(t);
    local tideCrossbow=flight!=null && this.valid(sk) && sk.isRanged()
        && sk.getItem()!=null && !::MSU.isNull(sk.getItem())
        && sk.getItem().getID()=="weapon.pale_fh_tide_crossbow";
    local soul33=this.has(t,"trait.pale_soul_33");
    local out=this.distribute(v,st.Record.ArmorVal,pct,pct==100);
    local wearF=out.Wear*(soul33 ? 0.90 : 1.0);
    local hpF=out.HP*(tideCrossbow ? 1.15 : 1.0)*(soul33 ? 0.90 : 1.0);
    local wear=::Math.min(st.Record.ArmorVal,::Math.ceil(wearF).tointeger());
    local baseHP=this.round(hpF);
    if (hpF>0 && baseHP==0) r.FractionalMountLoss <- true;
    if (M.Traits.hasTrait(st.Record,"serpent_old_scales"))
        wear=M.floor(wear*0.92).tointeger();
    local pierce=pct<100 ? baseHP : 0;
    if (M.Traits.hasTrait(st.Record,"pegasus_delicate") && pierce>0)
        baseHP+=::Math.round(pierce*0.06).tointeger();
    local spiderBonus=0;
    if (c==2 && !r.Shell && (m.Key=="giant_spider" || m.Key=="undead_giant_spider") && !("Spider" in r))
    {
        r.Spider <- true;
        spiderBonus=5+(M.Traits.hasTrait(st.Record,"spider_dry_shell") ? 3 : 0);
    }
    local overflow=::Math.max(0,baseHP-st.Record.Dur);
    local overflowRatio=overflow>0 ? ::Math.minf(1.0,overflow.tofloat()/::Math.maxf(1.0,(wear+baseHP).tofloat())) : 0.0;
    local hp=::Math.min(st.Record.Dur,baseHP+spiderBonus);
    st.Record.ArmorVal-=wear; st.Record.Dur-=hp; r.MountHP+=hp; r.MountArmor+=wear;
    if (st.Record.Dur<=0) { st.Destroyed=true; st.PendingDismount="destroyed"; }
    else if (!preview && hp>0 && flight!=null) S.Flight.refreshWingInjury(t);
    return {OverflowRatio=overflowRatio};
};
E.finishCalc <- function(t,sk,h)
{
    local r=h.FHHit, a=r.Attacker, p=h.MV_PropertiesForBeingHit;
    if (r.Settled) return;
    r.Settled=true;
    local hp=0.0,wear=0.0;
    if (r.Mode=="transfer")
    {
        h.DamageInflictedHitpoints=this.round(r.Initial);
        h.DamageArmor=0; h.DamageInflictedArmor=0;
        return;
    }
    if (r.Surface!="")
    {
        local fire=r.Surface=="fire" || r.Surface=="coldfire";
        local c=fire?2:7, val=fire?r.RawArmor:r.Initial;
        if (!r.Sheet.Immune[c])
        {
            local scaled=val*(100-this.percent(r.Sheet,c,0,r.Surface=="fire"))*0.01*r.Mitigation;
            if (fire)
            {
                wear=::Math.minf(val,r.OldArmor);
                hp=::Math.maxf(0.0,0.1*scaled-(r.OldArmor-wear)*::Const.Combat.ArmorDirectDamageMitigationMult);
                if (wear>=r.OldArmor) hp+=::Math.maxf(0.0,0.9*scaled-wear);
            }
            else hp=scaled;
            r.Wear[c]=wear;
            r.HP[c]=hp;
        }
        if (fire && r.Share>0)
            this.mountChannel(t,r,this.part("Fire",val,val,"地火"),::Math.floor(val*r.Share*0.01),0,this.ArmorShare[2],sk);
    }
    if (r.Physical && !r.Block)
    {
        r.BlockedPhysical="FHWard" in h || "FHBone" in h;
        local raw=r.BlockedPhysical ? 0.0:h.RawPostArmorHP;
        if ("PaleMount" in h)
        {
            local m=h.PaleMount;
            raw=::Math.maxf(0.0,raw-m.Share);
            if (m.RiderHP<::Math.round(raw) && m.RiderHP==::Math.floor((::Math.round(raw))*0.5)) raw=m.RiderHP;
        }
        local pierce=this.effectiveWeaponPierce(a,sk);
        local minimum=::Math.min(::Math.round(h.DamageMinimum),::Math.round(h.DamageMinimum*p.DamageReceivedTotalMult));
        hp=::Math.maxf(r.BlockedPhysical?0:minimum,raw*(100-this.percent(r.Sheet,0,pierce))*0.01);
        wear=r.BlockedPhysical ? 0.0 : ::Math.maxf(0.0,h.DamageInflictedArmor);
        r.PhysicalHP=hp; r.PhysicalWear=wear; r.HP[0]=hp; r.Wear[0]=wear;
    }
    local armor=::Math.maxf(0.0,r.OldArmor-wear);
    if (r.Parts.len() && r.Body==::Const.BodyPart.Head && !t.getSkills().hasSkill("injury.brain_damage"))
    {
        local col=r.Parts[0].Col;
        t.getFlags().set("HSC_InjurySource",col==7?"necro":"elemental");
        h.HSC_Element <- true;
    }
    if (r.Mode!="transfer" && this.has(t,"perk.rf_soul_link"))
    {
        local link=t.getSkills().getSkillByID("perk.rf_soul_link").getLink();
        if (this.valid(link) && link.isAlive() && !link.isDying()) r.Link=link;
    }
    r.Parts.sort(@(x,y) x.Col<=>y.Col);
    foreach (v in r.Parts)
    {
        if (r.Block || this.round(hp*(r.Link==null?1.0:0.6))>=r.OldHP) break;
        local col=v.Col, pct=v.Armor<0 ? this.ArmorShare[col] : v.Armor;
        local raw=v.Lo==v.Hi ? v.Lo : ::Math.rand(v.Lo.tointeger(),v.Hi.tointeger());
        if (r.Full && r.Flat>0) raw=::Math.max(1,raw-r.Flat);
        local factor=1.0+this.bonus(a,t,col,r.Mode)*0.01;
        local mounted=0,extra=0;
        if (r.Share>0 && r.State!=null && r.State.Record.Dur>0)
        {
            mounted=::Math.floor(raw*r.Share*0.01);
            extra=::Math.floor(v.Undead*r.Share*0.01);
            local mRes=this.mountChannel(t,r,v,mounted*factor,extra*factor,pct,sk);
            if (mRes!=null && mRes.OverflowRatio>0.0)
            {
                mounted=::Math.max(0,mounted-::Math.floor(mounted*mRes.OverflowRatio));
                extra=::Math.max(0,extra-::Math.floor(extra*mRes.OverflowRatio));
            }
        }
        if (r.Sheet.Immune[col]) continue;
        raw=raw-mounted+(this.undead(t) ? v.Undead-extra : 0);
        local pen=(col==3 || col==7) && this.has(a,"perk.bgp_necro_grandmaster") && r.Full ? 15 : 0;
        local val=raw*factor*(1.0-this.percent(r.Sheet,col,pen,r.Mode=="ground")*0.01)*r.Mitigation;
        local out=this.distribute(val,armor,pct,pct==100);
        armor-=out.Wear; hp+=out.HP; wear+=out.Wear;
        r.HP[col]+=out.HP; r.Wear[col]+=out.Wear;
        if (v.Stack && col>=2 && out.Wear+out.HP>=this.StackMinDamage-0.001 && r.Mode=="direct" && r.Stacks.find(col)==null) r.Stacks.push(col);
    }
    // Defer the mount minimum until all elemental components have been processed.
    if ("FractionalMountLoss" in r && r.MountHP==0 && r.State!=null && r.State.Record.Dur>0
        && !r.Block && (!("PaleMount" in h) || h.PaleMount.DurabilityLoss==0) && this.minimumDamage())
    {
        --r.State.Record.Dur;
        ++r.MountHP;
        if (r.State.Record.Dur<=0) { r.State.Destroyed=true; r.State.PendingDismount="destroyed"; }
        else if (::PaleSovereign.Flight.getState(t)!=null) ::PaleSovereign.Flight.refreshWingInjury(t);
    }
    if (r.Block) hp=0.0;
    if (r.Nonlethal) hp=::Math.minf(hp,::Math.max(0,r.OldHP-1));
    if (hp>0 && r.Link!=null)
    {
        // The linked pair shares one rounded total, even when that total is one.
        r.Transfer=this.hpLoss(hp)-this.hpLoss(hp*0.6);
        hp*=0.6;
    }
    local armorWear = ::Math.max(0, ::Math.min(this.round(r.OldArmor), this.round(wear)));
    if (armorWear>0 && h.DamageDirect>=1.0) h.DamageDirect=0.0;
    h.MV_ArmorRemaining=::Math.max(0,this.round(r.OldArmor)-armorWear);
    r.Absorbed=r.Block || r.BlockedPhysical;
    h.DamageInflictedHitpoints=this.hpLoss(hp);
    h.DamageInflictedArmor=armorWear;
    h.DamageArmor=armorWear;
    r.Overkill=::Math.max(0,h.DamageInflictedHitpoints-r.OldHP);
};
E.after <- function(t,a,sk,h,r)
{
    if (r==null || !r.Settled) return;
    if (r.Block) {r.Applied=0;r.ArmorApplied=0;return;}
    local alive=this.valid(t) && t.isAlive() && !t.isDying();
    r.Applied=alive ? ::Math.max(0,r.OldHP-t.getHitpoints()) : r.OldHP;
    if (r.Action!=null && this.valid(t))
    {
        local ledger=this.forTarget(r.Action,t);
        ledger.Applied <- r.Applied;
        ledger.PhysicalApplied <- ::Math.min(this.hpLoss(r.PhysicalHP),r.Applied);
    }
    r.ArmorApplied=alive ? this.round(::Math.maxf(0.0,r.OldArmor-t.getArmor(r.Body))) : h.DamageInflictedArmor;
    if (r.Mode=="transfer") return;
    if (alive && r.Applied>0 && this.has(t,"effects.mummy_miasma_aura"))
        t.getSkills().getSkillByID("effects.mummy_miasma_aura").countLoss(r.Applied);
    if (alive && r.Applied>0 && "onElementalLoss" in this) this.onElementalLoss(t,r);
    if (r.Transfer>0 && this.valid(r.Link) && r.Link.isAlive() && !r.Link.isDying())
        this.deal(r.Link,a,sk,1,r.Transfer,"transfer",0,false,r.Action);
    if (this.valid(t) && r.State!=null && r.MountHP+r.MountArmor>0) ::PaleSovereign.Mounts.reportDamage(t,r.State,r.MountHP,r.MountArmor);
    if (!alive) return;
    if (r.Parts.len() && !t.isHiddenToPlayer() && (r.Applied || h.DamageInflictedArmor>0))
    {
        local text="", accumulated=0.0, shown=0;
        foreach (i,n in r.HP)
        {
            if (n+r.Wear[i]<=0) continue;
            accumulated+=n;
            local subtotal=::Math.min(h.DamageInflictedHitpoints,this.hpLoss(accumulated));
            text+=" "+this.Names[i]+" "+this.round(r.Wear[i])+"甲/"+(subtotal-shown)+"血";
            shown=subtotal;
        }
        if (text!="") ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(t)+"【"+(this.valid(sk)?sk.getName():r.Parts[0].Source)+"】"+text);
    }
    if (r.Mode!="direct" || h.DamageInflictedHitpoints>=r.OldHP || !t.isAlive() || t.isDying()) return;
    if (r.Applied>0 || h.DamageInflictedArmor>0)
    {
        if ("FrostPush" in r && !t.getSkills().hasSkill("effects.pale_frost_unbalance"))
            t.getSkills().add(::new("scripts/skills/effects/pale_frost_unbalance_effect"));
        this.afterWear(t,a,sk,r);
        foreach (c in r.Stacks) this.stack(t,a,sk,c,r.Action,r.Body);
    }
    if (r.Share && r.BoneArmor && this.valid(a) && this.valid(sk) && !sk.isRanged() && !a.isAlliedWith(t)
        && (r.MountHP+r.MountArmor>0 || ("PaleMount" in h && h.PaleMount.DurabilityLoss+h.PaleMount.SaddleShare+h.PaleMount.SaddleBlock>0)))
    {
        local row=this.forTarget(r.Action,t);
        if (!("Bone" in row.Used))
        {
            row.Used.Bone <- true;
            this.deal(a,t,null,7,::Math.rand(8,12),"reflect",0,false,r.Action);
        }
    }
};
E.deal <- function(t,a,sk,col,amount,mode="direct",armor=-1,stack=true,action=null,share=false,nonlethal=false,body=null)
{
    if (!this.valid(t) || !t.isAlive() || t.isDying() || !t.isPlacedOnMap() || amount<=0) return 0;
    local h=clone ::Const.Tactical.HitInfo, before=t.getHitpoints();
    h.DamageRegular=amount; h.DamageArmor=0; h.DamageDirect=1.0; h.DamageFatigue=0;
    h.BodyPart=body==null?::Const.BodyPart.Body:body; h.BodyDamageMult=1.0;
    h.Injuries=null; h.InjuryThresholdMult=0.0; h.FatalityChanceMult=0.0; h.Tile=t.getTile();
    h.PaleNonPhysical <- true; h.PaleMountPhysical <- false;
    h.FHElem <- this.part(this.Keys[col],amount,amount,this.Names[col],0,stack,armor);
    h.FHMode <- mode; h.FHSplit <- share; h.FHNonlethal <- nonlethal;
    h.FHAction <- action==null ? this.getAction(sk) : action;
    if (mode!="direct") h.FHNoGuard <- true;
    t.onDamageReceived(this.valid(a)?a:null,this.valid(sk)?sk:null,h);
    if ("FHHit" in h) return h.FHHit.Applied;
    return this.valid(t) && t.isAlive() ? ::Math.max(0,before-t.getHitpoints()) : before;
};
E.applyElementalEffect <- function(t,a,sk,school,n,part,stack=true)
{
    local col=this.Keys.find(school);
    if (col==null || col<2 || !this.enabled()) return 0;
    return this.deal(t,a,sk,col,n,"direct",-1,stack,null,false,false,part);
};
E.HooksMod.hook("scripts/skills/perks/perk_rf_soul_link", function(q)
{
    q.onUpdate = @(__original) function(p) { if (!E.enabled()) __original(p); };
    q.onDamageReceived = @(__original) function(a,hp,armor)
    {
        if (!E.enabled()) __original(a,hp,armor);
        else this.m.TransferInfo=null;
    };
});
E.HooksMod.hook("scripts/skills/effects/rf_dented_armor_effect",function(q)
{
    q.onTurnEnd = @(__original) function()
    {
        __original();
        if ("FHExpiry" in this.m && ::Time.getRound()>=this.m.FHExpiry)
        {
            delete this.m.FHExpiry;
            if (!("FHOriginal" in this.m)) this.removeSelf();
        }
    };
});
