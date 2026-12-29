"use strict";
// 常驻亡灵升阶演出：法阵展开 → 躯体化作发光白影 → 新旧剪影交替变形、越来越快 → 白光迸发 → 新形态显露。
// 运行在 Coherent GT（Chrome 45）里，已实机确认可用：-webkit-filter、drop-shadow、mix-blend-mode: plus-lighter、画布贴 PNG；
// 不可用：画布渐变、getImageData、把 procedural 头像画进画布、-webkit-mask-image。所以剪影用滤镜做，粒子用贴图画。
// 时间轴与 art/pale_promotion_evolve/build_assets.py 里的配乐一一对应，改时间要重新生成配乐。
(function () {
    if (typeof WorldEventScreen === "undefined") return;

    var W = 1000, H = 800, CX = 500, GROUND = 575, BODY = 440;
    var TL = { white0: 1000, white1: 1850, morph0: 1900, morph1: 5350, burst: 5750, title: 6250, end: 10400 };
    var CUES = [[1750, "morph"], [3620, "rise"]];
    var THEMES = ["gold", "green", "cyan", "violet"];
    var LAYERS = ["rays", "pillar", "star", "mote", "wave"];
    var WHITE = "brightness(0) invert(1)";

    function clamp(v, a, b) { return v < a ? a : (v > b ? b : v); }
    function ramp(t, a, b) { return clamp((t - a) / (b - a), 0, 1); }
    function smooth(u) { return u * u * (3 - 2 * u); }
    function easeOut(u) { return 1 - Math.pow(1 - u, 3); }
    function easeBack(u) { var c = 1.9; u -= 1; return 1 + (c + 1) * u * u * u + c * u * u; }
    function rand(a, b) { return a + Math.random() * (b - a); }

    // 变形相位：每过一个整数就换一次形态，共 17 次，停在新形态。配乐按同一条公式落拍
    function morphPhase(t) {
        var u = ramp(t, TL.morph0, TL.morph1);
        return 5.5 * u + 11.5 * u * u * u;
    }

    var THEME_PALETTES = {
        gold:   { theme: "gold",   rgb: "255,212,120", dark: "40,28,10", text: "#f6dda0" },
        green:  { theme: "green",  rgb: "122,232,138", dark: "10,34,18", text: "#b4f0ac" },
        cyan:   { theme: "cyan",   rgb: "110,228,245", dark: "8,30,40",  text: "#b4f3fb" },
        violet: { theme: "violet", rgb: "190,122,255", dark: "26,14,44", text: "#dcbcff" }
    };

    function paletteByTheme(theme) {
        return THEME_PALETTES[theme] || THEME_PALETTES.cyan;
    }

    function palette(family, branch, tier) {
        if (family === "ghost") {
            return branch === "soul_reaver" || branch === "nether_reaper"
                ? THEME_PALETTES.violet
                : THEME_PALETTES.cyan;
        }
        if (family === "zombie") return THEME_PALETTES.green;
        if (family === "ranged") return THEME_PALETTES.cyan;
        return tier >= 3 ? THEME_PALETTES.gold : { theme: "gold", rgb: "240,204,134", dark: "40,28,10", text: "#f6dda0" };
    }

    function layerUrls(theme) {
        var ui = Path.GFX + "ui/events/", out = {
            outer: ui + "pale_promo_outer_" + theme + ".png",
            inner: ui + "pale_promo_inner_" + theme + ".png",
            glow: ui + "pale_promo_glow_" + theme + ".png"
        };
        for (var i = 0; i < LAYERS.length; ++i) out[LAYERS[i]] = ui + "pale_evo_" + LAYERS[i] + "_" + theme + ".png";
        return out;
    }

    function loadImage(url, timeout, cb) {
        if (!url) { cb(null); return; }
        var img = new Image(), settled = false;
        function finish(ok) {
            if (settled) return;
            settled = true;
            clearTimeout(timer);
            cb(ok && img.naturalWidth && img.naturalHeight ? img : null);
        }
        var timer = setTimeout(function () { finish(false); }, timeout);
        img.onload = function () { finish(true); };
        img.onerror = function () { finish(false); };
        img.src = url;
    }

    // 同一张头像要两个节点：一张本色，一张白影。必须在外观改掉之前都解码完
    function loadPair(url, first, cb) {
        var pair = [first, null], pending = first ? 1 : 2;
        function done() { if (--pending === 0) cb(pair[0] && pair[1] ? pair : null); }
        if (!first) loadImage(url, 1500, function (im) { pair[0] = im; done(); });
        loadImage(url, 1500, function (im) { pair[1] = im; done(); });
    }

    function transform(el, value) {
        el.style.webkitTransform = value;
        el.style.transform = value;
    }

    function place(el, x, y, w, h) {
        el.style.position = "absolute";
        el.style.left = (x - w * 0.5) + "px";
        el.style.top = (y - h * 0.5) + "px";
        el.style.width = w + "px";
        el.style.height = h + "px";
        return el;
    }

    // ───────────── 预载 ─────────────
    WorldEventScreen.prototype._ensurePromoPinBox = function () {
        if (this.mPalePromoPinBox && this.mPalePromoPinBox.parentNode) return this.mPalePromoPinBox;
        var box = document.createElement("div");
        box.className = "pale-promo-pinbox";
        box.style.cssText = "position:fixed;left:0;top:0;width:2px;height:2px;opacity:0.01;pointer-events:none;overflow:hidden;z-index:-1;";
        document.body.appendChild(box);
        this.mPalePromoPinBox = box;
        return box;
    };

    WorldEventScreen.prototype._promoLayers = function (theme, cb) {
        var assets = this.mPalePromoAssets || (this.mPalePromoAssets = {});
        var bucket = assets[theme] || (assets[theme] = {}), urls = layerUrls(theme), pending = 1;
        function done() { if (--pending === 0 && cb) cb(urls, bucket); }
        for (var key in urls) {
            if (bucket[key]) continue;
            ++pending;
            (function (k) {
                loadImage(urls[k], 1800, function (im) { if (im) bucket[k] = im; done(); });
            }(key));
        }
        done();
    };

    WorldEventScreen.prototype.palePromoPreload = function (_oldPath) {
        for (var i = 0; i < THEMES.length; ++i) this._promoLayers(THEMES[i], null);
        if (!_oldPath) return;
        // 把升阶前的头像钉在视口里，引擎才会一直留着它解码后的贴图
        var self = this, box = this._ensurePromoPinBox(), url = Path.PROCEDURAL + _oldPath;
        loadPair(url, null, function (pair) {
            if (!pair) return;
            while (box.firstChild) box.removeChild(box.firstChild);
            for (var p = 0; p < 2; ++p) {
                pair[p].style.cssText = "display:block;width:2px;height:2px;";
                box.appendChild(pair[p]);
            }
            self.mPalePromoCache = { path: _oldPath, pair: pair };
        });
    };

    // ───────────── 开始与结束 ─────────────
    WorldEventScreen.prototype._promoCommitLook = function (state) {
        if (state.lookCommitted) return;
        state.lookCommitted = true;
        if (state.token > 0 && this.mSQHandle !== null) {
            try { SQ.call(this.mSQHandle, "onPalePromoCommitLook", state.token); } catch (e) {}
        }
    };

    WorldEventScreen.prototype.stopPalePromotionAnim = function (_immediate, _skipped) {
        var state = this.mPalePromoState;
        if (!state) return;
        this._promoCommitLook(state);
        this.mPalePromoState = null;
        (window.cancelAnimationFrame || window.webkitCancelAnimationFrame || clearTimeout)(state.rafId);
        window.removeEventListener("keydown", state.keyHandler, true);
        state.stats.finished = true;
        state.stats.skipped = !!_skipped;
        state.stats.elapsedMs = Math.round(Date.now() - state.wallStart);
        this.mPalePromoLastStats = state.stats;
        var overlay = state.overlay;
        function drop() { if (overlay.parentNode) overlay.parentNode.removeChild(overlay); }
        if (_immediate) { drop(); return; }
        overlay.className += _skipped ? " is-closing" : " is-finishing";
        setTimeout(drop, _skipped ? 220 : 560);
    };

    WorldEventScreen.prototype.palePromoSupplyNewPath = function (_msg) {
        var self = this, parts = (_msg || "").split("|"), state = this.mPalePromoState;
        if (!state || state.token !== (parseInt(parts[0], 10) || 0) || !parts[1]) return;
        loadPair(Path.PROCEDURAL + parts[1], null, function (pair) {
            if (self.mPalePromoState !== state || !pair) return;
            state.setNew(pair);
            state.stats.newReadyAtMs = Math.round(Date.now() - state.wallStart);
        });
    };

    // Composite a 172x148 full mount sprite (color + white-filter canvas pair) from Path.GFX preview sheets,
    // with automatic 70x70 item icon fallback if any preview sheet fails to load.
    function loadImageWithFallback(primaryUrl, fallbackUrl, timeout, cb) {
        loadImage(primaryUrl, timeout, function (im) {
            if (im || !fallbackUrl || fallbackUrl === primaryUrl) { cb(im); return; }
            loadImage(fallbackUrl, timeout, cb);
        });
    }

    function makeCanvasPairFrom(srcCanvas) {
        var c2 = document.createElement("canvas");
        c2.width = srcCanvas.width;
        c2.height = srcCanvas.height;
        var ctx2 = c2.getContext("2d");
        ctx2.drawImage(srcCanvas, 0, 0);
        return [srcCanvas, c2];
    }

    function loadMountVisualPair(vis, cb) {
        if (!vis || typeof vis !== "object") { cb(null); return; }
        var root = Path.GFX + "ui/mounts/preview/";
        var fbUrl = vis.fallbackIcon ? (Path.GFX + vis.fallbackIcon) : "";
        function fallback() {
            if (!fbUrl) { cb(null); return; }
            loadPair(fbUrl, null, cb);
        }

        var cw = 172, ch = 148;
        if (vis.kind === "ground" && /^(tundra|war|undead|dread_war)_mammoth$/.test(vis.mountID)) {
            var mammoth = root + "fh_" + vis.mountID + "_v" + (+vis.variant || 0);
            var kit = vis.armorID && !vis.armorGone && /^[a-z0-9_]+$/.test(vis.armorID) ? root + vis.armorID : "";
            var damage = vis.armorDamaged ? "_damaged.png" : ".png";
            var layers = [mammoth + "_back.png", kit && kit + "_back" + damage, mammoth + "_front.png",
                kit && kit + "_front" + damage, vis.injured && mammoth + "_inj.png", root + "fh_" + vis.mountID + "_tack.png"];
            var parts = [], waiting = layers.length;
            var complete = function () {
                if (--waiting) return;
                if (!parts[0] || !parts[2]) { fallback(); return; }
                var cv = document.createElement("canvas");
                cv.width = cw;
                cv.height = ch;
                var ctx = cv.getContext("2d");
                for (var i = 0; i < parts.length; ++i) if (parts[i]) ctx.drawImage(parts[i], 0, 0);
                cb(makeCanvasPairFrom(cv));
            };
            $.each(layers, function (i, url) {
                if (!url) { complete(); return; }
                loadImage(url, 1400, function (im) { parts[i] = im; complete(); });
            });
            return;
        }
        if (vis.kind === "ground" && typeof vis.giantSpider === "number" && vis.giantSpider >= 0) {
            var skin = vis.giantSpider + (+vis.variant || 0);
            var url = root + "fh_sp_" + skin + "_" + (vis.armorID === "giant_spider_chitin_armor" ? 1 : 0);
            loadImage(url + "_back.png", 1600, function (rear) {
                if (!rear) { fallback(); return; }
                loadImage(url + "_front.png", 1600, function (near) {
                    if (!near) { fallback(); return; }
                    var composed = document.createElement("canvas");
                    composed.width = 172;
                    composed.height = 148;
                    var paint = composed.getContext("2d");
                    paint.drawImage(rear, 0, 0);
                    paint.drawImage(near, 0, 0);
                    cb(makeCanvasPairFrom(composed));
                });
            });
            return;
        }
        if (vis.kind === "ground" && typeof vis.sheetIndex === "number" && vis.sheetIndex >= 0) {
            var vIdx = vis.variant || 0;
            var sheetUrl = root + (vIdx > 0 ? ("riding_layers_v" + vIdx + ".png") : "riding_layers.png");
            var tackUrl = root + "riding_tack.png";
            var bId = (typeof vis.armorID === "string" && /^[a-z0-9_]+$/.test(vis.armorID)) ? vis.armorID : "";
            if (bId && /beast_armor$/.test(bId) && /^(wolf|hyena|hellhound)$/.test(vis.family || "")) {
                bId += "_" + vis.family;
            }
            var sheetImg = null, tackImg = null, bBack = null, bFront = null, left = 2 + (bId ? 2 : 0);
            var finishGround = function () {
                if (--left > 0) return;
                if (!sheetImg) { fallback(); return; }
                var cv = document.createElement("canvas");
                cv.width = cw;
                cv.height = ch;
                var ctx = cv.getContext("2d");
                var idx = vis.sheetIndex, row = Math.floor(idx / 3), col0 = 3 * (idx % 3);
                ctx.drawImage(sheetImg, col0 * cw, row * ch, cw, ch, 0, 0, cw, ch);
                if (bBack) ctx.drawImage(bBack, 0, 0, cw, ch);
                ctx.drawImage(sheetImg, (col0 + 1) * cw, row * ch, cw, ch, 0, 0, cw, ch);
                if (bFront) ctx.drawImage(bFront, 0, 0, cw, ch);
                if (tackImg) ctx.drawImage(tackImg, (idx % 9) * cw, Math.floor(idx / 9) * ch, cw, ch, 0, 0, cw, ch);
                cb(makeCanvasPairFrom(cv));
            };
            loadImage(sheetUrl, 1600, function (im) { sheetImg = im; finishGround(); });
            loadImage(tackUrl, 1600, function (im) { tackImg = im; finishGround(); });
            if (bId) {
                loadImage(root + bId + "_back.png", 1400, function (im) { bBack = im; finishGround(); });
                loadImage(root + bId + "_front.png", 1400, function (im) { bFront = im; finishGround(); });
            }
            return;
        }

        if (vis.kind === "flight" && typeof vis.familyPreviewIndex === "number" && vis.familyPreviewIndex >= 0) {
            var fvIdx = vis.variant || 0;
            var isAir = vis.stance !== "folded";
            var fSheetUrl = root + "flight_" + vis.family + "_v" + fvIdx + ".png";
            var fbId = (typeof vis.armorID === "string" && /^[a-z0-9_]+$/.test(vis.armorID)) ? vis.armorID : "";
            var sharedH = fbId === "linen_caparison" || fbId === "mail_barding" || fbId === "bone_barding";
            var aSuf = isAir ? "_air" : "", aVar = vis.armorVariant || 0;
            var fitted = PaleWyvernTack(vis.mountID, fbId, aVar, isAir, vis.armorCondition === 1);
            if (fitted && vis.armorCondition === 0) { fbId = ""; fitted = null; }
            var fSheetImg = null, fbBack = null, fbFront = null, overlay = null, fLeft = 1 + (fitted ? 1 : (fbId ? 2 : 0));
            var finishFlight = function () {
                if (--fLeft > 0) return;
                if (!fSheetImg) { fallback(); return; }
                var cv = document.createElement("canvas");
                cv.width = cw;
                cv.height = ch;
                var ctx = cv.getContext("2d");
                var baseCell = (vis.familyPreviewIndex * 10) + (isAir ? 4 : 0);
                var drawFlightCell = function (off) {
                    var cell = baseCell + off;
                    ctx.drawImage(fSheetImg, (cell % 9) * cw, Math.floor(cell / 9) * ch, cw, ch, 0, 0, cw, ch);
                };
                drawFlightCell(0);
                if (isAir) drawFlightCell(1);
                if (overlay) ctx.drawImage(overlay, fitted.col * cw, fitted.row * ch, cw, ch, 0, 0, cw, ch);
                if (fbBack) ctx.drawImage(fbBack, 0, 0, cw, ch);
                drawFlightCell(isAir ? 2 : 1);
                if (overlay) ctx.drawImage(overlay, (fitted.col + 1) * cw, fitted.row * ch, cw, ch, 0, 0, cw, ch);
                if (fbFront) ctx.drawImage(fbFront, 0, 0, cw, ch);
                cb(makeCanvasPairFrom(cv));
            };
            loadImage(fSheetUrl, 1600, function (im) { fSheetImg = im; finishFlight(); });
            if (fitted) {
                loadImage(root + fitted.file, 1600, function (im) { overlay = im; finishFlight(); });
            } else if (fbId) {
                var baseB = root + fbId + "_" + vis.family + "_back" + aSuf + ".png";
                var baseF = root + fbId + "_" + vis.family + "_front" + aSuf + ".png";
                var varB = sharedH ? baseB : (root + fbId + "_" + vis.family + "_back" + aSuf + "_v" + aVar + ".png");
                var varF = sharedH ? baseF : (root + fbId + "_" + vis.family + "_front" + aSuf + "_v" + aVar + ".png");
                loadImageWithFallback(varB, baseB, 1400, function (im) { fbBack = im; finishFlight(); });
                loadImageWithFallback(varF, baseF, 1400, function (im) { fbFront = im; finishFlight(); });
            }
            return;
        }

        fallback();
    }

    WorldEventScreen.prototype.palePlayMountUpgradeAnim = function (_spec) {
        if (!_spec || typeof _spec !== "object") return;
        var self = this;
        var cfg = {
            unit: _spec.oldName || "坐骑",
            oldBg: _spec.oldName || "",
            newBg: _spec.newName || "",
            family: (_spec.after && _spec.after.family) || "mount",
            branch: _spec.kind || "upgrade",
            tier: _spec.tier || 2,
            isHigh: !!_spec.isHigh,
            headerStart: _spec.headerStart || "",
            headerMorph: _spec.headerMorph || "",
            badge: _spec.badge || "",
            title: _spec.title || "",
            subtitle: _spec.subtitle || "",
            token: 0
        };
        this.stopPalePromotionAnim(true, false);
        var run = this.mPalePromoToken = (this.mPalePromoToken || 0) + 1;
        var pal = paletteByTheme(_spec.theme || "cyan");
        var oldPair = null, newPair = null, urls = null, art = null, pending = 3;
        function ready() {
            if (--pending > 0 || self.mPalePromoToken !== run) return;
            if (oldPair || newPair) {
                self._startPalePromotionStage(cfg, pal, urls, art, oldPair || newPair, newPair || oldPair);
            }
        }
        this._promoLayers(pal.theme, function (u, bucket) { urls = u; art = bucket; ready(); });
        loadMountVisualPair(_spec.before, function (pair) { oldPair = pair; ready(); });
        loadMountVisualPair(_spec.after, function (pair) { newPair = pair; ready(); });
    };

    WorldEventScreen.prototype.palePlayPromotionAnim = function (_payload) {
        var p = (_payload || "").split("|"), self = this;
        if (p.length < 8) return;
        var cfg = {
            oldPath: p[0] || "", newPath: p[1] || "", unit: p[2] || "常驻亡灵", oldBg: p[3] || "", newBg: p[4] || "",
            family: p[5] || "skeleton", branch: p[6] || "", tier: parseInt(p[7], 10) || 2,
            oldLv: parseInt(p[8], 10) || 7, newLv: parseInt(p[9], 10) || 1, token: parseInt(p[10], 10) || 0
        };
        this.stopPalePromotionAnim(true, false);
        var run = this.mPalePromoToken = (this.mPalePromoToken || 0) + 1;
        var pal = palette(cfg.family, cfg.branch, cfg.tier), oldPair = null, newPair = null, urls = null, art = null, pending = 3;
        function ready() {
            if (--pending > 0 || self.mPalePromoToken !== run) return;
            if (oldPair) {
                self._startPalePromotionStage(cfg, pal, urls, art, oldPair, newPair);
            } else if (cfg.token > 0 && self.mSQHandle !== null) {
                try { SQ.call(self.mSQHandle, "onPalePromoCommitLook", cfg.token); } catch (e) {}
            }
        }
        this._promoLayers(pal.theme, function (u, bucket) { urls = u; art = bucket; ready(); });
        var cache = this.mPalePromoCache;
        this.mPalePromoCache = null;
        if (cache && cache.path === cfg.oldPath) { oldPair = cache.pair; ready(); }
        else loadPair(cfg.oldPath ? Path.PROCEDURAL + cfg.oldPath : "", null, function (pair) { oldPair = pair; ready(); });
        if (cfg.newPath) loadPair(Path.PROCEDURAL + cfg.newPath, null, function (pair) { newPair = pair; ready(); });
        else ready();
    };

    WorldEventScreen.prototype.paleSetPromoTestSpeedMult = function (_mult) {
        window.PalePromoTestSpeedMult = (typeof _mult === "number" && _mult > 1) ? _mult : 1;
    };

    // ───────────── 舞台 ─────────────
    WorldEventScreen.prototype._startPalePromotionStage = function (cfg, pal, urls, art, oldPair, newPair) {
        var self = this, isT3 = cfg.isHigh !== undefined ? !!cfg.isHigh : (cfg.tier >= 3);

        function box(cls, parent) {
            var el = document.createElement("div");
            el.className = cls;
            parent.appendChild(el);
            return el;
        }
        function layer(url, x, y, w, h, parent, cls) {
            var el = document.createElement("img");
            el.src = url;
            el.className = "pale-promo-layer" + (cls ? " " + cls : "");
            el.style.opacity = "0";
            parent.appendChild(place(el, x, y, w, h));
            return el;
        }

        var overlay = document.createElement("div");
        overlay.className = "pale-promo-overlay";
        overlay.style.background = "-webkit-radial-gradient(50% 54%, ellipse, rgba(" + pal.dark + ",0.97) 0%, rgba(5,6,9,0.985) 62%)";
        var stage = box("pale-promo-stage", overlay);
        var fit = clamp(Math.min(window.innerWidth / 1200, window.innerHeight / 860), 0.7, 2.0);

        var raysA = layer(urls.rays, CX, BODY, 1180, 1180, stage), raysB = layer(urls.rays, CX, BODY, 900, 900, stage);
        var glow = layer(urls.glow, CX, BODY, 820, 820, stage);
        // 法阵平铺在脚下：外层压扁，里面各圈照常平面旋转
        var ground = box("pale-promo-ground", stage);
        place(ground, CX, GROUND, 760, 760);
        transform(ground, "scaleY(0.34)");
        var pool = layer(urls.glow, 380, 380, 900, 900, ground);
        var outer = layer(urls.outer, 380, 380, 690, 690, ground), inner = layer(urls.inner, 380, 380, 690, 690, ground);
        var core = isT3 ? layer(urls.outer, 380, 380, 330, 330, ground) : null;
        var waveA = layer(urls.wave, 380, 380, 760, 760, ground), waveB = layer(urls.wave, 380, 380, 760, 760, ground);
        var pillar = layer(urls.pillar, CX, GROUND - 330, 330, 700, stage, "is-foot");

        var cast = box("pale-promo-cast", stage), halo = "0 0 9px rgba(" + pal.rgb + ",1)", tallest = isT3 ? 290 : 272;
        function dimW(el) { return el.naturalWidth || el.width || 120; }
        function dimH(el) { return el.naturalHeight || el.height || 120; }
        function actorPair(pair) {
            var baseW = dimW(pair[0]), baseH = dimH(pair[0]);
            var mag = Math.min(2.3, tallest / Math.max(baseH, 90));
            for (var i = 0; i < 2; ++i) {
                var el = pair[i], w = Math.round(baseW * mag), h = Math.round(baseH * mag);
                el.style.cssText = "";
                el.className = "pale-promo-portrait";
                place(el, CX, GROUND + 14 - h * 0.5, w, h);
                el.style.opacity = "0";
                if (i === 1) el.style.webkitFilter = el.style.filter = WHITE + " drop-shadow(" + halo + ")";
                cast.appendChild(el);
            }
            return { color: pair[0], white: pair[1] };
        }
        var before = actorPair(oldPair), after = newPair ? actorPair(newPair) : null;
        var veil = layer(urls.pillar, CX, GROUND - 330, 250, 700, stage, "is-foot is-additive");
        var burstRing = layer(urls.wave, CX, BODY, 900, 900, stage, "is-additive");

        var canvas = document.createElement("canvas");
        canvas.className = "pale-promo-canvas is-additive";
        canvas.width = W;
        canvas.height = H;
        stage.appendChild(canvas);
        var ctx = canvas.getContext("2d");

        var header = box("pale-promo-header title-font-big", stage);
        header.style.color = pal.text;
        header.textContent = cfg.headerStart || (cfg.unit + " 的魂火骤然炽亮……");
        var reveal = box("pale-promo-reveal", stage);
        var badge = box("pale-promo-badge title-font-small", reveal);
        badge.style.color = badge.style.borderColor = pal.text;
        badge.textContent = cfg.badge || (isT3 ? "高 阶 觉 醒" : "中 阶 重 铸");
        var title = box("pale-promo-newtitle title-font-very-big", reveal);
        title.textContent = cfg.title || (cfg.unit + " 晋升为【" + cfg.newBg + "】！");
        title.style.textShadow = "0 2px 12px rgba(0,0,0,0.95), 0 0 22px rgba(" + pal.rgb + ",0.75)";
        box("pale-promo-sub description-font-normal", reveal).textContent = cfg.subtitle || (cfg.oldBg + "  →  " + cfg.newBg + "　|　等级 " + cfg.oldLv + " → " + cfg.newLv);
        var hint = box("pale-promo-skip description-font-small", overlay);
        hint.textContent = "点击画面 / 空格 直接揭晓　·　Esc 关闭";
        var flash = box("pale-promo-flash", overlay);
        document.body.appendChild(overlay);

        // ── 粒子 ──
        var i, inflow = [], helix = [], sparks = [], twinkles = [];
        for (i = 0; i < (isT3 ? 54 : 40); ++i) inflow.push({ a: rand(0, 6.28), r: rand(300, 560), off: Math.random(), size: rand(9, 24), spin: rand(0.9, 2.0) });
        for (i = 0; i < 44; ++i) helix.push({ strand: i % 2, off: Math.floor(i / 2) / 22, size: rand(13, 24) });
        for (i = 0; i < (isT3 ? 190 : 140); ++i) sparks.push({ a: rand(0, 6.28), v: rand(130, isT3 ? 620 : 500), life: rand(1.4, 3.4), size: rand(16, 56), star: Math.random() < 0.55, fall: rand(30, 120), tw: rand(5, 13) });
        for (i = 0; i < (isT3 ? 26 : 18); ++i) twinkles.push({ x: rand(-300, 300), y: rand(-330, 120), off: rand(0, 2.6), period: rand(1.5, 2.7), size: rand(18, 44) });
        function sprite(img, x, y, size, alpha) {
            if (!img || alpha <= 0.02 || size < 1) return;
            ctx.globalAlpha = Math.min(1, alpha);
            ctx.drawImage(img, x - size * 0.5, y - size * 0.5, size, size);
        }

        var stats = {
            started: true, finished: false, skipped: false, frames: 0, elapsedMs: 0, swaps: 0, worstFrameMs: 0,
            newReadyAtMs: newPair ? 0 : -1, theme: pal.theme, tier: cfg.tier, family: cfg.family, branchKey: cfg.branch,
            oldW: dimW(oldPair[0]), oldH: dimH(oldPair[0])
        };
        var state = {
            overlay: overlay, rafId: null, keyHandler: null, wallStart: Date.now(), last: Date.now(), stats: stats, token: cfg.token,
            lookCommitted: !(cfg.token > 0 && !newPair), rot: 0, rays: 0, cue: 0, phase: 0, burst: false, titled: false, calling: false, wantReveal: false,
            setNew: function (pair) { if (!after) after = actorPair(pair); }
        };
        this.mPalePromoLastStats = stats;
        this.mPalePromoState = state;

        function sound(key) {
            if (self.mSQHandle === null) return;
            try { SQ.call(self.mSQHandle, "onPalePromoSound", key); } catch (e) {}
        }
        // 第一次点击直接跳到揭晓；揭晓之后再点就关闭
        function advance() {
            var spdAdv = (typeof window.PalePromoTestSpeedMult === "number" && window.PalePromoTestSpeedMult > 1) ? window.PalePromoTestSpeedMult : 1;
            if (state.burst) {
                if ((Date.now() - state.wallStart) * spdAdv > TL.title + 300) self.stopPalePromotionAnim(false, true);
                return;
            }
            self._promoCommitLook(state);
            state.wantReveal = true;
        }
        overlay.addEventListener("mousedown", function (e) {
            e.preventDefault();
            e.stopPropagation();
            advance();
        });
        state.keyHandler = function (e) {
            var code = e.keyCode || e.which;
            if (code !== 27 && code !== 32 && code !== 13) return;
            e.preventDefault();
            e.stopImmediatePropagation();
            if (code === 27) self.stopPalePromotionAnim(false, true);
            else advance();
        };
        window.addEventListener("keydown", state.keyHandler, true);
        setTimeout(function () { overlay.className += " is-visible"; }, 16);

        function pose(who, color, white, sx, sy, dy) {
            who.color.style.opacity = color.toFixed(3);
            who.white.style.opacity = white.toFixed(3);
            var value = "translate(0px," + dy.toFixed(1) + "px) scale(" + sx.toFixed(3) + "," + sy.toFixed(3) + ")";
            transform(who.color, value);
            transform(who.white, value);
        }

        var raf = window.requestAnimationFrame || window.webkitRequestAnimationFrame || function (fn) { return setTimeout(fn, 16); };

        function tick() {
            if (self.mPalePromoState !== state) return;
            var now = Date.now();
            var spd = (typeof window.PalePromoTestSpeedMult === "number" && window.PalePromoTestSpeedMult > 1) ? window.PalePromoTestSpeedMult : 1;
            if (state.wantReveal && !state.burst && after && (now - state.wallStart) * spd < TL.burst - 120) {
                state.wallStart = now - Math.floor((TL.burst - 120) / spd);
                state.cue = CUES.length;
            }
            var t = (now - state.wallStart) * spd, dt = clamp((now - state.last) / 1000, 0.001, 0.05) * spd;
            if (stats.frames > 5) stats.worstFrameMs = Math.max(stats.worstFrameMs, now - state.last);
            state.last = now;
            ++stats.frames;
            // 旧头像真正画出来几帧之后，才让游戏换成新外观
            if (stats.frames >= 3) self._promoCommitLook(state);
            while (state.cue < CUES.length && t >= CUES[state.cue][0]) sound(CUES[state.cue++][1]);

            var open = easeOut(ramp(t, 60, 950)), charge = smooth(ramp(t, TL.white0, TL.white1)), build = ramp(t, TL.morph0, TL.morph1);
            var squeeze = smooth(ramp(t, TL.morph1, TL.burst - 40)), after0 = t - TL.burst, calm = ramp(after0, 0, 1500), live = t >= TL.burst;
            if (!state.calling && t >= TL.morph0) {
                state.calling = true;
                header.textContent = cfg.headerMorph || ("法阵正在重铸形骸——" + cfg.unit + " 要蜕变了！");
            }
            if (live && !state.burst) {
                state.burst = true;
                sound(isT3 ? "reveal_t3" : "reveal_t2");
                header.className += " is-hidden";
                hint.textContent = "点击画面 / Esc 关闭";
            }
            if (!state.titled && t >= TL.title) {
                state.titled = true;
                reveal.className += " is-shown";
            }

            // 法阵与光
            var beat = live ? 0 : Math.pow(0.5 + 0.5 * Math.cos(morphPhase(t) * Math.PI * 2), 3) * (build > 0 ? 1 : 0);
            state.rot += dt * (live ? 26 + 240 * (1 - calm) : 34 + 60 * charge + 260 * build * build + 220 * squeeze);
            state.rays += dt * (live ? 9 + 50 * (1 - calm) : 8 + 34 * build);
            var ring = (0.5 + 0.5 * open) * (live ? 1 + 0.10 * Math.sin(ramp(after0, 0, 420) * Math.PI) : 1 - 0.10 * squeeze), lit = open * (0.80 + 0.20 * Math.max(charge, beat));
            transform(outer, "rotate(" + state.rot.toFixed(2) + "deg) scale(" + ring.toFixed(3) + ")");
            transform(inner, "rotate(" + (-state.rot * 1.35).toFixed(2) + "deg) scale(" + (ring * 0.99).toFixed(3) + ")");
            outer.style.opacity = lit.toFixed(3);
            inner.style.opacity = lit.toFixed(3);
            if (core) {
                transform(core, "rotate(" + (state.rot * 1.9).toFixed(2) + "deg) scale(" + ring.toFixed(3) + ")");
                core.style.opacity = (lit * 0.85).toFixed(3);
            }
            pool.style.opacity = (open * (live ? 0.62 : 0.30 + 0.25 * charge + 0.25 * build)).toFixed(3);

            var rayA = live ? 0.50 + 0.50 * (1 - calm) : 0.10 * charge + 0.42 * build + 0.20 * squeeze;
            var rayS = live ? 0.95 + 0.22 * easeOut(ramp(after0, 0, 700)) : (0.62 + 0.30 * build) * (1 - 0.30 * squeeze);
            raysA.style.opacity = (rayA * (live ? 0.85 : 0.9)).toFixed(3);
            raysB.style.opacity = (rayA * 0.7).toFixed(3);
            transform(raysA, "rotate(" + state.rays.toFixed(2) + "deg) scale(" + rayS.toFixed(3) + ")");
            transform(raysB, "rotate(" + (-state.rays * 1.4 + 20).toFixed(2) + "deg) scale(" + (rayS * 1.05).toFixed(3) + ")");
            glow.style.opacity = (live ? 0.58 + 0.30 * (1 - calm) : 0.18 * open + 0.30 * charge + 0.22 * build + 0.12 * beat).toFixed(3);
            transform(glow, "scale(" + (live ? 1.12 - 0.12 * calm : 0.72 + 0.22 * charge + 0.10 * beat - 0.24 * squeeze).toFixed(3) + ")");

            var beam = live ? 0.95 * Math.pow(1 - ramp(after0, 0, 1300), 1.4) + 0.16 : 0.22 * open + 0.26 * charge + 0.34 * build + 0.18 * squeeze;
            var beamX = live ? 1.9 - 0.8 * easeOut(ramp(after0, 0, 900)) : (0.45 + 0.55 * open + 0.22 * build + 0.10 * beat) * (1 - 0.72 * squeeze);
            pillar.style.opacity = beam.toFixed(3);
            transform(pillar, "scale(" + beamX.toFixed(3) + "," + (0.35 + 0.65 * open).toFixed(3) + ")");
            veil.style.opacity = (live ? 0.55 * Math.pow(1 - ramp(after0, 0, 900), 2) : (0.10 * charge + 0.20 * build + 0.30 * squeeze)).toFixed(3);
            transform(veil, "scale(" + beamX.toFixed(3) + "," + open.toFixed(3) + ")");

            // 角色：本色 → 白影 → 新旧白影一缩一放地交替 → 白影褪去，露出新形态
            if (live) {
                var who = after || before, pop = 0.62 + 0.38 * easeBack(ramp(after0, -60, 520)), bob = Math.sin(Math.max(0, after0 - 520) * 0.0022) * 3;
                if (after) pose(before, 0, 0, 1, 1, 0);
                pose(who, 1, 1 - smooth(ramp(after0, 240, 1150)), pop, pop, bob);
            } else {
                var rise = -5 * smooth(ramp(t, 300, TL.white1)), h = morphPhase(t), mix = after ? smooth(0.5 - 0.5 * Math.cos(h * Math.PI)) : 0;
                if (Math.floor(h + 0.5) !== state.phase) {
                    state.phase = Math.floor(h + 0.5);
                    ++stats.swaps;
                }
                var wob = 0.05 * Math.sin(h * Math.PI * 2) * build, full = 1 + 0.07 * build + 0.05 * squeeze;
                var so = (0.36 + 0.64 * (1 - mix)) * full, sn = (0.36 + 0.64 * mix) * full, intro = 0.90 + 0.10 * easeBack(ramp(t, 60, 620));
                pose(before, ramp(t, 40, 320) * (charge < 1 ? 1 : 0), charge * clamp((1 - mix) * 3.2, 0, 1), so * intro * (1 + wob), so * intro * (1 - wob), rise);
                if (after) pose(after, 0, charge * clamp(mix * 3.2, 0, 1), sn * (1 - wob), sn * (1 + wob), rise);
            }

            // 冲击环、白光与震屏
            var w1 = ramp(after0, 0, 900), w2 = ramp(after0, 160, 1250), w3 = ramp(after0, 0, 620);
            waveA.style.opacity = (live ? 1 - w1 : 0).toFixed(3);
            transform(waveA, "scale(" + (0.25 + 2.0 * easeOut(w1)).toFixed(3) + ")");
            waveB.style.opacity = (live && after0 > 160 ? 0.8 * (1 - w2) : 0).toFixed(3);
            transform(waveB, "scale(" + (0.20 + 1.6 * easeOut(w2)).toFixed(3) + ")");
            burstRing.style.opacity = (live ? 0.75 * Math.pow(1 - w3, 1.5) : 0).toFixed(3);
            transform(burstRing, "scale(" + (0.15 + 1.15 * easeOut(w3)).toFixed(3) + ")");
            flash.style.opacity = (live ? Math.pow(1 - ramp(after0, 60, 820), 2.2) : 0.9 * Math.pow(ramp(t, TL.burst - 110, TL.burst), 2)).toFixed(3);
            var quake = live ? 9 * Math.pow(1 - ramp(after0, 0, 420), 2) : 1.6 * squeeze;
            transform(stage, "scale(" + fit.toFixed(3) + ") translate(" + rand(-quake, quake).toFixed(1) + "px," + rand(-quake, quake).toFixed(1) + "px)");

            // 粒子
            var sec = t / 1000, k, q, x, y;
            ctx.globalAlpha = 1;
            ctx.clearRect(0, 0, W, H);
            if (!live) {
                var hx = open * (0.35 + 0.65 * charge) * (1 - 0.6 * squeeze);
                for (k = 0; k < helix.length; ++k) {
                    q = helix[k];
                    var climb = (q.off + sec * (0.16 + 0.10 * build)) % 1, ang = climb * 9.4 + q.strand * Math.PI + state.rot * 0.022, near = Math.sin(ang);
                    x = CX + Math.cos(ang) * (190 - 90 * climb) * (1 - 0.45 * squeeze);
                    y = GROUND - climb * 430 + near * 26 * (1 - climb);
                    sprite(art.mote, x, y, q.size * (0.75 + 0.35 * near), hx * Math.sin(climb * Math.PI) * (0.62 + 0.38 * near));
                }
                for (k = 0; k < inflow.length; ++k) {
                    q = inflow[k];
                    var go = (q.off + sec * (0.30 + 0.45 * build + 0.5 * squeeze)) % 1, pull = 1 - go * go, turn = q.a + q.spin * go * 1.6;
                    x = CX + Math.cos(turn) * q.r * pull;
                    y = BODY + Math.sin(turn) * q.r * 0.72 * pull;
                    sprite(k % 4 === 0 ? art.star : art.mote, x, y, q.size * (0.5 + 0.8 * pull) * (k % 4 === 0 ? 1.7 : 1), charge * Math.sin(go * Math.PI) * (0.35 + 0.6 * build));
                }
            } else {
                var s = after0 / 1000;
                for (k = 0; k < sparks.length; ++k) {
                    q = sparks[k];
                    var age = s / q.life;
                    if (age >= 1) continue;
                    var reach = q.v * (1 - Math.exp(-s * 2.1)) * 0.78;
                    x = CX + Math.cos(q.a) * reach;
                    y = BODY + Math.sin(q.a) * reach * 0.86 + q.fall * s * s * 0.5;
                    sprite(q.star ? art.star : art.mote, x, y, q.size * (q.star ? 1.5 : 0.8) * (1 - 0.6 * age), (1 - age) * (0.60 + 0.40 * Math.sin(s * q.tw + k)));
                }
                for (k = 0; k < twinkles.length; ++k) {
                    q = twinkles[k];
                    var life = (s - 0.5 - q.off * 0.4) / q.period;
                    if (life < 0) continue;
                    var beatT = Math.sin((life % 1) * Math.PI), jump = Math.floor(life) * 97;
                    x = CX + ((q.x + 300 + jump) % 600) - 300;
                    y = BODY + ((q.y + 330 + jump * 1.7) % 450) - 330 - (life % 1) * 26;
                    sprite(art.star, x, y, q.size * (0.5 + 0.9 * beatT), beatT * beatT * 0.85);
                }
            }

            if (t >= TL.end) {
                self.stopPalePromotionAnim(false, false);
                return;
            }
            state.rafId = raf(tick);
        }
        state.rafId = raf(tick);
    };
}());
