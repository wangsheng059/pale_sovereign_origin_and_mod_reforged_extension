"use strict";
(function () {
    var SIDECAR_URL = "http://127.0.0.1:18765";
    var sidecarOnline = false;
    var planBWideBudget = false;
    var planBTimeoutMs = 1500;
    var lastProbeMs = 0;
    var reconnectTimer = null;

    // Prevent recording-script duplicate HUD injection; live mod owns #bgp-noble-hud & bgpHud* hooks.
    window.__bgpNobleHudLoaded = true;

    var KIND_ZH = {
        "base": "Plan A 阵线基线",
        "wait": "控距等待 (A类刹车)",
        "recover": "深呼吸",
        "indomitable": "不屈",
        "adrenaline": "肾上腺素",
        "shieldwall": "盾墙",
        "throw_net": "抛网",
        "disarm": "缴械",
        "stun": "击晕类攻击",
        "push": "击退类攻击",
        "attack_alt": "副技能破甲/重创",
        "decapitate": "斩首",
        "take_aim": "仔细瞄准",
        "aimed_shot": "瞄准射击",
        "rotation": "换位",
        "move_cover": "掩护卡位走位",
        "move_flank": "侧翼包抄走位",
        "arrow_knee": "瞄准膝盖",
        "cover_ally": "掩护盟友",
        "footwork": "步法",
        "shield_bash": "盾牌猛击",
        "split_shield": "砸击盾牌",
        "pocket_sand": "从口袋抛沙",
        "spearwall": "矛墙",
        "hook": "钩拽",
        "aoe_swing": "挥斩类攻击",
        "aoe_split": "竖劈类攻击",
        "aoe_reap_thresh": "收割",
        "fire_handgonne": "火铳开火",
        "puncture": "穿刺",
        "riposte": "还击",
        "juggernaut_charge": "巨力冲刺",
        "qh_swap": "快手切武器",
        "move_engage": "接敌突进卡位",
        "move_retreat": "战术撤步 (A类刹车)",
        "move_screen": "前排屏障护后排",
        "attack_primary": "主武器集火攻击",
        "step_and_attack": "踏步追击连斩",
        "move_anti_charge": "反冲锋控距 (A类刹车)",
        "move_occupy_corpse": "踩尸镇压防复活",
        "hold_pass": "原地驻守 (A类刹车)",
        "reload": "装填",
        "passing_step": "跨步",
        "pass_under": "穿行",
        "hold_steady": "稳住阵线",
        "break_free": "挣脱束缚",
        "hook_shield": "钩开盾牌",
        "line_breaker": "破阵者",
        "sm_tackle": "擒抱",
        "sm_stance": "剑术大师切换姿态",
        "officer_cmd": "军官点名强化",
        "company_order": "全军战阵号令",
        "tactical_buff": "战术蓄势增益",
        "ally_rescue": "解救包扎队友",
        "throw_bomb": "投掷罐瓶",
        "unleash_pet": "释放战犬",
        "mentor_summon": "召唤亡灵",
        "mentor_raise": "复活死者",
        "mentor_ce": "尸爆",
        "mentor_curse": "岁月诅咒",
        "mentor_weaken": "衰弱术",
        "mentor_infuse": "冥府活力",
        "mentor_possess": "支配亡灵",
        "mentor_reforge": "血肉重铸",
        "pale_nether_step": "幽冥穿行",
        "pale_banshee_wail": "哀伤尖嚎",
        "pale_horrific_wail": "凄厉哀嚎",
        "pale_ghost_touch": "鬼触",
        "aoe_thresh": "狂舞挥打",
        "net_pull": "拖网",
        "dynamic_duo_shuffle": "双人舞",
        "dynamic_duo_select": "选择搭档",
        "rally": "集结",
        "grant_night_vision": "授予夜视能力",
        "bgp_devastating_sweep": "毁灭横扫",
        "bgp_feint": "声东击西",
        "rf_sanguine_curse": "猩红诅咒",
        "rf_wail": "尖嚎",
        "schrat_small_root": "蔓缠",
        "vampire_bite": "啃咬",
        "pale_soul_strike": "魂火敲击",
        "pale_soul_chain": "缚魂锁链",
        "pale_soul_bind": "锁魂复生",
        "pale_corpse_shot": "尸弹",
        "uc_blood_flight": "血蝠飞行",
        "uc_consume_life": "吞噬生命",
        "uc_funeral_shrouds": "殡葬裹布",
        "uc_infect_corpse": "感染尸体",
        "uc_necrosavant_bite": "亡灵吸血鬼之咬",
        "uc_raise_dead": "复起亡者",
        "uc_summon_minion": "召唤骷髅随从",
        "uc_wave_of_terror": "恐惧浪潮",
        "pale_arrow_rain": "箭雨",
        "mon_crusader": "圣教军技能"
    };

    var SKILL_ZH = {
        "actives.slash": "挥砍",
        "actives.gash": "拖割",
        "actives.riposte": "还击",
        "actives.overhead_strike": "过顶击",
        "actives.split": "竖劈",
        "actives.swing": "挥斩",
        "actives.hammer": "锤击",
        "actives.crush_armor": "摧甲击",
        "actives.bash": "重击",
        "actives.knock_out": "锤倒",
        "actives.shieldwall": "盾墙",
        "actives.knock_back": "击退",
        "actives.rf_shield_bash": "盾牌猛击",
        "actives.rotation": "换位",
        "actives.footwork": "步法",
        "actives.recover": "深呼吸",
        "actives.rally_the_troops": "集结",
        "actives.impale": "刺击",
        "actives.repel": "逼退",
        "actives.strike": "劈击",
        "actives.hook": "钩拽",
        "actives.shoot_bolt": "发射弩矢",
        "actives.reload_bolt": "装填",
        "actives.stab": "刺击",
        "actives.puncture": "穿刺",
        "actives.rf_take_aim": "仔细瞄准",
        "actives.rf_hook_shield": "钩开盾牌",
        "actives.split_shield": "砸击盾牌",
        "actives.pale_pass_under": "穿行"
    };

    var REGIME_ZH = {
        "R0_gen75_default": "R0 · 均衡协同阵线",
        "R1_hold_defensive": "R1 · 固守阵线控距",
        "R2_focus_burst": "R2 · 集火突破核心",
        "R3_aggressive_push": "R3 · 全线压进绞杀",
        "hold": "HOLD · 固守高地/阵线",
        "push": "PUSH · 阵线协同压进",
        "focus": "FOCUS · 集火突破核心",
        "kite": "KITE · 控距拉扯消耗"
    };

    var S = {
        visible: false,
        autopilotOn: false,
        recordingMode: false,
        online: false,
        capFlight1: false,
        flightFallback: false,
        speed: 1.0,
        seed: 0,
        parityDelta: 0,
        round: 1,
        activeId: -1,
        activeSide: 0,
        activeInfo: null,
        units: {},
        unitNames: {},
        totals: {
            pAlive: 0, pMax: 0, eAlive: 0, eMax: 0,
            pHp: 1, pHpMax: 1, pArm: 1, pArmMax: 1,
            eHp: 1, eHpMax: 1, eArm: 1, eArmMax: 1
        },
        inFlight: false,
        inFlightStart: 0,
        lastReq: null,
        lastResp: null,
        macroRegime: "hold",
        gOpen: 1.0,
        ebBase: 0.05,
        ebPhase: 0.14,
        ebEff: 0.19,
        engagedAny: false,
        pCalls: 0,
        pOverrides: 0,
        pConsensus: 0,
        pFallbacks: 0,
        feed: [],
        battleEnded: null
    };

    function esc(str) {
        if (str === null || str === undefined) return "";
        return String(str)
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;");
    }

    function fmtSign(v, dec) {
        var n = Number(v);
        if (isNaN(n)) return "0.00";
        var s = n.toFixed(dec);
        return (n >= 0 ? "+" : "") + s;
    }

    function clamp(v, lo, hi) {
        if (v < lo) return lo;
        if (v > hi) return hi;
        return v;
    }

    function rememberName(id, name) {
        if (id !== null && id !== undefined && Number(id) >= 0 && name && String(name).length > 0) {
            S.unitNames[String(id)] = String(name);
        }
    }

    function unitLabel(id, explicitName) {
        if (explicitName && String(explicitName).length > 0) {
            rememberName(id, explicitName);
            var u0 = (id !== null && id !== undefined && Number(id) >= 0) ? S.units[String(id)] : null;
            if (u0) return "#" + (u0.slot + 1) + " " + u0.roleZh;
            return String(explicitName);
        }
        if (id === null || id === undefined || Number(id) < 0) return "-";
        var key = String(id);
        var u = S.units[key];
        if (u) return "#" + (u.slot + 1) + " " + u.roleZh;
        if (S.unitNames[key]) return S.unitNames[key];
        return "#" + id;
    }

    function skillLabel(sid, sname) {
        if (sname && String(sname).length > 0) return String(sname);
        if (sid && SKILL_ZH[sid]) return SKILL_ZH[sid];
        return sid || "行动";
    }

    function pushFeed(tagHtml, text) {
        S.feed.unshift({ tag: tagHtml, text: text });
        if (S.feed.length > 3) S.feed.length = 3;
    }

    function applyTotals(src) {
        if (!src) return;
        var t = src.totals ? src.totals : src;
        if (typeof t.pAlive !== "number" && typeof t.eAlive !== "number") return;
        var pAlive = Number(t.pAlive || 0);
        var eAlive = Number(t.eAlive || 0);
        var pMax = (typeof t.pMax === "number" && t.pMax > 0) ? Number(t.pMax) : Math.max(S.totals.pMax || 0, pAlive);
        var eMax = (typeof t.eMax === "number" && t.eMax > 0) ? Number(t.eMax) : Math.max(S.totals.eMax || 0, eAlive);
        if (S.recordingMode) {
            if (pMax < 12) pMax = 12;
            if (eMax < 12) eMax = 12;
        }
        S.totals = {
            pAlive: pAlive,
            pMax: pMax,
            eAlive: eAlive,
            eMax: eMax,
            pHp: Number(t.pHp || 0),
            pHpMax: Math.max(1, Number(t.pHpMax || 1)),
            pArm: Number(t.pArm || 0),
            pArmMax: Math.max(1, Number(t.pArmMax || 1)),
            eHp: Number(t.eHp || 0),
            eHpMax: Math.max(1, Number(t.eHpMax || 1)),
            eArm: Number(t.eArm || 0),
            eArmMax: Math.max(1, Number(t.eArmMax || 1))
        };
    }

    function resetBattleHudState() {
        S.inFlight = false;
        S.flightFallback = false;
        S.lastReq = null;
        S.lastResp = null;
        S.macroRegime = "hold";
        S.gOpen = 1.0;
        S.ebEff = S.ebBase + S.ebPhase;
        S.engagedAny = false;
        S.pCalls = 0;
        S.pOverrides = 0;
        S.pConsensus = 0;
        S.pFallbacks = 0;
        S.feed = [];
        S.units = {};
        S.unitNames = {};
        S.battleEnded = null;
        S.totals = {
            pAlive: 0, pMax: 0, eAlive: 0, eMax: 0,
            pHp: 1, pHpMax: 1, pArm: 1, pArmMax: 1,
            eHp: 1, eHpMax: 1, eArm: 1, eArmMax: 1
        };
    }

    function computePhaseMetrics(reqObj) {
        var r = (reqObj && reqObj.round) ? Number(reqObj.round) : S.round;
        if (!r || r < 1) r = 1;
        var engaged = false;
        if (reqObj && reqObj.actors && reqObj.actors.length) {
            var pList = [];
            var eList = [];
            var i, j, a, b;
            for (i = 0; i < reqObj.actors.length; ++i) {
                a = reqObj.actors[i];
                if (!a || a.hp <= 0) continue;
                if (a.side === 0) pList.push(a);
                else eList.push(a);
            }
            for (i = 0; i < pList.length && !engaged; ++i) {
                a = pList[i];
                for (j = 0; j < eList.length; ++j) {
                    b = eList[j];
                    var dx = Math.abs((a.x || 0) - (b.x || 0));
                    var dy = Math.abs((a.y || 0) - (b.y || 0));
                    if (dx <= 1 && dy <= 1 && (dx + dy) <= 2) {
                        engaged = true;
                        break;
                    }
                }
            }
        } else if (S.activeInfo && S.activeInfo.zoc > 0) {
            engaged = true;
        }
        if (engaged) S.engagedAny = true;
        var gOpen = 0.0;
        if (!S.engagedAny && r <= 4) {
            gOpen = clamp((5.0 - r) / 3.0, 0.0, 1.0);
        } else if (!S.engagedAny && r === 5) {
            gOpen = 0.15;
        } else {
            gOpen = 0.0;
        }
        S.gOpen = gOpen;
        S.ebEff = S.ebBase + S.ebPhase * gOpen;
    }

    function ensureDom() {
        if (!document || !document.body) return null;
        if (!document.getElementById("bgp-noble-hud-style")) {
            var st = document.createElement("style");
            st.id = "bgp-noble-hud-style";
            st.type = "text/css";
            st.innerHTML = ""
                + "#bgp-noble-hud {"
                + "  position: fixed; bottom: 18px; left: 14px; width: 376px;"
                + "  z-index: 99999; pointer-events: none; display: none;"
                + "  font-family: 'Microsoft YaHei UI', 'Microsoft YaHei', 'Segoe UI', sans-serif;"
                + "  color: #edf4fc; font-size: 14.5px; line-height: 1.42;"
                + "  background: rgba(8, 13, 22, 0.88);"
                + "  border: 1.5px solid rgba(98, 175, 255, 0.48);"
                + "  border-radius: 8px;"
                + "  box-shadow: 0 8px 28px rgba(0, 0, 0, 0.72);"
                + "  padding: 11px 13px;"
                + "}"
                + ".bh-row { display: flex; justify-content: space-between; align-items: center; }"
                + ".bh-hdr { border-bottom: 1px solid rgba(120, 180, 255, 0.30); padding-bottom: 7px; margin-bottom: 8px; }"
                + ".bh-title { font-size: 16px; font-weight: 700; color: #7cd4ff; letter-spacing: 0.3px; }"
                + ".bh-badge { font-size: 12.5px; font-weight: 700; padding: 2px 7px; border-radius: 4px; }"
                + ".bh-b-live { background: rgba(16, 185, 129, 0.24); color: #5ef2b8; border: 1px solid rgba(16, 185, 129, 0.55); }"
                + ".bh-b-off { background: rgba(245, 158, 11, 0.22); color: #fde68a; border: 1px solid rgba(245, 158, 11, 0.55); }"
                + ".bh-sub { font-size: 13px; color: #a7bfd8; margin-top: 3px; }"
                + ".bh-sec { background: rgba(18, 28, 46, 0.76); border: 1px solid rgba(100, 145, 200, 0.22); border-radius: 6px; padding: 7px 9px; margin-bottom: 7px; }"
                + ".bh-sec-title { font-size: 13px; font-weight: 700; color: #90c2f5; margin-bottom: 4px; }"
                + ".bh-score-grid { display: flex; justify-content: space-between; gap: 10px; }"
                + ".bh-army { width: 48%; }"
                + ".bh-bar-bg { width: 100%; height: 8px; background: rgba(255,255,255,0.12); border-radius: 4px; overflow: hidden; margin-top: 3px; }"
                + ".bh-bar-fill { height: 100%; border-radius: 4px; }"
                + ".bh-p-hp { background: linear-gradient(90deg, #2563eb, #38bdf8); }"
                + ".bh-e-hp { background: linear-gradient(90deg, #dc2626, #f87171); }"
                + ".bh-val-fill { background: linear-gradient(90deg, #10b981, #34d399); }"
                + ".bh-verdict { padding: 6px 9px; border-radius: 5px; font-weight: 700; font-size: 15.5px; margin-top: 4px; }"
                + ".bh-v-think { background: rgba(56, 189, 248, 0.20); border: 1px solid #38bdf8; color: #bae6fd; }"
                + ".bh-v-over { background: rgba(16, 185, 129, 0.24); border: 1px solid #34d399; color: #6ee7b7; }"
                + ".bh-v-keep { background: rgba(245, 158, 11, 0.20); border: 1px solid #fbbf24; color: #fde68a; }"
                + ".bh-v-enemy { background: rgba(239, 68, 68, 0.20); border: 1px solid #f87171; color: #fecaca; }"
                + ".bh-v-end { background: rgba(168, 85, 247, 0.28); border: 1px solid #c084fc; color: #f3e8ff; }"
                + ".bh-mono { font-family: Consolas, 'Courier New', monospace; }"
                + ".bh-cand { margin-top: 3px; }"
                + ".bh-cand-row { display: flex; align-items: center; font-size: 13.5px; margin-bottom: 3px; }"
                + ".bh-cand-lbl { width: 152px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; color: #dbe7f5; }"
                + ".bh-cand-bar { flex: 1; height: 8px; background: rgba(255,255,255,0.11); border-radius: 4px; margin: 0 7px; overflow: hidden; }"
                + ".bh-cand-fill { height: 100%; background: #3b82f6; }"
                + ".bh-cand-fill-best { height: 100%; background: #10b981; }"
                + ".bh-cand-stat { width: 66px; text-align: right; font-family: Consolas, monospace; font-size: 13.5px; color: #dbe7f5; }"
                + ".bh-feed { font-size: 13.5px; }"
                + ".bh-feed-item { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; padding: 2px 0; border-bottom: 1px dashed rgba(255,255,255,0.07); color: #e2ecf8; }"
                + ".bh-tag-b { color: #5ef2b8; font-weight: 700; }"
                + ".bh-tag-a { color: #fcd34d; font-weight: 700; }"
                + ".bh-tag-e { color: #fca5a5; font-weight: 700; }"
                + ".bh-tag-k { color: #f472b6; font-weight: 700; }";
            document.head.appendChild(st);
        }
        var el = document.getElementById("bgp-noble-hud");
        if (!el) {
            el = document.createElement("div");
            el.id = "bgp-noble-hud";
            document.body.appendChild(el);
        }
        return el;
    }

    function renderHud() {
        var el = ensureDom();
        if (!el) return;
        if (!S.visible) {
            el.style.display = "none";
            return;
        }
        el.style.display = "block";

        var t = S.totals;
        var pDen = Math.max(1, t.pMax || t.pAlive || 1);
        var eDen = Math.max(1, t.eMax || t.eAlive || 1);
        var pTotPct = clamp(Math.round(((t.pHp + t.pArm) / Math.max(1, t.pHpMax + t.pArmMax)) * 100), 0, 100);
        var eTotPct = clamp(Math.round(((t.eHp + t.eArm) / Math.max(1, t.eHpMax + t.eArmMax)) * 100), 0, 100);

        var resp = S.lastResp;
        var isLive = sidecarOnline || S.online || !!resp;
        var winPct = 50.0;
        if (resp && typeof resp.nn_value === "number") {
            winPct = clamp(50.0 + 50.0 * clamp(resp.nn_value, -1.0, 1.0), 1.0, 99.0);
        } else {
            var pPow = Math.max(1, t.pHp + t.pArm);
            var ePow = Math.max(1, t.eHp + t.eArm);
            winPct = clamp((pPow / (pPow + ePow)) * 100.0, 5.0, 95.0);
        }
        var totalSims = (resp && resp.total_sims) ? resp.total_sims : 0;
        var regimeStr = REGIME_ZH[S.macroRegime] || S.macroRegime;

        var actTitle = unitLabel(S.activeId);
        var actApStr = (S.activeInfo && typeof S.activeInfo.ap === "number") ? ("AP " + S.activeInfo.ap) : "";

        var verdictHtml = "";
        if (S.battleEnded) {
            var be = S.battleEnded;
            verdictHtml = '<div class="bh-verdict bh-v-end">'
                + (be.won ? '★ 战斗胜利 · AI 胜 (' + be.pAlive + ':' + be.eAlive + ')' : '▶ 战斗结束 · 敌方胜 (' + be.pAlive + ':' + be.eAlive + ')')
                + '</div>';
        } else if (S.flightFallback) {
            verdictHtml = '<div class="bh-verdict bh-v-keep">● 有单位在空中，暂用基础自动战斗</div>';
        } else if (S.inFlight) {
            verdictHtml = '<div class="bh-verdict bh-v-think">◆ IS-MCTS 实时搜索推演中...</div>';
        } else if (S.activeSide === 1) {
            verdictHtml = '<div class="bh-verdict bh-v-enemy">▶ 敌方原生 AI 行动中</div>';
        } else if (resp) {
            var tgtLbl = (resp.target_ext_id && resp.target_ext_id >= 0) ? (" → " + unitLabel(resp.target_ext_id)) : "";
            if (resp.mode_macro) {
                verdictHtml = '<div class="bh-verdict bh-v-over">◆ 态势: ' + esc(regimeStr) + '</div>';
            } else if (resp.override_active) {
                var actShort = KIND_ZH[resp.action_kind] || resp.action_kind || "覆写";
                verdictHtml = '<div class="bh-verdict bh-v-over">★ Plan B: ' + esc(actShort) + esc(tgtLbl) + '</div>';
            } else if (resp.consensus_top1) {
                verdictHtml = '<div class="bh-verdict bh-v-keep">● 共识 Top-1: Plan A = Plan B</div>';
            } else {
                verdictHtml = '<div class="bh-verdict bh-v-keep">● Plan A: 保持阵线基线</div>';
            }
        } else if (!isLive) {
            verdictHtml = '<div class="bh-verdict bh-v-keep">● 离线模式 · Plan A 阵线推演中</div>';
        } else {
            verdictHtml = '<div class="bh-verdict bh-v-keep">● 自动战斗已开启，等待展开搜索...</div>';
        }

        var candHtml = "";
        if (S.flightFallback) {
            candHtml = '<div class="bh-sub">有单位在空中，暂用基础自动战斗</div>';
        } else if (resp && resp.cand_visits && resp.cand_visits.length > 0) {
            var visits = resp.cand_visits;
            var cq = resp.cand_q || [];
            var sumV = 0;
            var idxs = [];
            var i;
            for (i = 0; i < visits.length; ++i) {
                sumV += (visits[i] || 0);
                idxs.push(i);
            }
            if (sumV < 1) sumV = 1;
            idxs.sort(function (a, b) {
                if (a === resp.best_idx) return -1;
                if (b === resp.best_idx) return 1;
                if (a === 0) return -1;
                if (b === 0) return 1;
                return (visits[b] || 0) - (visits[a] || 0);
            });
            var showN = Math.min(3, idxs.length);
            var macroNames = ["HOLD 固守", "PUSH 压进", "FOCUS 集火", "KITE 控距"];
            for (i = 0; i < showN; ++i) {
                var ci = idxs[i];
                var v = visits[ci] || 0;
                var pct = clamp(Math.round((v / sumV) * 100), 4, 100);
                var qv = (ci < cq.length) ? cq[ci] : 0.0;
                var isBest = (ci === resp.best_idx);
                var lbl = "";
                if (resp.mode_macro) {
                    lbl = (isBest ? "★ " : "  ") + (macroNames[ci] || ("策略 #" + ci));
                } else if (ci === 0) {
                    lbl = (isBest ? "★ " : "  ") + "Plan A 基线";
                } else if (isBest) {
                    lbl = "★ " + (KIND_ZH[resp.action_kind] || resp.action_kind);
                } else {
                    lbl = "  候选方案 #" + ci;
                }
                candHtml += '<div class="bh-cand-row">'
                    + '<div class="bh-cand-lbl" style="' + (isBest ? 'color:#6ee7b7;font-weight:700;' : '') + '">' + esc(lbl) + '</div>'
                    + '<div class="bh-cand-bar"><div class="' + (isBest ? 'bh-cand-fill-best' : 'bh-cand-fill') + '" style="width:' + pct + '%"></div></div>'
                    + '<div class="bh-cand-stat">' + fmtSign(qv, 2) + '</div>'
                    + '</div>';
            }
        } else if (!isLive) {
            candHtml = '<div class="bh-sub">本地 Plan B 后端未启动（当前使用内置战术评估）</div>';
        } else {
            candHtml = '<div class="bh-sub">等待我方回合展开搜索树...</div>';
        }

        var feedHtml = "";
        var fi;
        for (fi = 0; fi < S.feed.length; ++fi) {
            feedHtml += '<div class="bh-feed-item">' + S.feed[fi].tag + ' ' + esc(S.feed[fi].text) + '</div>';
        }
        if (!feedHtml) {
            feedHtml = '<div class="bh-sub">' + (isLive ? 'Gen 92 联机推演已连接，等待指令...' : '自动战斗已接管，实时记录战术行动...') + '</div>';
        }

        var badgeHtml = S.flightFallback
            ? ('<span class="bh-badge bh-b-off">' + S.speed.toFixed(1) + '× 基础自动战斗</span>')
            : (isLive
                ? ('<span class="bh-badge bh-b-live">' + S.speed.toFixed(1) + '× 胜率 ' + winPct.toFixed(0) + '%</span>')
                : ('<span class="bh-badge bh-b-off">' + S.speed.toFixed(1) + '× 离线 Plan A</span>'));
        var rightMetricHtml = isLive
            ? ('<span>推演<span class="bh-mono" style="display:inline-block;margin:0 5px;color:#dbe7f5;">' + totalSims + '</span>次</span>')
            : ('<span style="color:#fde68a;">离线态势估算</span>');

        el.innerHTML = ''
            + '<div class="bh-hdr">'
            +   '<div class="bh-row">'
            +     '<div class="bh-title">GEN 92 实时运算 · R' + S.round + '</div>'
            +     badgeHtml
            +   '</div>'
            + '</div>'
            + '<div class="bh-sec">'
            +   '<div class="bh-score-grid">'
            +     '<div class="bh-army">'
            +       '<div class="bh-row"><strong style="color:#60a5fa;">' + (isLive ? '我方 Gen92' : '我方 AI') + '</strong><span class="bh-mono">' + t.pAlive + '/' + pDen + '</span></div>'
            +       '<div class="bh-bar-bg"><div class="bh-bar-fill bh-p-hp" style="width:' + pTotPct + '%"></div></div>'
            +     '</div>'
            +     '<div class="bh-army">'
            +       '<div class="bh-row"><strong style="color:#f87171;">' + (S.recordingMode ? '敌方 原生' : '敌方 阵容') + '</strong><span class="bh-mono">' + t.eAlive + '/' + eDen + '</span></div>'
            +       '<div class="bh-bar-bg"><div class="bh-bar-fill bh-e-hp" style="width:' + eTotPct + '%"></div></div>'
            +     '</div>'
            +   '</div>'
            +   '<div class="bh-row bh-sub" style="margin-top:5px;">'
            +     '<span>AI 胜势评估<strong class="bh-mono" style="display:inline-block;margin-left:16px;color:#6ee7b7;font-size:14px;">' + winPct.toFixed(1) + '%</strong></span>'
            +     rightMetricHtml
            +   '</div>'
            +   '<div class="bh-bar-bg"><div class="bh-bar-fill bh-val-fill" style="width:' + Math.round(winPct) + '%"></div></div>'
            + '</div>'
            + '<div class="bh-sec">'
            +   '<div class="bh-row">'
            +     '<span style="font-weight:700;color:#ffffff;">' + esc(actTitle) + '</span>'
            +     '<span class="bh-mono" style="color:#93c5fd;">' + esc(actApStr) + '</span>'
            +   '</div>'
            +   verdictHtml
            + '</div>'
            + '<div class="bh-sec">'
            +   '<div class="bh-sec-title">Top-3 搜索候选 (评分 Q)</div>'
            +   '<div class="bh-cand">' + candHtml + '</div>'
            + '</div>'
            + '<div class="bh-sec" style="margin-bottom:0;">'
            +   '<div class="bh-feed">' + feedHtml + '</div>'
            + '</div>';
    }

    function onPlanBRequestPayload(reqOrStr) {
        try {
            var req = (typeof reqOrStr === "string") ? JSON.parse(reqOrStr) : reqOrStr;
            if (!req) return;
            S.online = true;
            S.inFlight = true;
            S.inFlightStart = Date.now();
            S.lastReq = req;
            if (req.round) S.round = Number(req.round);
            if (req.rootId !== undefined && req.rootId !== null) {
                S.activeId = Number(req.rootId);
                S.activeSide = 0;
            }
            computePhaseMetrics(req);
            if (S.autopilotOn || S.recordingMode) {
                S.visible = true;
                renderHud();
            }
        } catch (eReq) {}
    }

    function onPlanBResponseObj(resp) {
        try {
            if (!resp || !resp.ok) return;
            S.online = true;
            S.inFlight = false;
            S.lastResp = resp;
            S.pCalls += 1;
            if (resp.active_regime) S.macroRegime = String(resp.active_regime);
            if (!resp.mode_macro) {
                if (resp.override_active) S.pOverrides += 1;
                else if (resp.consensus_top1) S.pConsensus += 1;
                else S.pFallbacks += 1;
            }
            var actLbl = unitLabel(S.activeId);
            if (resp.mode_macro) {
                pushFeed('<span class="bh-tag-b">[R' + S.round + ' 宏观]</span>',
                    '态势=' + String(resp.active_regime || "").toUpperCase()
                    + ' · Sims=' + (resp.total_sims || 0) + ' · V=' + fmtSign(resp.nn_value || 0, 2));
            } else if (resp.override_active) {
                var tgt = (resp.target_ext_id && resp.target_ext_id >= 0) ? (" → " + unitLabel(resp.target_ext_id)) : "";
                pushFeed('<span class="bh-tag-b">[R' + S.round + ' ★PlanB]</span>',
                    actLbl + ' ' + (KIND_ZH[resp.action_kind] || resp.action_kind) + tgt
                    + ' (Gap ' + fmtSign(resp.gap || 0, 2) + ')');
            } else if (resp.consensus_top1) {
                pushFeed('<span class="bh-tag-a">[R' + S.round + ' ●共识]</span>',
                    actLbl + ' Plan A/B 一致 Top-1');
            } else {
                pushFeed('<span class="bh-tag-a">[R' + S.round + ' ●PlanA]</span>',
                    actLbl + ' 门控保持基线 (Gap ' + fmtSign(resp.gap || 0, 2) + ' < ' + S.ebEff.toFixed(2) + ')');
            }
            if (S.visible) renderHud();
        } catch (eResp) {}
    }

    function notifyBackend(method, payload) {
        try {
            if (typeof Screens !== "undefined" && Screens.TacticalScreen && Screens.TacticalScreen.mSQHandle !== null && Screens.TacticalScreen.mSQHandle !== undefined) {
                SQ.call(Screens.TacticalScreen.mSQHandle, method, payload || null, function () {});
            }
        } catch (e) {}
    }

    function scheduleReconnectProbe() {
        if (sidecarOnline || reconnectTimer !== null) return;
        if (!S.autopilotOn && !S.visible && !S.recordingMode) return;
        reconnectTimer = setTimeout(function () {
            reconnectTimer = null;
            if (!sidecarOnline && (S.autopilotOn || S.visible || S.recordingMode)) {
                probeSidecar(true);
            }
        }, 5000);
    }

    function clearReconnectProbe() {
        if (reconnectTimer !== null) {
            clearTimeout(reconnectTimer);
            reconnectTimer = null;
        }
    }

    function probeSidecar(force) {
        var now = Date.now();
        if (!force && now - lastProbeMs < 5000) return;
        lastProbeMs = now;
        try {
            var xhr = new XMLHttpRequest();
            xhr.open("GET", SIDECAR_URL + "/health", true);
            xhr.timeout = 800;
            xhr.onload = function () {
                if (xhr.status === 200) {
                    var audit4 = false;
                    var wideB = false;
                    var cTout = 1500;
                    var hasFlight1 = false;
                    var capsCsv = "";
                    try {
                        if (xhr.responseText) {
                            var hData = JSON.parse(xhr.responseText);
                            audit4 = !!(hData && hData.audit_4table);
                            wideB = !!(hData && hData.wide_budget);
                            if (hData && hData.caps && typeof hData.caps.length === "number") {
                                var capIdx;
                                var capParts = [];
                                for (capIdx = 0; capIdx < hData.caps.length; ++capIdx) {
                                    var capStr = String(hData.caps[capIdx] || "");
                                    if (capStr.length > 0) capParts.push(capStr);
                                    if (capStr === "flight1") hasFlight1 = true;
                                }
                                capsCsv = capParts.join(",");
                            }
                            if (hData && typeof hData.client_timeout_ms === "number" && hData.client_timeout_ms >= 1500) {
                                cTout = Math.min(10000, Math.round(hData.client_timeout_ms));
                            } else if (wideB) {
                                cTout = 5000;
                            }
                        }
                    } catch (eH) {}
                    sidecarOnline = true;
                    planBWideBudget = wideB;
                    planBTimeoutMs = cTout;
                    S.online = true;
                    S.capFlight1 = hasFlight1;
                    if (hasFlight1) S.flightFallback = false;
                    clearReconnectProbe();
                    notifyBackend("bgpRolloutSetStatus", {
                        online: true,
                        audit_4table: audit4,
                        wide_budget: wideB,
                        client_timeout_ms: cTout,
                        cap_flight1: hasFlight1,
                        caps_csv: capsCsv
                    });
                } else {
                    sidecarOnline = false;
                    planBWideBudget = false;
                    planBTimeoutMs = 1500;
                    S.online = false;
                    S.capFlight1 = false;
                    S.flightFallback = false;
                    notifyBackend("bgpRolloutSetStatus", { online: false, audit_4table: false, wide_budget: false, client_timeout_ms: 1500, cap_flight1: false, caps_csv: "" });
                    scheduleReconnectProbe();
                }
                if (S.visible) renderHud();
            };
            xhr.onerror = function () {
                sidecarOnline = false;
                S.online = false;
                notifyBackend("bgpRolloutSetStatus", { online: false, audit_4table: false });
                scheduleReconnectProbe();
                if (S.visible) renderHud();
            };
            xhr.ontimeout = function () {
                sidecarOnline = false;
                S.online = false;
                notifyBackend("bgpRolloutSetStatus", { online: false, audit_4table: false });
                scheduleReconnectProbe();
                if (S.visible) renderHud();
            };
            xhr.send(null);
        } catch (e) {
            sidecarOnline = false;
            S.online = false;
            scheduleReconnectProbe();
        }
    }

    function installBridge() {
        if (typeof TacticalScreen === "undefined" || !TacticalScreen.prototype) {
            setTimeout(installBridge, 200);
            return;
        }
        if (TacticalScreen.prototype.bgpPlanBRequest) return;

        TacticalScreen.prototype.bgpRolloutProbe = function () {
            probeSidecar(true);
        };

        setTimeout(function () { probeSidecar(true); }, 50);

        // Live Autopilot HUD handlers (compatible with both normal campaign battles and record_noble_mirror_g87.py)
        TacticalScreen.prototype.bgpHudAutopilotState = function (_data) {
            try {
                if (!_data) return;
                if (_data.reset) {
                    resetBattleHudState();
                }
                var wantVis = !!_data.visible;
                S.autopilotOn = wantVis;
                if (typeof _data.online === "boolean") {
                    S.online = _data.online;
                    if (_data.online) sidecarOnline = true;
                }
                if (typeof _data.flightFallback === "boolean") {
                    S.flightFallback = _data.flightFallback;
                }
                if (typeof _data.speed === "number" && _data.speed > 0) S.speed = Number(_data.speed);
                if (_data.round) S.round = Number(_data.round);
                if (typeof _data.activeId === "number") {
                    S.activeId = Number(_data.activeId);
                    rememberName(_data.activeId, _data.aname);
                }
                if (typeof _data.side === "number") S.activeSide = Number(_data.side);
                if (typeof _data.ap === "number") S.activeInfo = _data;
                applyTotals(_data);
                if (wantVis) {
                    S.battleEnded = null;
                    S.visible = true;
                    if (S.feed.length === 0) {
                        pushFeed('<span class="bh-tag-b">[自动战斗]</span>',
                            (sidecarOnline || S.online) ? 'Gen 92 联机推演已接管战场' : 'Plan A 自动战斗已接管战场');
                    }
                    computePhaseMetrics(null);
                } else {
                    S.inFlight = false;
                    if (!S.recordingMode) S.visible = false;
                }
                renderHud();
            } catch (eAS) {}
        };

        TacticalScreen.prototype.bgpHudRoster = function (_data) {
            try {
                if (!_data) return;
                resetBattleHudState();
                S.recordingMode = true;
                S.autopilotOn = true;
                S.visible = true;
                S.speed = Number(_data.speed || 1.5);
                S.seed = Number(_data.seed || 0);
                S.parityDelta = Number(_data.parityDelta || 0);
                S.units = {};
                if (_data.units && _data.units.length) {
                    var i;
                    for (i = 0; i < _data.units.length; ++i) {
                        var u = _data.units[i];
                        S.units[String(u.id)] = u;
                    }
                }
                applyTotals(_data);
                pushFeed('<span class="bh-tag-b">[初始化]</span>',
                    '12v12 贵族军团镜像就绪 (Δ=' + S.parityDelta + ') · ' + S.speed.toFixed(1) + '× OBS实录启动');
                renderHud();
            } catch (e1) {}
        };

        TacticalScreen.prototype.bgpHudTurn = function (_data) {
            try {
                if (!_data) return;
                if (!S.recordingMode && !S.autopilotOn) return;
                S.visible = true;
                if (typeof _data.online === "boolean") {
                    S.online = _data.online;
                    if (_data.online) sidecarOnline = true;
                }
                if (typeof _data.flightFallback === "boolean") {
                    S.flightFallback = _data.flightFallback;
                }
                if (typeof _data.speed === "number" && _data.speed > 0) S.speed = Number(_data.speed);
                if (_data.round) S.round = Number(_data.round);
                S.activeId = Number(_data.activeId);
                rememberName(_data.activeId, _data.aname);
                S.activeSide = Number(_data.side);
                S.activeInfo = _data;
                applyTotals(_data);
                if (typeof _data.pCalls === "number" && _data.pCalls > S.pCalls) S.pCalls = _data.pCalls;
                if (typeof _data.pOverrides === "number" && _data.pOverrides > S.pOverrides) S.pOverrides = _data.pOverrides;
                if (typeof _data.pFallbacks === "number" && _data.pFallbacks > S.pFallbacks) S.pFallbacks = _data.pFallbacks;
                if (_data.zoc && _data.zoc > 0) S.engagedAny = true;
                computePhaseMetrics(null);
                renderHud();
            } catch (e2) {}
        };

        TacticalScreen.prototype.bgpHudAction = function (_data) {
            try {
                if (!_data) return;
                if (!S.recordingMode && !S.autopilotOn) return;
                var actorName = unitLabel(_data.aid, _data.aname);
                var skName = skillLabel(_data.sid, _data.sname);
                var tgt = (_data.tid !== undefined && _data.tid !== null && Number(_data.tid) >= 0)
                    ? (" → " + unitLabel(_data.tid, _data.tname))
                    : "";
                if (_data.side === 1) {
                    pushFeed('<span class="bh-tag-e">[R' + _data.round + ' 敌方AI]</span>',
                        actorName + ' ' + skName + tgt);
                } else {
                    pushFeed('<span class="bh-tag-a">[R' + _data.round + ' 执行]</span>',
                        actorName + ' ' + skName + tgt);
                }
                renderHud();
            } catch (e3) {}
        };

        TacticalScreen.prototype.bgpHudDmg = function (_data) {
            try {
                if (!_data) return;
                if (!S.recordingMode && !S.autopilotOn) return;
                applyTotals(_data);
                if (_data.killed) {
                    pushFeed('<span class="bh-tag-k">[R' + _data.round + ' ✖阵亡]</span>',
                        unitLabel(_data.vid, _data.vname) + ' 被 ' + unitLabel(_data.aid, _data.aname) + ' 击杀');
                }
                renderHud();
            } catch (e4) {}
        };

        TacticalScreen.prototype.bgpHudBattleEnd = function (_data) {
            try {
                if (!_data) return;
                S.battleEnded = _data;
                S.inFlight = false;
                if (!S.recordingMode) {
                    S.visible = false;
                    clearReconnectProbe();
                }
                renderHud();
            } catch (e5) {}
        };

        TacticalScreen.prototype.bgpHudJson = function (rawStr) {
            try {
                if (typeof rawStr !== "string" || rawStr.length < 2) return;
                var obj = JSON.parse(rawStr);
                if (!obj || !obj.hudMethod) return;
                var fn = this[obj.hudMethod];
                if (typeof fn === "function") fn.call(this, obj);
            } catch (eJson) {}
        };

        var origHide = TacticalScreen.prototype.hide;
        if (typeof origHide === "function") {
            TacticalScreen.prototype.hide = function () {
                S.visible = false;
                S.autopilotOn = false;
                S.recordingMode = false;
                clearReconnectProbe();
                resetBattleHudState();
                renderHud();
                return origHide.apply(this, arguments);
            };
        }

        // Gen 77 Plan B primary live endpoint: receives flat JSON string from Squirrel, POSTs to /plan_b_decide,
        // updates the bottom-left HUD directly, and delivers back a flat primitive-only object (CoherentUI C++ safe!).
        TacticalScreen.prototype.bgpPlanBRequest = function (arg) {
            var meta = { req_id: 0, rootId: 0, round: 0 };
            var jsonStr = "";
            var parsedReq = null;
            if (typeof arg === "string") {
                jsonStr = arg;
            } else if (arg && typeof arg === "object" && typeof arg.raw === "string") {
                meta.req_id = arg.reqId || 0;
                jsonStr = arg.raw;
            } else if (arg && typeof arg === "object") {
                parsedReq = arg;
                meta.req_id = arg.req_id || 0;
                meta.rootId = arg.rootId || 0;
                meta.round = arg.round || 0;
                jsonStr = JSON.stringify(arg);
            }
            if (!parsedReq && jsonStr && jsonStr.length >= 2) {
                try {
                    parsedReq = JSON.parse(jsonStr);
                    if (parsedReq) {
                        meta.req_id = parsedReq.req_id || meta.req_id || 0;
                        meta.rootId = parsedReq.rootId || 0;
                        meta.round = parsedReq.round || 0;
                    }
                } catch (eP) { parsedReq = null; }
            }
            if (!sidecarOnline) {
                notifyBackend("bgpPlanBDeliver", { ok: false, req_id: meta.req_id, offline: true, rtt_ms: 0 });
                probeSidecar(false);
                return;
            }
            if (!jsonStr || typeof jsonStr !== "string" || jsonStr.length < 16) {
                notifyBackend("bgpPlanBDeliver", { ok: false, req_id: meta.req_id, rtt_ms: 0 });
                return;
            }
            var t0 = Date.now();
            function sendPlanBAttempt(attempt) {
                try {
                    var xhr = new XMLHttpRequest();
                    xhr.open("POST", SIDECAR_URL + "/plan_b_decide", true);
                    xhr.setRequestHeader("Content-Type", "text/plain;charset=UTF-8");
                    xhr.timeout = planBTimeoutMs;
                    xhr.onload = function () {
                        var rtt = Date.now() - t0;
                        if (xhr.status === 200 && xhr.responseText) {
                            try {
                                var data = JSON.parse(xhr.responseText);
                                if (data && data.ok) {
                                    onPlanBResponseObj(data);
                                    // Send strictly flat primitive fields back to Squirrel (CoherentUI C++ safe!)
                                    var fu = (data.follow_up && typeof data.follow_up === "object") ? data.follow_up : null;
                                    var fuKind = (fu && fu.action_kind) ? String(fu.action_kind) : "";
                                    notifyBackend("bgpPlanBDeliver", {
                                        ok: true,
                                        req_id: meta.req_id,
                                        actor_id: meta.rootId,
                                        resolved_root_id: Number(data.resolved_root_id !== undefined ? data.resolved_root_id : -1),
                                        round: meta.round,
                                        mode_macro: !!data.mode_macro,
                                        active_regime: String(data.active_regime || "R0_gen75_default"),
                                        regime_idx: Number(data.regime_idx || 0),
                                        switched: !!data.switched,
                                        override_active: !!data.override_active,
                                        base_materialized: !!data.base_materialized,
                                        park_after_move: !!data.park_after_move,
                                        consensus_top1: !!data.consensus_top1,
                                        action_kind: String(data.action_kind || "base"),
                                        skill_id: String(data.skill_id || ""),
                                        best_kind: Number(data.best_kind !== undefined ? data.best_kind : 0),
                                        target_ext_id: Number(data.target_ext_id !== undefined ? data.target_ext_id : -1),
                                        dest_x: Number(data.dest_x !== undefined ? data.dest_x : -1),
                                        dest_y: Number(data.dest_y !== undefined ? data.dest_y : -1),
                                        focus_target_id: Number(data.focus_target_id !== undefined ? data.focus_target_id : -1),
                                        line_anchor: Number(data.line_anchor !== undefined ? data.line_anchor : 0),
                                        fu_has: !!(fuKind && fuKind !== "base"),
                                        fu_kind: fuKind,
                                        fu_skill_id: (fu && fu.skill_id) ? String(fu.skill_id) : "",
                                        fu_target_ext_id: Number(fu && fu.target_ext_id !== undefined ? fu.target_ext_id : -1),
                                        fu_dest_x: Number(fu && fu.dest_x !== undefined ? fu.dest_x : -1),
                                        fu_dest_y: Number(fu && fu.dest_y !== undefined ? fu.dest_y : -1),
                                        fu_park: !!(fu && fu.park_after_move),
                                        fu_conditional: !!(fu && fu.conditional),
                                        fu_req_kill_refund: !!(fu && fu.requires_kill_refund),
                                        fu_exp_base_ap: Number(fu && fu.exp_base_ap !== undefined ? fu.exp_base_ap : -1),
                                        fu_exp_ap_deficit: Number(fu && fu.exp_ap_deficit !== undefined ? fu.exp_ap_deficit : 0),
                                        fu_req_ap: Number(fu && fu.fu_req_ap !== undefined ? fu.fu_req_ap : -1),
                                        fu_req_fat: Number(fu && fu.fu_req_fat !== undefined ? fu.fu_req_fat : -1),
                                        fu_probe_bsk: !!(fu && fu.probe_berserk_fired),
                                        gap: Number(data.gap || 0.0),
                                        rtt_ms: rtt
                                    });
                                    return;
                                }
                            } catch (e2) {}
                        }
                        S.inFlight = false;
                        if (S.visible) renderHud();
                        notifyBackend("bgpPlanBDeliver", { ok: false, req_id: meta.req_id, status: xhr.status, rtt_ms: rtt });
                    };
                    xhr.onerror = function () {
                        // Retry once on transient loopback keep-alive reset before declaring sidecar offline.
                        if (attempt === 0 && (Date.now() - t0) < 400) {
                            setTimeout(function () { sendPlanBAttempt(1); }, 25);
                            return;
                        }
                        sidecarOnline = false;
                        S.online = false;
                        S.inFlight = false;
                        if (S.visible) renderHud();
                        notifyBackend("bgpRolloutSetStatus", { online: false, audit_4table: false });
                        notifyBackend("bgpPlanBDeliver", { ok: false, req_id: meta.req_id, error: true, rtt_ms: Date.now() - t0 });
                        scheduleReconnectProbe();
                    };
                    xhr.ontimeout = function () {
                        S.inFlight = false;
                        if (S.visible) renderHud();
                        notifyBackend("bgpPlanBDeliver", { ok: false, req_id: meta.req_id, timeout: true, rtt_ms: Date.now() - t0 });
                    };
                    xhr.send(jsonStr);
                    // Defer HUD state update and DOM render until AFTER xhr.send so network dispatch has zero UI latency.
                    if (attempt === 0 && parsedReq) {
                        onPlanBRequestPayload(parsedReq);
                    }
                } catch (e) {
                    S.inFlight = false;
                    if (S.visible) renderHud();
                    notifyBackend("bgpPlanBDeliver", { ok: false, req_id: meta.req_id, error: true, rtt_ms: Date.now() - t0 });
                }
            }
            sendPlanBAttempt(0);
        };

        // Gen 88 Round 5.3: Export Table 4 execution audit JSON asynchronously to /plan_b_audit.
        TacticalScreen.prototype.bgpPlanBAudit = function (jsonStr) {
            try {
                if (!sidecarOnline || typeof jsonStr !== "string" || jsonStr.length < 2) return;
                var xhr = new XMLHttpRequest();
                xhr.open("POST", SIDECAR_URL + "/plan_b_audit", true);
                xhr.setRequestHeader("Content-Type", "application/json;charset=UTF-8");
                xhr.timeout = 1500;
                xhr.send(jsonStr);
            } catch (eAudPost) {}
        };

        // Legacy candidate evaluation bridge (now explicitly enables Rust IS-MCTS when server supports it)
        TacticalScreen.prototype.bgpRolloutRequest = function (payload) {
            if (!sidecarOnline) {
                probeSidecar(false);
                return;
            }
            if (!payload || !payload.actor_id) return;
            try {
                payload.use_rust_ismcts = true;
                var xhr = new XMLHttpRequest();
                xhr.open("POST", SIDECAR_URL + "/rollout_eval", true);
                xhr.setRequestHeader("Content-Type", "application/json;charset=UTF-8");
                xhr.timeout = 550;
                xhr.onload = function () {
                    if (xhr.status === 200 && xhr.responseText) {
                        try {
                            var data = JSON.parse(xhr.responseText);
                            if (data && data.ok) {
                                data.actor_id = payload.actor_id;
                                data.round = payload.round || 0;
                                notifyBackend("bgpRolloutDeliver", data);
                            }
                        } catch (e2) {}
                    }
                };
                xhr.onerror = function () {
                    sidecarOnline = false;
                    S.online = false;
                    notifyBackend("bgpRolloutSetStatus", { online: false });
                };
                xhr.ontimeout = function () {};
                xhr.send(JSON.stringify(payload));
            } catch (e) {}
        };
    }

    installBridge();
})();
