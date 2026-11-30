"use strict";
(function () {
    var SIDECAR_URL = "http://127.0.0.1:18765";
    var sidecarOnline = false;
    var lastProbeMs = 0;

    function notifyBackend(method, payload) {
        try {
            if (typeof Screens !== "undefined" && Screens.TacticalScreen && Screens.TacticalScreen.mSQHandle !== null) {
                SQ.call(Screens.TacticalScreen.mSQHandle, method, payload || null, function () {});
            }
        } catch (e) {}
    }

    function probeSidecar(force) {
        var now = Date.now();
        if (!force && now - lastProbeMs < 15000) return;
        lastProbeMs = now;
        try {
            var xhr = new XMLHttpRequest();
            xhr.open("GET", SIDECAR_URL + "/health", true);
            xhr.timeout = 120;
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
            setTimeout(installBridge, 250);
            return;
        }
        if (TacticalScreen.prototype.bgpRolloutProbe) return;

        TacticalScreen.prototype.bgpRolloutProbe = function () {
            probeSidecar(true);
        };

        setTimeout(function () { probeSidecar(true); }, 600);

        TacticalScreen.prototype.bgpRolloutRequest = function (payload) {
            if (!sidecarOnline) {
                probeSidecar(false);
                return;
            }
            if (!payload || !payload.actor_id) return;
            try {
                var xhr = new XMLHttpRequest();
                xhr.open("POST", SIDECAR_URL + "/rollout_eval", true);
                xhr.setRequestHeader("Content-Type", "application/json;charset=UTF-8");
                xhr.timeout = 180;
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
