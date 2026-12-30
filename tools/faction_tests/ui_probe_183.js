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

    var isTipVisible = function (tip) {
        if (!tip || !tip.mContainer) return false;
        var hasBlock = tip.mContainer.hasClass("display-block");
        var hasNone = tip.mContainer.hasClass("display-none");
        var parentHidden = tip.mContainer.parent().hasClass("display-none");
        return !!(tip.mIsVisible && hasBlock && !hasNone && !parentHidden);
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
                    error: ""
                };
                try {
                    if (!tip || !tip.mContainer) {
                        res.ok = false;
                        res.error = "no TooltipModule";
                    } else {
                        res.visible = isTipVisible(tip);
                        var raw = (tip.mContainer.text() || "").replace(/\s+/g, " ").trim();
                        res.textLen = raw.length;
                        res.sample = raw.slice(0, 80);
                    }
                } catch (e) {
                    res.ok = false;
                    res.error = String(e);
                }
                SQ.call(screen.mSQHandle, "fhWorldTipReport", res);
            };
            try {
                if (mode === "show" && tip) {
                    // Ensure parent TooltipScreen container is shown before triggering world-map tile tooltip.
                    var host = tip.mContainer ? tip.mContainer.parent() : null;
                    if (host && host.length && host.hasClass("display-none")) {
                        host.removeClass("display-none").addClass("display-block");
                    }
                    // World-map entity/tile tooltips query onQueryTileTooltipData via contentType "tile"
                    // (without EntityId, which triggers tactical-only onQueryEntityTooltipData).
                    tip.mouseEnterTile({ X: 820, Y: 420 });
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
                    tag: tag, mode: mode, ok: false, visible: false, textLen: 0, sample: "", error: String(e)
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
            var hoverIndex = (req && typeof req.hoverIndex === "number") ? req.hoverIndex : -1;
            var keepHint = !!(req && req.keepHint);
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
                // narrow mode uses vanilla 24.0rem (240px < 352px) so zz_resistance.js switches to .compact 4+4 layout.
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

                tip.buildFromData(req.data, false, "tile-entity");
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
                    compact: false,
                    parentWidth: 0,
                    rowCount: 0,
                    cellCount: 0,
                    stackCount: 0,
                    missingIcons: 0,
                    badIconSize: 0,
                    rowLayout: "none",
                    overflowX: 0,
                    keys: "",
                    values: "",
                    strongCount: 0,
                    weakCount: 0,
                    neutralCount: 0,
                    focusedCount: 0,
                    hintVisible: false,
                    hintHidOnLeave: false,
                    hintText: "",
                    summaryText: "",
                    mountText: "",
                    legacyPredict: false
                };
                try {
                    var container = tip.mContainer;
                    var box = container.find(".fh-res-box").first();
                    res.boxCount = container.find(".fh-res-box").length;
                    var fullText = (container.text() || "").replace(/\s+/g, " ");
                    res.legacyPredict = /命中率|预计伤害|期望伤害/.test(fullText);

                    container.find(".text").each(function () {
                        var t = ($(this).text() || "").trim();
                        if (t.indexOf("坐骑") === 0 && !res.mountText) {
                            res.mountText = t;
                        }
                    });

                    if (box.length) {
                        res.compact = box.hasClass("compact");
                        res.parentWidth = Math.round(box.parent().innerWidth() || 0);
                        var rows = box.find(".fh-res-row");
                        var cells = box.find(".fh-res-cell");
                        var stacks = box.find(".fh-stack");
                        res.rowCount = rows.length;
                        res.cellCount = cells.length;
                        res.stackCount = stacks.length;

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
                            vals.push((cell.find(".fh-res-value").text() || "").trim());
                            if (cell.hasClass("strong")) ++res.strongCount;
                            if (cell.hasClass("weak")) ++res.weakCount;
                            if (cell.hasClass("neutral")) ++res.neutralCount;
                            if (cell.hasClass("focused")) ++res.focusedCount;
                            var el = img[0];
                            if (!el || !el.complete || !el.naturalWidth) {
                                ++res.missingIcons;
                            } else {
                                var rect = el.getBoundingClientRect();
                                if (Math.abs(rect.width - 30) > 2 || Math.abs(rect.height - 30) > 2) {
                                    ++res.badIconSize;
                                }
                            }
                            if (this.scrollWidth > this.clientWidth + 2) {
                                ++res.overflowX;
                            }
                        });
                        stacks.find("img").each(function () {
                            if (!this.complete || !this.naturalWidth) ++res.missingIcons;
                        });
                        res.keys = keys.join(",");
                        res.values = vals.join(",");

                        if (box[0].scrollWidth > box[0].clientWidth + 2) {
                            ++res.overflowX;
                        }

                        // Capture any persistent bottom summary text if A1 renders one.
                        var extra = box.children().not(".fh-res-row,.fh-status-strip,.fh-res-hint");
                        if (extra.length) {
                            res.summaryText = extra.text().replace(/\s+/g, " ").trim().slice(0, 160);
                        }

                        if (hoverIndex >= 0 && hoverIndex < cells.length) {
                            var hint = box.find(".fh-res-hint").first();
                            var targetCell = cells.eq(hoverIndex);
                            targetCell.trigger("mouseenter");
                            res.hintVisible = hint.is(":visible");
                            res.hintText = (hint.text() || "").trim().slice(0, 220);
                            box.trigger("mouseleave");
                            res.hintHidOnLeave = !hint.is(":visible");
                            if (keepHint) {
                                targetCell.trigger("mouseenter");
                            }
                        }
                    }
                } catch (e) {
                    res.error = String(e);
                }
                SQ.call(screen.mSQHandle, "fhResistReport", res);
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
