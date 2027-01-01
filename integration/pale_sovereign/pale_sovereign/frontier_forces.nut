local S=::PaleSovereign,F=S.FH,M=S.Mounts;
F.FrontierLines <- {
    barbarian=[
        ["冻原掠袭队","thrall",25,"marauder",35,"axe_hurler",15,"warhound",15,"skald",10],
        ["猛犸铁蹄重骑队","mammoth",10,"ironbreaker",30,"chosen",25,"marauder",20,"beastmaster",15],
        ["寒岭鹰狼猎队","eagle_rider",28,"eagle_beast",12,"wolf_marauder",25,"firstborn",20,"frost_unhold",15],
        ["极北血誓破城军","mammoth",10,"frost_unhold",10,"ironbreaker",30,"chosen",30,"eagle_rider",10,"drummer",10]],
    orc_bloodfang=[["血牙黑铁破城潮","warrior",40,"boar",20,"rock_guard",15,"young",15,"warlord",5,"berserker",5]],
    orc_mirefang=[["沼林巡猎队","young",10,"warrior",45,"berserker",15,"sky_raider",20,"dragon_beast",5,"bog_guard",5],
        ["腐鳞飞龙毒巫潮","warrior",45,"berserker",15,"sky_raider",25,"dragon_beast",5,"bog_guard",5,"shaman",5],
        ["腐鳞血誓军","warrior",37,"berserker",16,"sky_raider",25,"dragon_beast",6,"bog_guard",6,"shaman",6,"warlord",4]],
    orc_skullsplitter=[["赤疤铁躯狂袭潮","bone_flayer",30,"ironscar_ravager",25,"scar_snatcher",20,"feral_boar_reaver",15,"crimson_chanter",10]],
    undead=[["古帝军团铁壁","legion_med",30,"veteran_pole",25,"honor_guard",20,"decanus",15,"aux_light",10],
        ["暗夜血族猎杀队","undead_vampire",35,"vampire_lord",10,"undead_bat",15,"honor_guard",20,"ghost",20],
        ["黑石冥界镇压军","honor_guard",28,"veteran_pole",20,"centurion",10,"priest",15,"legatus",5,"undead_vampire",15,"gargoyle",7],
        ["古帝不朽军团","legion_med",20,"honor_guard",25,"veteran_pole",20,"decanus",10,"centurion",10,"legatus",5,"priest",10]]
};
F.WeakLimit <- { young=[60,40,25,10,5,0], scar_snatcher=[40,30,20,10,5,0], skirmisher=[55,45,35,20,10,5], thrall=[55,40,25,10,5,0],
    aux_light=[50,40,25,10,5,0], zombie=[75,60,45,30,15,10], draugr_thrall=[50,35,25,10,5,0] };
F.weakMaximum <- function(role,count,day,elite=false)
{
    if (!(role in this.WeakLimit)) return count;
    local index=this.lineEra(day), pct=this.WeakLimit[role][index];
    if (elite && index>=3) pct=index==3?pct/2:0;
    return count*pct/100;
};
F.frontierFoot <- function(h,i=0)
{
    if (h.Kind=="barbarian") return i%4==1?"axe_hurler":"marauder";
    if (h.Kind=="undead") return i%3==1?"veteran_pole":"legion_med";
    if (h.Kind=="orc_skullsplitter") return "bone_flayer";
    return i%5==3?"berserker":"warrior";
};
F.frontierReady <- function(h,u)
{
    if (h==null || h.Destroyed || h.Frozen || u.SourceEpoch!=h.Epoch || h.Owner!=u.SourceOwnerUID) return false;
    local d=this.resolveUnit(h,u);
    if (d.Mount!=u.Mount || d.Role!=u.Role) return false;
    if (u.Role in this.IndependentPrice)
    {
        local p=this.beastPool(h,this.IndependentPrice[u.Role]);
        if (p==null || !this.supplied(h,p)) return false;
    }
    if (u.Role=="shaman" && h.Kind=="orc_mirefang" && !this.operating(h,2)) return false;
    if ((u.Role=="vampire_lord" || u.Role=="priest") && h.Kind=="undead" && !this.operating(h,0)) return false;
    if (u.Mount=="") return true;
    local pool=this.beastPool(h,u.Mount);
    return pool!=null && this.supplied(h,pool) && M.Enemies.isEnemyMountsEnabled() && u.Mount in M.Mounts;
};
F.frontRoll <- function(seed,slot,tag)
{
    local v=(seed%99991+slot*3571+tag*1531)%99991;
    return ((v*17389+4357)%99991)%100;
};
F.frontLine <- function(h,kind,crisis,seed)
{
    local k=h.Kind,d=this.D.Day, large=this.missionClass(kind)>=3;
    if (k=="orc_mirefang") return crisis?2:large?1:0;
    if (this.isTribe(k)) return 0;
    local row=clone this.LineWeights[this.lineEra(d)];
    if (k=="barbarian")
    {
        if (crisis && large) return 3;
        if (!this.operating(h,0) || !large && kind!="raid" || d<60) row[1]=0;
        if (!this.operating(h,1) || !S.Flight.isEnabled() || d<65) row[2]=0;
        if (!large) row[3]=0;
    }
    if (k=="undead")
    {
        if (crisis && large) return kind=="counter"?2:3;
        if (::World.getTime().IsDaytime || !this.operating(h,0)) row[1]=0;
        row[2]=0;row[3]=0;
    }
    if (d>30 && row[2]>0 && S.Difficulty.getIntensityScalar()>1.0) {row[0]-=5;row[2]+=5;}
    local roll=seed%(row[0]+row[1]+row[2]+row[3]);
    foreach (i,v in row) { roll-=v; if (roll<0) return i; }
    return 0;
};
F.supportLimits <- function(n,large,crisis)
{
    local cap=crisis?32:20, span=::Math.min(cap,n);
    return { Air=::Math.min(crisis?8:large?5:4,n*(large||crisis?25:20)/100),
        Total=span*(crisis?12:large?7:5)/cap, Elite=span*(crisis?6:large?4:2)/cap };
};
F.shamanSlots <- function(n,day,strength,authorized,seed)
{
    if (!authorized || day<45 || strength<250 || n<15) return 0;
    local slots=n>=30?2:1, count=0;
    for (local i=0;i<slots;++i) if (this.frontRoll(seed,i,6)<(day<60?40:60)) ++count;
    return count;
};
F.tribalSplit <- function(n)
{
    local ret=[0,0,0];
    foreach (v in this.seats(["血誓联军",0,40,1,35,2,25],n)) ++ret[v];
    return ret;
};
F.frontTemplate <- function(h,kind,n,index,crisis,seed,budget,plain=false,total=null)
{
    local k=h.Kind, slots=this.seats(this.FrontierLines[k][index],n), d=this.D.Day, big=this.missionClass(kind)>=3;
    local o={}, result=[], riders=M.Enemies.isEnemyMountsEnabled(), air=S.Flight.isEnabled(), joint=kind=="joint";
    local support=this.supportLimits(n,big,crisis), flies=0, experts=0, mams=0, magic=0, heavies=0, trolls=0;
    local sc=this.shamanSlots(total==null?n:total,d,budget,big,seed);
    if (joint) sc=::Math.min(1,sc);
    local small=0, mammothLimit=crisis && n>=24?3:big || index==1?2:d>=101 && this.frontRoll(seed,0,2)<5?1:0;
    if (k=="orc_mirefang")
    {
        // Reserve legal shaman and beast slots before drawing airborne riders.
        local allowed=d>100?support.Total : ::Math.min(3,n/2), q=[];
        for (local i=0;i<::Math.min(sc,allowed);++i) q.push("shaman");
        if (air && this.operating(h,0) && d>=30 && budget>=115 && this.frontRoll(seed,0,17)<(d>=45 && budget>=300?75:60))
        {
            for (local j=0;j<(crisis && n>=30?2:1) && q.len()<allowed;++j)
                q.push(j==0 && d>=65 && budget>=160 && this.frontRoll(seed,j,8)<(d>=100?45:25)?"dragon_beast":"dragon_whelp");
        }
        for (local i=0;i<support.Air && q.len()<allowed && riders && air && d>=50 && budget>=210;++i)
            q.push(d>=85 && budget>=300 && this.frontRoll(seed,i,9)<(d>=150?40:35)?"wyvern_rider":"sky_raider");
        local j=0;
        foreach (i,r in slots) if (r=="sky_raider" || r=="dragon_beast" || r=="shaman") slots[i]=j<q.len()?q[j++]:"warrior";
        foreach (i,r in slots) if (r=="warrior" && j<q.len()) slots[i]=q[j++];
    }
    if (k=="orc_bloodfang" && sc>0)
        for (local i=0;i<sc && i<slots.len();++i) slots[i]="shaman";
    if (k=="barbarian" && index==0 && mammothLimit==1 && slots.len()>0) slots[0]="mammoth";
    foreach (i,key in slots)
    {
        local role=key, mid="", roll=this.frontRoll(seed,i,3), champ=big && d>=101 && i==0 && roll<30;
        local core=this.frontierFoot(h,i);
        if (role in this.WeakLimit && small++>=this.weakMaximum(role,n,d,big || crisis)) role=core;
        if (k=="barbarian")
        {
            if (role=="mammoth")
            {
                if (++mams>mammothLimit || !this.operating(h,0) || budget<240 || d<60) role="ironbreaker";
                else if (mams==2) role="battle_mammoth";
                else if (!riders) role="chosen";
                else { role=mams==1 && big?"lord":"chosen";mid="tundra_mammoth"; }
            }
            if (role=="eagle_rider") { if (++flies>(index==2?5:2) || !air || !riders || d<65 || budget<260) role="axe_hurler";else mid="frost_eagle_mount"; }
            if (role=="wolf_marauder") { if (i%3==1) role="warhound";else if (riders && d>=30) mid="tamed_direwolf"; }
            if (role=="firstborn" && i%2==1) role="skald";
            if (role=="beastmaster" && i%2==0 || role=="skald" && i%3==0) role="drummer";
            if (role=="drummer" && i%2==1 && index==3) role="axe_hurler";
            if (index==3 && role=="chosen" && i%3==2) role="firstborn";
        }
        else if (k=="orc_bloodfang")
        {
            if (role=="boar") { role="warrior"; if (d>=35 && riders && this.operating(h,0)) mid=d>=70 && budget>=240?"ironmane_boar":"war_boar"; }
            if (role=="rock_guard" && (++trolls>3 || budget<240)) role=core;
            if (role=="warlord" && (!big || d<60)) role=core;
        }
        else if (k=="orc_mirefang")
        {
            if (role=="bog_guard" && (++trolls>3 || budget<200)) role=core;
            if (role=="shaman" || role=="wyvern_rider" || role=="dragon_beast")
                if (++experts>support.Elite && d>100) role=role=="wyvern_rider"?"sky_raider":role=="dragon_beast"?"dragon_whelp":core;
            if (role=="wyvern_rider") mid="wyvern_tamed";
            if (role=="sky_raider") mid="wyvern_young";
        }
        else if (k=="orc_skullsplitter")
        {
            if (role=="ironscar_ravager" && (++heavies>5 || d<40)) role="bone_flayer";
            if (role=="crimson_chanter" && (++magic>(big && !joint?2:1) || d<35)) role="bone_flayer";
            if (role=="feral_boar_reaver")
            {
                if (d<35 || !riders || !this.operating(h,1) || ++flies>4) role="bone_flayer";
                else mid=champ?"ironmane_boar":"war_boar";
            }
        }
        else
        {
            if (i==0 && crisis && big && !plain) role="legatus";
            if (role=="decanus" && i%2==1) role="centurion";
            if (role=="centurion" && riders && d>=45 && this.operating(h,2)) mid=d>=105 && i%2==0?"gilded_necroserpent":"bone_warhorse";
            if (!this.operating(h,1) && (role=="honor_guard" || role=="veteran_pole") && i%2==0) role="legion_med";
            if (role=="ghost" && d>=65 && i%2==1) role="banshee";
        }
        if (joint && (role=="rock_guard" || role=="bog_guard") && trolls>(k=="orc_bloodfang"?2:1)) role=core;
        if (plain) { role=core;mid="";champ=false; }
        local promoted=i==0 && this.isTribe(k) && ("NewWarlord" in this.tribeLedger(k)) && this.tribeLedger(k).NewWarlord;
        if (promoted) {role="warlord";mid="";champ=true;}
        if (big && this.isTribe(k) && this.tribeLedger(k).Revenge!="" && i==0 && d>=45 && n>=14)
            {role=k=="orc_skullsplitter"?"ironscar_ravager":"warlord";mid="";champ=true;}
        local t=role in this.Troop[k]?this.Troop[k][role]:null;
        if (t!=null && t in ::Const.World.Spawn.Troops && "StartingResourceMin" in ::Const.World.Spawn.Troops[t]
            && ::Const.World.Spawn.Troops[t].StartingResourceMin>budget || role=="eagle_rider" && d<65 || role=="lord" && mid!="" && budget<340)
        { role=core;mid="";champ=false; }
        local u=this.unit(h,role,mid,champ);
        if (!this.frontierReady(h,u)) u=this.unit(h,core);
        if (promoted && u.Role=="warlord") u.FrontTitle <- k=="orc_bloodfang"?"血牙碾铁者":k=="orc_mirefang"?"腐鳞猎龙者":"赤疤剥颅者";
        local price=this.priceUnit(h,u.Role,u.Mount,u.Champion,u.Bloodline);
        if (price==null) return null;
        local check=clone o; this.plus(check,price.Cost);
        if (!this.quote(h,check) && !plain)
        {
            u=this.unit(h,core);
            price=this.priceUnit(h,core);
            check=clone o; this.plus(check,price.Cost);
        }
        if (!this.quote(h,check)) return null;
        o=check;this.chargeUnit(h,u,price);
        result.push(u);
    }
    return {Members=result,Cost=o,Count=n,Line=index,Power=this.formationPower(result)};
};

// Start with an affordable native formation. Reuse its seed and doctrine on every
// size trial. A joint army gets one combined power ceiling and exact tribal shares.
F.frontField <- function(src,kind,n,lines,crisis,seed,tier,plain)
{
    local d=this.D.Day, k=this.missionClass(kind), joint=kind=="joint", owner=this;
    local draw=function(size)
    {
        local shares=joint?owner.tribalSplit(size):[size], quotes=[], power=0.0;
        local strength=size*(d<=30?16:d<=60?22:d<=100?28:36);
        foreach (i,key in src)
        {
            local q=owner.frontTemplate(owner.getHub(key),kind,shares[i],lines[i],crisis,seed+i*431,strength,plain,size);
            if (q==null || q.Count!=shares[i]) return null;
            quotes.push(q);
            power+=q.Power;
        }
        return {Quotes=quotes,Power=power,Count=size};
    };
    local best=draw(n);
    if (best==null) return null;
    local raw=best.Power, pressure=S.Difficulty.fieldPressure(d);
    local budget=S.Difficulty.applySoftCap(raw,raw*(S.Difficulty.getArmyMult(d)+tier*0.05),"party",d).Effective;
    local cap=k==1?28:k==2?34:crisis?44:40;
    local top=::Math.min(cap,n+::Math.floor(n*pressure*(crisis && k>=3?0.40:0.35)).tointeger());
    local low=n+1, size=top;
    while (low<=top && budget>raw)
    {
        local trial=draw(size);
        if (trial==null || trial.Power>budget) top=size-1;
        else
        {
            if (trial.Power>=best.Power) best=trial;
            low=size+1;
        }
        size=(low+top)/2;
    }
    best.Budget <- budget;
    best.Base <- raw;
    if (!plain && d>100)
        foreach (i,key in src) this.frontAdapt(this.getHub(key),kind,best.Quotes[i],best,crisis);
    return best;
};

// Replace ordinary foot troops only. Never displace a leader, mount or specialist.
F.frontAdapt <- function(h,kind,q,army,crisis)
{
    local d=this.D.Day, choices=this.counterChoices(h,d);
    if (choices.len()==0) return;
    local n=q.Count, big=this.missionClass(kind)>=3, joint=kind=="joint", counts={}, changed=0;
    local free=[], support=this.supportLimits(n,big,crisis), air=0, special=0, elite=0;
    foreach (i,u in q.Members)
    {
        if (!(u.Role in counts)) counts[u.Role] <- 0;
        ++counts[u.Role];
        if (u.Role=="sky_raider" || u.Role=="wyvern_rider") ++air;
        if (["sky_raider","wyvern_rider","dragon_beast","dragon_whelp","shaman"].find(u.Role)!=null) ++special;
        if (["wyvern_rider","dragon_beast","shaman"].find(u.Role)!=null) ++elite;
        if (i>0 && !u.Boss && !u.Champion && u.Mount=="" &&
            ["thrall","marauder","axe_hurler","chosen","ironbreaker","firstborn","young","warrior","berserker","scar_snatcher","bone_flayer","legion_med","aux_light","veteran_pole","honor_guard","ghost","undead_vampire"].find(u.Role)!=null)
            free.push(i);
    }
    local caps={rock_guard=joint?2:3,bog_guard=joint?1:3,ironscar_ravager=5,feral_boar_reaver=4,
        crimson_chanter=big && !joint?2:1,shaman=!big || army.Count<15?0:joint || n<30?1:2};
    foreach (r in choices)
    {
        local spec=this.counterUnit(h,r.Key,0,kind), role=spec[0], mid=spec[1];
        if (role=="sky_raider" && (!S.Flight.isEnabled() || !this.operating(h,0)) ||
            mid=="war_boar" && role=="warrior" && !this.operating(h,0) ||
            (role=="veteran_pole" || role=="honor_guard") && !this.operating(h,1)) continue;
        if (!(role in counts)) counts[role] <- 0;
        for (local j=0;j<n*r.Percent/100 && changed<n*(d<=150?15:20)/100;++j)
        {
            // At full specialist strength the Scar clan can still refit ordinary flayers.
            if (h.Kind=="orc_skullsplitter" && (role=="bone_flayer" || counts[role]>=caps[role] ||
                role=="feral_boar_reaver" && (!this.operating(h,1) || !M.Enemies.isEnemyMountsEnabled())))
            {
                local kit=r.Key=="ranged" || r.Key=="air"?"shield":r.Key=="armor" || r.Key=="heavy" || r.Key=="giant"?"axe":r.Key=="undead"?"dual_axe":"dual";
                for (local at=free.len()-1;at>=0;--at)
                {
                    local old=q.Members[free[at]];
                    if (old.Role!="bone_flayer" || old.ScarKit==kit) continue;
                    old.ScarKit=kit;
                    free.remove(at);
                    ++changed;
                    break;
                }
                continue;
            }
            if (role in caps && counts[role]>=caps[role]) break;
            if (role=="sky_raider" && (air>=support.Air || special>=support.Total) ||
                role=="shaman" && h.Kind=="orc_mirefang" && (special>=support.Total || elite>=support.Elite)) break;
            local u=this.unit(h,role,mid);
            if (!this.frontierReady(h,u)) break;
            local p=this.priceUnit(h,role,mid,false,u.Bloodline);
            if (p==null) break;
            local power=this.rolePower(h,u), placed=false;
            for (local at=free.len()-1;at>=0;--at)
            {
                local slot=free[at], old=q.Members[slot];
                if (old.Role==role && old.Mount==mid || this.FrontAnti[h.Kind][choices[0].Key]==old.Role && r!=choices[0]) continue;
                local delta=power-this.rolePower(h,old);
                if (army.Power+delta>army.Budget) continue;
                local cost=clone q.Cost;
                foreach (pool,value in old.Paid) cost[pool]-=value;
                this.plus(cost,p.Cost);
                if (!this.quote(h,cost)) continue;
                this.chargeUnit(h,u,p);
                q.Cost=cost;
                q.Members[slot]=u;
                q.Power+=delta;
                army.Power+=delta;
                --counts[old.Role];
                ++counts[role];
                if (role=="sky_raider") { ++air; ++special; }
                if (role=="shaman") { ++special; ++elite; }
                ++changed;
                free.remove(at);
                placed=true;
                break;
            }
            if (!placed) break;
        }
    }
};

F.bloodOathReady <- function()
{
    if (!this.isCrisis("greenskins") || !this.on("OrcHub")) return false;
    local z=this.frontierState();
    if (z.Pacts.len()!=3) return false;
    foreach (p in z.Pacts)
        if (!p.Alliance || p.Until>this.D.Day || !this.allied(this.getHub(p.A),this.getHub(p.B))) return false;
    foreach (k in this.Tribes) if (!this.freshHome(this.getHub(k))) return false;
    return true;
};
F.frontierOrder <- function(h,kind,target,crisis=false)
{
    if (!this.freshHome(h) || target==null || !this.canDispatch(h,kind,target,crisis)) return this.deferredOrder(h,kind,"capacity_or_site");
    local joint=kind=="joint", k=this.missionClass(kind), d=this.D.Day, band=this.period(d)[k], src=joint?clone this.Tribes:[h.UID];
    if (joint && (!this.isTribe(h.Kind) || !this.bloodOathReady())) return this.deferredOrder(h,kind,"no_oath");
    local tier=this.tier(h,d,k>=3), lo=band[0], hi=band[1];
    if (k>=3) { lo=::Math.min(lo,24);hi=::Math.min(32,hi); }
    if (crisis && h.Kind=="barbarian" && kind=="expedition") {lo=24;hi=32;}
    if (hi<lo || lo<=0) return this.deferredOrder(h,kind,"day_band");
    local z=this.frontierState(), id=h.UID+"."+kind+"."+target.getID();
    if (!("Draws" in z) || z.Draws.Day!=d) z.Draws <- {Day=d,Rolls={}};
    if (!(id in z.Draws.Rolls)) z.Draws.Rolls[id] <- ::Math.rand(1,99990);
    local seed=z.Draws.Rolls[id], size=lo+seed%(hi-lo+1), names=[], lines=[], floorCost=[], plainCost=[];
    foreach (key in src)
    {
        local a=this.getHub(key);
        if (!this.canDispatch(a,kind,target,crisis) || this.wildDistance(this.site(a).getTile(),target.getTile())==null) return this.deferredOrder(h,kind,"partner_or_route");
        tier=::Math.min(tier,this.tier(a,d,k>=3));
        names.push(a.Name);
        lines.push(this.frontLine(a,kind,crisis,seed));
        // Precompute O(1) per-unit core-pool lower bounds to skip impossible template iterations.
        local prices=this.Prices[a.Kind], pools=this.Pools[a.Kind];
        local f0=prices[this.frontierFoot(a,0)], f3=prices[this.frontierFoot(a,3)];
        local minAny=array(f0.len(),999999), minFoot=array(f0.len(),0);
        for (local j=0;j<f0.len();++j) minFoot[j]=::Math.min(f0[j],f3[j]);
        foreach (role,row in prices)
            if (role!="champion")
                for (local j=0;j<minAny.len() && j<row.len();++j)
                    if (row[j]<minAny[j]) minAny[j]=row[j];
        floorCost.push({Pools=pools,Min=minAny});
        plainCost.push({Pools=pools,Min=minFoot});
    }
    local canAffordShare=function(bounds,shares)
    {
        foreach (i,key in src)
        {
            local a=this.getHub(key), m=shares[i], b=bounds[i];
            for (local j=0;j<b.Min.len();++j)
                if (b.Min[j]>0 && b.Pools[j]!="" && this.available(a,b.Pools[j])<b.Min[j]*m) return false;
        }
        return true;
    };
    if (!canAffordShare(floorCost,joint?this.tribalSplit(lo):[lo])) return this.deferredOrder(h,kind,"budget_or_stock");
    for (local n=size;n>=lo;--n)
    {
        local share=joint?this.tribalSplit(n):[n];
        if (!canAffordShare(floorCost,share)) continue;
        for (local simple=0;simple<2;++simple)
        {
            if (simple>0 && !canAffordShare(plainCost,share)) continue;
            local army=this.frontField(src,kind,n,lines,crisis,seed,tier,simple>0);
            if (army==null) continue;
            local quotes=army.Quotes, squad=[], ok=true, sum=army.Power;
            foreach (q in quotes) squad.extend(q.Members);
            local leader=null;
            if (!joint && !("Transient" in h) && kind=="expedition" && h.Kind!="undead" && !("Continuation" in h)
                && (crisis && "Vanguards" in this.D.Crises && this.D.Crises.Vanguards>=2 || this.D.Day>100 && seed%5==0))
            {
                foreach (u in h.Roster) if (u.Boss && u.Role in this.FrontierLeaders && this.present(h,u) && !(u.Role in z.Bosses))
                {
                    local free=true;
                    foreach (active in this.D.Plans) if ("Personal" in active && active.Personal==u.Role) free=false;
                    if (free) leader=u;
                    break;
                }
                if (leader!=null)
                {
                    local prev=squad[0], detached=clone leader, d=this.resolveUnit(h,leader);
                    detached.Mount=d.Mount;
                    detached.LeaderOrigin <- h.UID;
                    detached.HomeMount <- leader.Mount;
                    foreach (currency,amount in prev.Paid) if (currency in quotes[0].Cost) quotes[0].Cost[currency]-=amount;
                    squad[0]=detached;
                    sum=this.formationPower(squad);
                }
            }
            local price=this.Levy[tier], crowns=0, uid=this.next("order"), holds={};
            foreach (i,key in src)
            {
                local a=this.getHub(key), quote=quotes[i], cost=clone quote.Cost, ref=uid+"."+a.UID;
                cost.StrategicCrowns <- i+1==src.len()?price-crowns:price*quote.Count/army.Count;
                crowns+=cost.StrategicCrowns;
                if (!this.reserve(a,ref,cost)) { ok=false;break; }
                holds[key] <- {Hold=ref,Cost=cost,Epoch=a.Epoch,Owner=a.Owner,Count=quote.Count,Line=lines[i]};
            }
            if (!ok) { foreach (key,hold in holds) this.cancel(this.getHub(key),hold.Hold);continue; }
            local warning=k>=3 || tier>=2, plan={ UID=uid,Kind=kind,Source=h.UID,Class=k,Target=target.getID(),Crisis=crisis,
                Contributors=src,Holds=holds,Members=squad,Donors=names,Power=sum,Tier=tier,Created=d,Day=d+(warning?5:0),Deadline=d+10,
                State="reserved",Seen=target.isDiscovered(),TargetEpoch=target.getFlags().getAsInt("FH_Epoch"),Frontier=true,Seed=seed,
                Title=joint?"血誓兽潮三部联军":this.FrontierLines[h.Kind][lines[0]][0],TargetFaction=target.getFaction()};
            this.bindRaid(plan,target);
            if (leader!=null) plan.Personal <- leader.Role;
            this.D.Plans[uid] <- plan;
            if (warning) this.report("warning",h,target,plan.Day,0,kind,uid);
            return plan;
        }
    }
    return this.deferredOrder(h,kind,"budget_or_stock");
};
F.validateFrontierOrder <- function(plan,h,dest)
{
    if (!this.freshHome(h) || dest.getFaction()!=plan.TargetFaction || plan.Kind=="joint" && !this.bloodOathReady()) return false;
    if ("Personal" in plan)
    {
        local u=this.findUnit(h.UID,plan.Members[0].UID);
        if (u==null || !this.present(h,u) || u.HP!=plan.Members[0].HP || u.Durability!=plan.Members[0].Durability
            || this.resolveUnit(h,u).Mount!=plan.Members[0].Mount) return false;
    }
    if ("FrontTask" in plan && !this.validFrontTask(plan.FrontTask)) return false;
    if (plan.Crisis && (!this.on("CrisisLink") || this.D.Crises.Live=="none")) return false;
    if (plan.Class>1 && !("FrontTask" in plan) && this.of(dest)!=null && !this.enemyHub(h,this.of(dest))) return false;
    foreach (k in plan.Contributors)
    {
        local a=this.getHub(k), part=plan.Holds[k];
        if (!this.freshHome(a) || a.Owner!=part.Owner || a.Epoch!=part.Epoch) return false;
        if (this.wildDistance(this.site(a).getTile(),dest.getTile())==null) return false;
        foreach (u in plan.Members) if (u.SourceHubUID==k && !this.frontierReady(a,u)) return false;
    }
    return true;
};
F.launchFrontier <- function(plan,g)
{
    g.Name=plan.Title;
    foreach (u in g.Members) if ("FrontTitle" in u) this.tribeLedger(u.Kind).NewWarlord=false;
    local unit=this.entity(g.ID);
    if (unit!=null)
    {
        unit.setName(g.Name);
        if (this.isTribe(g.Source)) { unit.getFlags().set("FH_Tribe",g.Source);this.layer(unit,"fh_war_banner","fh_"+g.Source+"_flag",0,42); }
    }
    if ("Personal" in plan)
    {
        local h=this.getHub(plan.Source);
        h.Away[plan.Personal] <- g.UID;
        this.refreshLocation(h);
    }
    if ("FrontTask" in plan) this.bindFrontTask(plan,g);
    if ("ObjectiveID" in plan) g.ObjectiveID <- plan.ObjectiveID;
    if ("CrisisKey" in plan) this.D.Front.Records[plan.CrisisKey] <- g.UID;
};
F.frontierDispatch <- function(h,kind,target,crisis=false,tag="")
{
    local plan=this.buildOperation(h,kind,target,null,crisis);
    if (plan==null && kind=="joint") plan=this.buildOperation(h,"expedition",target,null,crisis);
    if (plan==null) return null;
    if (tag!="") plan.SpecialOrder <- tag;
    if (tag=="revenge" || tag=="challenge")
    {
        local seen=target.getTile().SquareCoords;
        plan.HuntFrom <- {X=seen.X,Y=seen.Y};
    }
    if (plan.Day<=this.D.Day) return this.launchPlan(plan);
    return plan;
};
F.separateCompany <- function(g)
{
    local p=this.entity(g.ID);
    if (p==null) return;
    if (p.isInCombat() || this.Active!=null && this.Active.Group==g.UID) { g.Disband <- true;return; }
    local byHome={};
    foreach (u in g.Members)
    {
        if (!u.Alive) continue;
        if (!(u.SourceHubUID in byHome)) byHome[u.SourceHubUID] <- [];
        byHome[u.SourceHubUID].push(u);
    }
    g.Members=[];
    foreach (uid,xs in byHome)
    {
        local h=this.getHub(uid), site=this.site(h), returning=null;
        if (site!=null && this.freshHome(h) && h.Epoch==xs[0].SourceEpoch && this.wildDistance(p.getTile(),site.getTile())!=null)
            returning=this.newParty(h,p,site,"patrol",this.SideNames[h.Kind]+"归建队",xs);
        if (returning!=null) { returning.State="returning";returning.Recall=true; }
        else foreach (u in xs) { u.Alive=false;this.refundMount(u,true); }
    }
    this.endParty(g);
};
F.disbandBloodOath <- function()
{
    foreach (id,plan in clone this.D.Plans)
        if ("Frontier" in plan && plan.Contributors.len()==3) this.cancelPlan(plan);
    foreach (id,g in clone this.D.Parties)
        if (g.Contributors.len()==3 && this.isTribe(g.Source)) this.separateCompany(g);
};
F.frontierReturned <- function(h,g)
{
    foreach (u in g.Members)
    {
        if (!(u.Role in this.FrontierLeaders)) continue;
        if (u.Role in h.Away) delete h.Away[u.Role];
        if (u.Role in this.frontierState().Bosses) continue;
        if ("HomeMount" in u && u.Mount=="" && u.Durability>0) u.Mount=u.HomeMount;
        foreach (i,original in h.Roster) if (original.UID==u.UID) h.Roster[i]=u;
        this.refreshLocation(h);
    }
    if (!this.isTribe(h.Kind) || !("TribeVictory" in g) || !g.TribeVictory) return;
    local a=this.tribeLedger(h.Kind);
    this.credit(h,"WarbandStock",15);
    if (++a.ReturnWins>=2)
    {
        a.ReturnWins=0;a.NewWarlord <- true;
        this.notice(h.Name+"的获胜者戴上了铁冠。"+this.SideNames[h.Kind]+"的新督军正召集战士。",g.UID);
    }
};
F.frontierEnemy <- function(h,other)
{
    if (h==null || other==null || h==other || other.Destroyed || h.Destroyed || h.Frozen || other.Frozen) return false;
    if (this.isTribe(h.Kind) && this.isTribe(other.Kind)) return !this.allied(h,other);
    if (this.isTribe(h.Kind) && other.Kind=="court" || this.isTribe(other.Kind) && h.Kind=="court") return !this.allied(h,other);
    if (other.Kind=="holy" && !this.holyAlive() || h.Kind=="holy" && !this.holyAlive()) return false;
    local k=this.isFrontier(h.Kind)?h.Kind:other.Kind, target=k==h.Kind?other:h;
    if (k=="undead") return this.isCrisis("undead") && !this.allied(h,other);
    if (k=="barbarian") return target.Kind=="north" || target.Kind=="holy" && this.isCrisis("barbarian");
    return this.isTribe(k) && !this.allied(h,other) && (target.Kind=="north" || target.Kind=="south" || target.Kind=="holy");
};
F.frontierDay <- function(h,d)
{
    if (h.Frozen || h.Destroyed || h.Siege || h.Suspended>d || this.IsPreSim) { this.dropCampaignPlan(h);return; }
    foreach (id,plan in clone this.D.Plans)
        if (plan.Source==h.UID && plan.Day<=d) this.launchPlan(plan);
    local z=this.frontierState(), live=this.isCrisis(this.isTribe(h.Kind)?"greenskins":h.Kind);
    if (live && h.Kind=="barbarian" && "Winter" in z && z.Winter.Halt) return;
    if (d>=h.Due.Patrol)
    {
        local target=this.localDestination(h,true);
        if (target!=null && this.frontierDispatch(h,"patrol",target)!=null) h.Due.Patrol=d+::Math.rand(6,10);
        else h.Due.Patrol=d+2;
    }
    if (this.isTribe(h.Kind) && !live && z.FeudAt<=d)
    {
        local other=this.Tribes[(this.Tribes.find(h.Kind)+1)%3], home=this.getHub(other);
        if (this.period(d)[2][0]<=0) z.FeudAt=31;
        else if (this.freshHome(home) && !this.allied(h,home) && this.frontierDispatch(h,"raid",this.site(home),false,"feud")!=null)
        {
            z.FeudAt=d+::Math.rand(18,28);
            this.notice(h.Name+"扬起了决斗旗。一支血斗队已前往"+home.Name+"。",h.UID);
        }
        else if (h.Kind==this.Tribes.top()) z.FeudAt=d+4;
    }
    if (this.isTribe(h.Kind))
    {
        local a=this.tribeLedger(h.Kind), retryKey=h.UID+".challenge";
        if ((a.Revenge!="" || this.intimidation(h.Kind)>=80 && d>=a.Challenge)
            && !(retryKey in z.Cooldowns && z.Cooldowns[retryKey]>d))
        {
            local g=this.frontierDispatch(h,"expedition",::World.State.getPlayer(),false,a.Revenge!=""?"revenge":"challenge");
            if (g!=null) { a.Challenge=d+this.TribeRules.Challenge;a.Revenge=""; }
            else z.Cooldowns[retryKey] <- d+2;
        }
    }
    if (live && !this.isTribe(h.Kind)) return;
    if (d<h.Due.Raid || d<31 || h.Kind=="undead" && !live) return;
    local target=this.strategicTarget(h,d<=100?30:999,h.Kind=="barbarian"?"north":"");
    if (target==null) return;
    local multi=this.isTribe(h.Kind) && live && this.bloodOathReady();
    if (multi && h.Kind!="orc_bloodfang") return;
    local wantExp=!multi && d>100 && d>=h.Due.Expedition;
    local kind=multi?"joint":wantExp?"expedition":"raid";
    local sent=this.frontierDispatch(h,kind,this.site(target),live);
    if (sent==null && wantExp)
    {
        // Fall back to a raid when global expedition slots or stock block a full expedition.
        h.Due.Expedition=d+4;
        kind="raid";
        sent=this.frontierDispatch(h,"raid",this.site(target),live);
    }
    if (sent!=null)
    {
        h.Due.Raid=d+::Math.rand(10,16);
        if (kind!="raid") h.Due.Expedition=d+::Math.rand(18,28);
    }
    else
    {
        h.Due.Raid=d+3;
        if (kind!="raid") h.Due.Expedition=d+4;
    }
};
F.Hooks.Hour.push(function()
{
    if (!F.on("OrcHub")) return;
    foreach (g in clone F.D.Parties) if ("Disband" in g && g.Disband) F.separateCompany(g);
});

F.orcBiome <- @(m,w) m>=5.0 && w>=5.0?"hybrid":m>=6.0?"mountain":w>=5.0?"swamp":"standard";
F.scanOrcCampBiome <- function(s)
{
    local flags=s.getFlags();
    if (flags.has("OrcBiome")) return flags.get("OrcBiome");
    local map=::World.getMapSize(), o=s.getTile(), p=o.SquareCoords, tt=::Const.World.TerrainType, m=0, w=0;
    for (local x=::Math.max(0,p.X-3);x<=::Math.min(map.X-1,p.X+3);++x)
    for (local y=::Math.max(0,p.Y-3);y<=::Math.min(map.Y-1,p.Y+3);++y)
    {
        local tile=::World.getTileSquare(x,y);
        if (tile.getDistanceTo(o)>3) continue;
        if (tile.Type==tt.Mountains) m+=6;
        else if (this.terrainIn(tile,["Highlands"])) m+=4;
        else if (tile.Type==tt.Hills) m+=3;
        if (tile.Type==tt.Swamp) w+=6;
        else if (this.terrainIn(tile,["LeaveForest","AutumnForest"]))
            for (local i=0;i<6;++i) if (tile.hasNextTile(i) && tile.getNextTile(i).Type==tt.Swamp) {w+=2;break;}
    }
    flags.set("FH_MountainQ",m);flags.set("FH_SwampQ",w);
    local value=this.orcBiome(m/4.0,w/4.0);
    flags.set("OrcBiome",value);
    return value;
};
F.tentCity <- @(id) id=="location.orc_settlement" || id=="location.orc_sea_of_tents";
F.biomeSlots <- function(h,site,budget,seed)
{
    if (site==null || h.Kind=="orc_skullsplitter" || !this.isTribe(h.Kind)) return 0;
    local stone=h.Kind=="orc_bloodfang", required=stone?240:200, t=this.scanOrcCampBiome(site), hybrid=t=="hybrid";
    if (budget<required || !hybrid && t!=(stone?"mountain":"swamp") || !this.operating(h,1)) return 0;
    local late=this.D.Day>=81 || this.isCrisis("greenskins"), size=site.getTypeID(), large=this.tentCity(size);
    if (size=="location.orc_hideout" || size=="location.orc_camp" && this.D.Day<=35 && !late) return 0;
    local mid=this.D.Day>35, rate=hybrid?(late?100:mid?25:10):late?(large?75:55):mid?(large?50:35):15;
    if (this.frontRoll(seed,stone?0:1,23)>=rate) return 0;
    return late?(hybrid?1:2)+seed%2:mid && !hybrid?1+seed%2:1;
};
F.localFrontier <- function(p,type,guard,free,fixed,budget,list)
{
    local flags=p.getFlags(), k=type=="orc"?this.tribeID(p.getFaction()):type=="barbarian"?"barbarian":null;
    if (k==null || k=="barbarian" && !this.on("BarbarianHub")) return false;
    local h=this.getHub(k);
    if (!this.freshHome(h)) return false;
    // Only garrisons have a camp under them: the three tribes send their bands through frontierDispatch.
    // Locations inherit getTypeID, so an "in" test for it is always false.
    local site=guard?p:null, size=guard?p.getTypeID():"", seed=M.Enemies.getOrCreateSeed(p), n=free.len(), authorized=guard || S.FlightContent.orcExpedition(list,flags);
    local tall=guard && (size.find("cave")!=null || size.find("sanctuary")!=null || this.tentCity(size));
    local idx=this.frontLine(h,authorized?"expedition":"patrol",false,seed), quota=this.biomeSlots(h,site,budget,seed);
    local floorN=::Math.max(3,(n+1)/2), chosen=null, troops=[], price=null, charge=!guard || this.D.Stages[1];
    for (local count=n;count>=floorN && chosen==null;--count)
    {
        local q=this.frontTemplate(h,authorized?"expedition":"patrol",count,idx,false,seed,budget);
        if (q==null) continue;
        local left=quota, weak=0, current=0.0;
        foreach (i,u in q.Members)
        {
            if ((u.Role=="rock_guard" || u.Role=="bog_guard") && --left<0) q.Members[i]=this.unit(h,this.frontierFoot(h,i));
            else if (u.Role in this.WeakLimit && ++weak>this.weakMaximum(u.Role,count,this.D.Day,tall || authorized && !guard)) q.Members[i]=this.unit(h,this.frontierFoot(h,i));
        }
        if (left>0) foreach (i,u in q.Members)
        {
            if (left<1) break;
            if (u.Mount=="" && (u.Role=="warrior" || u.Role=="berserker"))
            {
                q.Members[i]=this.unit(h,k=="orc_bloodfang"?"rock_guard":"bog_guard","",this.D.Day>=81 && this.frontRoll(seed,i,17)<5);
                --left;
            }
        }
        current=this.formationPower(q.Members);
        if (current>budget)
        {
            for (local i=count-1;i>=0 && current>budget;--i)
            {
                local u=q.Members[i], foot=this.unit(h,this.frontierFoot(h,i)), diff=this.rolePower(h,u)-this.rolePower(h,foot);
                if (diff>0) { q.Members[i]=foot;current-=diff; }
            }
        }
        if (current>budget) continue;
        price=this.listCost(q.Members,h);
        if (price==null) continue;
        // Neither native barbarian roamers nor replaced camp garrisons get a refund; apply a half core-pool levy while charging beasts in full.
        if (charge && k=="barbarian" && "TribalWarband" in price && price.TribalWarband>1)
            price.TribalWarband=(price.TribalWarband+1)/2;
        if (!charge || this.quote(h,price,guard)) chosen=q.Members;
    }
    if (chosen==null) return false;
    local token=this.next("local"), rec={ID=p.getID(),Kind=k,Members=chosen,Home=h.UID,Epoch=h.Epoch,Guard=guard,Token=token};
    if (charge && !this.reserve(h,token,price,guard)) return false;
    try
    {
        foreach (t in fixed) troops.push(t);
        foreach (u in chosen)
        {
            local t=this.troop(h,u,p.getFaction(),p);
            t.FH_Profile.LocalID <- token;
            troops.push(t);
        }
        this.publishTroops(p,troops);
    }
    catch(e) { if (charge) this.cancel(h,token);throw e; }
    if (charge) this.commit(h,token,null,token);
    this.frontierState().Camps[token] <- rec;
    flags.set("FH_LocalID",token);
    flags.set("FH_LocalLine",this.FrontierLines[k][idx][0]);
    if (this.isTribe(k)) flags.set("FH_Tribe",k);
    flags.set("PaleFlightSpawnInjected",true);
    return true;
};
F.refreshCampRecords <- function()
{
    if (!("Front" in this.D)) return;
    local z=this.D.Front;
    foreach (uid,r in clone z.Camps)
    {
        local obj=this.entity(r.ID), h=this.getHub(r.Home);
        if (obj==null || h==null || obj.getFlags().get("FH_LocalID")!=uid) {delete z.Camps[uid];continue;}
        local live=[];
        foreach (u in r.Members) if (u.Alive) live.push(u);
        local t=obj.getTroops(), seen={};
        foreach (x in t)
        {
            foreach (u in live)
            {
                if (u.UID in seen) continue;
                local troop=this.troop(h,u,obj.getFaction(),obj);
                if (x.Script!=troop.Script) continue;
                troop.FH_Profile.LocalID <- uid;
                foreach (key,v in troop) if (key!="Initiative" && key!="Name" && key!="Variant") x[key] <- v;
                seen[u.UID] <- true;
                break;
            }
        }
    }
};
F.Hooks.Rebind.push(@() F.refreshCampRecords());
