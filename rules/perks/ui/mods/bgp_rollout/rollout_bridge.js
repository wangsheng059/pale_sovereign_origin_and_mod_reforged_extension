"use strict";
(function () {
    var SIDECAR_URL = "http://127.0.0.1:18765";
    var sidecarOnline = false;
    var lastProbeMs = 0;

    function notifyBackend(method, payload) {
        try {
            if (typeof Screens !== "undefined" && Screens.TacticalScreen && Screens.TacticalScreen.mSQHandle !== null && Screens.TacticalScreen.mSQHandle !== undefined) {
                SQ.call(Screens.TacticalScreen.mSQHandle, method, payload || null, function () {});
            }
        } catch (e) {}
    }

    function probeSidecar(force) {
        var now = Date.now();
        if (!force && now - lastProbeMs < 10000) return;
        lastProbeMs = now;
        try {
            var xhr = new XMLHttpRequest();
            xhr.open("GET", SIDECAR_URL + "/health", true);
            xhr.timeout = 150;
            xhr.onload = function () {
                if (xhr.status === 200) {
                    sidecarOnline = true;
                    notifyBackend("bgpRolloutSetStatus", { online: true });
                } else {
                    sidecarOnline = false;
                    notifyBackend("bgpRolloutSetStatus", { online: false });
                }
            };
            xhr.onerror = function () {
                sidecarOnline = false;
                notifyBackend("bgpRolloutSetStatus", { online: false });
            };
            xhr.ontimeout = function () {
                sidecarOnline = false;
                notifyBackend("bgpRolloutSetStatus", { online: false });
            };
            xhr.send(null);
        } catch (e) {
            sidecarOnline = false;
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

        // Gen 77 Plan B primary live endpoint: receives flat JSON string from Squirrel, POSTs to /plan_b_decide,
        // and delivers back a flat primitive-only object (zero nested arrays across CoherentUI C++ boundary!).
        TacticalScreen.prototype.bgpPlanBRequest = function (arg) {
            var meta = { req_id: 0, rootId: 0, round: 0 };
            var jsonStr = "";
            if (typeof arg === "string") {
                jsonStr = arg;
            } else if (arg && typeof arg === "object" && typeof arg.raw === "string") {
                meta.req_id = arg.reqId || 0;
                jsonStr = arg.raw;
            } else if (arg && typeof arg === "object") {
                meta.req_id = arg.req_id || 0;
                meta.rootId = arg.rootId || 0;
                meta.round = arg.round || 0;
                jsonStr = JSON.stringify(arg);
            }
            if (jsonStr && jsonStr.length >= 2) {
                try {
                    var parsed = JSON.parse(jsonStr);
                    if (parsed) {
                        meta.req_id = parsed.req_id || meta.req_id || 0;
                        meta.rootId = parsed.rootId || 0;
                        meta.round = parsed.round || 0;
                    }
                } catch (eP) {}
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
            try {
                var xhr = new XMLHttpRequest();
                xhr.open("POST", SIDECAR_URL + "/plan_b_decide", true);
                xhr.setRequestHeader("Content-Type", "text/plain;charset=UTF-8");
                xhr.timeout = 1100;
                xhr.onload = function () {
                    var rtt = Date.now() - t0;
                    if (xhr.status === 200 && xhr.responseText) {
                        try {
                            var data = JSON.parse(xhr.responseText);
                            if (data && data.ok) {
                                // Send strictly flat primitive fields back to Squirrel (CoherentUI C++ safe!)
                                notifyBackend("bgpPlanBDeliver", {
                                    ok: true,
                                    req_id: meta.req_id,
                                    actor_id: meta.rootId,
                                    round: meta.round,
                                    mode_macro: !!data.mode_macro,
                                    active_regime: String(data.active_regime || "R0_gen75_default"),
                                    regime_idx: Number(data.regime_idx || 0),
                                    switched: !!data.switched,
                                    override_active: !!data.override_active,
                                    action_kind: String(data.action_kind || "base"),
                                    target_ext_id: Number(data.target_ext_id !== undefined ? data.target_ext_id : -1),
                                    dest_x: Number(data.dest_x !== undefined ? data.dest_x : -1),
                                    dest_y: Number(data.dest_y !== undefined ? data.dest_y : -1),
                                    focus_target_id: Number(data.focus_target_id !== undefined ? data.focus_target_id : -1),
                                    line_anchor: Number(data.line_anchor !== undefined ? data.line_anchor : 0),
                                    gap: Number(data.gap || 0.0),
                                    rtt_ms: rtt
                                });
                                return;
                            }
                        } catch (e2) {}
                    }
                    notifyBackend("bgpPlanBDeliver", { ok: false, req_id: meta.req_id, status: xhr.status, rtt_ms: rtt });
                };
                xhr.onerror = function () {
                    sidecarOnline = false;
                    notifyBackend("bgpRolloutSetStatus", { online: false });
                    notifyBackend("bgpPlanBDeliver", { ok: false, req_id: meta.req_id, error: true, rtt_ms: Date.now() - t0 });
                };
                xhr.ontimeout = function () {
                    notifyBackend("bgpPlanBDeliver", { ok: false, req_id: meta.req_id, timeout: true, rtt_ms: Date.now() - t0 });
                };
                xhr.send(jsonStr);
            } catch (e) {
                notifyBackend("bgpPlanBDeliver", { ok: false, req_id: meta.req_id, error: true, rtt_ms: Date.now() - t0 });
            }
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
                    notifyBackend("bgpRolloutSetStatus", { online: false });
                };
                xhr.ontimeout = function () {};
                xhr.send(JSON.stringify(payload));
            } catch (e) {}
        };
    }

    installBridge();
})();
