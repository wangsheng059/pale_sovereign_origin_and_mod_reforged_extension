"""Compose the local client with the currently installed Plan A scripts."""
import re
from zipfile import ZipFile
from audit import HERE, PROFILE, ROOT

AUTO = "mod_bg_unique_perks/autopilot"
BOOT = "scripts/!mods_preload/mod_local_rules.nut"
BRIDGE = "ui/mods/bgp_rollout/rollout_bridge.js"


def once(code, old, new):
    if code.count(old) != 1:
        raise ValueError("Private client needs review at " + old[:90])
    return code.replace(old, new)


def restore_handlers(text, patch):
    # The two dispatchers were removed in 62efaddd. Keep any later edits outside their hunks.
    lines = text.splitlines()
    chunks = re.split(r"(?m)^@@ .*?@@.*\n", patch)[1:]
    if not chunks:
        raise ValueError("Missing handler patch")
    for chunk in reversed(chunks):
        part = chunk.splitlines()
        before = [s[1:] for s in part if not s.startswith("+")]
        after = [s[1:] for s in part if not s.startswith("-")]
        offsets = [i for i, s in enumerate(lines) if s.rstrip() == before[0]
                   and [v.rstrip() for v in lines[i:i+len(before)]] == before]
        if len(offsets) != 1:
            raise ValueError("Plan A dispatcher changed. Review the private patch before launch.")
        pos = offsets[0]
        lines[pos:pos+len(before)] = after
    return "\n".join(lines) + "\n"


def include(name):
    return f'::include("{AUTO}/{name}");'


def assemble(path, *, reference=False, candidate=False):
    with ZipFile(path) as z:
        def load(key):
            return z.read(key).decode("utf-8-sig").replace("\r\n", "\n")

        # Normal play rebuilds the client at launch. Bind its interface to
        # the actual rules ZIP, keeping candidate code out of older installs.
        wait_support = not reference and (
            candidate or "function waitForApproach(" in load(AUTO + "/wait_and_hold.nut"))
        changes = {}
        for key in (AUTO + "/frontline_exec_modes.nut", "scripts/ai/bgp_autopilot_frontline.nut"):
            patch_path = HERE / (key.split("/")[-1][:-4] + ".patch")
            patch = patch_path.read_text("utf8")
            changes[key] = restore_handlers(load(key), patch)
            if key.endswith("frontline_exec_modes.nut"):
                local = once(load(key), "F.frontlineOnExecute <-", "F.privateLocalExecute <-")
                changes[key] = once(changes[key], "if (this.m.IsPlanBAtomic)", """if (!this.m.IsPlanBAtomic && this.m.PlanBExecTrack == null && this.m.PlanBBagStep2 == null)
            return ::BGP.Autopilot.Frontline.privateLocalExecute.call(this, _entity);
        if (this.m.IsPlanBAtomic)""")
                changes[AUTO + "/base_dispatch.nut"] = local
        changes[BOOT] = once(load(BOOT), '::BGP.HooksMod.require("mod_reforged"',
                             f'::Hooks.registerJS("{BRIDGE}");\n::BGP.HooksMod.require("mod_reforged"')
        main = load(AUTO + ".nut")
    parts = {f.removeprefix("rules/perks/"): (ROOT / f).read_text("utf-8-sig")
             for f in PROFILE["excluded_module_files"] if f.startswith("rules/perks/")}
    key = AUTO + "/planb_templates_and_probe.nut"
    code = parts[key]
    parts[key] = code[:code.index("F.installSafeCharacterPropertiesClone <-")] + code[code.index("F.clonePropsForAttackProbe <-"):]
    counts = "Calls Hits Timeouts StaleDrops RegimeSwitches AtomicOverrides AtomicFallbacks ConsensusTop1 BaseMaterialized FollowUpHits FollowUpDrops MaxMs SamplesMs".split()
    for prefix, end, anchor in (("", ",", "RolloutCalls = 0,"), ("this.Perf.", ";", "this.Perf.RolloutCalls = 0;")):
        metrics = [prefix + "PlanB" + n + " = " + ("[]" if n == "SamplesMs" else "0") + end for n in counts]
        main = once(main, anchor, anchor + "\n        " + "\n        ".join(metrics))
    anchor = "StepStartTime = -1.0"
    main = once(main, anchor, anchor + ''',
            PlanBActiveRegime = "R0_gen75_default", PlanBRegimeIdx = 0,
            PlanBMacroRounds = {}, PlanBAtomicDone = {}, PlanBAtomicCmd = null,
            PlanBFollowUp = null, PlanBParked = {}, PlanBTurnTiles = {},
            PlanBLastExecAudit = null, PlanBRejectRetryKey = "", PlanBRejectRetryCount = 0,
            PlanBR1HadUndisc = false, PlanBSquadFocusID = -1, PlanBSquadLineAnchor = 0, PlanBSquadRound = -1''')
    order = ["planb_" + name for name in ("templates_and_probe", "actor_serializer", "perks_serializer",
             "mount_serializer", "flight_serializer", "frontier_serializer", "board_serializer",
             "gate_and_legal", "client_and_hud")] + ["frontline_planb_atomic_eval"]
    anchor = include("micro_rollout")
    parts[AUTO + "/base_dispatch.nut"] = changes.pop(AUTO + "/base_dispatch.nut")
    order.insert(0, "base_dispatch")
    main = once(main, anchor, "\n".join([anchor] + [include(n) for n in order]))
    key = AUTO + "/frontline_planb_atomic_eval.nut"
    for suffix in ("hold_pass", "stow_offhand", "recover", "skill_target"):
        parts[key] = parts[key].replace('"planb_' + suffix + '"', '"local_' + suffix + '"')
    changes[AUTO + ".nut"] = main
    changes, parts = configure(changes, parts)
    if wait_support:
        wait_guards(changes, parts)
    return changes, parts


def wait_guards(changes, parts):
    key = AUTO + "/planb_board_serializer.nut"
    # CurrentEntities is distinct from the all-actors fallback. An empty
    # serialized list alone does not prove the active actor was last.
    parts[key] = once(parts[key], 'local tqParts = [];', '''local tqParts = [];
    local observedTail = false;''')
    parts[key] = once(parts[key], 'if (!foundRoot)', '''if (foundRoot && tqParts.len() == 0 && seq == bar.m.CurrentEntities)
                {
                    local active = bar.getActiveEntity();
                    observedTail = active != null && !::MSU.isNull(active) && active.getID() == rootID;
                }
                if (!foundRoot)''')
    anchor = r'+ ",\"tq\":[" + tqJson + "]"'
    parts[key] = once(parts[key], anchor, anchor + '\n        ' +
                      r'+ (observedTail ? ",\"tqEmptyAt\":[" + rootID + "," + curRound + "]" : "")')
    key = AUTO + "/planb_client_and_hud.nut"
    anchor = "this.PlanB.InFlightStateSig = this.planBStateSig(_actor);"
    parts[key] = once(parts[key], anchor, anchor + """
        this.PlanB.PrivateExpected <- this.privateCommandState(_actor);""")
    anchor = "st.PlanBAtomicCmd = {"
    parts[key] = once(parts[key], anchor, anchor + """
                        PrivateState = F.PlanB.PrivateExpected,""")
    anchor = "&& stPendPB.PlanBAtomicCmd.Round == ::Time.getRound());"
    parts[key] = once(parts[key], anchor, anchor + """
                            if (hasPendingCmd && F.privateDropChanged(actor,stPendPB,stPendPB.PlanBAtomicCmd))
                                hasPendingCmd = false;""")
    anchor = "stPendPB.PlanBAtomicCmd = fu.Cmd;"
    parts[key] = once(parts[key], anchor, """fu.Cmd.PrivateState <- F.privateCommandState(actor);
                                    """ + anchor)
    key = AUTO + "/planb_perks_serializer.nut"
    anchor = 'if (uSk.hasSkill("effects.bgp_command_link"))'
    parts[key] = once(parts[key], anchor, r'''if (uSk.hasSkill("perk.bgp_flaws_to_fangs") && u.getFaction() == ::Const.Faction.Player)
        s += ",\"flawsCommander\":true";
    ''' + anchor)
    anchor = 'local cCnt = 0;'
    parts[key] = once(parts[key], anchor, r'''if (cmdLk.m.Flaws && cmdLk.hasAny(::BGP.FlawsCoward))
                    s += ",\"cmdFangs\":" + (cmdLk.m.WaitRound == ::BGP.getRound() ? 2 : 1);
                ''' + anchor)
    anchor = 'local stgE = uSk.getSkillByID("effects.staggered");'
    parts[key] = once(parts[key], anchor, anchor + r'''
            if (stgE != null && "PaleLastRound" in stgE.m && u.getTurnOrderInitiative() <= -100000
                && stgE.m.PaleLastRound > ::Tactical.TurnSequenceBar.getCurrentRound())
                s += ",\"stagEndNext\":true";''')
    key = AUTO + "/private_modes.nut"
    parts[key] += "\n" + (HERE / "private_wait.nut").read_text("utf8")
    parts[key] = once(parts[key], '+a.getTile().ID+":"+a.getFatigue();',
                      '+a.getTile().ID+":"+a.getFatigue()+":"+(a.isWaitActionSpent()?1:0)+":"+this.planBStateSig(a);')
    parts[key] = once(parts[key], "local req = ++this.PlanB.NextReqID;",
                      '''if (best.ClassName == "bgp_autopilot_frontline" && best.m.Mode == "wait") name = "wait";
    local req = ++this.PlanB.NextReqID;''')
    parts[key] = once(parts[key], "F.privateModeSync <- function() {",
                      "F.privateModeSync <- function() {\n    this.privateWaitArbitration();")
    key = AUTO + "/frontline_planb_atomic_eval.nut"
    anchor = "if (subM == -3 &&"
    parts[key] = once(parts[key], anchor, '''if (subM == -8 && F.privateBoundSidearm(_entity, cmd, bi))
                    {
                        pickedBag = bi;
                        break;
                    }
                    ''' + anchor)
    anchor = "this.m.LastPlanBCmd = cmd;"
    parts[key] = once(parts[key], anchor, anchor + '''
            if (F.privateDropChanged(_entity, pbState, cmd)) {
                this.m.LastPlanBCmd = null;
                return null;
            }
            if (ck == "wait" && !F.privateWaitCurrent(_entity, cmd)) {
                F.handlePlanBCommandRejected(_entity, agent, pbState, cmd, "wait_state_changed");
                this.m.LastPlanBCmd = null;
                return null;
            }''')
    key = AUTO + "/frontline_exec_modes.nut"
    anchor = 'local actSid = "";'
    changes[key] = once(changes[key], anchor, '''if (::BGP.Autopilot.Frontline.privateDropChanged(_entity,pbSt,execCmd)) {
                    this.m.LastPlanBCmd = null;
                    this.m.Mode = null;
                    this.m.Skill = null;
                    this.m.TargetTile = null;
                    return true;
                }
                ''' + anchor)
    changes[key] = once(changes[key], '''::Tactical.TurnSequenceBar.entityWaitTurn(_entity);
                if (this.m.PlanBExecTrack != null) this.m.PlanBExecTrack.Executed = true;''',
                        '''local accepted = ::Tactical.TurnSequenceBar.entityWaitTurn(_entity);
                if (this.m.PlanBExecTrack != null)
                {
                    if (accepted == true && _entity.isWaitActionSpent()) this.m.PlanBExecTrack.Executed = true;
                    else this.m.PlanBExecTrack.Failure = "wait_not_accepted";
                }''')
    changes[key] = once(changes[key], "local equippedOkM = false;", '''local equippedOkM = false;
            if (this.m.PlanBExecTrack != null && this.m.PlanBExecTrack.Cmd.Kind == "qh_swap"
                && this.m.PlanBExecTrack.Cmd.DestX == -8
                && !::BGP.Autopilot.Frontline.privateBoundSidearm(_entity, this.m.PlanBExecTrack.Cmd, w))
                w = null;''')
    guard = "if (::Tactical.TurnSequenceBar.canEntityWait(_entity))"
    changes[key] = once(changes[key], guard, '''if (::Tactical.TurnSequenceBar.canEntityWait(_entity)
                && (this.m.PlanBExecTrack == null || ::BGP.Autopilot.Frontline.privateWaitCurrent(_entity, this.m.PlanBExecTrack.Cmd)))''')


def configure(changes, parts):
    main = changes[AUTO + ".nut"]
    anchor = 'page.addElement(::MSU.Class.BooleanSetting("bgpMicroRollout"'
    settings = '''page.addEnumSetting("bgpPrivatePlanMode", "Plan B 辅助", ["纯 Plan A", "Plan B 辅助", "Plan B 主导", "后台对照"],
    "私人自动战斗策略", "纯 Plan A 仅用游戏内策略。辅助只采用搜索主动推荐的改选。主导优先使用搜索指令。后台对照保留本地选择并记录建议。辅助和主导需要开启「远程评估与盾卫前顶」，断线或指令无效时回到本地策略。");
page.addElement(::MSU.Class.BooleanSetting("bgpShowPlanBHud", true, "显示私人推演面板", "战斗中显示连接、耗时、推演次数和深度。"));
'''
    main = once(main, anchor, settings + anchor)
    anchor = include("planb_client_and_hud")
    changes[AUTO + ".nut"] = once(main, anchor, include("private_modes") + "\n" + anchor)
    parts[AUTO + "/private_modes.nut"] = (HERE / "modes.nut").read_text("utf8")
    key = AUTO + "/planb_board_serializer.nut"
    anchor = r'+ ",\"puct_max_depth\":8"'
    parts[key] = once(parts[key], anchor, anchor + '\n        ' +
                      r'+ ",\"pure_plan_b_mode\":" + (this.privateMode() == 1 ? "false" : "true")')
    key = AUTO + "/planb_gate_and_legal.nut"
    parts[key] = once(parts[key], 'if (_actor.getFaction() != ::Const.Faction.Player) return null;',
                      'if (!this.privateControlled(_actor)) return null;')
    key = AUTO + "/planb_client_and_hud.nut"
    s = parts[key].replace('F.Rollout.ServerOnline && ::Autopilot.conf("bgpSmartFrontline")', 'F.privateActive()')
    s = s.replace("::Autopilot.isUnderAIControl(actor", "F.privateControlled(actor")
    s = once(s, 'F.recordPlanBTurnTile(actor);', '''if (actor.getFaction() == ::Const.Faction.PlayerAnimals &&
                        this.getBehavior(::Const.AI.Behavior.ID.BGP_Frontline) == null)
                        this.addBehavior(::new("scripts/ai/bgp_autopilot_frontline"));
                    F.recordPlanBTurnTile(actor);''')
    s = once(s, "++this.Perf.PlanBCalls;", """++this.Perf.PlanBCalls;
        ++this.Private.Calls;
        if (_actor.getFaction() == ::Const.Faction.PlayerAnimals) {
            ++this.Private.PetCalls;
            ::logInfo("[PrivatePB] pet="+aidInf+" request="+reqID);
        }""")
    s = once(s, 'local isMac = ("mode_macro"', '''if (reqId >= 0 && reqId == F.Private.ShadowID) {
                F.Private.ShadowID = -1;
                if (F.privateMode() == 3 && "ok" in _data && _data.ok) {
                    ++F.Private.ShadowHits;
                    ::logInfo("[PrivatePB] shadow="+reqId+" B="+_data.action_kind+" skill="+_data.skill_id+" target="+_data.target_ext_id+" x="+_data.dest_x+" y="+_data.dest_y+" depth="+_data.depth+" ms="+_data.rtt_ms);
                }
                return;
            }
            if (!F.privateActive()) return;
            local isMac = ("mode_macro"''')
    s = once(s, '++F.Perf.PlanBHits;', '''++F.Perf.PlanBHits;
            ++F.Private.Hits;
            if (F.privateMode() == 1 && (isMac || !("override_active" in _data) || !_data.override_active)) return;''')
    s = once(s, '        __original();\n    };\n});\n\n// Plan B CoherentUI', '''        __original();
        try { F.privateObserve(this); } catch (err) { ::logInfo("[PrivatePB] observation failed " + err); }
    };
});

// Plan B CoherentUI''')
    s = once(s, 'if (cfgOn) wantVis = true;', 'if (cfgOn && F.privateMode() != 0) wantVis = true;')
    s = once(s, 'if (bgpHudIsRecordingMode()) return;', '''if (bgpHudIsRecordingMode()) return;
        if (F.privateMode() != 0 && !F.Rollout.ServerOnline && ::Time.getExactTime() - F.Private.LastProbe > 6.0) {
            F.Private.LastProbe = ::Time.getExactTime();
            try { this.m.TacticalScreen.m.JSHandle.asyncCall("bgpRolloutProbe", null); } catch (ignored) {}
        }''')
    s = once(s, "if (_pbState == null) return;", '''if (_pbState == null) return;
    if (_status == "executed") ++F.Private.Executed;
    if (_status == "rejected") ++F.Private.Rejected;
    if (_cmd != null && "ActorID" in _cmd && "Kind" in _cmd && (_status == "executed" || _status == "rejected"))
        ::logInfo("[PrivatePB] "+_status+" actor="+_cmd.ActorID+" action="+_cmd.Kind+" skill="+_actualSkillId+" reason="+_reason);''')
    s = once(s, "F.Rollout.ServerOnline = isOn;", """if (!isOn && F.Rollout.ServerOnline) {
                F.Private.LastMode = -1;
                F.PlanB.InFlightKey = "";
                F.Private.ShadowID = -1;
            }
            F.Rollout.ServerOnline = isOn;""")
    s = once(s, "if (myT != null)\n                {\n                    if (actor.getFaction()", "if (myT != null && ::Tactical.TurnSequenceBar.getActiveEntity() != null && ::Tactical.TurnSequenceBar.getActiveEntity().getID() == actor.getID())\n                {\n                    if (actor.getFaction()")
    s = s.replace("++F.Perf.PlanBStaleDrops;", "++F.Perf.PlanBStaleDrops; ++F.Private.Stale;")
    s = once(s, "local wantVis = false;", '''local wantVis = false;
        local modeIndex = F.privateMode();
        if (!("PrivateMode" in F.Hud) || F.Hud.PrivateMode != modeIndex) {
            F.Hud.PrivateMode <- modeIndex;
            F.Hud.LastTurnKey = "";
        }''')
    s = once(s, r'\"bgpHudTurn\",\"round\":', r'\"bgpHudTurn\",\"privateMode\":" + modeIndex + ",\"round\":')
    parts[key] = s
    key = AUTO + "/frontline_planb_atomic_eval.nut"
    parts[key] = parts[key].replace('F.Rollout.ServerOnline && ::Autopilot.conf("bgpSmartFrontline")', 'F.privateActive()')
    parts[key] = once(parts[key], 'if (info.Enemies.len() > 0 && F.privateActive())',
                      'if (!F.privateActive()) return null;\n    if (info.Enemies.len() > 0)')
    anchor = 'this.m.LastPlanBCmd = cmd;'
    parts[key] = once(parts[key], anchor, anchor + '''
            if (F.privateRiderKinds.find(ck) != null) {
                local approved = null;
                try { approved = F.privateRiderTarget(_entity, cmd); } catch (err) {}
                if (approved == null) {
                    F.handlePlanBCommandRejected(_entity, agent, pbState, cmd, "rider_target_invalid");
                    this.m.LastPlanBCmd = null;
                    return null;
                }
                this.m.IsPlanBAtomic = true;
                this.m.Mode = approved.Self ? "local_recover" : "local_skill_target";
                this.m.Skill = approved.Skill;
                this.m.TargetTile = approved.Tile;
                return 5800.0;
            }''')
    key = "scripts/ai/bgp_autopilot_frontline.nut"
    changes[key] = once(changes[key], 'if (!::Autopilot.isUnderAIControl(_entity) ||', '''if (_entity.getFaction() == ::Const.Faction.PlayerAnimals) {
            local pf = ::BGP.Autopilot.Frontline;
            if (!pf.privateActive() || !pf.privateControlled(_entity)) return 0;
            local cmd = pf.battleState().PlanBAtomicCmd;
            if (cmd == null || cmd.ActorID != _entity.getID()) return 0;
        } else if (!::Autopilot.isUnderAIControl(_entity) ||''')
    changes[key] = once(changes[key], "if (scPlanB != null) return scPlanB;", '''if (scPlanB != null) return scPlanB;
        if (_entity.getFaction() == ::Const.Faction.PlayerAnimals) return 0;''')
    key = AUTO + "/frontline_exec_modes.nut"
    changes[key] = once(changes[key], 'this.m.IsPlanBAtomic = false;',
        'this.m.IsPlanBAtomic = false;\n            if (_entity.getFaction() == ::Const.Faction.PlayerAnimals) ++::BGP.Autopilot.Frontline.Private.PetExec;')
    anchor = 'local done = (ucAction && beforeUse.Failure != "") || this._onExecuteInner(_entity);'
    changes[key] = once(changes[key], anchor, '''local gate = ::BGP.Autopilot.Frontline;
        local mounted = beforeUse != null && beforeUse.Cmd != null &&
            gate.privateRiderKinds.find(beforeUse.Cmd.Kind) != null;
        if (mounted) {
            local approved = null;
            try { approved = gate.privateRiderTarget(_entity, beforeUse.Cmd); } catch (err) {}
            if (approved == null || approved.Skill != this.m.Skill || this.m.TargetTile == null ||
                approved.Tile.ID != this.m.TargetTile.ID) beforeUse.Failure = "rider_target_changed";
        }
        local done = ((mounted || ucAction) && beforeUse.Failure != "") || this._onExecuteInner(_entity);
        if (mounted && done && !beforeUse.Executed && beforeUse.Failure == "")
            beforeUse.Failure = "rider_skill_not_used";''')
    js = parts[BRIDGE]
    js = once(js, 'req_id: meta.req_id,\n                                        actor_id:', '''req_id: meta.req_id,
                                        depth: Number(data.max_depth || 0),
                                        actor_id:''')
    js = once(js, 'onPlanBResponseObj(data);', 'data.privateRtt = rtt;\n                                    onPlanBResponseObj(data);')
    js = once(js, " + totalSims + '</span>次</span>'", " + totalSims + '</span>次 · 深度 ' + (resp && resp.max_depth || 0) + ' · ' + (resp && resp.privateRtt || 0) + ' ms</span>'")
    js = once(js, 'TacticalScreen.prototype.bgpHudTurn = function (_data) {', '''TacticalScreen.prototype.bgpHudTurn = function (_data) {
            if (_data) S.privateMode = ["纯 Plan A", "Plan B 辅助", "Plan B 主导", "后台对照"][_data.privateMode] || "Plan A";''')
    js = js.replace("'我方 Gen92'", "(S.privateMode || 'Plan B')").replace("Gen 92 联机推演已连接", "本机推演已连接")
    js = once(js, "var hData = JSON.parse(xhr.responseText);", """var hData = JSON.parse(xhr.responseText);
                            if (!hData || !hData.ok || !hData.rust_ready || !hData.ranker_ready ||
                                !hData.enemy_bc_loaded || hData.protocol_version !== 'gen88.round6.v1' || hData.wide_budget) {
                                xhr.onerror(); return;
                            }""")
    js = once(js, "var audit4 = false;", "if (!xhr.responseText) { xhr.onerror(); return; }\n                    var audit4 = false;")
    js = once(js, "} catch (eH) {}\n                    sidecarOnline = true;", "} catch (eH) { xhr.onerror(); return; }\n                    sidecarOnline = true;")
    js = once(js, 'var isLive = sidecarOnline || S.online || !!resp;', 'var isLive = sidecarOnline && S.online;')
    js = once(js, 'var resp = S.lastResp;', 'var resp = sidecarOnline && S.online ? S.lastResp : null;')
    parts[BRIDGE] = js
    return changes, parts
