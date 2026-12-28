// One read-only inventory snapshot and server-side actions for the camp ledger.
local S = ::PaleSovereign, H = ::HumanSlaveCapture, Q = ::AC.Acquire;
S.CaptureCamp <- { Busy = false };
local B = S.CaptureCamp;

B.allowed <- function(it, method)
{
    if (!S.isActive() || ::Tactical.isActive()) return "只能在营地安置俘虏";
    if (it == null || it.getID() != "misc.hsc_captive" || it.m.HSC_Used) return "这名俘虏已经离开";
    if (::World.Assets.getStash().getItems().find(it) == null) return "这名俘虏已不在仓库里";
    if (method == "convert") return S.hasUndeadSlot() ? "" : "常驻亡灵或战团已满";
    if (method != "recruit") return "请选择安置方式";
    if (S.isCrusaderCaptive(it)) return "净世圣廷的俘虏拒绝为活人效力";
    return ::World.getPlayerRoster().getSize() < H.getBrothersMax() ? "" : "战团已满";
};

B.place <- function(id, method)
{
    if (this.Busy) return { ok=false, msg="正在安置上一名俘虏" };
    local it = null;
    foreach (x in H.getStashCaptives())
        if (x.getInstanceID() == id) { it = x; break; }
    local block = this.allowed(it, method);
    if (block != "") return { ok=false, msg=block };
    this.Busy = true;
    local success = false, stash = ::World.Assets.getStash(), label = S.captiveLabel(it);
    try
    {
        // A regular inventory use lets vanilla consume the source slot. Here the ledger owns that step.
        S.CaptiveConvertMark = null;
        success = method == "convert" ? S.convertCaptive(it) : H.recruitCaptive(it);
        if (success)
        {
            it.m.HSC_Used = true;
            stash.remove(it);
            ::World.Assets.updateFormation(true);
            ::World.State.updateTopbarAssets();
        }
    }
    catch (e) { ::logError("[Pale] Captive placement: " + e); }
    this.Busy = false;
    if (!success) return { ok=false, msg="未能安置，请检查名册与仓库。" };
    return { ok=true, msg=label + (method == "convert" ? "已转化为常驻行尸。" : "已作为活人加入战团。") };
};

B.data <- function()
{
    local M = S.Mounts, P = M.Pets, rows = [], counter = {}, tally = {};
    local levelLimit = ::HSC_ChampionRules.MaxRecruitLevel;
    local extra = ("executionerCaptiveLevelBonus" in S) ? S.executionerCaptiveLevelBonus() : 0;
    foreach (it in H.getStashCaptives())
    {
        local level = ::Math.min(levelLimit, it.m.HSC_Level);
        local desc = (it.m.HSC_Champion ? "冠军" : "普通") + (S.isCrusaderCaptive(it) ? " · 净世圣廷" : "");
        if (it.m.HSC_ExtraPerkPoints>0) desc+=" · 额外特技点 +" + it.m.HSC_ExtraPerkPoints;
        if ("_net" in it.m.HSC_Brushes) desc+=" · 网捕";
        rows.push({ kind="human", id=it.getInstanceID(), name=S.captiveLabel(it), note=desc, icon=M.UI.itemIconPath(it.getIcon()),
            info="身价 " + it.getValue() + " 克朗", human=level, undead=::Math.min(11, level+extra),
            recruit=this.allowed(it,"recruit"), convert=this.allowed(it,"convert") });
    }
    local seen = {};
    local addPet = function(t, kind, name, icon, level, hp, where, champion, uid)
    {
        if (uid != "" && uid in seen) return;
        if (uid != "") seen[uid] <- true;
        local C = ::Const.Companions.TypeList;
        local group = t == C.UnholdArmor ? C.Unhold : t;
        if (!(group in tally)) tally[group] <- 0;
        ++tally[group];
        rows.push({kind=kind, name=name, icon=icon, type=t, id=group, note=where + " · " + level + " 级" + (champion ? " · 冠军" : ""),
            info=(kind=="saddle" ? "耐久 " : "生命值 ") + hp + "%", cap=P.getPetCap(t)});
    };
    foreach (entry in M.UI.collectAllCoffinItems())
    {
        local item = entry.Item;
        if (!P.isCompanionItem(item)) continue;
        local t = item.getType(), where = entry.Role;
        if (t == ::Const.Companions.TypeList.TomeReanimation) continue;
        if (entry.HolderBroID != 0)
        {
            local bro = S.findBroByID(entry.HolderBroID);
            if (bro != null) where = bro.getName();
        }
        local bound = ::BGP.NecroPet.isOwnItem(item) || t in ::AC_PH_Compat.FlightBoundPetTypes;
        addPet(t, bound ? "bound" : "beast", item.getName(), M.UI.itemIconPath(item.getIcon()), item.m.Level,
            100-item.m.Wounds.tointeger(), where, P.getPetMetaField(item,"ch","")=="1", P.getPetMetaField(item,"uid",""));
    }
    local addMount = function(rec,where)
    {
        if (!P.isPetMountRecord(rec)) return;
        local sum = P.getPetSummary(rec);
        addPet(sum.Type,"saddle",sum.Name + " · " + M.Mounts[rec.Mount].Name, M.UI.itemIconPath(M.mountIconOf(rec)),
            sum.Level, rec.Dur*100/::Math.max(1,rec.DurMax),where,M.isChampRecord(rec),sum.PetUID);
    };
    foreach (it in ::World.Assets.getStash().getItems())
        if (it != null && it.getID() == M.MountItemID) addMount(it.getRecord(),"仓库");
    foreach (bro in ::World.getPlayerRoster().getAll()) addMount(M.getBoundRecord(bro),bro.getName());
    foreach (row in rows) if (row.kind != "human") row.count <- tally[row.id];
    foreach (key in ["Day","Stored","Joined","Lost","Claimed","Tamed","Bound","Handed"])
        counter[key] <- S.get("Acquisition." + key);
    local actor = S.chief(), ref = ::BGP.Tame.calcRefPct(actor,0.25);
    return { rows=rows, report=counter, regular=H.captureChance(false), net=H.captureChance(true),
        suspended=H.isCaptureSuspended(), max=H.Config.MaxCapturesPerBattle,
        chance=::BGP.Tame.formatPct(ref), rooted=::BGP.Tame.formatPct(::Math.minf(100.0, ref*::BGP.Tame.RootedMult)),
        grand=actor!=null && actor.getSkills().hasSkill("perk.bgp_necro_grandmaster"),
        slots=::World.Assets.getStash().getNumberOfEmptySlots(), limit=levelLimit };
};

S.LedgerGo.x_acquisition <- null;
S.addPage("x_acquisition","俘虏与驯兽","pale_intake",function(ev, screen)
{
    S.LastPageHint = "ACQUISITION";
    screen.Text = "绳结、封蜡和鞍扣都核对过了。带回营地的到底是活人、伙伴，还是一口沉甸甸的棺椁，账簿上只记一次。";
});

S.Mod.hook("scripts/ui/screens/world/world_event_screen", function(q)
{
    q.onPaleAcquisition <- function(data)
    {
        local ev = S.ledgerEvent();
        if (!S.inLedger() || ev == null || ev.m.ActiveScreen.ID != "x_acquisition" || typeof data!="array" || data.len()!=2)
            return {ok=false,msg="请重新打开俘虏与驯兽名册。"};
        local result = B.place(data[0].tostring(), data[1]);
        result.board <- B.data();
        result.resources <- S.ledgerResources();
        return result;
    };
});
