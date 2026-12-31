// Isolated-client UI probe for g183 (Coherent GT Chromium 45 ES5 strict).
// Tests real TooltipModule world-map hide/restore and tactical 8-column resistance layout.
(function () {
    "use strict";

    var getTip = function () {
        if (!window.Screens) return null;
        var screen = window.Screens.Tooltip || window.Screens.TooltipScreen;
        if (!screen || !screen.getModule) return null;
        return screen.getModule("TooltipModule");
    };

    var readTipState = function (tip) {
        // mod_nested_tooltips renders live tooltips into .msu-nested-tooltip on body and clears them via TooltipStack.clear() on hideTooltip().
        var stackLen = 0;
        if (window.MSU && MSU.NestedTooltip && MSU.NestedTooltip.TooltipStack) {
            try { stackLen = MSU.NestedTooltip.TooltipStack.size(); } catch (eS) { stackLen = 0; }
        }
        var nested = $(".msu-nested-tooltip").filter(":visible");
        if (nested.length > 0) {
            var nRaw = (nested.text() || "").replace(/\s+/g, " ").trim();
            return { visible: true, textLen: nRaw.length, sample: nRaw.slice(0, 80), source: "nested", stackLen: stackLen };
        }
        if (tip && tip.mContainer) {
            var hasBlock = tip.mContainer.hasClass("display-block");
            var hasNone = tip.mContainer.hasClass("display-none");
            var parentHidden = tip.mContainer.parent().hasClass("display-none");
            var vis = !!(tip.mIsVisible && hasBlock && !hasNone && !parentHidden);
            var raw = (tip.mContainer.text() || "").replace(/\s+/g, " ").trim();
            return { visible: vis, textLen: raw.length, sample: raw.slice(0, 80), source: "vanilla", stackLen: stackLen };
        }
        return { visible: false, textLen: 0, sample: "", source: "none", stackLen: stackLen };
    };

    var pickCleanMapPoint = function () {
        var w = window.innerWidth || 1280;
        var h = window.innerHeight || 720;
        var pts = [
            [Math.round(w * 0.50), Math.round(h * 0.50)],
            [Math.round(w * 0.35), Math.round(h * 0.55)],
            [Math.round(w * 0.65), Math.round(h * 0.55)],
            [Math.round(w * 0.50), Math.round(h * 0.65)]
        ];
        if (window.MSU && MSU.NestedTooltip && MSU.NestedTooltip.hasTooltipSourceBeneathCursor) {
            for (var i = 0; i < pts.length; ++i) {
                if (!MSU.NestedTooltip.hasTooltipSourceBeneathCursor({ left: pts[i][0], top: pts[i][1] })) {
                    return { X: pts[i][0], Y: pts[i][1] };
                }
            }
        }
        return { X: pts[0][0], Y: pts[0][1] };
    };

    var attachWorld = function () {
        if (!window.WorldEventScreen || WorldEventScreen.prototype.fhWorldTipProbe) return;
        WorldEventScreen.prototype.fhWorldTipProbe = function (req) {
            var screen = this;
            var mode = req && req.mode ? req.mode : "check";
            var tag = req && req.tag ? req.tag : mode;
            var tip = getTip();
            var report = function () {
                var res = {
                    tag: tag,
                    mode: mode,
                    ok: true,
                    visible: false,
                    textLen: 0,
                    sample: "",
                    source: "none",
                    stackLen: 0,
                    error: ""
                };
                try {
                    if (!tip || !tip.mContainer) {
                        res.ok = false;
                        res.error = "no TooltipModule";
                    } else {
                        var st = readTipState(tip);
                        res.visible = st.visible;
                        res.textLen = st.textLen;
                        res.sample = st.sample;
                        res.source = st.source;
                        res.stackLen = st.stackLen;
                    }
                } catch (e) {
                    res.ok = false;
                    res.error = String(e);
                }
                SQ.call(screen.mSQHandle, "fhWorldTipReport", res);
            };
            try {
                if (mode === "show" && tip) {
                    var ev = pickCleanMapPoint();
                    var tipMode = req && req.tipMode ? req.tipMode : "tile-entity";
                    if (tipMode === "tile-entity" && req && req.entityId !== null && typeof req.entityId !== "undefined") {
                        ev.EntityId = req.entityId;
                    }
                    if (window.MSU && MSU.NestedTooltip) {
                        // Drive the genuine MSU.NestedTooltip path (same as player hover; hideTooltip clears TooltipStack).
                        var delay = 150;
                        try {
                            if (MSU.getSettingValue && MSU.ID) {
                                var d = parseInt(MSU.getSettingValue(MSU.ID, "showDelay"), 10);
                                if (!isNaN(d) && d >= 0) delay = d;
                            }
                        } catch (eD) {}
                        tip.mouseEnterTile(ev);
                        window.setTimeout(report, Math.max(500, delay + 350));
                        return;
                    }
                    // Vanilla fallback without mod_nested_tooltips.
                    var host = tip.mContainer ? tip.mContainer.parent() : null;
                    if (host && host.length && host.hasClass("display-none")) {
                        host.removeClass("display-none").addClass("display-block");
                    }
                    tip.mouseEnterTile(ev);
                    tip.showTileTooltip();
                    window.setTimeout(report, 450);
                    return;
                }
                if (mode === "hide" && tip) {
                    tip.hideTooltip();
                    window.setTimeout(report, 200);
                    return;
                }
                window.setTimeout(report, 250);
            } catch (e) {
                SQ.call(screen.mSQHandle, "fhWorldTipReport", {
                    tag: tag, mode: mode, ok: false, visible: false, textLen: 0, sample: "", source: "none", stackLen: 0, error: String(e)
                });
            }
        };
    };

    var attachTactical = function () {
        if (!window.TacticalScreen || TacticalScreen.prototype.fhResistProbe) return;

        var savedStyle = null;

        var ensureWideStyle = function () {
            if (document.getElementById("fh-probe-183-wide")) return;
            var st = document.createElement("style");
            st.id = "fh-probe-183-wide";
            st.type = "text/css";
            st.textContent =
                ".tooltip-module.fh-probe-wide, " +
                ".tooltip-module.fh-probe-wide .right-content-container, " +
                ".tooltip-module.fh-probe-wide .content-container, " +
                ".tooltip-module.fh-probe-wide .content-container .l-right-column, " +
                ".tooltip-module.fh-probe-wide .content-container .l-right-column.is-full-width { " +
                "width: 420px !important; max-width: 420px !important; }";
            (document.head || document.documentElement).appendChild(st);
        };

        var restoreTipStyle = function (tip) {
            if (!tip || !tip.mContainer) return;
            tip.mContainer.removeClass("fh-probe-wide");
            if (savedStyle !== null) {
                tip.mContainer.css({
                    width: savedStyle.width,
                    maxWidth: savedStyle.maxWidth,
                    minWidth: savedStyle.minWidth
                });
                savedStyle = null;
            }
        };

        TacticalScreen.prototype.fhResistHide = function () {
            var tip = getTip();
            if (tip) {
                restoreTipStyle(tip);
                tip.hideTooltip();
            }
        };

        TacticalScreen.prototype.fhResistProbe = function (req) {
            var screen = this;
            var tag = req && req.tag ? req.tag : "resist";
            var narrow = !!(req && req.narrow);
            var tip = getTip();

            if (!tip || !tip.mContainer) {
                SQ.call(screen.mSQHandle, "fhResistReport", { tag: tag, error: "no TooltipModule" });
                return;
            }

            try {
                restoreTipStyle(tip);
                savedStyle = {
                    width: tip.mContainer[0].style.width || "",
                    maxWidth: tip.mContainer[0].style.maxWidth || "",
                    minWidth: tip.mContainer[0].style.minWidth || ""
                };

                // Wide mode expands inner tooltip content columns (>=380px) so zz_resistance.js uses 8-col single row;
                // narrow mode uses vanilla 24.0rem (240px < 320px) so zz_resistance.js switches to .compact 4+4 layout.
                if (narrow) {
                    tip.mContainer.removeClass("fh-probe-wide");
                } else {
                    ensureWideStyle();
                    tip.mContainer.addClass("fh-probe-wide");
                }

                // Make parent screen visible while building so innerWidth() returns live pixels.
                var host = tip.mContainer.parent();
                if (host && host.length) host.removeClass("display-none").addClass("display-block");
                tip.mContainer.removeClass("display-none").addClass("display-block");

                // Exercise the real MSU.NestedTooltip placeholder/path pipeline (also catches P8 scalar-array TypeErrors).
                if (window.MSU && MSU.NestedTooltip && MSU.NestedTooltip.replaceIconImagesWithPlaceholders) {
                    MSU.NestedTooltip.replaceIconImagesWithPlaceholders(req.data);
                }
                tip.buildFromData(req.data, false, "tile-entity");
                if (window.MSU && MSU.NestedTooltip) {
                    if (MSU.NestedTooltip.replaceIconImagePlaceholders) {
                        MSU.NestedTooltip.replaceIconImagePlaceholders(tip.mContainer);
                    }
                    if (MSU.NestedTooltip.parseImgPaths) {
                        MSU.NestedTooltip.parseImgPaths(tip.mContainer);
                    }
                }
                tip.mIsVisible = true;
                tip.mContainer.css({
                    left: "680px",
                    top: "120px",
                    opacity: 0.99
                });
            } catch (e) {
                SQ.call(screen.mSQHandle, "fhResistReport", { tag: tag, error: "build " + String(e) });
                return;
            }

            window.setTimeout(function () {
                var res = {
                    tag: tag,
                    error: "",
                    boxCount: 0,
                    tipCount: 0,
                    compact: false,
                    parentWidth: 0,
                    rowCount: 0,
                    cellCount: 0,
                    missingIcons: 0,
                    badIconSize: 0,
                    iconWidth: 0,
                    iconHeight: 0,
                    columnWidth: 0,
                    valueFont: 0,
                    badValueStyle: 0,
                    gridIconCount: 0,
                    badGridIconSize: 0,
                    hasAttrList: false,
                    barIds: "",
                    rowLayout: "none",
                    overflowX: 0,
                    keys: "",
                    values: "",
                    strongCount: 0,
                    weakCount: 0,
                    neutralCount: 0,
                    focusedCount: 0,
                    paperW: 0, ornamentW: 0, seamless: false, leftAligned: true,
                    effects: 0, effectRows: 0, effectCapacity: 1, effectOverflow: 0,
                    effectText: "", extraText: "", live: "", liveOK: false,
                    mountText: "",
                    legacyPredict: false
                };
                try {
                    var container = tip.mContainer;
                    var ornament = container.find(".top-ornament").first();
                    var paper = container[0].getBoundingClientRect(), cap = ornament[0].getBoundingClientRect();
                    res.paperW = paper.width;
                    res.ornamentW = cap.width;
                    res.seamless = Math.abs(paper.left - cap.left) <= 1 && Math.abs(paper.width - cap.width) <= 1 &&
                        /^no-repeat/.test(container.css("background-repeat")) &&
                        /^no-repeat/.test(ornament.css("background-repeat")) &&
                        /^100%/.test(container.css("background-size")) && /^100%/.test(ornament.css("background-size"));
                    var effects = container.find(".maxi-tt-effects-row .text").first(), effectY = null;
                    res.effectText = effects.text().replace(/\s+/g, "").slice(0, 40);
                    res.effectCapacity = Math.max(1, Math.floor((effects.closest(".l-right-column").innerWidth() || 0) / 33));
                    effects.find("img.maxi-tt-grid-icon").each(function () {
                        var rect = this.getBoundingClientRect();
                        ++res.effects;
                        if (!this.complete || !this.naturalWidth) ++res.missingIcons;
                        if (rect.left < paper.left || rect.right > paper.right) ++res.effectOverflow;
                        if (effectY === null || Math.abs(effectY - rect.top) > 2) ++res.effectRows;
                        effectY = rect.top;
                    });
                    var box = container.find(".fh-res-box").first();
                    res.boxCount = container.find(".fh-res-box").length;
                    res.tipCount = container.find(".fh-res-tip").length;
                    res.hasAttrList = container.find(".tooltipAttributeList").length > 0;
                    var barList = [];
                    container.find("[id^='tooltip-module-content-progressbar-container-']").each(function () {
                        var bid = ($(this).attr("id") || "").replace("tooltip-module-content-progressbar-container-", "");
                        if (bid) barList.push(bid);
                    });
                    res.barIds = barList.join(",");
                    container.find("img.maxi-tt-grid-icon").each(function () {
                        ++res.gridIconCount;
                        var gr = this.getBoundingClientRect();
                        if (Math.abs(gr.width - 30) > 2 || Math.abs(gr.height - 30) > 2) {
                            ++res.badGridIconSize;
                        }
                    });
                    var fullText = (container.text() || "").replace(/\s+/g, " ");
                    res.legacyPredict = /命中率|预计伤害|期望伤害/.test(fullText);

                    container.find(".text").each(function () {
                        var t = ($(this).text() || "").trim();
                        if (!res.mountText && (t.indexOf("战争猛犸") >= 0 || t.indexOf("冻原猛犸") >= 0 || t.indexOf("坐骑") === 0)) {
                            res.mountText = t;
                        }
                    });

                    if (box.length) {
                        res.compact = box.hasClass("compact");
                        res.parentWidth = Math.round(box.parent().innerWidth() || 0);
                        var rows = box.find(".fh-res-row");
                        var cells = box.find(".fh-res-cell");
                        var left = box.parent()[0].getBoundingClientRect().left;
                        var lastY = null;
                        rows.each(function () {
                            var first = $(this).find(".fh-res-cell")[0].getBoundingClientRect();
                            if (lastY === null || Math.abs(first.top - lastY) > 2) {
                                if (Math.abs(first.left - left) > 1) res.leftAligned = false;
                            }
                            lastY = first.top;
                        });
                        res.rowCount = rows.length;
                        res.cellCount = cells.length;

                        if (rows.length === 1) {
                            res.rowLayout = "one_group";
                        } else if (rows.length >= 2) {
                            var r0 = rows[0].getBoundingClientRect();
                            var r1 = rows[1].getBoundingClientRect();
                            if (Math.abs(r0.top - r1.top) <= 3) {
                                res.rowLayout = "single_row";
                            } else if (r1.top >= r0.bottom - 3) {
                                res.rowLayout = "two_rows";
                            } else {
                                res.rowLayout = "overlap";
                            }
                        }

                        var keys = [];
                        var vals = [];
                        cells.each(function () {
                            var cell = $(this);
                            var img = cell.find("img").first();
                            var src = img.attr("src") || "";
                            var m = src.match(/\/([a-z0-9_]+)\.png$/i);
                            keys.push(m ? m[1] : src);
                            var value = cell.find(".fh-res-value").first();
                            vals.push((value.text() || "").trim());
                            var ink = (value.css("color") || "").replace(/\s+/g, "").toLowerCase();
                            res.valueFont = parseFloat(value.css("font-size")) || 0;
                            res.columnWidth = this.getBoundingClientRect().width;
                            if (Math.abs(res.columnWidth - 40) > 0.5 || res.valueFont !== 13 ||
                                    !/^(?:rgb\(0,0,0\)|rgba\(0,0,0,1\)|#000(?:000)?)$/.test(ink)) {
                                ++res.badValueStyle;
                            }
                            if (cell.hasClass("strong")) ++res.strongCount;
                            if (cell.hasClass("weak")) ++res.weakCount;
                            if (cell.hasClass("neutral")) ++res.neutralCount;
                            if (cell.hasClass("focused")) ++res.focusedCount;
                            var el = img[0];
                            if (!el || !el.complete || !el.naturalWidth) {
                                ++res.missingIcons;
                            } else {
                                var rect = el.getBoundingClientRect();
                                res.iconWidth = rect.width;
                                res.iconHeight = rect.height;
                                if (Math.abs(rect.width - 11) > 0.5 || Math.abs(rect.height - 11) > 0.5) {
                                    ++res.badIconSize;
                                }
                            }
                            if (this.scrollWidth > this.clientWidth + 2) {
                                ++res.overflowX;
                            }
                        });
                        res.keys = keys.join(",");
                        res.values = vals.join(",");

                        if (box[0].scrollWidth > box[0].clientWidth + 2) {
                            ++res.overflowX;
                        }

                        cells.first().trigger("mouseenter");
                        res.extraText = box.text().replace(/\s+/g, "") === vals.join("") &&
                            !box.find(".fh-res-summary,.fh-res-hint,.fh-status-strip").length ? "" : box.text().slice(0, 80);
                    }
                } catch (e) {
                    res.error = String(e);
                }
                var report = function () { SQ.call(screen.mSQHandle, "fhResistReport", res); };
                if (res.error || (tag !== "resist_wide_on" && tag !== "resist_sparse_zero")) {
                    report();
                    return;
                }
                var slot = tip.mContainer.find(".fh-res-slot").first();
                var firstValue = function () { return slot.find(".fh-res-value").first().text() || "empty"; };
                var before = firstValue(), changed = tag === "resist_wide_on" ? "+19%" : "+3%";
                var step = function (apply, expected, done) {
                    SQ.call(screen.mSQHandle, "fhResistChange", {tag:tag, apply:apply}, function (ok) {
                        var ticks = 0;
                        var check = function () {
                            var value = firstValue();
                            if (ok && value !== expected && ++ticks < 28) { window.setTimeout(check, 65); return; }
                            res.live += ">" + value;
                            done(!!ok && value === expected && $.contains(document, slot[0]));
                        };
                        window.setTimeout(check, 90);
                    });
                };
                res.live = before;
                step(true, changed, function (a) {
                    step(false, before, function (b) {
                        res.liveOK = a && b && before === (tag === "resist_wide_on" ? "+22%" : "empty");
                        report();
                    });
                });
            }, 550);
        };
    };

    var boot = function () {
        attachWorld();
        attachTactical();
    };
    boot();
    $(boot);
}());
