this.fh_frontier_action <- ::inherit("scripts/skills/skill",{
    m={ Key="", Def=null, Until=-1, Secondary=false },
    function init(key)
    {
        local row=::PaleSovereign.FH.Actions[key], mode=row[6];
        this.m.Key=key;this.m.Def=row;
        this.m.ID="actives."+key;
        this.m.Name=row[0];
        this.m.Description=row[8];
        this.m.Icon="skills/fh_"+row[7]+".png";
        this.m.IconDisabled="skills/fh_"+row[7]+"_sw.png";
        this.m.Type=::Const.SkillType.Active;
        this.m.Order=::Const.SkillOrder.OffensiveTargeted;
        this.m.IsActive=true;this.m.IsStacking=false;this.m.IsSerialized=false;
        this.m.IsTargeted=mode!="call" && mode!="pulse" && mode!="wake";
        this.m.IsAttack=mode!="call" && mode!="bless" && mode!="wake";
        this.m.IsAOE=mode=="arc" || mode=="line" || mode=="pulse" || mode=="call";
        this.m.IsRanged=mode=="spell" || mode=="throw";
        this.m.IsUsingHitchance=this.m.IsAttack && mode!="spell";
        this.m.IsWeaponSkill=row.len()==9 && this.m.IsAttack && !this.m.IsRanged;
        this.m.IsIgnoredAsAOO=true;this.m.IsDoingForwardMove=false;
        this.m.IsVisibleTileNeeded=this.m.IsTargeted;
        this.m.ActionPointCost=row[1];this.m.FatigueCost=row[2];
        this.m.MinRange=row[4];this.m.MaxRange=row[5];
        this.m.DirectDamageMult=row.len()>9?row[9][3]:0.0;
        if (this.m.DamageType==null) this.m.DamageType=::MSU.Class.DamageType();
        this.m.DamageType.clear();
        this.m.DamageType.add(this.m.IsWeaponSkill && key!="orc_ironscar_slam" && key!="fh_skull_crush" ? ::Const.Damage.DamageType.Cutting : ::Const.Damage.DamageType.Blunt);
    }
    function getItem()
    {
        if (!this.m.IsWeaponSkill || this.getContainer()==null) return null;
        return ::Elemental.equipped(this.getContainer().getActor(),::Const.ItemSlot.Mainhand);
    }
    function getTooltip()
    {
        local ret=this.m.IsWeaponSkill?this.getDefaultTooltip():this.getDefaultUtilityTooltip();
        if (this.m.Def[3]>0) ret.push({id=19,type="text",icon="ui/icons/action_points.png",text="冷却 "+this.m.Def[3]+" 回合。"+(this.m.Until>::Time.getRound()?"尚需 "+(this.m.Until-::Time.getRound())+" 回合。":"")});
        return ret;
    }
    function onCombatStarted() { this.m.Until=-1;this.m.Secondary=false; }
    function onCombatFinished() { this.m.Until=-1; }
    function isUsable()
    {
        if (!this.skill.isUsable() || this.m.Until>::Time.getRound()) return false;
        local a=this.getContainer().getActor(), f=::PaleSovereign.FH, m=::PaleSovereign.Mounts, k=this.m.Key;
        if (!f.frontLive(a)) return false;
        if (this.m.IsWeaponSkill && this.getItem()==null) return false;
        if (k=="fh_wolf_howl") return f.isWolf(a) && m.isMounted(a);
        if (k=="fh_eagle_dive") return f.diveWeapon(a)!=null;
        if (k=="fh_ancestor_chop") return this.getItem().isWeaponType(::Const.Items.WeaponType.Axe) && this.getItem().isItemType(::Const.Items.ItemType.TwoHanded);
        if (k=="orc_flayer_rend") return a.getFlags().get("FH_ScarKit")=="dual" && this.getItem().isWeaponType(::Const.Items.WeaponType.Cleaver);
        if (k=="orc_reaver_hook_slash")
        {
            local race=a.getSkills().getSkillByID("racial.orc_feral_reaver");
            return m.isMounted(a) && race!=null && race.m.Steps>=2;
        }
        if (k=="pale_mount_mammoth_sweep") return f.mammothState(a)!=null && m.getMountFatigueAvailable(a)>=18;
        if (k=="pale_conqueror_awaken_guard") return f.canAwaken(a);
        if (k=="pale_conqueror_imperial_edict") return a.getFlags().getAsInt("FH_EmperorPhase")!=2;
        return true;
    }
    function onVerifyTarget(from,to)
    {
        if (from==null || to==null) return false;
        local d=this.m.Def, a=this.getContainer().getActor(), f=::PaleSovereign.FH, dist=from.getDistanceTo(to);
        if (d[5]==0) return from.ID==to.ID;
        if (!to.IsOccupiedByActor || dist<d[4] || dist>d[5]) return false;
        local t=to.getEntity();
        if (!f.frontLive(t)) return false;
        if (d[6]=="bless") return a.isAlliedWith(t) && t.getHitpoints()>12 && t.getSkills().hasSkill("racial.orc_scarhide");
        if (a.isAlliedWith(t)) return false;
        if (d[6]=="throw")
        {
            local sk=f.diveWeapon(a);
            return !::PaleSovereign.Flight.isAirborne(t) && sk!=null && sk.isUsableOn(to);
        }
        if (d[6]=="rush") return !::PaleSovereign.Flight.isAirborne(t) && f.rushLanding(a,to,this.m.Key)!=null;
        if (d.len()>9 && ::PaleSovereign.Flight.isAirborne(t)) return false;
        return d[6]=="spell" || ::Math.abs(from.Level-to.Level)<=1;
    }
    function onAnySkillUsed(sk,t,p)
    {
        if (sk!=this) return;
        local k=this.m.Key, a=this.getContainer().getActor(), f=::PaleSovereign.FH, row=this.m.Def;
        if (row.len()>9)
        {
            local hit=row[9], min=hit[0], max=hit[1];
            if (k=="pale_mount_mammoth_sweep")
            {
                local st=f.mammothState(a);
                if (st!=null && st.Mount.Tier==4) {min=38;max=54;}
            }
            p.DamageRegularMin=min;p.DamageRegularMax=max;p.DamageArmorMult=hit[2]*(k=="pale_mount_mammoth_sweep" && f.mammothTrait(f.mammothState(a),"worn_tusks")?0.85:1.0);
            p.DamageDirectAdd=0.0;
        }
        if (k=="fh_ancestor_chop") p.DamageArmorMult*=1.20;
        if (k=="orc_ironscar_slam") p.DamageArmorMult*=1.25;
        if (k=="orc_scar_pounce") p.MeleeSkill+=8;
        if (k=="orc_reaver_hook_slash") p.DamageTotalMult*=1.15;
        if (k=="orc_flayer_rend")
        {
            p.DamageTotalMult*=0.70;
            if (this.m.Secondary && t!=null && f.openFlesh(t)) p.DamageDirectAdd+=0.20;
        }
    }
    function onTargetHit(sk,t,part,hp,armor)
    {
        if (sk!=this || !::PaleSovereign.FH.frontLive(t)) return;
        ::PaleSovereign.FH.frontHit(this.getContainer().getActor(),this,t,part,hp,armor);
    }
    function onUse(a,tile)
    {
        local key=this.m.Key, f=::PaleSovereign.FH, mode=this.m.Def[6];
        if (!this.onVerifyTarget(a.getTile(),tile)) return false;
        local used=true;
        switch(mode)
        {
            case "call": used=f.frontCall(a,key);break;
            case "wake": used=f.awaken(a,this);break;
            case "bless":
                local ally=tile.getEntity();
                ally.setHitpoints(ally.getHitpoints()-12);
                f.frontStatus(ally,"boiling_blood",2);break;
            case "spell":
                local t=tile.getEntity();
                if (::Elemental.enabled()) ::Elemental.deal(t,a,this,7,::Math.rand(18,28));
                else f.frontRaw(a,t,this,::Math.rand(18,28));
                if (f.frontLive(t) && !t.getCurrentProperties().IsImmuneToBleeding) t.getSkills().add(::new("scripts/skills/effects/bleeding_effect"));
                break;
            case "throw":
                local real=f.diveWeapon(a);
                used=real!=null && real.use(tile);
                break;
            case "rush": used=f.frontRush(a,this,tile);break;
            case "hit":
                local enemy=tile.getEntity();
                this.m.Secondary=false;
                this.attackEntity(a,enemy);
                if (key=="orc_flayer_rend" && f.adjacent(a,enemy))
                {
                    this.m.Secondary=true;
                    this.attackEntity(a,enemy);
                    this.m.Secondary=false;
                }
                break;
            default:
                local list=f.frontArc(a,tile,mode);
                if (!list.len()) return false;
                if (key=="pale_mount_mammoth_sweep") ::PaleSovereign.Mounts.addMountFatigue(a,18);
                foreach (unit in list) if (f.frontLive(a) && f.frontLive(unit)) this.attackEntity(a,unit);
                break;
        }
        if (used) this.m.Until=::Time.getRound()+this.m.Def[3];
        return used;
    }
});
