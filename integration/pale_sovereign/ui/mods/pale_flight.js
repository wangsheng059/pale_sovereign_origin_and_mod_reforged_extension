// Flight Tactical & Camp UI Frontend (§7.7.3 #1/#3 & §7.7.4 #12).
// Loaded after pale_mount_bar.js; all numeric formulas come strictly from Squirrel (flight.nut via flight_ui.nut).
// Strict ES5 for Coherent GT (Chrome 45).
(function () {
    "use strict";

    function esc(s) {
        return String(s === undefined || s === null ? "" : s)
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
            .replace(/"/g, "&quot;");
    }

    function resolveIconUrl(rel) {
        if (typeof rel !== "string") return "";
        var trimmed = rel.replace(/^\s+|\s+$/g, "");
        if (!trimmed) return "";
        if (trimmed.indexOf("coui://") === 0) return trimmed;
        return Path.GFX + trimmed;
    }

    function anyFlyingPreview(now, next) {
        return !!((now && now.flying) || (next && next.flying));
    }

    function hasFlyingMountInCatalog(snap) {
        var cat = (snap && snap.mountCatalog) || {};
        for (var k in cat) {
            if (cat.hasOwnProperty(k) && cat[k].flying) return true;
        }
        return false;
    }

    function hasWingArmorInCatalog(snap) {
        var cat = (snap && snap.armorCatalog) || {};
        for (var k in cat) {
            if (cat.hasOwnProperty(k) && cat[k].wingArmor) return true;
        }
        return false;
    }

    // -------------------------------------------------------------------------
    // 1. Tactical Flight Bar & Mount-Bar Tick Marks (§7.7.3 #1)
    // -------------------------------------------------------------------------
    if (typeof TacticalScreenTurnSequenceBarModule !== "undefined") {
        var TP = TacticalScreenTurnSequenceBarModule.prototype;
        var origCreateDIV = TP.createDIV;
        var origDestroyDIV = TP.destroyDIV;
        var origUpdateStatsPanel = TP.updateStatsPanel;

        TP.createDIV = function (_parentDiv) {
            origCreateDIV.call(this, _parentDiv);
            var fRow = $('<div class="pale-flight-bar"/>');
            var fIcon = $('<img/>');
            var fMid = $('<div class="pfb-mid text-font-small"/>');
            var fLock = $('<div class="pfb-lock text-font-small"/>');
            fRow.append($('<div class="pfb-icon"/>').append(fIcon), fMid, fLock);
            this.mStatsContainer.append(fRow);

            var wingTick = null;
            var upkeepTick = null;
            if (this.mPaleMountBar) {
                wingTick = $('<div class="pmb-wing-tick"/>');
                upkeepTick = $('<div class="pmb-upkeep-tick"/>');
                this.mPaleMountBar.dur.box.append(wingTick);
                this.mPaleMountBar.fat.box.append(upkeepTick);
            }

            this.mPaleFlightBar = {
                row: fRow,
                icon: fIcon,
                mid: fMid,
                lock: fLock,
                wingTick: wingTick,
                upkeepTick: upkeepTick,
                boundEffect: "",
                boundEntityId: null
            };
        };

        TP.destroyDIV = function () {
            if (this.mPaleFlightBar) {
                this.mPaleFlightBar.row.unbindTooltip();
            }
            this.mPaleFlightBar = null;
            origDestroyDIV.call(this);
        };

        TP.updateStatsPanel = function (_data) {
            origUpdateStatsPanel.call(this, _data);
            var fBar = this.mPaleFlightBar;
            if (!fBar || _data === null || typeof _data !== "object") {
                return;
            }

            var m = this.mPaleMount;
            var leftBox = this.mStatsContainer ? this.mStatsContainer.parent() : null;
            var baseFlight = (m && m.flight && m.flight.active) ? m.flight : null;
            var f = ("paleFlightPreview" in _data && _data.paleFlightPreview && _data.paleFlightPreview.active)
                ? _data.paleFlightPreview
                : baseFlight;

            if (!m || !f) {
                if (leftBox) {
                    leftBox.removeClass("is-pale-flying-mount");
                }
                if (fBar.wingTick) {
                    fBar.wingTick.removeClass("is-visible");
                }
                if (fBar.upkeepTick) {
                    fBar.upkeepTick.removeClass("is-visible is-over");
                }
                if (fBar.boundEffect) {
                    fBar.row.unbindTooltip();
                    fBar.boundEffect = "";
                    fBar.boundEntityId = null;
                }
                return;
            }

            if (leftBox) {
                leftBox.addClass("is-pale-flying-mount");
            }

            var iconUrl = resolveIconUrl(f.stanceIcon);
            if (iconUrl) {
                fBar.icon.attr("src", iconUrl).show();
            } else {
                fBar.icon.hide();
            }

            var entId = ("id" in _data && _data.id !== undefined && _data.id !== null) ? _data.id : fBar.boundEntityId;
            var tipEff = (typeof f.tooltipEffect === "string" && f.tooltipEffect.length > 0) ? f.tooltipEffect : m.effect;
            if (entId !== null && tipEff && (fBar.boundEntityId !== entId || fBar.boundEffect !== tipEff)) {
                fBar.row.unbindTooltip();
                fBar.row.bindTooltip({ contentType: "status-effect", entityId: entId, statusEffectId: tipEff });
                fBar.boundEntityId = entId;
                fBar.boundEffect = tipEff;
            }

            fBar.mid.removeClass("is-warn is-danger")
                .toggleClass("is-warn", f.midState === "warn")
                .toggleClass("is-danger", f.midState === "danger")
                .text(f.midText || "");

            fBar.lock.removeClass("is-ready is-warn is-danger")
                .toggleClass("is-ready", f.lockState === "ready")
                .toggleClass("is-warn", f.lockState === "warn")
                .toggleClass("is-danger", f.lockState === "danger")
                .text(f.lockText || "");

            if (fBar.wingTick) {
                fBar.wingTick.toggleClass("is-visible", !!f.showWingTick);
                if (typeof f.wingThresholdPct === "number" && f.wingThresholdPct > 0) {
                    fBar.wingTick.css("left", f.wingThresholdPct + "%");
                }
            }

            if (fBar.upkeepTick) {
                var showUp = !!f.showUpkeepTick;
                fBar.upkeepTick.toggleClass("is-visible", showUp)
                    .toggleClass("is-over", !!(showUp && f.upkeepExceeds));
                if (showUp && typeof f.upkeepPct === "number") {
                    var clampedPct = Math.max(0, Math.min(100, f.upkeepPct));
                    fBar.upkeepTick.css("left", clampedPct + "%");
                }
            }

            if (this.mPaleMountBar && this.mPaleMountBar.charge && typeof f.chargeText === "string") {
                this.mPaleMountBar.charge.removeClass("is-ready is-tired is-warn")
                    .toggleClass("is-ready", f.chargeState === "ready")
                    .toggleClass("is-tired", f.chargeState === "tired")
                    .toggleClass("is-warn", f.chargeState === "warn")
                    .text(f.chargeText);
            }
        };

        // Read-only DOM bounding-box probe helper for g11 multi-resolution geometry verification (§7.7.5).
        TP.paleQueryFlightHudGeometry = function () {
            var out = {
                viewportW: window.innerWidth || 0,
                viewportH: window.innerHeight || 0,
                visible: false,
                overlapStatus: false,
                overlapMountBar: false,
                overlapSkills: false
            };
            if (!this.mPaleFlightBar || !this.mPaleMountBar || !this.mStatsContainer) {
                return out;
            }
            var fEl = this.mPaleFlightBar.row[0];
            var mEl = this.mPaleMountBar.row[0];
            if (!fEl || !mEl) {
                return out;
            }
            var fRect = fEl.getBoundingClientRect();
            var mRect = mEl.getBoundingClientRect();
            out.visible = fRect.width > 0 && fRect.height > 0;
            out.flightRect = { left: fRect.left, top: fRect.top, right: fRect.right, bottom: fRect.bottom, width: fRect.width, height: fRect.height };
            out.mountRect = { left: mRect.left, top: mRect.top, right: mRect.right, bottom: mRect.bottom, width: mRect.width, height: mRect.height };
            if (!out.visible) {
                return out;
            }
            // Flight bar stacks directly above mount bar (allow 1px subpixel rounding tolerance)
            out.overlapMountBar = (fRect.bottom > mRect.top + 1.5);

            var leftBox = this.mStatsContainer.parent();
            var statusEl = leftBox.find(".status-effects-container")[0];
            if (statusEl) {
                var sRect = statusEl.getBoundingClientRect();
                out.statusRect = { left: sRect.left, top: sRect.top, right: sRect.right, bottom: sRect.bottom };
                if (sRect.height > 0 && sRect.bottom > fRect.top + 1.5) {
                    out.overlapStatus = true;
                }
            }

            var skillsEl = $(".turnsequencebar-module .right-container")[0];
            if (skillsEl) {
                var rRect = skillsEl.getBoundingClientRect();
                out.skillsRect = { left: rRect.left, top: rRect.top, right: rRect.right, bottom: rRect.bottom };
                var horizHit = fRect.right > rRect.left + 1.5 && fRect.left < rRect.right - 1.5;
                var vertHit = fRect.bottom > rRect.top + 1.5 && fRect.top < rRect.bottom - 1.5;
                if (horizHit && vertHit) {
                    out.overlapSkills = true;
                }
            }
            return out;
        };
    }

    // -------------------------------------------------------------------------
    // 2. Tactical Charge Preview HUD Flight Extension (§7.7.3 #3)
    // -------------------------------------------------------------------------
    if (typeof TacticalScreen !== "undefined" && typeof TacticalScreen.prototype.paleChargePreview === "function") {
        var origChargePreview = TacticalScreen.prototype.paleChargePreview;

        TacticalScreen.prototype.paleChargePreview = function (_data) {
            origChargePreview.call(this, _data);
            if (!_data || !_data.valid || !_data.active || !this.mPaleChargeHud) {
                return;
            }

            var hud = this.mPaleChargeHud;
            var act = _data.active;
            var metrics = hud.find(".pale-charge-metric");

            // Metric 1: Ram multiplier suffix for flight dive/grounded charge or Scheme 2 ground size scaling
            if (metrics.length >= 1) {
                var m1SubEl = metrics.eq(0).find(".pale-charge-ms");
                if (_data.flightCharge && _data.isSpectralPhase && act.chargeMode === "dive") {
                    m1SubEl.text("俯冲直取主目标（途经不伤地面）");
                } else if (typeof act.ramMultSuffix === "string" && act.ramMultSuffix.length > 0) {
                    var curSub = m1SubEl.text();
                    if (curSub.indexOf(act.ramMultSuffix) < 0) {
                        m1SubEl.text(curSub + act.ramMultSuffix);
                    }
                }
            }

            if (!_data.flightCharge) {
                return;
            }

            // Metric 3: Air-to-air counts only same-layer airborne enemies; dive shows post-landing ground bog
            if (metrics.length >= 3 && act.chargeMode === "air") {
                var m3 = metrics.eq(2);
                var airCnt = typeof act.airAdjacentEnemies === "number" ? act.airAdjacentEnemies : 0;
                m3.find(".pale-charge-mv").removeClass("is-danger is-caution").text("同层敌 " + airCnt + " · 无陷阵");
                var reachTxt = act.ignoreReach ? "无视触及距离" : ("触及距离 +" + (act.appliedReach || 0));
                m3.find(".pale-charge-ms").text("保持腾空 · " + reachTxt);
            }

            // Alerts: replace/augment with exact §7.7.3 #3 flight risk & consequence lines
            if (jQuery.isArray(act.flightAlerts)) {
                var alertBox = hud.find(".pale-charge-alerts");
                if (alertBox.length === 0) {
                    alertBox = $('<div class="pale-charge-alerts"/>').appendTo(hud);
                }
                var htmlList = [];
                for (var i = 0; i < act.flightAlerts.length; ++i) {
                    var fa = act.flightAlerts[i];
                    if (!fa || !fa.text) continue;
                    var cls = fa.tier === "danger" ? " is-danger" : (fa.tier === "pos" ? " is-pos" : " is-caution");
                    var prefix = fa.tier === "pos" ? "✓ " : "⚠ ";
                    htmlList.push('<div class="pale-charge-alert' + cls + '">' + prefix + esc(fa.text) + "</div>");
                }
                if (htmlList.length > 0) {
                    alertBox.html(htmlList.join(""));
                } else {
                    alertBox.remove();
                }
            }
        };
    }

    // -------------------------------------------------------------------------
    // 3. Camp Mount Prep Panel Flight Rows, Filters & 3-Stance Preview (§7.7.4 #12)
    // -------------------------------------------------------------------------
    if (typeof WorldEventScreen !== "undefined" && WorldEventScreen.prototype.PaleMountsExt) {
        var WP = WorldEventScreen.prototype;
        var ext = WP.PaleMountsExt;

        // Prepend unified SizeClass row across ALL 14 families (ground + flying, #128),
        // and append 4 flight comparison rows (shown ONLY when either current or candidate mount is a flying mount)
        ext.ROWS.splice(2, 0,
            ["体型", function (p) { return p && p.hasMount && p.sizeLabel ? p.sizeLabel : null; }, 0, String]
        );
        ext.ROWS.push(
            ["滞空费", function (p) { return p && p.flying && p.riding ? p.hoverFatigue : null; }, -1, String, anyFlyingPreview],
            ["开战能滞空", function (p) { return p && p.flying && p.riding ? p.openHoverTurns : null; }, 1, function (v) { return v + " 回合"; }, anyFlyingPreview],
            ["起飞疲劳", function (p) { return p && p.flying && p.riding ? p.takeOffFatigue : null; }, -1, String, anyFlyingPreview],
            ["最远俯冲伤害", function (p) { return p && p.flying && p.riding && p.maxDiveRam ? p.maxDiveRam : null; }, 1, String, anyFlyingPreview]
        );

        // Append flying-mount filter on mount tab & wing-barding filter on armor tab (gated behind catalog presence)
        ext.FILTERS.mount.push([
            "flying",
            "能飞的",
            hasFlyingMountInCatalog,
            function (item, snap) {
                if (!item) return false;
                if (item.flying) return true;
                if (item.mountID && snap.mountCatalog[item.mountID] && snap.mountCatalog[item.mountID].flying) return true;
                if (item.saddleInfo && item.saddleInfo.mountID && snap.mountCatalog[item.saddleInfo.mountID] && snap.mountCatalog[item.saddleInfo.mountID].flying) return true;
                return false;
            }
        ]);

        ext.FILTERS.armor.push([
            "wing",
            "翼鞍",
            hasWingArmorInCatalog,
            function (armor, snap) {
                return !!(armor && armor.armorID && snap.armorCatalog[armor.armorID] && snap.armorCatalog[armor.armorID].wingArmor);
            }
        ]);

        // Separate flying mount preview renderer (§7.7.4 #12):
        // Never touches the 37-mount ground atlas; supports 24 flight_<family>_v<0-3>.png atlases
        // (172x148 cells, 10 cells per mount: folded 0-1, folded-broken 2-3, spread 4-6, spread-broken 7-9)
        // with graceful icon fallback when formal P3/P4 sheets are not yet packed, plus 3 stance toggle buttons.
        WP.mpFlightShowcase = function (card, snap, rec, armor, rides, portrait, spectral, hand, lift, pose, uiState) {
            var self = this;
            var mounted = !!(rec && rides && !rec.wreck && rec.dur > 0);
            var stance = (uiState && uiState.flightStance) ? uiState.flightStance : "spread";
            var root = "coui://gfx/ui/mounts/preview/";
            var frame = $('<div class="pale-fit"/>');
            var head = card.find(".pale-m-head").addClass("has-fit");
            var fallback = head.find(".pale-m-portrait").hide();

            var poses = (snap && snap.poses) || {};
            var seat = (mounted && (poses[pose] || poses.mount || {})[rec.mountID]) || [0, -1, 1, 1];
            var mScale = seat[2] || 1;
            var sScale = seat[3] || 1;
            var art = $('<div class="pale-fit-art"/>').appendTo(frame);
            var pedW = 8.8 * sScale;
            $('<div class="fit-pedestal"/>').css({
                width: pedW.toFixed(2) + "rem",
                height: (2.02 * sScale).toFixed(2) + "rem",
                left: (8.0 - pedW * 0.5).toFixed(2) + "rem",
                bottom: (mounted ? 0.68 - (sScale - 1.18) * 0.42 : 0.75).toFixed(2) + "rem"
            }).appendTo(art);

            if (mounted) {
                art.addClass("is-mounted");
                if (stance === "spread") art.addClass("is-flight-spread");
                if (stance === "broken") art.addClass("is-flight-broken");
                if (rec.undead) frame.addClass("is-undead");
                if (rec.undead && snap && snap.resources && snap.resources.IsPaleOrigin) frame.addClass("is-soul");
            }

            var addImg = function (path, cls, scaled, fallbackPath) {
                if (!path) return null;
                var img = $("<img/>").addClass(cls);
                var triedFallback = false;
                if (cls === "fit-rider") {
                    img.css("opacity", 0).on("load", function () {
                        var w = this.naturalWidth / 10, h = this.naturalHeight / 10;
                        $(this).css({
                            width: w + "rem",
                            height: h + "rem",
                            opacity: 1,
                            left: (8.0 + (seat[0] - (lift ? lift[0] : 0)) / 10 - w / 2) + "rem",
                            top: (7.4 - (seat[1] - (lift ? lift[1] : 0)) / 10 - h / 2) + "rem"
                        });
                    });
                }
                if (scaled) {
                    img.css({
                        "-webkit-transform": "scale(" + mScale.toFixed(4) + ")",
                        "-webkit-transform-origin": "8.0rem 7.4rem"
                    });
                }
                img.on("error", function () {
                    if (fallbackPath && !triedFallback) {
                        triedFallback = true;
                        $(this).attr("src", fallbackPath);
                        return;
                    }
                    $(this).remove();
                    if (cls === "fit-rider") fallback.show();
                }).attr("src", path).appendTo(art);
                return img;
            };

            var cat = (snap && snap.mountCatalog) || {};
            var mEntry = rec ? cat[rec.mountID] : null;
            var hasFlightSheet = !!(mounted && mEntry && mEntry.hasFlightPreviewSheet);

            if (mounted && hasFlightSheet) {
                art.addClass("has-sheet");
                var varIdx = rec.variant || 0;
                var famIdx = mEntry.familyPreviewIndex || 0;
                var famTotal = Math.max(1, mEntry.familyPreviewCount || 1);
                var sheetUrl = root + "flight_" + rec.family + "_v" + varIdx + ".png";
                var hasLiveWingInj = rec.durMax > 0 && (rec.dur * 100 <= 35 * rec.durMax);
                var baseCell = stance === "folded" ? (hasLiveWingInj ? 2 : 0) : (stance === "broken" ? 7 : 4);
                var isAir = stance !== "folded";

                var drawSheetCell = function (slotOffset) {
                    var cell = famIdx * 10 + baseCell + slotOffset;
                    var cols = 9;
                    var rowsCnt = Math.max(1, Math.ceil((famTotal * 10) / cols));
                    var col = cell % cols;
                    var row = Math.floor(cell / cols);
                    var el = $('<div class="fit-piece"/>').css({
                        "background-image": 'url("' + sheetUrl + '")',
                        "background-size": (cols * 100) + "% " + (rowsCnt * 100) + "%",
                        "background-position": (cols > 1 ? (col * 100 / (cols - 1)) : 0) + "% " + (rowsCnt > 1 ? (row * 100 / (rowsCnt - 1)) : 0) + "%",
                        "-webkit-transform": "scale(" + mScale.toFixed(4) + ")",
                        "-webkit-transform-origin": "8.0rem 7.4rem"
                    });
                    el.appendTo(art);
                };

                var drawFlightBarding = function (side) {
                    if (!armor || !armor.armorID || armor.val <= 0 || !/^[a-z0-9_]+$/.test(armor.armorID)) return;
                    var broken = armor.maxVal > 0 && armor.val * 2 <= armor.maxVal;
                    var suffix = (broken ? "_damaged" : "") + (isAir ? "_air" : "");
                    var baseUrl = root + armor.armorID + "_" + rec.family + "_" + side + suffix + ".png";
                    var sharedHorse = armor.armorID === "linen_caparison" || armor.armorID === "mail_barding" || armor.armorID === "bone_barding";
                    var aVar = (typeof armor.variant === "number" && armor.variant >= 0) ? armor.variant : 0;
                    var fitted = PaleWyvernTack(rec.mountID, armor.armorID, aVar, isAir, broken);
                    if (fitted) {
                        var column = fitted.col + (side === "front" ? 1 : 0);
                        $('<div class="fit-piece"/>').css({
                            "background-image": 'url("' + root + fitted.file + '")',
                            "background-size": "800% " + (fitted.rows * 100) + "%",
                            "background-position": (column * 100 / 7) + "% " + (fitted.row * 100 / (fitted.rows - 1)) + "%",
                            "-webkit-transform": "scale(" + mScale.toFixed(4) + ")",
                            "-webkit-transform-origin": "8.0rem 7.4rem"
                        }).appendTo(art);
                    } else if (!sharedHorse) {
                        var varUrl = root + armor.armorID + "_" + rec.family + "_" + side + suffix + "_v" + aVar + ".png";
                        addImg(varUrl, "fit-armor", true, baseUrl);
                    } else {
                        addImg(baseUrl, "fit-armor", true, null);
                    }
                };

                drawSheetCell(0);
                if (isAir) drawSheetCell(1);
                drawFlightBarding("back");
                addImg(portrait, "fit-rider");
                drawSheetCell(isAir ? 2 : 1);
                drawFlightBarding("front");
            } else if (mounted) {
                addImg(resolveIconUrl(rec.icon), "fit-icon", false);
                if (portrait) {
                    addImg(portrait, "fit-rider", false);
                }
                var stanceLabel = stance === "folded" ? "收翼" : (stance === "broken" ? "折翼" : "展翼");
                frame.append($('<div class="pale-fit-wing-badge' + (stance === "broken" ? " is-broken" : "") + '"/>').text(stanceLabel));
            } else if (portrait) {
                art.addClass("is-foot");
                addImg(portrait, "fit-rider", false);
            } else {
                addImg(rec ? resolveIconUrl(rec.icon) : fallback.find("img").attr("src"), "fit-icon", false);
                if (rec && (rec.wreck || rec.dur <= 0)) {
                    addImg("coui://gfx/ui/items/mounts/pale_mount_wreck_overlay_70x70.png", "fit-icon", false);
                }
            }

            // 3 stance toggle buttons (folded / spread / broken, default spread) using vanilla skin
            if (mounted && uiState) {
                var sBar = $('<div class="pale-fit-stances"/>');
                var defs = [["folded", "收翼"], ["spread", "展翼"], ["broken", "折翼"]];
                for (var si = 0; si < defs.length; ++si) {
                    (function (sKey, sText) {
                        var btn = $('<div class="pale-fit-sbtn' + (stance === sKey ? " is-on" : "") + '"/>').text(sText);
                        btn.on("click", function (ev) {
                            ev.stopPropagation();
                            if (uiState.flightStance === sKey || (!uiState.flightStance && sKey === "spread")) return;
                            uiState.flightStance = sKey;
                            self.drawPaleMountsCard(uiState);
                        });
                        sBar.append(btn);
                    }(defs[si][0], defs[si][1]));
                }
                frame.append(sBar);
            }

            var vTag = mounted ? (rec.variantName || "") : "";
            var label = mounted ? (rec.name + (vTag ? " · " + vTag : "")) : (rec && (rec.wreck || rec.dur <= 0) ? "残骸 · 禁骑" : "步战");
            frame.append($('<div class="fit-label"/>').text(label));
            head.prepend(frame);
        };
    }
})();
