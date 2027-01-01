// Plan B JSON serializers for actor perks (R5/R6) and active/passive skill descriptors.
local A = ::BGP.Autopilot;
local F = A.Frontline;

// Perks the engine has a rule for and no other field tells it about. They go by name.
// Not perk.rf_target_practice: the hit bonus of the shots in skSlots holds it already.
F.PerksByName <- ["perk.fast_adaption", "perk.anticipation", "perk.mastery.sword", "perk.mastery.mace", "perk.mastery.dagger",
    "perk.mastery.axe", "perk.mastery.polearm", "perk.mastery.bow", "perk.mastery.crossbow",
    "perk.mastery.hammer", "perk.mastery.cleaver", "perk.mastery.flail", "perk.mastery.spear"];

F.serializeActorPerksR5Json <- function( _ctx )
{
    local u = _ctx.u, uSk = _ctx.uSk, cp = _ctx.cp, visIds = _ctx.visIds, s = "", named = "";
    foreach (id in this.PerksByName)
        if (uSk.hasSkill(id)) named += (named == "" ? "" : ",") + "\"" + id + "\"";
    if (named != "") s += ",\"perks\":[" + named + "]";
    if (uSk.hasSkill("perk.quick_hands")) s += ",\"hasQH\":true";
    if (uSk.hasSkill("perk.rf_hybridization")) s += ",\"hasHyb\":true";
    try { if (cp.IsSpecializedInCleavers) s += ",\"hasMClv\":true"; } catch (eMClv) {}
    // By the perk, not by cp.IsSpecializedInThrowing: a cultist hunter has only the latter, which spares fatigue.
    if (uSk.hasSkill("perk.mastery.throwing")) s += ",\"hasMThr\":true";
    local wounds = 0;
    foreach (sk in uSk.m.Skills)
        if (sk != null && sk.isType(::Const.SkillType.TemporaryInjury) && !sk.isGarbage()) ++wounds;
    if (wounds > 0) s += ",\"wounds\":" + wounds;
    if (uSk.hasSkill("perk.underdog")) s += ",\"hasUnd\":true";
    if (uSk.hasSkill("perk.rf_poise"))
    {
        s += ",\"hasPoise\":true";
        try {
            local pSk = uSk.getSkillByID("perk.rf_poise");
            if (pSk != null)
                s += ",\"poiHp\":" + (::Math.round(pSk.getHitpointsDamage() * 1000.0) / 1000.0) + ",\"poiArm\":" + (::Math.round(pSk.getArmorDamage() * 1000.0) / 1000.0);
        } catch (ePoi) {}
    }
    if (uSk.hasSkill("perk.rf_vigorous_assault")) s += ",\"hasVA\":true";
    if (uSk.hasSkill("perk.duelist")) s += ",\"hasDuel\":true";
    if (uSk.hasSkill("perk.rf_decisive"))
    {
        s += ",\"hasDec\":true";
        try {
            local decSk = uSk.getSkillByID("perk.rf_decisive");
            if (decSk != null && decSk.m.Stacks > 0)
                s += ",\"decSt\":" + decSk.m.Stacks.tointeger();
        } catch (eDec) {}
    }
    if (uSk.hasSkill("perk.rf_second_wind")) s += ",\"hasSWind\":true";
    if (uSk.hasSkill("perk.berserk"))
    {
        s += ",\"hasBsk\":true";
        try {
            local bsSk = uSk.getSkillByID("perk.berserk");
            if (bsSk != null && bsSk.m.IsSpent) s += ",\"bs\":1";
        } catch (eBskS) {}
    }
    if (uSk.hasSkill("perk.killing_frenzy")) s += ",\"hasKF\":true";
    try {
        local kfEff = uSk.getSkillByID("effects.killing_frenzy");
        if (kfEff != null)
        {
            local kfT = 1;
            try { kfT = ::Math.max(1, kfEff.m.TurnsLeft.tointeger()); } catch (eKFT) {}
            s += ",\"kfT\":" + kfT;
        }
    } catch (eKF) {}
    if (uSk.hasSkill("perk.dodge")) s += ",\"hasDod\":true";
    if (uSk.hasSkill("perk.relentless")) s += ",\"hasRel\":true";
    if (uSk.hasSkill("perk.fearsome")) s += ",\"hasFear\":true";
    if (uSk.hasSkill("perk.rf_menacing")) s += ",\"hasMen\":true";
    if (uSk.hasSkill("perk.bullseye")) s += ",\"hasBull\":true";
    if (uSk.hasSkill("perk.crippling_strikes")) s += ",\"hasCrip\":true";
    if (uSk.hasSkill("perk.coup_de_grace")) s += ",\"hasCdG\":true";
    if (uSk.hasSkill("perk.battle_flow"))
    {
        s += ",\"hasBFlow\":true";
        try {
            local bfSk = uSk.getSkillByID("perk.battle_flow");
            if (bfSk != null && bfSk.m.IsSpent) s += ",\"bfUsed\":true";
        } catch (eBFS) {}
    }
    if (uSk.hasSkill("perk.rf_exude_confidence")) s += ",\"hasExude\":true";
    if (uSk.hasSkill("perk.rf_shield_sergeant")) s += ",\"hasShSgt\":true";
    if (uSk.hasSkill("perk.hold_out")) s += ",\"hasHOut\":true";
    if (uSk.hasSkill("perk.head_hunter"))
    {
        s += ",\"hasHH\":true";
        try {
            local hhSk = uSk.getSkillByID("perk.head_hunter");
            if (hhSk != null && hhSk.m.Stacks > 0) s += ",\"hhSt\":" + hhSk.m.Stacks.tointeger();
        } catch (eHHS) {}
    }
    if (uSk.hasSkill("perk.backstabber")) s += ",\"hasBStab\":true";
    if (uSk.hasSkill("perk.rf_long_reach")) s += ",\"hasLR\":true";
    if (uSk.hasSkill("perk.rf_through_the_ranks")) s += ",\"hasTTR\":true";
    if (uSk.hasSkill("perk.mastery.flail")) s += ",\"hasMFl\":true";
    if (uSk.hasSkill("perk.mastery.spear"))
    {
        s += ",\"hasMSp\":true";
        try {
            local spSk = uSk.getSkillByID("perk.mastery.spear");
            if (spSk != null && spSk.m.IsSpent) s += ",\"spUsed\":true";
        } catch (eSp) {}
    }
    if (uSk.hasSkill("perk.rf_survival_instinct")) s += ",\"hasSI\":true";
    if (uSk.hasSkill("perk.rf_concussive_strikes")) s += ",\"hasConc\":true";
    if (uSk.hasSkill("perk.rf_tempo"))
    {
        s += ",\"hasTmp\":true";
        try {
            local tmpSk = uSk.getSkillByID("perk.rf_tempo");
            if (tmpSk != null)
            {
                try { if (tmpSk.m.Stacks > 0) s += ",\"tmpSt\":" + tmpSk.m.Stacks.tointeger(); } catch (eTm1) {}
                try { if (tmpSk.m.HasCarriedOverInitiative) s += ",\"tmpCarry\":true"; } catch (eTm2) {}
                try { if (tmpSk.m.APBonusThisTurn > 0) s += ",\"tmpApB\":" + tmpSk.m.APBonusThisTurn.tointeger(); } catch (eTm3) {}
                try {
                    local fB = tmpSk.m.FatBonusThisTurn;
                    if (fB < 0.999) s += ",\"tmpFatSt\":" + ::Math.max(0, ::Math.round((1.0 - fB) / 0.05).tointeger());
                } catch (eTm4) {}
            }
        } catch (eTm) {}
    }
    if (uSk.hasSkill("perk.rf_exploit_opening"))
    {
        s += ",\"hasExp\":true";
        try {
            local expSk = uSk.getSkillByID("perk.rf_exploit_opening");
            if (expSk != null)
            {
                local eArr = null;
                try { eArr = expSk.m.Opponents; } catch (eEx1) {}
                if (eArr == null) { try { eArr = expSk.m.Targets; } catch (eEx2) {} }
                if (eArr != null && eArr.len() > 0)
                {
                    local eBuf = "";
                    foreach (eIt in eArr)
                    {
                        local eid = (typeof eIt == "integer") ? eIt : ((eIt != null && !::MSU.isNull(eIt)) ? eIt.getID() : -1);
                        if (typeof eid == "integer" && (eid in visIds))
                            eBuf += (eBuf.len() > 0 ? "," : "") + eid;
                    }
                    if (eBuf.len() > 0) s += ",\"expIds\":[" + eBuf + "]";
                }
            }
        } catch (eExp) {}
    }
    if (uSk.hasSkill("perk.rf_skirmisher")) s += ",\"hasSkr\":true";
    if (uSk.hasSkill("perk.rf_bolster")) s += ",\"hasBls\":true";
    if (uSk.hasSkill("perk.rf_phalanx")) s += ",\"hasPhx\":true";
    if (uSk.hasSkill("perk.rf_rattle"))
    {
        s += ",\"hasRat\":true";
        try {
            local rtSk = uSk.getSkillByID("perk.rf_rattle");
            if (rtSk != null && rtSk.m.RequiredWeaponType == null) s += ",\"ratNoWep\":true";
        } catch (eRatW) {}
    }
    if (uSk.hasSkill("perk.rf_rebuke")) {
        local nativeRebuke = true;
        try { nativeRebuke = uSk.getSkillByID("perk.rf_rebuke").m.IsSerialized != false; } catch (ignoredRebuke) {}
        if (nativeRebuke) s += ",\"hasReb\":true";
    }
    if (uSk.hasSkill("perk.rf_vigilant"))
    {
        s += ",\"hasVig\":true";
        try {
            local vigSk = uSk.getSkillByID("perk.rf_vigilant");
            if (vigSk != null)
            {
                local vb = vigSk.m.CurrBonus.tointeger();
                if (vb > 0) s += ",\"vigAp\":" + vb;
            }
        } catch (eVig) {}
    }
    if (uSk.hasSkill("effects.bgp_frenzy"))
    {
        try {
            local frzEff = uSk.getSkillByID("effects.bgp_frenzy");
            if (frzEff != null)
            {
                try {
                    local frzSt = frzEff.m.Stacks.tointeger();
                    if (frzSt > 0) s += ",\"frzSt\":" + frzSt;
                } catch (eFr0) {}
                try { if (frzEff.m.ApplyNow) s += ",\"frzAp\":2"; } catch (eFr1) {}
                try { if (frzEff.m.PendingAP) s += ",\"frzPendAp\":true"; } catch (eFr2) {}
            }
        } catch (eFrz) {}
    }
    try {
        local uLvl = u.getLevel().tointeger();
        if (uLvl > 1) s += ",\"lvl\":" + uLvl;
    } catch (eLvl) {}
    // The holder's opening tally is fixed. Do not count current weapons after swaps.
    try {
        local fleshOwner = uSk.getSkillByID("perk.bgp_one_flesh");
        if (fleshOwner != null && u.getFaction() == ::Const.Faction.Player)
            s += ",\"cmdOwnerCnt\":" + fleshOwner.getCount().tointeger();
    } catch (eOwnerCnt) {}
    if (uSk.hasSkill("effects.bgp_command_link"))
    {
        try {
            local cmdLk = uSk.getSkillByID("effects.bgp_command_link");
            if (cmdLk != null)
            {
                local cCnt = 0;
                try { cCnt = cmdLk.m.Count.tointeger(); } catch (eCL1) {}
                if (cCnt > 0) s += ",\"cmdCnt\":" + cCnt;
                try { if (cmdLk.m.PainDone) s += ",\"cmdPain\":1"; } catch (eCL2) {}
                try { if (cmdLk.m.SwapSpent) s += ",\"cmdSwapSp\":1"; } catch (eCL3) {}
                try { if (cmdLk.m.ShareUsed) s += ",\"cmdShareU\":1"; } catch (eCL4) {}
            }
            if ("getCultistTier" in ::BGP)
            {
                local cTier = ::BGP.getCultistTier(u).tointeger();
                if (cTier >= 0) s += ",\"cultT\":" + cTier;
            }
        } catch (eCL) {}
    }
    // Gen 88 Round 5.3 (#81): Exact remaining applicable BluntBody (low nibble) / BluntHead (high nibble) injury counts
    try {
        local bbBody = 0, bbHead = 0;
        if (cp.IsAffectedByInjuries)
        {
            local exclInj = null;
            try { exclInj = u.getExcludedInjuries(); } catch (eEx1) { try { exclInj = u.m.ExcludedInjuries; } catch (eEx2) {} }
            foreach (injB in ::Const.Injury.BluntBody)
            {
                if (!uSk.hasSkill(injB.ID) && (exclInj == null || exclInj.find(injB.ID) == null))
                {
                    if (++bbBody >= 15) break;
                }
            }
            foreach (injH in ::Const.Injury.BluntHead)
            {
                if (!uSk.hasSkill(injH.ID) && (exclInj == null || exclInj.find(injH.ID) == null))
                {
                    if (++bbHead >= 15) break;
                }
            }
        }
        s += ",\"bbInj\":" + (bbBody | (bbHead << 4));
    } catch (eBBI) {}
    // Gen 88 Round 6 (#96): Exact remaining applicable CuttingBody (low nibble) / CuttingHead (high nibble) injury counts
    try {
        local cutBody = 0, cutHead = 0;
        if (cp.IsAffectedByInjuries)
        {
            local exclInjC = null;
            try { exclInjC = u.getExcludedInjuries(); } catch (eExC1) { try { exclInjC = u.m.ExcludedInjuries; } catch (eExC2) {} }
            foreach (injCB in ::Const.Injury.CuttingBody)
            {
                if (!uSk.hasSkill(injCB.ID) && (exclInjC == null || exclInjC.find(injCB.ID) == null))
                {
                    if (++cutBody >= 15) break;
                }
            }
            foreach (injCH in ::Const.Injury.CuttingHead)
            {
                if (!uSk.hasSkill(injCH.ID) && (exclInjC == null || exclInjC.find(injCH.ID) == null))
                {
                    if (++cutHead >= 15) break;
                }
            }
        }
        s += ",\"cutInj\":" + (cutBody | (cutHead << 4));
    } catch (eCutI) {}
    if (uSk.hasSkill("perk.rf_unstoppable"))
    {
        s += ",\"hasUnst\":true";
        try {
            local unSk = uSk.getSkillByID("perk.rf_unstoppable");
            if (unSk != null)
            {
                try {
                    local ust = unSk.m.Stacks.tointeger();
                    if (ust > 0) s += ",\"unstSt\":" + ust;
                } catch (eUn1) {}
                try {
                    if (unSk.m.IsGainingStackThisTurn) s += ",\"unstGain\":true";
                } catch (eUn2) {}
            }
        } catch (eUnst) {}
    }
    if (uSk.hasSkill("perk.rf_sweeping_strikes"))
    {
        s += ",\"hasSwp\":true";
        try {
            local swpSk = uSk.getSkillByID("perk.rf_sweeping_strikes");
            if (swpSk != null)
            {
                try { if (swpSk.m.IsInEffect) s += ",\"swpAct\":true"; } catch (eSw1) {}
                try {
                    local sArr = swpSk.m.TargetsAffected;
                    if (sArr != null && sArr.len() > 0)
                    {
                        local sBuf = "";
                        foreach (sIt in sArr)
                        {
                            local sid = (typeof sIt == "integer") ? sIt : ((sIt != null && !::MSU.isNull(sIt)) ? sIt.getID() : -1);
                            if (typeof sid == "integer" && (sid in visIds))
                                sBuf += (sBuf.len() > 0 ? "," : "") + sid;
                        }
                        if (sBuf.len() > 0) s += ",\"swpIds\":[" + sBuf + "]";
                    }
                } catch (eSw2) {}
            }
        } catch (eSwpS) {}
    }
    if (uSk.hasSkill("perk.rf_whirling_death"))
    {
        s += ",\"hasWD\":true";
        try {
            local wdSk = uSk.getSkillByID("perk.rf_whirling_death");
            if (wdSk != null && wdSk.m.Stacks > 0) s += ",\"wdSt\":" + wdSk.m.Stacks.tointeger();
        } catch (eWD) {}
    }
    if (uSk.hasSkill("perk.rf_from_all_sides")) s += ",\"hasFAS\":true";
    try {
        local fasEff = uSk.getSkillByID("effects.rf_from_all_sides");
        if (fasEff != null && fasEff.m.Stacks > 0) s += ",\"fasSt\":" + fasEff.m.Stacks.tointeger();
    } catch (eFAS) {}
    if (uSk.hasSkill("perk.rf_steady_brace"))
    {
        s += ",\"hasSBrc\":true";
        try {
            local sbSk = uSk.getSkillByID("perk.rf_steady_brace");
            if (sbSk != null && !sbSk.m.IsInEffect) s += ",\"sbrcBrk\":true";
        } catch (eSBr) {}
    }
    if (uSk.hasSkill("perk.rf_man_of_steel")) s += ",\"hasMoS\":true";
    if (uSk.hasSkill("perk.rf_follow_up")) s += ",\"hasFUp\":true";
    if (uSk.hasSkill("effects.rf_follow_up"))
    {
        s += ",\"isFUp\":true";
        try {
            local fuEff = uSk.getSkillByID("effects.rf_follow_up");
            if (fuEff != null && fuEff.m.ProcCount > 0) s += ",\"fUpP\":" + fuEff.m.ProcCount.tointeger();
        } catch (eFUp) {}
    }
    if (uSk.hasSkill("perk.rf_angler")) s += ",\"hasAng\":true";
    if (uSk.hasSkill("effects.rf_bearded_blade")) s += ",\"isBBlade\":true";
    if (uSk.hasSkill("effects.rf_take_aim")) s += ",\"isTA\":true";
    if (uSk.hasSkill("effects.rf_rattled")) s += ",\"ratT\":1";
    if (uSk.hasSkill("perk.resilient")) s += ",\"hasRes\":true";
    if (uSk.hasSkill("trait.ailing")) s += ",\"hasAil\":true";
    if (uSk.hasSkill("perk.rf_sanguinary"))
    {
        s += ",\"hasSng\":true";
        try {
            local sngSk = uSk.getSkillByID("perk.rf_sanguinary");
            if (sngSk != null) s += ",\"sngU\":" + ::Math.max(0, sngSk.m.UsesRemaining.tointeger());
        } catch (eSng) {}
    }
    if (uSk.hasSkill("perk.rf_bloodlust"))
    {
        s += ",\"hasBld\":true";
        try {
            local blSk = uSk.getSkillByID("perk.rf_bloodlust");
            if (blSk != null && blSk.m.Stacks > 0) s += ",\"bldSt\":" + blSk.m.Stacks.tointeger();
        } catch (eBld) {}
    }
    // Gen 88 Round 5 (#65-#86, A5): serialize active states & passive perks
    try {
        local bvSk = uSk.getSkillByID("actives.rf_bestial_vigor");
        if (bvSk != null)
        {
            try { if (bvSk.m.IsSpent) s += ",\"bvSpent\":true"; } catch (eBV1) {}
            try { if (bvSk.m.IsBonusActive) s += ",\"bvBonus\":true"; } catch (eBV2) {}
        }
    } catch (eBV0) {}
    try {
        local scEff = uSk.getSkillByID("effects.rf_sanguine_curse");
        if (scEff != null)
        {
            local scT = 2;
            try { scT = ::Math.max(1, scEff.m.TurnsLeft.tointeger()); } catch (eSC1) {}
            s += ",\"sCurseT\":" + scT;
            try {
                if (!u.getFlags().has("undead") || cp.FatigueEffectMult != 0)
                {
                    local preCurseFat = ::Math.max(1, ::Math.floor(cp.Stamina * (cp.StaminaMult / 0.8) + 0.0001).tointeger());
                    s += ",\"sCurseFatMax\":" + preCurseFat;
                }
            } catch (eSC1b) {}
            try {
                local scC = scEff.m.Caster;
                if (scC != null && !::MSU.isNull(scC))
                {
                    local scCid = scC.getID();
                    if (scCid in visIds) s += ",\"sCurseBy\":" + scCid;
                }
            } catch (eSC2) {}
        }
        local scSk = uSk.getSkillByID("actives.rf_sanguine_curse");
        if (scSk != null)
        {
            try {
                local scV = scSk.m.Victim;
                if (scV != null && !::MSU.isNull(scV))
                {
                    local scVid = scV.getID();
                    if (scVid in visIds) s += ",\"sCurseVic\":" + scVid;
                }
            } catch (eSC3) {}
        }
    } catch (eSC0) {}
    try {
        local ggSk = uSk.getSkillByID("perk.bgp_gods_gaze");
        if (ggSk != null)
        {
            s += ",\"hasGG\":true";
            local ggSt = 0;
            try { ggSt = ::Math.max(0, ggSk.m.StunCharges.tointeger()); } catch (eGG1) {}
            if (ggSt > 0) s += ",\"ggStun\":" + ggSt;
        }
    } catch (eGG0) {}
    try {
        local gcEff = uSk.getSkillByID("effects.rf_grave_chill");
        if (gcEff != null)
        {
            local gcT = 2;
            try { gcT = ::Math.max(1, gcEff.m.TurnsLeft.tointeger()); } catch (eGC1) {}
            s += ",\"gChlT\":" + gcT;
        }
    } catch (eGC0) {}
    try {
        local shlEff = uSk.getSkillByID("effects.shellshocked");
        if (shlEff != null)
        {
            local shlT = 3;
            try { shlT = ::Math.max(1, shlEff.m.TurnsLeft.tointeger()); } catch (eSH1) {}
            s += ",\"shlT\":" + shlT;
        }
    } catch (eSH0) {}
    try {
        local tntEff = uSk.getSkillByID("effects.taunted");
        if (tntEff != null)
        {
            local tSrc = null;
            try { tSrc = tntEff.getTauntSource(); } catch (eTN1) {}
            if (tSrc != null && !::MSU.isNull(tSrc))
            {
                s += ",\"isTaunt\":true";
                local tSid = tSrc.getID();
                if (tSid in visIds) s += ",\"tauntBy\":" + tSid;
                try {
                    local tDef = tntEff.getMeleeDefenseModifier().tointeger();
                    if (tDef != 0) s += ",\"tauntDef\":" + ::Math.abs(tDef);
                } catch (eTN2) {}
            }
        }
    } catch (eTN0) {}
    try {
        local duoSk = uSk.getSkillByID("perk.rf_dynamic_duo");
        if (duoSk == null) duoSk = uSk.getSkillByID("effects.rf_dynamic_duo_partner");
        if (duoSk == null)
        {
            try {
                foreach (addSk in uSk.m.SkillsToAdd)
                {
                    if (addSk != null && (addSk.getID() == "perk.rf_dynamic_duo" || addSk.getID() == "effects.rf_dynamic_duo_partner"))
                    {
                        duoSk = addSk;
                        break;
                    }
                }
            } catch (eDDAdd) {}
        }
        if (duoSk != null)
        {
            s += ",\"hasDuo\":true";
            try {
                local dP = null;
                try { dP = duoSk.getPartner(); } catch (eDD1a) {}
                if (dP == null)
                {
                    try {
                        local pSk = duoSk.m.PartnerSkill;
                        if (pSk != null && !::MSU.isNull(pSk) && !::MSU.isNull(pSk.getContainer()))
                            dP = pSk.getContainer().getActor();
                    } catch (eDD1b) {}
                }
                if (dP != null && !::MSU.isNull(dP))
                {
                    local dPid = dP.getID();
                    if (dPid in visIds) s += ",\"duoPid\":" + dPid;
                }
            } catch (eDD1) {}
            try {
                local dAtk = duoSk.m.AttackBonusEnemies;
                if (dAtk != null && dAtk.len() > 0)
                {
                    local daBuf = "";
                    foreach (daIt in dAtk)
                    {
                        local daId = (typeof daIt == "integer") ? daIt : ((daIt != null && !::MSU.isNull(daIt)) ? daIt.getID() : -1);
                        if (typeof daId == "integer" && (daId in visIds)) daBuf += (daBuf.len() > 0 ? "," : "") + daId;
                    }
                    if (daBuf.len() > 0) s += ",\"duoAtkIds\":[" + daBuf + "]";
                }
            } catch (eDD2) {}
            try {
                local dDef = duoSk.m.DefenseBonusEnemies;
                if (dDef != null && dDef.len() > 0)
                {
                    local ddBuf = "";
                    foreach (ddIt in dDef)
                    {
                        local ddId = (typeof ddIt == "integer") ? ddIt : ((ddIt != null && !::MSU.isNull(ddIt)) ? ddIt.getID() : -1);
                        if (typeof ddId == "integer" && (ddId in visIds)) ddBuf += (ddBuf.len() > 0 ? "," : "") + ddId;
                    }
                    if (ddBuf.len() > 0) s += ",\"duoDefIds\":[" + ddBuf + "]";
                }
            } catch (eDD3) {}
        }
        local dShuf = uSk.getSkillByID("actives.rf_dynamic_duo_shuffle");
        if (dShuf != null)
        {
            try { if (dShuf.m.IsSpent) s += ",\"duoSp\":true"; } catch (eDD4) {}
        }
    } catch (eDD0) {}
    local cmbIsActive = false;
    if (uSk.hasSkill("perk.rf_combo"))
    {
        s += ",\"hasCmb\":true";
        try {
            local cmbSk = uSk.getSkillByID("perk.rf_combo");
            if (cmbSk != null && cmbSk.m.IsInEffect) { cmbIsActive = true; s += ",\"cmbAct\":true"; }
        } catch (eCmb) {}
    }
    if (uSk.hasSkill("perk.rf_double_strike"))
    {
        s += ",\"hasDStk\":true";
        try {
            local dsSk = uSk.getSkillByID("perk.rf_double_strike");
            if (dsSk != null && dsSk.m.IsInEffect) s += ",\"dsAct\":true";
        } catch (eDStk) {}
    }
    if (uSk.hasSkill("perk.rf_hip_shooter"))
    {
        s += ",\"hasHip\":true";
        try {
            local hipSk = uSk.getSkillByID("perk.rf_hip_shooter");
            if (hipSk != null && hipSk.m.Count > 0) s += ",\"hipCnt\":" + hipSk.m.Count.tointeger();
        } catch (eHip) {}
    }
    if (uSk.hasSkill("perk.rf_iron_sights")) s += ",\"hasISgt\":true";
    if (uSk.hasSkill("perk.rf_opportunist"))
    {
        s += ",\"hasOpp\":true";
        try {
            local oppSk = uSk.getSkillByID("perk.rf_opportunist");
            if (oppSk != null)
            {
                try { if (oppSk.m.IsPrimed) s += ",\"oppPrm\":true"; } catch (eOp1) {}
                try { s += ",\"oppAtk\":" + ::Math.max(0, oppSk.m.AttacksRemaining.tointeger()); } catch (eOp2) {}
                try { s += ",\"oppTrn\":" + ::Math.max(0, oppSk.m.TurnsRemaining.tointeger()); } catch (eOp3) {}
            }
        } catch (eOp0) {}
    }
    if (uSk.hasSkill("perk.rf_flail_spinner")) s += ",\"hasFlSp\":true";
    if (uSk.hasSkill("perk.rf_dent_armor")) s += ",\"hasDent\":true";
    if (uSk.hasSkill("perk.rf_bear_down")) s += ",\"hasBear\":true";
    if (uSk.hasSkill("perk.rf_bone_breaker"))
    {
        s += ",\"hasBone\":true";
        try {
            local bbSk = uSk.getSkillByID("perk.rf_bone_breaker");
            if (bbSk != null)
            {
                local bbList = null;
                try { bbList = bbSk.m.__TargetsThisTurn; } catch (eBB1) { try { bbList = bbSk.m.TargetsAppliedThisTurn; } catch (eBB2) {} }
                if (bbList != null && bbList.len() > 0)
                {
                    local bbBuf = "";
                    foreach (bbIt in bbList)
                    {
                        local bbId = (typeof bbIt == "integer") ? bbIt : ((bbIt != null && !::MSU.isNull(bbIt)) ? bbIt.getID() : -1);
                        if (typeof bbId == "integer" && (bbId in visIds)) bbBuf += (bbBuf.len() > 0 ? "," : "") + bbId;
                    }
                    if (bbBuf.len() > 0) s += ",\"bbTurnIds\":[" + bbBuf + "]";
                }
            }
        } catch (eBB0) {}
    }
    if (uSk.hasSkill("perk.rf_battle_fervor"))
    {
        s += ",\"hasBFv\":true";
        try {
            local bfvSk = uSk.getSkillByID("perk.rf_battle_fervor");
            if (bfvSk != null)
            {
                try { if (bfvSk.m.Stacks > 0) s += ",\"bfvSt\":" + bfvSk.m.Stacks.tointeger(); } catch (eBF1) {}
                try { if (bfvSk.m.HasAttackedThisTurn) s += ",\"bfvAtk\":true"; } catch (eBF2) {}
            }
        } catch (eBF0) {}
    }
    if (uSk.hasSkill("perk.rf_calculated_strikes")) s += ",\"hasCalc\":true";
    if (uSk.hasSkill("perk.rf_death_dealer")) s += ",\"hasDDeal\":true";
    if (uSk.hasSkill("perk.rf_between_the_ribs")) s += ",\"hasRibs\":true";
    if (uSk.hasSkill("perk.rf_bully")) s += ",\"hasBully\":true";
    _ctx.cmbIsActive = cmbIsActive;
    return s;
};

F.serializeActorPerksR6Json <- function( _ctx )
{
    local u = _ctx.u, uSk = _ctx.uSk, cp = _ctx.cp, ut = _ctx.ut;
    local _actor = _ctx.actor, curRound = _ctx.curRound, visIds = _ctx.visIds, s = "";
    // Gen 88 Round 6 (#89-#97): serialize live perks & dynamic states
    if (uSk.hasSkill("perk.rf_fresh_and_furious"))
    {
        s += ",\"hasFaF\":true";
        try {
            local fafSk = uSk.getSkillByID("perk.rf_fresh_and_furious");
            if (fafSk != null)
            {
                try { if (fafSk.m.IsSpent) s += ",\"fafSp\":1"; } catch (eFaF1) {}
                try { if (fafSk.m.RequiresRecover) s += ",\"fafRec\":1"; } catch (eFaF2) {}
            }
        } catch (eFaF0) {}
    }
    local offTrUnspent = false;
    if (uSk.hasSkill("perk.rf_offhand_training"))
    {
        s += ",\"hasOffTr\":true";
        try {
            local otSk = uSk.getSkillByID("perk.rf_offhand_training");
            if (otSk != null)
            {
                local otSp = false;
                try { otSp = otSk.m.IsSpent; } catch (eOT1) {}
                if (otSp) s += ",\"offTrSp\":1";
                else offTrUnspent = true;
            }
        } catch (eOT0) {}
    }
    if (uSk.hasSkill("effects.rf_trip_artist"))
    {
        s += ",\"hasTrip\":true";
        try {
            local trSk = uSk.getSkillByID("effects.rf_trip_artist");
            if (trSk != null && trSk.m.IsSpent) s += ",\"tripSp\":1";
        } catch (eTr0) {}
    }
    if (uSk.hasSkill("perk.rf_deep_cuts"))
    {
        s += ",\"hasDCut\":true";
        try {
            local dcSk = uSk.getSkillByID("perk.rf_deep_cuts");
            if (dcSk != null)
            {
                local dcTid = dcSk.m.__TargetID;
                if (dcTid != null && typeof dcTid == "integer" && (dcTid in visIds))
                    s += ",\"dCutTgt\":" + dcTid;
            }
        } catch (eDC0) {}
    }
    if (uSk.hasSkill("perk.rf_strength_in_numbers"))
    {
        s += ",\"hasSiN\":true";
        try {
            local sinCnt = ::Tactical.Entities.getAlliedActors(u.getFaction(), ut, 1, true).len();
            s += ",\"sinAdj\":" + sinCnt;
        } catch (eSiN) {}
    }
    if (uSk.hasSkill("perk.rf_retribution"))
    {
        s += ",\"hasRetr\":true";
        try {
            local rtSk2 = uSk.getSkillByID("perk.rf_retribution");
            if (rtSk2 != null && rtSk2.m.Stacks > 0) s += ",\"retrSt\":" + rtSk2.m.Stacks.tointeger();
        } catch (eRetr) {}
    }
    if (uSk.hasSkill("perk.rf_leverage"))
    {
        s += ",\"hasLev\":true";
        try {
            local lvSk = uSk.getSkillByID("perk.rf_leverage");
            if (lvSk != null && lvSk.m.IsForceEnabled) s += ",\"levForce\":true";
        } catch (eLev) {}
    }
    if (uSk.hasSkill("perk.rf_wear_them_down")) s += ",\"hasWtD\":true";
    if (uSk.hasSkill("effects.rf_worn_down")) s += ",\"isWorn\":true";
    if (uSk.hasSkill("perk.rf_mauler"))
    {
        s += ",\"hasMaul\":true";
        try {
            local mlSk = uSk.getSkillByID("perk.rf_mauler");
            if (mlSk != null && mlSk.m.RequiredWeaponType == null) s += ",\"maulAnyW\":true";
        } catch (eMaul) {}
    }
    if (uSk.hasSkill("perk.rf_dismantle"))
    {
        s += ",\"hasDism\":true";
        try {
            local dmSk = uSk.getSkillByID("perk.rf_dismantle");
            if (dmSk != null && dmSk.m.RequiredWeaponType == null) s += ",\"dismAnyW\":true";
        } catch (eDism) {}
    }
    if (uSk.hasSkill("effects.rf_dismantled"))
    {
        try {
            local dmEff = uSk.getSkillByID("effects.rf_dismantled");
            if (dmEff != null)
            {
                local dh = 0, db = 0;
                try { dh = dmEff.m.HeadHitCount.tointeger(); } catch (eDm1) {}
                try { db = dmEff.m.BodyHitCount.tointeger(); } catch (eDm2) {}
                if (dh > 0) s += ",\"dismH\":" + dh;
                if (db > 0) s += ",\"dismB\":" + db;
            }
        } catch (eDmE) {}
    }
    if (uSk.hasSkill("perk.rf_swordmaster_juggernaut")) s += ",\"hasJug\":true";
    if (uSk.hasSkill("perk.bgp_iron_juggernaut"))
    {
        s += ",\"hasIJug\":true";
        try {
            local ijSk = uSk.getSkillByID("perk.bgp_iron_juggernaut");
            if (ijSk != null)
            {
                try {
                    local ijD = ijSk.getChargeDamage().tointeger();
                    if (ijD > 0) s += ",\"ijDmg\":" + ijD;
                } catch (eIJD) {}
                try { if (ijSk.m.IsCharged) s += ",\"ijChg\":true"; } catch (eIJC) {}
            }
        } catch (eIJ) {}
    }
    s += ",\"hasCrossbowMastery\":" + (uSk.hasSkill("perk.mastery.crossbow") ? "true" : "false");
    if (uSk.hasSkill("perk.pale_ud_regenerative")) s += ",\"hasPReg\":true";
    if (uSk.hasSkill("perk.bgp_necro_regeneration")) s += ",\"hasNReg\":true";
    if (uSk.hasSkill("perk.bgp_necro_flesh_of_iron")) s += ",\"hasFoI\":true";
    if (uSk.hasSkill("effects.bgp_necro_minion"))
    {
        s += ",\"isNMin\":true";
        try {
            local minEff = uSk.getSkillByID("effects.bgp_necro_minion");
            if (minEff != null)
            {
                local hasMinReg = false;
                local hasMinAReg = false;
                try { hasMinReg = minEff.m.HasRegen; } catch (eMR0a) {}
                try { hasMinAReg = minEff.m.HasArmorRegen; } catch (eMR0b) {}
                if (hasMinReg)
                {
                    try {
                        local mr = ::BGP.Necro.WillScale.Regen(minEff.getWill()).tointeger();
                        if (mr > 0) s += ",\"minReg\":" + mr;
                    } catch (eMR1) {}
                }
                if (hasMinAReg)
                {
                    try {
                        local mar = ::BGP.Necro.WillScale.IronRegen.tointeger();
                        if (mar > 0) s += ",\"minAReg\":" + mar;
                    } catch (eMR2) {}
                }
                try {
                    local mast = null;
                    try { mast = minEff.getMaster(); } catch (eM1) { try { mast = minEff.m.Master; } catch (eM2) {} }
                    if (mast != null && !::MSU.isNull(mast))
                    {
                        local mid = mast.getID();
                        if (typeof mid == "integer")
                        {
                            s += ",\"masterId\":" + mid;
                            if (mast.isAlive() && mast.getSkills().hasSkill("perk.bgp_necro_fly_swarm"))
                                s += ",\"hasFlyMinion\":true";
                        }
                    }
                } catch (eMF) {}
            }
        } catch (eMin) {}
    }
    if (uSk.hasSkill("perk.pale_ud_soften_blows") || uSk.hasSkill("quirk.soften_blows"))
    {
        s += ",\"hasSoft\":true";
        try {
            local softSk = uSk.getSkillByID("perk.pale_ud_soften_blows");
            if (softSk == null) softSk = uSk.getSkillByID("quirk.soften_blows");
            if (softSk != null && softSk.m.IsUsed) s += ",\"softU\":1";
        } catch (eSoft) {}
    }
    // 场上亡灵宠物的特质（quirk.bgp_*）与亡灵弟兄的同名特技规则相同
    if (uSk.hasSkill("perk.pale_ud_unlife") || uSk.hasSkill("quirk.bgp_unlife"))
    {
        s += ",\"hasUnl\":true";
        try {
            local ulSk = uSk.getSkillByID("perk.pale_ud_unlife");
            if (ulSk == null) ulSk = uSk.getSkillByID("quirk.bgp_unlife");
            if (ulSk != null && ulSk.m.IsSpent) s += ",\"unlUsed\":true";
        } catch (eUl) {}
    }
    if (uSk.hasSkill("perk.pale_ud_plague") || uSk.hasSkill("quirk.bgp_plague")) s += ",\"hasPlg\":true";
    if (uSk.hasSkill("perk.pale_ud_rot_stench") || uSk.hasSkill("quirk.bgp_rot_stench")) s += ",\"hasRot\":true";
    if (uSk.hasSkill("quirk.bgp_soul_siphon")) s += ",\"hasSip\":true,\"sipQ\":1";
    else if (uSk.hasSkill("perk.pale_ud_soul_siphon")) s += ",\"hasSip\":true";
    if (uSk.hasSkill("perk.bgp_necro_fly_swarm")) s += ",\"hasFly\":true";
    if (uSk.hasSkill("perk.bgp_necro_grandmaster"))
    {
        s += ",\"hasNGM\":true";
        try {
            local ngmSk = uSk.getSkillByID("perk.bgp_necro_grandmaster");
            if (ngmSk != null && ngmSk.m.LastPulseRound == curRound) s += ",\"ngmPulsed\":true";
        } catch (eNGM) {}
    }
    if (uSk.hasSkill("effects.bgp_necro_surge")) s += ",\"hasNSurge\":true";
    if (uSk.hasSkill("perk.pathfinder")) s += ",\"hasPath\":true";
    if (uSk.hasSkill("perk.overwhelm")) s += ",\"hasOvw\":true";
    if (uSk.hasSkill("perk.nine_lives"))
    {
        s += ",\"has9L\":true";
        try {
            local nlSk = uSk.getSkillByID("perk.nine_lives");
            if (nlSk != null && (nlSk.isHidden() || nlSk.m.IsSpent)) s += ",\"nlUsed\":true";
        } catch (e9LU) {}
    }
    if (uSk.hasSkill("effects.nine_lives")) s += ",\"is9LBuff\":true";
    if (uSk.hasSkill("perk.steel_brow") || cp.IsImmuneToCriticals) s += ",\"hasSB\":true";
    if (uSk.hasSkill("perk.bgp_devastating_blow"))
    {
        try {
            local dbSk = uSk.getSkillByID("perk.bgp_devastating_blow");
            if (dbSk != null && dbSk.m.LastUsedRound > 0)
            {
                local cdUntil = dbSk.m.LastUsedRound.tointeger() + dbSk.m.Cooldown.tointeger();
                if (cdUntil >= curRound) s += ",\"devCd\":" + cdUntil;
            }
        } catch (eDBCd) {}
    }
    if (uSk.hasSkill("effects.pale_rot_regen")) s += ",\"isRotReg\":true";
    if (uSk.hasSkill("effects.pale_death_burst"))
    {
        s += ",\"isDBurst\":true";
        try {
            local dbEff = uSk.getSkillByID("effects.pale_death_burst");
            if (dbEff != null && dbEff.m.Used) s += ",\"dbUsed\":true";
        } catch (eDBU) {}
    }
    if (uSk.hasSkill("effects.pale_first_strike")) s += ",\"isFirstS\":true";
    if (uSk.hasSkill("effects.pale_unyielding")) s += ",\"isUny\":true";
    if (uSk.hasSkill("effects.pale_flesh_frenzy")) s += ",\"isFleshF\":true";
    if (uSk.hasSkill("effects.pale_dead_command_status")) s += ",\"isDeadCmd\":true";
    if (uSk.hasSkill("effects.rf_between_the_eyes")) s += ",\"isBtE\":true";
    if (uSk.hasSkill("effects.rf_cheap_trick")) s += ",\"isCT\":true";
    try {
        local ctSk = uSk.getSkillByID("actives.rf_cheap_trick");
        if (ctSk != null && ctSk.m.IsSpent) s += ",\"ctUsed\":true";
    } catch (eCTU) {}
    if (uSk.hasSkill("effects.rf_sprint")) s += ",\"isSpr\":true";
    if (uSk.hasSkill("effects.rf_deep_impact"))
    {
        try {
            local diEff = uSk.getSkillByID("effects.rf_deep_impact");
            local diP = 85;
            if (diEff != null)
            {
                try { diP = ::Math.round(diEff.m.DamageTotalMult * 100.0).tointeger(); } catch (eDI0a) {
                    try { diP = ::Math.round(diEff.m.SkillMult * 100.0).tointeger(); } catch (eDI0b) {
                        try { diP = ::Math.round(diEff.m.DamageMult * 100.0).tointeger(); } catch (eDI1) {
                            try { diP = ::Math.round(diEff.m.Mult * 100.0).tointeger(); } catch (eDI2) {}
                        }
                    }
                }
            }
            s += ",\"diPct\":" + ::Math.max(50, ::Math.min(100, diP));
        } catch (eDI) { s += ",\"isDI\":true"; }
    }
    if (uSk.hasSkill("effects.rf_hooked_shield")) s += ",\"isHookSh\":true";
    try {
        local hkSh = uSk.getSkillByID("actives.rf_hook_shield");
        if (hkSh != null)
        {
            try {
                if (hkSh.m.LastTargetID != null && typeof hkSh.m.LastTargetID == "integer" && (hkSh.m.LastTargetID in visIds))
                    s += ",\"hkLastTgt\":" + hkSh.m.LastTargetID;
            } catch (eHK1) {}
            try {
                if (hkSh.m.IsSpent) s += ",\"hkRefUsed\":true";
            } catch (eHK2a) {
                try { if (hkSh.m.IsAPRefunded || hkSh.m.HasRefundedAP) s += ",\"hkRefUsed\":true"; } catch (eHK2b) {}
            }
        }
    } catch (eHK) {}
    if (uSk.hasSkill("effects.rf_covering_ally") || uSk.hasSkill("effects.rf_cover_ally"))
    {
        s += ",\"isCovAlly\":true";
        try {
            local caEff = uSk.getSkillByID("effects.rf_covering_ally");
            if (caEff == null) caEff = uSk.getSkillByID("effects.rf_cover_ally");
            local caTgt = null;
            if (caEff != null)
            {
                try { caTgt = caEff.m.Ally; } catch (eCA0) { try { caTgt = caEff.m.Target; } catch (eCA1) {} }
            }
            if (caTgt != null && !::MSU.isNull(caTgt))
            {
                local caId = caTgt.getID();
                if (typeof caId == "integer" && (caId in visIds)) s += ",\"covTgt\":" + caId;
            }
        } catch (eCA) {}
    }
    if (uSk.hasSkill("special.rf_bodyguard"))
    {
        try {
            local guardSk = uSk.getSkillByID("special.rf_bodyguard");
            local vip = guardSk.getVIP();
            if (!::MSU.isNull(vip) && (vip.getID() in visIds)) s += ",\"vip\":" + vip.getID() + ",\"vipR\":" + guardSk.getRadius();
        } catch (eVip) {}
    }
    if (uSk.hasSkill("effects.rf_covered_by_ally"))
    {
        s += ",\"isCovBy\":true";
        try {
            local cbEff = uSk.getSkillByID("effects.rf_covered_by_ally");
            local cbProv = null;
            if (cbEff != null)
            {
                try { cbProv = cbEff.m.CoverProvider; } catch (eCB0) {
                    try { cbProv = cbEff.m.Provider; } catch (eCB1) { try { cbProv = cbEff.m.Coverer; } catch (eCB2) {} }
                }
            }
            if (cbProv != null && !::MSU.isNull(cbProv))
            {
                local cbId = cbProv.getID();
                if (typeof cbId == "integer" && (cbId in visIds)) s += ",\"covBy\":" + cbId;
            }
        } catch (eCB) {}
    }
    if (uSk.hasSkill("effects.bgp_feint_guard") || uSk.hasSkill("effects.bgp_guard_stance")) s += ",\"isFGuard\":true";
    if (uSk.hasSkill("effects.bgp_feint_haste"))
    {
        s += ",\"isFHaste\":true";
        try {
            local fhEff = uSk.getSkillByID("effects.bgp_feint_haste");
            if (fhEff != null) s += ",\"fHasteR\":" + fhEff.m.AppliedRound.tointeger();
        } catch (eFH) {}
    }
    if (uSk.hasSkill("effects.rf_onslaught"))
    {
        local onR = 1;
        try {
            local onEff = uSk.getSkillByID("effects.rf_onslaught");
            if (onEff != null) onR = ::Math.max(1, onEff.m.RoundsLeft.tointeger());
        } catch (eOnR) {}
        s += ",\"onsR\":" + onR;
    }
    if (uSk.hasSkill("effects.adrenaline"))
    {
        local adrT = 1;
        try {
            local adEff = uSk.getSkillByID("effects.adrenaline");
            if (adEff != null) adrT = ::Math.max(1, adEff.m.TurnsLeft.tointeger());
        } catch (eAdT) {}
        s += ",\"adrT\":" + adrT;
    }
    if (uSk.hasSkill("effects.hyena_potion") || uSk.hasSkill("effects.rf_hyena_potion") || uSk.hasSkill("effects.hyena_fur_potion")) s += ",\"hasHyenaP\":true";
    if (uSk.hasSkill("trait.bleeder")) s += ",\"hasBleeder\":true";
    try { if (cp.IsResistantToAnyStatuses) s += ",\"hasStRes\":true"; } catch (eASR) {}
    foreach (field, id in { withT = "effects.withered", chlT = "effects.chilled" })
    {
        local fading = uSk.getSkillByID(id);
        if (fading != null) s += ",\"" + field + "\":" + fading.m.TurnsLeft;
    }
    if (uSk.hasSkill("effects.net"))
    {
        s += ",\"isNet\":true";
        try {
            local bfSkN = uSk.getSkillByID("actives.break_free");
            if (bfSkN != null && bfSkN.getActionPointCost() >= 6) s += ",\"angNet\":true";
        } catch (eAN) {}
    }
    if (uSk.hasSkill("effects.web")) s += ",\"isWeb\":true";
    if (uSk.hasSkill("effects.rooted") || (cp.IsRooted && !uSk.hasSkill("effects.net") && !uSk.hasSkill("effects.web")))
        s += ",\"isRoot\":true" + (uSk.hasSkill("effects.rooted") ? "" : ",\"held\":1");
    if (cp.IsStunned) s += ",\"isStun\":true";
    if (uSk.hasSkill("effects.shieldwall")) s += ",\"isSW\":true";
    if (uSk.hasSkill("effects.riposte")) s += ",\"isRip\":true";
    if (uSk.hasSkill("effects.bgp_graft_bone"))
    {
        s += ",\"gBone\":true";
        try {
            local gbSk = uSk.getSkillByID("effects.bgp_graft_bone");
            if (gbSk != null)
            {
                local gbP = ::Math.max(0, gbSk.m.Pool.tointeger());
                local gbT = gbP > 0 ? gbSk.m.Thorns.tointeger() : 0;
                s += ",\"gBoneP\":" + gbP + ",\"gBoneT\":" + gbT;
            }
        } catch (eGb) {}
    }
    if (uSk.hasSkill("effects.bgp_graft_tendon")) s += ",\"gTend\":true";
    if (uSk.hasSkill("effects.pale_living_bond")) s += ",\"livBond\":true";
    if (this.isCasterRole(u) || uSk.hasSkill("perk.bgp_necro_regeneration") || uSk.hasSkill("perk.bgp_necro_flesh_of_iron"))
    {
        try {
            local wVal = ::BGP.Necro.getWill(u).tointeger();
            if (wVal >= 0) s += ",\"will\":" + wVal;
        } catch (eW) {}
    }
    if (uSk.hasSkill("effects.dazed"))
    {
        local dzT = 1;
        try {
            local dzE = uSk.getSkillByID("effects.dazed");
            if (dzE != null) dzT = ::Math.max(1, dzE.m.TurnsLeft.tointeger());
        } catch (eDz) {}
        s += ",\"dazeT\":" + dzT;
    }
    if (uSk.hasSkill("effects.staggered"))
    {
        local stgT = 1;
        try {
            local stgE = uSk.getSkillByID("effects.staggered");
            if (stgE != null) stgT = ::Math.max(1, stgE.m.TurnsLeft.tointeger());
        } catch (eStg) {}
        s += ",\"stagT\":" + stgT;
    }
    if (uSk.hasSkill("effects.possessed_undead"))
    {
        local posT = 1;
        try {
            local pfx = uSk.getSkillByID("effects.possessed_undead");
            if (pfx != null)
            {
                try { if (pfx.m.BGP_TurnsLeft > 0) posT = pfx.m.BGP_TurnsLeft.tointeger(); } catch (ePt1) {
                    try { if (pfx.m.TurnsLeft > 0) posT = pfx.m.TurnsLeft.tointeger(); } catch (ePt2) {}
                }
                try {
                    local caster = pfx.m.Possessor;
                    if (caster != null && !::MSU.isNull(caster) && caster.isAlive())
                        s += ",\"posBy\":" + caster.getID();
                } catch (eOwner) {}
                try { s += ",\"posBaseAP\":" + u.getBaseProperties().ActionPoints.tointeger(); } catch (eBase) {}
                if (pfx.m.BGP_Will != null)
                    s += ",\"posW\":" + pfx.m.BGP_Will.tointeger();
            }
        } catch (ePw) {}
        s += ",\"posT\":" + posT;
    }
    if (uSk.hasSkill("effects.bgp_necro_infusion"))
    {
        local infT = 1;
        try {
            local inE = uSk.getSkillByID("effects.bgp_necro_infusion");
            if (inE != null) infT = ::Math.max(1, inE.m.TurnsLeft.tointeger());
        } catch (eInT) {}
        s += ",\"infT\":" + infT;
    }
    if (uSk.hasSkill("effects.bgp_curse_of_ages"))
    {
        local curT = 1;
        local curD = 10;
        try {
            local cuE = uSk.getSkillByID("effects.bgp_curse_of_ages");
            if (cuE != null)
            {
                try { curT = ::Math.max(1, cuE.m.TurnsLeft.tointeger()); } catch (eCu1) {}
                try { curD = ::Math.max(1, cuE.m.Decay.tointeger()); } catch (eCu2) {}
            }
        } catch (eCu) {}
        s += ",\"curT\":" + curT + ",\"curD\":" + curD;
    }
    if (uSk.hasSkill("effects.rf_arrow_to_the_knee") || uSk.hasSkill("effects.rf_arrow_to_the_knee_debuff"))
    {
        local knT = 1;
        try {
            local knE = uSk.getSkillByID("effects.rf_arrow_to_the_knee");
            if (knE == null) knE = uSk.getSkillByID("effects.rf_arrow_to_the_knee_debuff");
            if (knE != null) knT = ::Math.max(1, knE.m.TurnsLeft.tointeger());
        } catch (eKn) {}
        s += ",\"kneeT\":" + knT;
    }
    if (uSk.hasSkill("effects.bgp_undead_poison"))
    {
        local upT = 1;
        try {
            local upE = uSk.getSkillByID("effects.bgp_undead_poison");
            if (upE != null) upT = ::Math.max(1, upE.m.TurnsLeft.tointeger());
        } catch (eUP) {}
        s += ",\"uPoisT\":" + upT;
    }
    if (uSk.hasSkill("effects.pale_corpse_poison"))
    {
        local cpT = 1;
        try {
            local cpE = uSk.getSkillByID("effects.pale_corpse_poison");
            if (cpE != null) cpT = ::Math.max(1, cpE.m.TurnsLeft.tointeger());
        } catch (eCPo) {}
        s += ",\"cPoisT\":" + cpT;
    }
    if (uSk.hasSkill("racial.goblin_ambusher") || uSk.hasSkill("effects.poison_coat") || uSk.hasSkill("effects.goblin_poison_coat") || uSk.hasSkill("effects.goblin_poison_potion"))
        s += ",\"hasGPois\":true";
    try {
        local scE = uSk.getSkillByID("effects.spider_poison_coat");
        if (scE != null)
        {
            local scL = 1;
            try { scL = scE.m.AttacksLeft.tointeger(); } catch (eSC1) {}
            if (scL > 0) s += ",\"spCoat\":" + scL;
        }
    } catch (eSC) {}
    try {
        local gpT = 0;
        local spT = 0;
        local spSt = 0;
        local spTickN = 0;
        foreach (skP in uSk.m.Skills)
        {
            if (skP == null) continue;
            local pid = skP.getID();
            if (pid == "effects.goblin_poison")
            {
                local tP = 1;
                try { tP = ::Math.max(1, skP.m.TurnsLeft.tointeger()); } catch (eGP1) {}
                if (tP > gpT) gpT = tP;
            }
            else if (pid == "effects.spider_poison")
            {
                local tS = 1;
                try { tS = ::Math.max(1, skP.m.TurnsLeft.tointeger()); } catch (eSP1) {}
                if (tS > spT) spT = tS;
                spSt += 1;
                try {
                    if (skP.m.LastRoundApplied == curRound) spTickN += 1;
                } catch (eSP2) {}
            }
        }
        if (gpT > 0) s += ",\"gPoisT\":" + gpT;
        if (spT > 0)
        {
            s += ",\"sPoisT\":" + spT + ",\"sPoisSt\":" + spSt;
            if (spTickN > 0)
            {
                s += ",\"sPoisTick\":true";
                if (spSt > spTickN) s += ",\"sPoisRemSt\":" + (spSt - spTickN);
            }
        }
    } catch (ePois) {}
    if (uSk.hasSkill("effects.rf_hold_steady"))
    {
        local hsR = 1;
        try {
            local hsE = uSk.getSkillByID("effects.rf_hold_steady");
            if (hsE != null) hsR = ::Math.max(1, hsE.m.RoundsLeft.tointeger());
        } catch (eHSR) {}
        s += ",\"isHoldS\":true,\"hstR\":" + hsR;
    }
    if (uSk.hasSkill("effects.sleeping")) s += ",\"isSleep\":true";
    if (uSk.hasSkill("effects.charmed"))
    {
        s += ",\"isCharm\":true";
        try {
            local chE = uSk.getSkillByID("effects.charmed");
            if (chE != null)
            {
                try { s += ",\"charmT\":" + ::Math.max(1, chE.m.TurnsLeft.tointeger()); } catch (eCh1) {}
                try {
                    local origF = chE.m.OriginalFaction;
                    if (typeof origF == "integer")
                    {
                        local oSide = (origF == ::Const.Faction.Player || origF == ::Const.Faction.PlayerAnimals) ? 0 : 1;
                        if (oSide == 1)
                        {
                            try {
                                if (_actor.isAlliedWith(origF)) oSide = 0;
                            } catch (eCh2b) {
                                try { if (::World.FactionManager.isAlliedWithPlayer(origF)) oSide = 0; } catch (eCh2c) {}
                            }
                        }
                        s += ",\"origSide\":" + oSide;
                    }
                } catch (eCh2) {}
                try {
                    local chM = null;
                    try { chM = chE.m.Master; } catch (eCh3a) { try { chM = chE.m.Caster; } catch (eCh3b) {} }
                    if (chM != null && !::MSU.isNull(chM))
                    {
                        local chId = chM.getID();
                        if (typeof chId == "integer" && (chId in visIds)) s += ",\"charmBy\":" + chId;
                    }
                    else if (chE.ClassName == "pale_banshee_charmed_effect") s += ",\"charmSong\":true";
                } catch (eCh3) {}
            }
        } catch (eCh) {}
    }
    if (uSk.hasSkill("effects.rf_commanded")) s += ",\"isCmd\":true";
    if (uSk.hasSkill("effects.rf_dented_armor")) s += ",\"isDent\":true";
    if (uSk.hasSkill("effects.bgp_seal_vanguard")) s += ",\"sealT\":1";
    else if (uSk.hasSkill("effects.bgp_seal_center")) s += ",\"sealT\":2";
    else if (uSk.hasSkill("effects.bgp_seal_shadow")) s += ",\"sealT\":3";
    try {
        // The kind this brother holds, or would get from his best talent.
        local vessel = uSk.getSkillByID("effects.bgp_vessel");
        if (vessel != null) s += ",\"hasVes\":true,\"vesK\":" + vessel.m.Kind;
        else if (u.getFaction() == ::Const.Faction.Player)
        {
            local top = ::BGP.getTopTalent(u);
            if (top != null) s += ",\"vesK\":" + ::BGP.AttrInfo[top.Attr].Kind;
        }
        if (u.getFaction() == ::Const.Faction.Player)
        {
            local tier = ::BGP.getCultistTier(u);
            if (tier >= 0) s += ",\"vesT\":" + tier;
        }
    } catch (eVes) {}
    try {
        local discSk = uSk.getSkillByID("actives.bgp_discerning");
        if (discSk != null)
        {
            local dRem = -1;
            try { dRem = ::Math.max(0, 3 - discSk.m.Targets.len()); } catch (eD1) {}
            if (dRem < 0)
            {
                try { dRem = discSk.getRemainingUses().tointeger(); } catch (eD2) {}
            }
            if (dRem >= 0) s += ",\"discRem\":" + dRem;
        }
    } catch (eDisc) {}
    try {
        local sbH = uSk.getSkillByID("actives.sb_heal_skill");
        if (sbH != null)
        {
            local hC = sbH.m.Skillcharge.tointeger();
            s += ",\"sbHealC\":" + ::Math.max(0, hC);
        }
    } catch (eSBH) {}
    local smStVal = this.getSwordmasterStance(uSk);
    if (smStVal > 0) s += ",\"smSt\":" + smStVal;
    try {
        local bleedN = 0;
        local bleedTicked = false;
        local bleedNewN = 0;
        foreach (skB in uSk.m.Skills)
        {
            if (skB != null && skB.getID() == "effects.bleeding")
            {
                local stB = 1;
                try { if (skB.m.Stacks > 0) stB = skB.m.Stacks.tointeger(); } catch (eBS1) {}
                bleedN += stB;
                try {
                    if (skB.m.LastRoundApplied == curRound) bleedTicked = true;
                } catch (eBS2a) {
                    try { if (skB.m.HasDealtDamageThisTurn) bleedTicked = true; } catch (eBS2b) {}
                }
                try {
                    if (skB.m.StacksThisTurn > 0)
                        bleedNewN += skB.m.StacksThisTurn.tointeger();
                } catch (eBS3) {}
            }
        }
        if (bleedN > 0) s += ",\"bleedSt\":" + bleedN;
        if (bleedTicked) s += ",\"bleedTurn\":true";
        if (bleedNewN > 0) s += ",\"bleedNew\":" + bleedNewN;
    } catch (eBldSt) {}
    if (uSk.hasSkill("effects.hex_master"))
    {
        try {
            local hm = uSk.getSkillByID("effects.hex_master");
            if (hm != null)
            {
                local slv = null;
                try { slv = hm.m.Slave; } catch (eHx1) {}
                if (slv != null && !::MSU.isNull(slv))
                {
                    local slvActor = null;
                    try { slvActor = slv.getContainer().getActor(); } catch (eHx2) {}
                    if (slvActor != null && !::MSU.isNull(slvActor))
                    {
                        local slvId = slvActor.getID();
                        if (typeof slvId == "integer" && (slvId in visIds))
                            s += ",\"hexTgt\":" + slvId;
                    }
                }
                local hxT = 1;
                try { if (hm.m.TurnsLeft > 0) hxT = hm.m.TurnsLeft.tointeger(); } catch (eHx3) {}
                s += ",\"hexT\":" + hxT;
            }
        } catch (eHx) {}
    }
    // Gen 89 (#125/#126): mod_undead_curse (`UC_IsDeathless`) state & perks serialization
    // Always read directly inside try/catch (never use membership operator on u.m, which returns false for prototype-inherited keys).
    // Serialize live form state, not derived guesses based on gear weight.
    try {
        local aura = uSk.getSkillByID("special.uc_aura_manager");
        if (aura != null) s += ",\"ucDread\":" + (aura.m.IsDreaded ? "true" : "false");
        local flagsUC = u.getFlags();
        if (flagsUC.has("uc.MinionOwner") && (flagsUC.has("uc.Minion") || flagsUC.has("uc.FallenShell")))
            s += ",\"ucOwner\":" + flagsUC.getAsInt("uc.MinionOwner");
    } catch (eOwnerUC) {}
    try {
        if (cp.DamageReceivedMiasmaMult != 1.0) s += ",\"miasmaMult\":" + cp.DamageReceivedMiasmaMult.tofloat();
    } catch (eMiasmaMult) {}
    local ucDL = false;
    try { if (u.m.UC_IsDeathless == true) ucDL = true; } catch (eUCD) {}
    if (ucDL)
    {
        s += ",\"ucDL\":true";
        local ucForm = 0;
        try {
            local uf = u.getFlags();
            if (uf != null && uf.has("uc.Form"))
            {
                local ufVal = uf.get("uc.Form");
                if (ufVal == "uc_form_skeleton_effect") ucForm = 1;
                else if (ufVal == "uc_form_mummy_effect") ucForm = 2;
                else if (ufVal == "uc_form_necrosavant_effect") ucForm = 3;
            }
        } catch (eUCF) {}
        if (ucForm > 0) s += ",\"ucForm\":" + ucForm;
        if (ucForm == 2)
        {
            try {
                local fSk = uSk.getSkillByID("effects.uc_form");
                if (fSk != null && fSk.m.HasAttackedThisTurn) s += ",\"ucAtk\":true";
                if (fSk != null && fSk.m.Shell != null && fSk.m.Shell.len() >= 2)
                    s += ",\"ucSh\":[" + fSk.m.Shell[0].tointeger() + "," + fSk.m.Shell[1].tointeger() + "]";
            } catch (eUCSh) {}
        }
        try {
            local rfbSk = uSk.getSkillByID("effects.uc_rise_from_bones");
            if (rfbSk != null)
            {
                local rfbCh = rfbSk.m.Charges.tointeger();
                if (rfbCh > 0) s += ",\"ucRise\":" + rfbCh;
            }
        } catch (eUCRf) {}
        if (uSk.hasSkill("effects.uc_bone_pile")) s += ",\"ucPile\":true";
        try {
            local shSk = uSk.getSkillByID("perk.uc_soul_harvest");
            if (shSk != null)
            {
                local shCh = shSk.m.Charges.tointeger();
                if (shCh > 0) s += ",\"ucSoul\":" + shCh;
            }
        } catch (eUCSH) {}
        local ucPks = 0;
        if (uSk.hasSkill("perk.uc_necrotic_resonance")) ucPks = ucPks | 1;
        if (uSk.hasSkill("perk.uc_child_of_night")) ucPks = ucPks | 2;
        if (uSk.hasSkill("perk.uc_rot_restraint")) ucPks = ucPks | 4;
        if (uSk.hasSkill("perk.uc_dominion")) ucPks = ucPks | 8;
        if (uSk.hasSkill("perk.uc_grave_cold")) ucPks = ucPks | 16;
        if (uSk.hasSkill("perk.uc_grave_miasma")) ucPks = ucPks | 32;
        if (uSk.hasSkill("perk.uc_horrifying_presence") && ("UndeadCurse" in ::getroottable())
            && ::UndeadCurse.getHelmetVision(u) >= ::UndeadCurse.Const.Perks.DreadMinVision)
            ucPks = ucPks | 64;
        if (uSk.hasSkill("perk.uc_decrepitude")) ucPks = ucPks | 128;
        if (uSk.hasSkill("perk.uc_deferred_death")) ucPks = ucPks | 256;
        if (uSk.hasSkill("perk.uc_soul_harvest")) ucPks = ucPks | 512;
        if (ucPks != 0) s += ",\"ucPks\":" + ucPks;
        if (uSk.hasSkill("effects.uc_consume_life"))
        {
            local ucCLVal = 1;
            try {
                local clSk = uSk.getSkillByID("effects.uc_consume_life");
                if (clSk != null && clSk.m.IsPrimed == true) ucCLVal = 2;
            } catch (eUCCL) {}
            s += ",\"ucCL\":" + ucCLVal;
        }
        if (uSk.hasSkill("effects.uc_funeral_shrouds")) s += ",\"ucFS\":true";
        if (ucForm == 1 && ("UndeadCurse" in ::getroottable()))
        {
            try {
                local curMin = ::UndeadCurse.getMinionsOnField(u).len().tointeger();
                local capMin = ::UndeadCurse.getMinionLimit(u).tointeger();
                s += ",\"ucMin\":[" + curMin + "," + capMin + "]";
            } catch (eUCMin) {}
        }
    }
    if (uSk.hasSkill("effects.uc_on_the_edge")) s += ",\"ucEdge\":true";
    if (uSk.hasSkill("effects.uc_decrepitude")) s += ",\"ucDecr\":true";
    _ctx.offTrUnspent = offTrUnspent;
    return s;
};

F.serializeActorSkillsJson <- function( _ctx )
{
    local u = _ctx.u, uSk = _ctx.uSk, cp = _ctx.cp, ut = _ctx.ut, _actor = _ctx.actor;
    local rootID = _ctx.rootID, mapW = _ctx.mapW, mapH = _ctx.mapH, visActors = _ctx.visActors;
    local cmbIsActive = _ctx.cmbIsActive, offTrUnspent = _ctx.offTrUnspent, s = "";
    // Gen 87 Pillar 1 + Gen 88 A1/#70/#73: Direct runtime `[SkillSlot; 16]` 11-tuple active skill list.
    // Prioritize usable/affordable skills before unusable ones (A1), snapshot/restore mutable fields around
    // `onAnySkillUsed` (#70 rf_vampire_bite HitChanceBonus leak), and emit `cmbMask` when Combo is active (#73).
    try {
        local isRootAct = (u.getID() == rootID);
        local rawActList = uSk.getAllSkillsOfType(::Const.SkillType.Active);
        local actPri = [];
        local actRem = [];
        local actPet = [];
        foreach (ask0 in rawActList)
        {
            if (ask0 == null) continue;
            local asid0 = ask0.getID();
            if (asid0=="actives.rf_passing_step" && "PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && ::PaleSovereign.Mounts.isCavalry(u)) continue;
            // A rider thrown off mid-search can slay mounts on foot, so the skill the saddle hides is sent too.
            if (ask0.isHidden() && !(asid0 == "actives.pale_slay_mount" && ::PaleSovereign.Mounts.isMounted(u))) continue;
            // Bare fists count where they are all an enemy has: monks, the sacrifice, the grave revenant.
            if (asid0 == "" || asid0 == "actives.hand_to_hand" && !uSk.hasSkill("effects.disarmed") && (u.isPlayerControlled() || u.getMainhandItem() != null)) continue;
            if (asid0 == "actives.companions_tame" || asid0 == "actives.leash_companion")
                actPet.push(ask0);
            else if (this.isUnleashPetSkillID(asid0))
            {
                if (ask0.isUsable() && ask0.isAffordable() && this.hasValidUnleashTile(ask0, ut))
                    actPri.push(ask0);
                else
                    actPet.push(ask0);
            }
            else if (ask0.isUsable() && ask0.isAffordable())
                actPri.push(ask0);
            else
                actRem.push(ask0);
        }
        local actList = [];
        foreach (a1 in actPri) actList.push(a1);
        foreach (a2 in actRem) actList.push(a2);
        foreach (a3 in actPet) actList.push(a3);
        local baseTotM = ::Math.maxf(0.01, cp.DamageRegularMult * cp.DamageTotalMult);
        local natural = this.naturalRoll(u, cp);
        local roll = natural != null ? natural : [cp.DamageRegularMin, cp.DamageRegularMax, cp.DamageArmorMult];
        local baseAvg = ::Math.maxf(1.0, 0.5 * (roll[0] + roll[1]) * baseTotM);
        local baseArmM = ::Math.maxf(0.01, roll[2]);
        local skBuf = "";
        local skBaseApBuf = "";
        local skWepBuf = "";
        local skDistBuf = "";
        local skFatAddBuf = "";
        local skFatRawBuf = "";
        local aiming = this.aimingPerks(u, uSk);
        local fatTracked = this.trackedFatigueMult(uSk);
        local rush = uSk.getSkillByID("perk.rf_the_rush_of_battle");
        if (rush != null) fatTracked *= 1.0 - rush.getBonus() * 0.01;
        local actorFatOnSk = 0;
        try { actorFatOnSk = cp.FatigueOnSkillUse.tointeger(); } catch (eAFos) {}
        if (actorFatOnSk != 0) s += ",\"fatOnSk\":" + actorFatOnSk;
        local skCnt = 0;
        local skMax = isRootAct ? 24 : 16;
        local cmbMask = 0;
        local offTrMask = 0;
        local skTgtBuf = "";
        local ohItemSk = null;
        try { ohItemSk = u.getItems().getItemAtSlot(::Const.ItemSlot.Offhand); } catch (eOHSk) {}
        foreach (ask in actList)
        {
            local asid = ask.getID();
            local aap = ask.getActionPointCost().tointeger();
            local afat = ask.getFatigueCost().tointeger();
            local armin = ask.getMinRange().tointeger();
            local armax = ask.getMaxRange().tointeger();
            local baseApVal = -1;
            try { baseApVal = ask.getBaseValue("ActionPointCost").tointeger(); } catch (eBAp) {}
            if (cmbIsActive && skCnt < 24)
            {
                if (baseApVal > 3 || (baseApVal < 0 && aap >= 3 && asid != "actives.footwork" && asid != "actives.rf_sanguine_curse"))
                    cmbMask = cmbMask | (1 << skCnt);
            }
            local swMeta = 0;
            try {
                local sIt = ask.getItem();
                if (sIt != null && !::MSU.isNull(sIt))
                {
                    if (sIt.isItemType(::Const.Items.ItemType.Weapon))
                    {
                        if (sIt.isWeaponType(::Const.Items.WeaponType.Axe)) swMeta = swMeta | 1;
                        if (sIt.isWeaponType(::Const.Items.WeaponType.Cleaver)) swMeta = swMeta | 2;
                    }
                    if (ohItemSk != null && !::MSU.isNull(ohItemSk) && ::MSU.isEqual(sIt,ohItemSk))
                    {
                        swMeta = swMeta | 4;
                        if (offTrUnspent && aap == 0 && skCnt < 24)
                            offTrMask = offTrMask | (1 << skCnt);
                    }
                }
            } catch (eSWM) {}
            local ahb = 0;
            try { ahb = ask.m.HitChanceBonus.tointeger(); } catch (eAH) {}
            local ignShBit = 0;
            try { if (!ask.m.IsShieldRelevant) ignShBit = 16; } catch (eISh) {}
            local isRawUsable = ask.isUsable();
            local isRawAff = ask.isAffordable();
            swMeta = swMeta | 32 | (isRawUsable ? 8 : 0) | (isRawAff ? 16 : 0);
            local isUsableAff = (isRawUsable && isRawAff);
            if (isUsableAff && this.isUnleashPetSkillID(asid) && !this.hasValidUnleashTile(ask, ut))
                isUsableAff = false;
            local afl = (ask.isAttack() ? 1 : 0) | (ask.isAOE() ? 2 : 0) | (ask.isRanged() ? 4 : 0) | (isUsableAff ? 8 : 0) | ignShBit;
            local dmgPct = 100;
            local armPct = 0;
            local dirPct = 0;
            local admg = 0;
            if (ask.isAttack())
            {
                local atkMod = this.probeAttackSkillMods(ask, asid, cp, ahb, baseAvg, baseTotM, baseArmM);
                ahb = atkMod.ahb + this.aimingBonus(aiming, ask);
                dmgPct = atkMod.dmgPct;
                armPct = atkMod.armPct;
                dirPct = atkMod.dirPct;
                admg = atkMod.admg;
            }
            if (isRootAct && (afl & 8) != 0)
            {
                try {
                    local isTgtOk = false;
                    try { isTgtOk = ask.m.IsTargeted; } catch (eIsT) { try { isTgtOk = ask.isTargeted(); } catch (eIsT2) {} }
                    // Preserve the configured chance scale, including the Beastmaster bonus.
                    if (asid == "actives.companions_tame" && "Tame" in ::BGP)
                        s += ",\"tameAnchor\":" + ::Math.round(::BGP.Tame.getAnchorPct(u) * ::BGP.Tame.getResolveMult(u) * 10000.0).tointeger();
                    if (isTgtOk || asid == "actives.uc_necrosavant_bite")
                    {
                        local okIds = "";
                        foreach (vu in visActors)
                        {
                            local vt = vu.getTile();
                            if (vt != null && ask.isUsableOn(vt, ut))
                                okIds += (okIds.len() > 0 ? "," : "") + vu.getID();
                        }
                        skTgtBuf += (skTgtBuf.len() > 0 ? "," : "") + "\"" + asid + "\":[" + okIds + "]";
                    }
                } catch (eTOk) {}
            }
            local fatAdjVal = actorFatOnSk;
            local fatMultAdj = 1.0;
            try {
                foreach (cAdj in cp.SkillCostAdjustments)
                {
                    if (cAdj == null) continue;
                    local adjOk = false;
                    try { adjOk = ask.isAdjustmentApplicable(cAdj); } catch (eFA0) {
                        try { adjOk = ("ID" in cAdj) && cAdj.ID == asid; } catch (eFA0b) {}
                    }
                    if (adjOk)
                    {
                        if ("FatigueAdjust" in cAdj) fatAdjVal += cAdj.FatigueAdjust.tointeger();
                        if ("FatigueMultAdjust" in cAdj) fatMultAdj *= cAdj.FatigueMultAdjust;
                    }
                }
            } catch (eFA1) {}
            local rawFatStr = "-1";
            try {
                local rawF = ask.m.FatigueCost * ask.m.FatigueCostMult * cp.FatigueEffectMult * fatMultAdj;
                if (rawF > 0.0)
                    rawF = rawF / fatTracked;
                local rawTenK = ::Math.max(0, ::Math.round(rawF * 10000.0).tointeger());
                local rawWhole = (rawTenK / 10000).tointeger();
                local rawFrac = rawTenK - rawWhole * 10000;
                if (rawFrac == 0) rawFatStr = "" + rawWhole;
                else
                {
                    local fStr = "" + rawFrac;
                    while (fStr.len() < 4) fStr = "0" + fStr;
                    while (fStr.len() > 1 && fStr.slice(fStr.len() - 1) == "0") fStr = fStr.slice(0, fStr.len() - 1);
                    rawFatStr = rawWhole + "." + fStr;
                }
            } catch (eFRaw) { rawFatStr = "-1"; }
            skBuf += (skCnt > 0 ? "," : "") + "[\"" + asid + "\"," + aap + "," + afat + "," + armin + "," + armax + "," + ahb + "," + afl + "," + dmgPct + "," + armPct + "," + dirPct + "," + admg + "]";
            skBaseApBuf += (skCnt > 0 ? "," : "") + baseApVal;
            skWepBuf += (skCnt > 0 ? "," : "") + swMeta;
            skDistBuf += (skCnt > 0 ? "," : "") + this.probeDistance(ask, u, cp);
            skFatAddBuf += (skCnt > 0 ? "," : "") + fatAdjVal;
            skFatRawBuf += (skCnt > 0 ? "," : "") + rawFatStr;
            if (++skCnt >= skMax) break;
        }
        if (skCnt > 0)
        {
            s += ",\"skSlots\":[" + skBuf + "]";
            s += ",\"skBaseAp\":[" + skBaseApBuf + "]";
            s += ",\"skWep\":[" + skWepBuf + "]";
            s += ",\"skDist\":[" + skDistBuf + "]";
            s += ",\"skFatAdd\":[" + skFatAddBuf + "]";
            s += ",\"skFatRaw\":[" + skFatRawBuf + "]";
        }
        else
        {
            // Emit explicit empty array so Rust distinguishes collected-empty from legacy omitted `skSlots`.
            s += ",\"skSlots\":[]";
        }
        if (isRootAct && skTgtBuf.len() > 0) s += ",\"skTgtOk\":{" + skTgtBuf + "}";
        // Round 7: Compact root-only legal tile lists (`skTileOk`) for tile-targeted Necro/Pale spells
        // (enforced strictly at unmutated root state so empty/corpse aim tiles match `isUsableOn` 1:1).
        if (isRootAct)
        {
            local tileOkBuf = "";
            try {
                local tileSids = [
                    "actives.bgp_necro_raise",
                    "actives.raise_undead",
                    "actives.bgp_corpse_explosion",
                    "actives.bgp_necro_curse_of_ages",
                    "actives.pale_soul_bind",
                    "actives.pale_crusader_sanctify",
                    "actives.pale_summon_skeleton",
                    "actives.pale_summon_zombie",
                    "actives.uc_blood_flight",
                    "actives.darkflight",
                    "actives.uc_infect_corpse",
                    "actives.uc_raise_dead"
                ];
                try {
                    foreach (askU in rawActList)
                    {
                        if (askU == null) continue;
                        local uSid = askU.getID();
                        if (uSid.find("actives.uc_summon_minion") == 0 && tileSids.find(uSid) == null)
                            tileSids.push(uSid);
                    }
                } catch (eUCSum) {}
                foreach (tsid in tileSids)
                {
                    local tsk = uSk.getSkillByID(tsid);
                    if (tsk == null) continue;
                    local ptsBuf = "";
                    local ptsCnt = 0;
                    if (!tsk.isHidden() && tsk.isUsable() && tsk.isAffordable())
                    {
                        if (tsid == "actives.pale_summon_skeleton" || tsid == "actives.pale_summon_zombie"
                            || tsid == "actives.uc_infect_corpse" || tsid == "actives.uc_raise_dead"
                            || tsid.find("actives.uc_summon_minion") == 0)
                        {
                            for (local ds = 0; ds < 6; ++ds)
                            {
                                if (!ut.hasNextTile(ds)) continue;
                                local nt = ut.getNextTile(ds);
                                if (nt != null && nt.IsVisibleForPlayer && tsk.isUsableOn(nt, ut))
                                {
                                    ptsBuf += (ptsCnt > 0 ? "," : "") + "[" + nt.SquareCoords.X + "," + nt.SquareCoords.Y + "]";
                                    ++ptsCnt;
                                }
                            }
                        }
                        else if (tsid == "actives.uc_blood_flight" || tsid == "actives.darkflight")
                        {
                            local bfR = 6;
                            try { bfR = ::Math.min(10, ::Math.max(1, tsk.getMaxRange().tointeger() + 1)); } catch (eBFR) {}
                            local bfx0 = ::Math.max(0, ut.SquareCoords.X - bfR);
                            local bfx1 = ::Math.min(mapW - 1, ut.SquareCoords.X + bfR);
                            local bfy0 = ::Math.max(0, ut.SquareCoords.Y - bfR);
                            local bfy1 = ::Math.min(mapH - 1, ut.SquareCoords.Y + bfR);
                            for (local bfx = bfx0; bfx <= bfx1; ++bfx)
                            {
                                for (local bfy = bfy0; bfy <= bfy1; ++bfy)
                                {
                                    local btl = ::Tactical.getTileSquare(bfx, bfy);
                                    if (btl == null || !btl.IsVisibleForPlayer || btl.IsOccupiedByActor) continue;
                                    if (tsk.isUsableOn(btl, ut))
                                    {
                                        ptsBuf += (ptsCnt > 0 ? "," : "") + "[" + bfx + "," + bfy + "]";
                                        ++ptsCnt;
                                    }
                                }
                            }
                        }
                        else if (tsid == "actives.bgp_necro_curse_of_ages")
                        {
                            local seenCurse = {};
                            foreach (vuC in visActors)
                            {
                                if (vuC.isAlliedWith(_actor)) continue;
                                local vtC = vuC.getTile();
                                if (vtC == null) continue;
                                local ringC = [vtC];
                                for (local dc = 0; dc < 6; ++dc)
                                    if (vtC.hasNextTile(dc)) ringC.push(vtC.getNextTile(dc));
                                foreach (ctC in ringC)
                                {
                                    if (ctC == null || !ctC.IsVisibleForPlayer || (ctC.ID in seenCurse)) continue;
                                    seenCurse[ctC.ID] <- true;
                                    if (tsk.isUsableOn(ctC, ut))
                                    {
                                        ptsBuf += (ptsCnt > 0 ? "," : "") + "[" + ctC.SquareCoords.X + "," + ctC.SquareCoords.Y + "]";
                                        ++ptsCnt;
                                    }
                                }
                            }
                        }
                        else
                        {
                            // Corpse-targeted skills (`bgp_necro_raise`, `raise_undead`, `bgp_corpse_explosion`, `pale_soul_bind`)
                            for (local cpx = 0; cpx < mapW; ++cpx)
                            {
                                for (local cpy = 0; cpy < mapH; ++cpy)
                                {
                                    local ctl = ::Tactical.getTileSquare(cpx, cpy);
                                    if (ctl == null || !ctl.IsVisibleForPlayer || !ctl.IsCorpseSpawned) continue;
                                    if (tsk.isUsableOn(ctl, ut))
                                    {
                                        ptsBuf += (ptsCnt > 0 ? "," : "") + "[" + cpx + "," + cpy + "]";
                                        ++ptsCnt;
                                    }
                                }
                            }
                        }
                    }
                    tileOkBuf += (tileOkBuf.len() > 0 ? "," : "") + "\"" + tsid + "\":[" + ptsBuf + "]";
                }
            } catch (eTileOk) {}
            if (tileOkBuf.len() > 0) s += ",\"skTileOk\":{" + tileOkBuf + "}";
            // Gen 92 Step 0.2: Root-only exact C++ post-move ranged LOS map (`stepRngLos`: [[destX,destY,[foeId,...]], ...])
            // for reachable non-ZoC tiles (1..2 steps) so Rust `STEP_AND_ATTACK` matches cliff-overhang occlusion 1:1.
            try {
                local rPri = null;
                local rAp = _actor.getActionPoints();
                foreach (askR in rawActList)
                {
                    if (askR == null || askR.isHidden() || !askR.isRanged()) continue;
                    if (!askR.isUsable() || !askR.isAffordable()) continue;
                    local rap = askR.getActionPointCost();
                    if (rAp >= rap + 2)
                    {
                        if (rPri == null || askR.getMaxRange() > rPri.getMaxRange()) rPri = askR;
                    }
                }
                if (rPri != null && !cp.IsRooted)
                {
                    local rVis = cp.getVision();
                    local rMinR = rPri.getMinRange();
                    local rMaxR = rPri.getMaxRange();
                    local rMaxLvl = 4;
                    try { rMaxLvl = rPri.m.MaxLevelDifference; } catch (eRML) {}
                    local pfStep = null;
                    try {
                        local rtStep = ::getroottable();
                        if ("PaleSovereign" in rtStep && ::PaleSovereign != null && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isEnabled())
                            pfStep = ::PaleSovereign.Flight;
                    } catch (ePFSt) {}
                    local userAirStep = pfStep != null && pfStep.isAirborne(_actor);
                    local rFoes = [];
                    foreach (vf in visActors)
                    {
                        if (vf == null || vf.isAlliedWith(_actor)) continue;
                        local vft = vf.getTile();
                        local vfAir = pfStep != null && pfStep.isAirborne(vf);
                        if (vft != null) rFoes.push([vf.getID(), vft, vfAir]);
                    }
                    if (rFoes.len() > 0)
                    {
                        local rSeen = {};
                        rSeen[ut.ID] <- 0;
                        local rQ = [ut];
                        local rStepBuf = "";
                        local rStepCnt = 0;
                        local rFactions = _actor.getAlliedFactions();
                        for (local rqI = 0; rqI < rQ.len(); ++rqI)
                        {
                            local curR = rQ[rqI];
                            local curD = rSeen[curR.ID];
                            if (curD >= 2) continue;
                            for (local rd = 0; rd < 6; ++rd)
                            {
                                if (!curR.hasNextTile(rd)) continue;
                                local nxtR = curR.getNextTile(rd);
                                if (nxtR == null || (nxtR.ID in rSeen)) continue;
                                if (!nxtR.IsEmpty || ::Math.abs(nxtR.Level - curR.Level) > (userAirStep ? 3 : 1)) continue;
                                rSeen[nxtR.ID] <- curD + 1;
                                rQ.push(nxtR);
                                if (!userAirStep && nxtR.getZoneOfControlCountOtherThan(rFactions) > 0) continue;
                                local okBuf = "";
                                local okCnt = 0;
                                foreach (rfPair in rFoes)
                                {
                                    local rft = rfPair[1];
                                    local rfAir = rfPair[2];
                                    local dRF = nxtR.getDistanceTo(rft);
                                    local dlRF = nxtR.Level - rft.Level;
                                    local effMaxLvl = (userAirStep || rfAir) ? ::Math.max(4, rMaxLvl) : rMaxLvl;
                                    if (dRF >= rMinR && dRF <= rMaxR + ::Math.max(0, dlRF) && ::Math.abs(dlRF) <= effMaxLvl)
                                    {
                                        if (userAirStep || rfAir || nxtR.hasLineOfSightTo(rft, rVis))
                                        {
                                            okBuf += (okCnt > 0 ? "," : "") + rfPair[0];
                                            ++okCnt;
                                        }
                                    }
                                }
                                rStepBuf += (rStepCnt > 0 ? "," : "") + "[" + nxtR.SquareCoords.X + "," + nxtR.SquareCoords.Y + ",[" + okBuf + "]]";
                                ++rStepCnt;
                            }
                        }
                        if (rStepCnt > 0) s += ",\"stepRngLos\":[" + rStepBuf + "]";
                    }
                }
            } catch (eStepLos) {}
        }
        if (cmbIsActive && cmbMask != 0) s += ",\"cmbMask\":" + cmbMask;
        if (offTrUnspent && offTrMask != 0) s += ",\"offTrMask\":" + offTrMask;
    } catch (eSkS) {}
    return s;
};
