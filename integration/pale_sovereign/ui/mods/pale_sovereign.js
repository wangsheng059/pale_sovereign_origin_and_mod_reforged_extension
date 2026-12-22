(function () {
    var paleBanner = "banner_90";
    var showCompanyPanel = NewCampaignMenuModule.prototype.showCompanyCrisisSelectionPanel;
    NewCampaignMenuModule.prototype.showCompanyCrisisSelectionPanel = function () {
        var scenario = this.mScenarios && this.mScenarios[this.mSelectedScenario];
        var paleOrigin = scenario && scenario.ID === "scenario.pale_sovereign";
        if (paleOrigin && !this.mPalePreviousBanners) {
            this.mPalePreviousBanners = this.mBanners;
            this.mPalePreviousBannerIndex = this.mCurrentBannerIndex;
            this.mBanners = [paleBanner].concat(this.mBanners);
            this.mCurrentBannerIndex = 0;
        } else if (!paleOrigin && this.mPalePreviousBanners) {
            this.mBanners = this.mPalePreviousBanners;
            this.mCurrentBannerIndex = this.mPalePreviousBannerIndex;
            this.mPalePreviousBanners = null;
        }
        if (this.mBanners && this.mBanners.length && this.mBanners[this.mCurrentBannerIndex]) {
            this.mBannerImage.attr("src", Path.GFX + "ui/banners/" + this.mBanners[this.mCurrentBannerIndex] + ".png");
        }
        showCompanyPanel.call(this);
    };

    var createLoadingScreen = LoadingScreen.prototype.createDIV;
    LoadingScreen.prototype.createDIV = function (parent) {
        createLoadingScreen.call(this, parent);
        this.mPaleDefaultLoadingTitle = this.mTipOfTheDayLabel.siblings(".title").text();
    };

    var showLoadingScreen = LoadingScreen.prototype.show;
    LoadingScreen.prototype.show = function (data) {
        showLoadingScreen.call(this, data);
        if (this.mTipOfTheDayLabel !== null) {
            this.mTipOfTheDayLabel.siblings(".title").text(
                data && data.PaleSovereignTitle ? data.PaleSovereignTitle : this.mPaleDefaultLoadingTitle
            );
        }
    };

    var createOptionsBar = WorldScreenTopbarOptionsModule.prototype.createDIV;
    WorldScreenTopbarOptionsModule.prototype.createDIV = function (parent) {
        createOptionsBar.call(this, parent);
        var optionsBar = this;
        this.mPaleCampButton = this.mContainer.createTextButton("亡者营地", function () {
            if (optionsBar.mSQHandle !== null) {
                SQ.call(optionsBar.mSQHandle, "onPaleCampButtonPressed");
            }
        }, "pale-camp-button display-none", 1);
    };

    var destroyOptionsBar = WorldScreenTopbarOptionsModule.prototype.destroyDIV;
    WorldScreenTopbarOptionsModule.prototype.destroyDIV = function () {
        destroyOptionsBar.call(this);
        this.mPaleCampButton = null;
    };

    var updateOptionsBar = WorldScreenTopbarOptionsModule.prototype.onAssetsInformation;
    WorldScreenTopbarOptionsModule.prototype.onAssetsInformation = function (source, data) {
        updateOptionsBar.call(this, source, data);
        if (this.mPaleCampButton && data && data.current) {
            this.mPaleCampButton.toggleClass("display-none", !data.current.PaleCampVisible);
        }
    };

    var champion = [
        "perk.bgp_necro_possess", "perk.bgp_necro_flesh_reforge",
        "perk.bgp_necro_mind_meld", "perk.bgp_necro_infusion", "perk.bgp_necro_undying_champion"
    ];
    var scourge = [
        "perk.bgp_necro_flesh_of_iron", "perk.bgp_necro_regeneration", "perk.bgp_necro_blood_sucking",
        "perk.bgp_necro_fly_swarm", "perk.bgp_necro_curse_of_ages", "perk.bgp_corpse_explosion"
    ];

    var original = CharacterScreenPerksModule.prototype.createPerkUnlockDialogContent;
    CharacterScreenPerksModule.prototype.createPerkUnlockDialogContent = function (perk) {
        var content = original.call(this, perk);
        var brother = this.mDataSource.getSelectedBrother();
        if (brother == null || brother.PaleOath !== 0) {
            return content;
        }
        var warning = null;
        if (champion.indexOf(perk.ID) !== -1) {
            warning = "“枯骨重铸王冠，万魂归于一躯。”\n\n确认立下亡灵勇士誓约，开放缚魂锁链注魂、魂玉铭刻、灵阶突破、常驻亡灵升阶与候补管理；名册上限 24 人、每场最多部署 9 人，常驻亡灵数量只受名册限制。亡灵天灾独有特技永久锁定（亡灵法术精通与亡灵法术大师仍可学习），洗点后仍遵守誓约。";
        } else if (scourge.indexOf(perk.ID) !== -1) {
            warning = "“生者皆为柴薪，万物终归死寂。”\n\n确认立下亡灵天灾誓约，开放尸弹、锁魂复生、魂玉统领与炼化换玉；名册上限 24 人、每场最多部署 13 人（完成「禁忌的初窥」后 14 人，飞升后 16 人），常驻亡灵数量只受名册限制（不可升阶）。亡灵勇士独有特技永久锁定（亡灵法术精通与亡灵法术大师仍可学习），洗点后仍遵守誓约。";
        }
        if (warning !== null) {
            content.find(".right-column").append(
                $('<div class="description description-font-small font-color-title"/>').css({ "margin-top": "0.7em", "white-space": "pre-line" }).text(warning)
            );
        }
        return content;
    };

    // -------------------------------------------------------------------------
    // Plan-A Permanent Undead Promotion Animation
    // Coherent GT Chrome 45 / Renoir native: pre-baked glowing dual-ring magic
    // circle PNGs & portraits animated via GPU DOM transforms + pure source-over
    // canvas primitives (zero canvas gradients, zero offscreen canvas draws).
    // -------------------------------------------------------------------------
    var PROMO_DURATION_MS = 7000;
    var PROMO_STAGE_W = 760;
    var PROMO_STAGE_H = 620;
    var PROMO_THEMES = ["gold", "green", "cyan", "violet"];

    function promoThemeUrls(theme) {
        var base = Path.GFX + "ui/events/pale_promo_";
        return {
            outer: base + "outer_" + theme + ".png",
            inner: base + "inner_" + theme + ".png",
            glow: base + "glow_" + theme + ".png"
        };
    }

    function promoPalette(family, branchKey, tier) {
        if (family === "ghost") {
            if (branchKey === "soul_reaver" || branchKey === "nether_reaper") {
                return { theme: "violet", primary: "#b86eff", rgb: "196,122,255", core: "#f8eaff", ring: "#c47aff", badge: "#d3a6ff" };
            }
            if (branchKey === "mourning_banshee") {
                return { theme: "cyan", primary: "#bce2ff", rgb: "188,226,255", core: "#ffffff", ring: "#d8efff", badge: "#e2f3ff" };
            }
            if (branchKey === "void_walker") {
                return { theme: "cyan", primary: "#70e6dc", rgb: "112,230,220", core: "#fff7d6", ring: "#9cf2fa", badge: "#a8f4fa" };
            }
            if (branchKey === "spectral_knight") {
                return { theme: "cyan", primary: "#7be8ff", rgb: "123,232,255", core: "#f0fdff", ring: "#96f0ff", badge: "#b4f5ff" };
            }
            return { theme: "cyan", primary: "#5ce2ee", rgb: "98,232,242", core: "#ecffff", ring: "#86f0fa", badge: "#9cf2fa" };
        }
        if (family === "zombie") {
            return { theme: "green", primary: "#6cd478", rgb: "112,224,124", core: "#e6ffe2", ring: "#8be684", badge: "#9ee898" };
        }
        if (family === "ranged") {
            return { theme: "cyan", primary: "#58d4ca", rgb: "98,232,242", core: "#ecffff", ring: "#84e8dc", badge: "#9eece2" };
        }
        // skeleton melee default
        return {
            theme: "gold",
            primary: tier >= 3 ? "#f0c96e" : "#dfc07c",
            rgb: tier >= 3 ? "240,201,110" : "223,192,124",
            core: "#fff8de",
            ring: "#f0c66c",
            badge: "#f2d896"
        };
    }

    function promoSetTransform(el, val) {
        if (!el) return;
        el.style.webkitTransform = val;
        el.style.transform = val;
    }

    function promoLoadImage(url, timeoutMs, cb) {
        if (!url) {
            cb(null);
            return;
        }
        var img = new Image();
        var settled = false;
        var timer = setTimeout(function () {
            if (settled) return;
            settled = true;
            cb(null);
        }, timeoutMs || 1500);
        img.onload = function () {
            if (settled) return;
            settled = true;
            clearTimeout(timer);
            cb(img);
        };
        img.onerror = function () {
            if (settled) return;
            settled = true;
            clearTimeout(timer);
            cb(null);
        };
        img.src = url;
    }

    function promoCreateParticles(count, cx, cy, isTier3) {
        var list = [];
        for (var i = 0; i < count; ++i) {
            var angle = (Math.PI * 2 * i) / count + (Math.random() - 0.5) * 0.45;
            var dist = 132 + Math.random() * (isTier3 ? 180 : 142);
            list.push({
                angle: angle,
                startDist: dist,
                spin: (Math.random() < 0.5 ? 1 : -1) * (0.95 + Math.random() * 1.45),
                size: 2.2 + Math.random() * (isTier3 ? 4.4 : 3.4),
                phase: Math.random(),
                burstAngle: angle + (Math.random() - 0.5) * 0.55,
                burstSpeed: 128 + Math.random() * (isTier3 ? 255 : 198),
                driftX: (Math.random() - 0.5) * 28,
                driftY: -(26 + Math.random() * 60),
                bright: Math.random() > 0.40
            });
        }
        return list;
    }

    WorldEventScreen.prototype._ensurePromoPinBox = function () {
        if (this.mPalePromoPinBox && this.mPalePromoPinBox.parentNode) {
            return this.mPalePromoPinBox;
        }
        var box = document.createElement("div");
        box.className = "pale-promo-pinbox";
        box.style.cssText = "position:fixed;left:0;top:0;width:2px;height:2px;opacity:0.01;pointer-events:none;overflow:hidden;z-index:-1;";
        document.body.appendChild(box);
        this.mPalePromoPinBox = box;
        return box;
    };

    WorldEventScreen.prototype.palePromoPreload = function (_oldPath) {
        var self = this;
        if (!this.mPalePromoAssets) {
            this.mPalePromoAssets = {};
        }
        // Preload all 4 pre-baked necromantic circle themes once per session.
        for (var i = 0; i < PROMO_THEMES.length; ++i) {
            (function (themeName) {
                if (self.mPalePromoAssets[themeName]) return;
                var urls = promoThemeUrls(themeName);
                var bucket = { outer: null, inner: null, glow: null };
                self.mPalePromoAssets[themeName] = bucket;
                promoLoadImage(urls.outer, 2000, function (im) { if (im) bucket.outer = im; });
                promoLoadImage(urls.inner, 2000, function (im) { if (im) bucket.inner = im; });
                promoLoadImage(urls.glow, 2000, function (im) { if (im) bucket.glow = im; });
            }(PROMO_THEMES[i]));
        }
        if (!_oldPath) return;
        // Pin the pre-promotion procedural <img> inside the viewport so Coherent GT Renoir retains its decoded texture.
        var pinBox = this._ensurePromoPinBox();
        var oldUrl = Path.PROCEDURAL + _oldPath;
        var pinImg = document.createElement("img");
        pinImg.style.cssText = "display:block;width:2px;height:2px;";
        var settled = false;
        var timer = setTimeout(function () {
            if (settled) return;
            settled = true;
            if (pinImg.parentNode === pinBox) pinBox.removeChild(pinImg);
        }, 1800);
        pinImg.onload = function () {
            if (settled) return;
            settled = true;
            clearTimeout(timer);
            if (!pinImg.naturalWidth || !pinImg.naturalHeight) {
                if (pinImg.parentNode === pinBox) pinBox.removeChild(pinImg);
                return;
            }
            var children = pinBox.childNodes;
            for (var c = children.length - 1; c >= 0; --c) {
                if (children[c] !== pinImg) {
                    pinBox.removeChild(children[c]);
                }
            }
            self.mPalePromoCache = {
                path: _oldPath,
                url: oldUrl,
                img: pinImg,
                w: pinImg.naturalWidth,
                h: pinImg.naturalHeight
            };
        };
        pinImg.onerror = function () {
            if (settled) return;
            settled = true;
            clearTimeout(timer);
            if (pinImg.parentNode === pinBox) pinBox.removeChild(pinImg);
        };
        pinBox.appendChild(pinImg);
        pinImg.src = oldUrl;
    };

    WorldEventScreen.prototype.stopPalePromotionAnim = function (_immediate, _skipped) {
        var state = this.mPalePromoState;
        if (!state) return;
        if (!state.lookCommitted && state.token > 0 && this.mSQHandle !== null) {
            state.lookCommitted = true;
            try {
                SQ.call(this.mSQHandle, "onPalePromoCommitLook", state.token);
            } catch (e) {}
        }
        this.mPalePromoState = null;

        if (state.rafId !== null) {
            (window.cancelAnimationFrame || window.webkitCancelAnimationFrame || clearTimeout)(state.rafId);
            state.rafId = null;
        }
        if (state.keyHandler) {
            window.removeEventListener("keydown", state.keyHandler, true);
            state.keyHandler = null;
        }
        if (state.stats) {
            state.stats.finished = true;
            state.stats.skipped = !!_skipped;
            state.stats.elapsedMs = Math.round(Date.now() - state.wallStart);
            this.mPalePromoLastStats = state.stats;
        }
        var ov = state.overlay;
        if (ov) {
            if (_immediate) {
                ov.remove();
            } else {
                ov.addClass(_skipped ? "is-closing" : "is-finishing");
                setTimeout(function () {
                    ov.remove();
                }, _skipped ? 200 : 500);
            }
        }
    };

    WorldEventScreen.prototype.palePromoSupplyNewPath = function (_msg) {
        var self = this;
        var parts = (_msg || "").split("|");
        var tok = parseInt(parts[0], 10) || 0;
        var newPath = parts[1] || "";
        var state = this.mPalePromoState;
        if (!state || state.token !== tok || !newPath) return;
        var newUrl = Path.PROCEDURAL + newPath;
        promoLoadImage(newUrl, 1600, function (im) {
            if (self.mPalePromoState !== state || !im || !im.naturalWidth || !im.naturalHeight) return;
            var newMag = Math.min(state.oldMag, 234 / Math.max(im.naturalHeight, 100));
            var dw = Math.round(im.naturalWidth * newMag);
            var dh = Math.round(im.naturalHeight * newMag);
            im.className = "pale-promo-portrait";
            im.style.width = dw + "px";
            im.style.height = dh + "px";
            im.style.left = Math.round(state.cx - dw * 0.5) + "px";
            im.style.top = Math.round(state.anchorY - dh) + "px";
            im.style.opacity = "0";
            $(state.oldPortEl).after(im);
            state.newPortEl = im;
            state.newReady = true;
            state.stats.newW = im.naturalWidth;
            state.stats.newH = im.naturalHeight;
            state.stats.newReadyAtMs = Math.round(Date.now() - state.wallStart);
        });
    };

    WorldEventScreen.prototype.palePlayPromotionAnim = function (_payload) {
        var self = this;
        var parts = (_payload || "").split("|");
        if (parts.length < 8) return;

        var cfg = {
            oldPath: parts[0] || "",
            newPath: parts[1] || "",
            unitName: parts[2] || "常驻亡灵",
            oldBg: parts[3] || "",
            newBg: parts[4] || "",
            family: parts[5] || "skeleton",
            branchKey: parts[6] || "",
            tier: parseInt(parts[7], 10) || 2,
            oldLv: parseInt(parts[8], 10) || 7,
            newLv: parseInt(parts[9], 10) || 1,
            token: parseInt(parts[10], 10) || 0
        };

        this.stopPalePromotionAnim(true, false);

        var runToken = (this.mPalePromoToken || 0) + 1;
        this.mPalePromoToken = runToken;

        var pal = promoPalette(cfg.family, cfg.branchKey, cfg.tier);
        var urls = promoThemeUrls(pal.theme);
        if (!this.mPalePromoAssets) this.mPalePromoAssets = {};
        if (!this.mPalePromoAssets[pal.theme]) {
            this.mPalePromoAssets[pal.theme] = { outer: null, inner: null, glow: null };
        }
        var bucket = this.mPalePromoAssets[pal.theme];

        var oldMeta = null;
        if (this.mPalePromoCache && this.mPalePromoCache.path === cfg.oldPath
            && this.mPalePromoCache.img && this.mPalePromoCache.img.complete
            && this.mPalePromoCache.img.naturalWidth > 0) {
            var c = this.mPalePromoCache;
            this.mPalePromoCache = null;
            oldMeta = { url: c.url, img: c.img, w: c.w, h: c.h };
        }
        var newMeta = null;
        var outerImg = bucket.outer;
        var innerImg = bucket.inner;
        var glowImg = bucket.glow;
        var pending = cfg.newPath ? 5 : 4;

        function onPartLoaded() {
            if (--pending > 0) return;
            if (self.mPalePromoToken !== runToken) return;
            self._startPalePromotionStage(cfg, pal, urls, oldMeta, newMeta, outerImg, innerImg, glowImg);
        }

        if (oldMeta) {
            onPartLoaded();
        } else {
            var oldUrl = cfg.oldPath ? (Path.PROCEDURAL + cfg.oldPath) : "";
            promoLoadImage(oldUrl, 1400, function (im) {
                if (im && im.naturalWidth && im.naturalHeight) {
                    oldMeta = { url: oldUrl, img: im, w: im.naturalWidth, h: im.naturalHeight };
                }
                onPartLoaded();
            });
        }

        if (cfg.newPath) {
            var newUrl = Path.PROCEDURAL + cfg.newPath;
            promoLoadImage(newUrl, 1600, function (im) {
                if (im && im.naturalWidth && im.naturalHeight) {
                    newMeta = { url: newUrl, img: im, w: im.naturalWidth, h: im.naturalHeight };
                }
                onPartLoaded();
            });
        }

        if (outerImg) {
            onPartLoaded();
        } else {
            promoLoadImage(urls.outer, 1600, function (im) {
                if (im) { outerImg = im; bucket.outer = im; }
                onPartLoaded();
            });
        }

        if (innerImg) {
            onPartLoaded();
        } else {
            promoLoadImage(urls.inner, 1600, function (im) {
                if (im) { innerImg = im; bucket.inner = im; }
                onPartLoaded();
            });
        }

        if (glowImg) {
            onPartLoaded();
        } else {
            promoLoadImage(urls.glow, 1600, function (im) {
                if (im) { glowImg = im; bucket.glow = im; }
                onPartLoaded();
            });
        }
    };

    WorldEventScreen.prototype._startPalePromotionStage = function (cfg, pal, urls, oldMeta, newMeta, outerImg, innerImg, glowImg) {
        var self = this;
        if (!oldMeta || !oldMeta.img) {
            if (cfg.token > 0 && this.mSQHandle !== null) {
                try { SQ.call(this.mSQHandle, "onPalePromoCommitLook", cfg.token); } catch (e) {}
            }
            return;
        }

        var isT3 = cfg.tier >= 3;
        var cx = PROMO_STAGE_W * 0.5;
        var cy = 286;
        var anchorY = 392;

        // Compact uniform magnification derived from the pre-promotion portrait height.
        var baseMag = isT3 ? 1.42 : 1.52;
        var oldMag = Math.min(baseMag, 212 / Math.max(oldMeta.h, 100));
        var ringBaseSize = isT3 ? 504 : 456;
        var coreBaseSize = 286;

        var overlay = $('<div class="pale-promo-overlay"/>');
        var stage = $('<div class="pale-promo-stage"/>');

        // 1. Background radial soul-fire aura (DOM <img>, zero canvas gradients)
        var glowEl = document.createElement("img");
        glowEl.className = "pale-promo-glow";
        glowEl.src = urls.glow;
        glowEl.style.opacity = "0";
        stage.append(glowEl);

        // 2. Outer rune ring (rotates clockwise)
        var outerEl = document.createElement("img");
        outerEl.className = "pale-promo-ring pale-promo-ring-outer";
        outerEl.src = urls.outer;
        outerEl.style.width = ringBaseSize + "px";
        outerEl.style.height = ringBaseSize + "px";
        outerEl.style.marginLeft = (-ringBaseSize * 0.5) + "px";
        outerEl.style.marginTop = (-ringBaseSize * 0.5) + "px";
        outerEl.style.opacity = "0";
        stage.append(outerEl);

        // 3. Inner octagram & skull ring (rotates counter-clockwise)
        var innerEl = document.createElement("img");
        innerEl.className = "pale-promo-ring pale-promo-ring-inner";
        innerEl.src = urls.inner;
        innerEl.style.width = ringBaseSize + "px";
        innerEl.style.height = ringBaseSize + "px";
        innerEl.style.marginLeft = (-ringBaseSize * 0.5) + "px";
        innerEl.style.marginTop = (-ringBaseSize * 0.5) + "px";
        innerEl.style.opacity = "0";
        stage.append(innerEl);

        // 4. Optional T3 sacred third inner ring (rotates clockwise fast)
        var coreEl = null;
        if (isT3) {
            coreEl = document.createElement("img");
            coreEl.className = "pale-promo-ring pale-promo-ring-core";
            coreEl.src = urls.outer;
            coreEl.style.width = coreBaseSize + "px";
            coreEl.style.height = coreBaseSize + "px";
            coreEl.style.marginLeft = (-coreBaseSize * 0.5) + "px";
            coreEl.style.marginTop = (-coreBaseSize * 0.5) + "px";
            coreEl.style.opacity = "0";
            stage.append(coreEl);
        }

        // 5. Portraits: reuse the exact pre-decoded <img> DOM nodes without reassigning .src.
        function stylePortraitImg(el, w, h, mag, initOpacity) {
            el.className = "pale-promo-portrait";
            var dw = Math.round(w * mag);
            var dh = Math.round(h * mag);
            el.style.width = dw + "px";
            el.style.height = dh + "px";
            el.style.left = Math.round(cx - dw * 0.5) + "px";
            el.style.top = Math.round(anchorY - dh) + "px";
            el.style.opacity = String(initOpacity);
            return el;
        }
        var oldPortEl = stylePortraitImg(oldMeta.img, oldMeta.w, oldMeta.h, oldMag, 1);
        stage.append(oldPortEl);
        var newPortEl = null;
        if (newMeta && newMeta.img) {
            var newMag = Math.min(oldMag, 234 / Math.max(newMeta.h, 100));
            newPortEl = stylePortraitImg(newMeta.img, newMeta.w, newMeta.h, newMag, 0);
            stage.append(newPortEl);
        }

        // 6. Pure source-over canvas for spiraling soul-fire particles, arcane arcs & shockwaves
        var canvas = document.createElement("canvas");
        canvas.className = "pale-promo-canvas";
        canvas.width = PROMO_STAGE_W;
        canvas.height = PROMO_STAGE_H;
        stage.append(canvas);

        // 7. Climax radial flash bloom (DOM <img>, zero canvas gradients)
        var flashEl = document.createElement("img");
        flashEl.className = "pale-promo-flash";
        flashEl.src = urls.glow;
        flashEl.style.opacity = "0";
        stage.append(flashEl);

        var header = $('<div class="pale-promo-header title-font-big"/>').text(cfg.unitName + "  ·  " + cfg.oldBg);
        stage.append(header);

        var reveal = $('<div class="pale-promo-reveal"/>');
        var badge = $('<div class="pale-promo-badge title-font-small"/>').css({
            borderColor: pal.badge,
            color: pal.badge
        }).text(isT3 ? "高 阶 觉 醒" : "中 阶 重 铸");
        var newTitle = $('<div class="pale-promo-newtitle title-font-very-big"/>').text(cfg.unitName + " · 【" + cfg.newBg + "】");
        var subLine = $('<div class="pale-promo-sub description-font-normal"/>').text(
            cfg.oldBg + "  →  " + cfg.newBg + "　|　等级 " + cfg.oldLv + " → " + cfg.newLv
        );
        reveal.append(badge).append(newTitle).append(subLine);
        stage.append(reveal);

        var skipHint = $('<div class="pale-promo-skip description-font-small"/>').text("点击画面 / 按 Esc 或 空格 跳过");
        overlay.append(stage).append(skipHint);
        $("body").append(overlay);

        setTimeout(function () {
            overlay.addClass("is-visible");
        }, 16);

        var particles = promoCreateParticles(isT3 ? 68 : 42, cx, cy, isT3);
        var ctx = canvas.getContext("2d");
        var raf = window.requestAnimationFrame || window.webkitRequestAnimationFrame || function (fn) { return setTimeout(fn, 16); };

        var stats = {
            started: true,
            finished: false,
            skipped: false,
            frames: 0,
            elapsedMs: 0,
            oldW: oldMeta.w,
            oldH: oldMeta.h,
            newW: newMeta ? newMeta.w : 0,
            newH: newMeta ? newMeta.h : 0,
            newReadyAtMs: newMeta ? 0 : -1,
            flickerSwaps: 0,
            flickerSfxCount: 0,
            sigilLoaded: !!(outerImg && innerImg),
            outerLoaded: !!outerImg,
            innerLoaded: !!innerImg,
            glowLoaded: !!glowImg,
            sigilW: outerImg ? outerImg.naturalWidth : 0,
            sigilH: outerImg ? outerImg.naturalHeight : 0,
            theme: pal.theme,
            tier: cfg.tier,
            family: cfg.family,
            branchKey: cfg.branchKey
        };
        this.mPalePromoLastStats = stats;

        var state = {
            overlay: overlay,
            rafId: null,
            keyHandler: null,
            wallStart: Date.now(),
            stats: stats,
            token: cfg.token,
            lookCommitted: !(cfg.token > 0 && !newMeta),
            cx: cx,
            anchorY: anchorY,
            oldMag: oldMag,
            oldPortEl: oldPortEl,
            newPortEl: newPortEl,
            newReady: !!newPortEl,
            lastShowNew: false,
            flickerPulse: 0,
            lastFlickerSfxAt: -999,
            chargeCueSent: false,
            burstCueSent: false,
            revealShown: false,
            rotDeg: 0,
            lastNow: Date.now()
        };
        this.mPalePromoState = state;

        function doSkip() {
            self.stopPalePromotionAnim(false, true);
        }

        overlay.on("mousedown", function (e) {
            e.preventDefault();
            e.stopPropagation();
            doSkip();
        });

        state.keyHandler = function (e) {
            var code = e.keyCode || e.which;
            if (code === 27 || code === 32 || code === 13) {
                e.preventDefault();
                e.stopImmediatePropagation();
                doSkip();
            }
        };
        window.addEventListener("keydown", state.keyHandler, true);

        function tick() {
            if (self.mPalePromoState !== state) return;
            var now = Date.now();
            var dt = Math.min(0.05, Math.max(0.001, (now - state.lastNow) / 1000));
            state.lastNow = now;
            var t = now - state.wallStart;
            stats.frames++;

            // 2-phase look commit: trigger C++ applyUndeadLook only after 3 painted Tier-1 frames.
            if (!state.lookCommitted && stats.frames >= 3) {
                state.lookCommitted = true;
                if (cfg.token > 0 && self.mSQHandle !== null) {
                    SQ.call(self.mSQHandle, "onPalePromoCommitLook", cfg.token);
                }
            }

            // Synchronized Squirrel SFX cues (7000ms ritual cadence)
            if (!state.chargeCueSent && t >= 1150) {
                state.chargeCueSent = true;
                if (self.mSQHandle !== null) {
                    SQ.call(self.mSQHandle, "onPalePromoSound", cfg.family === "ghost" ? "charge_ghost" : "charge");
                }
            }
            if (!state.burstCueSent && t >= 3800) {
                state.burstCueSent = true;
                if (self.mSQHandle !== null) {
                    SQ.call(self.mSQHandle, "onPalePromoSound", isT3 ? "burst_t3" : "burst_t2");
                }
                header.addClass("is-hidden");
            }
            if (!state.revealShown && t >= 4080) {
                state.revealShown = true;
                reveal.addClass("is-shown");
            }

            // Rotation speed curve (deg/s): calm intro -> rapid ritual charge -> climax -> calm settle -> gentle outro wind-down
            var spinDegPerSec = 40;
            if (t >= 1150 && t < 3800) {
                var uSpin = (t - 1150) / 2650;
                spinDegPerSec = 40 + uSpin * uSpin * (isT3 ? 270 : 220);
            } else if (t >= 3800 && t < 5000) {
                var uCool = (t - 3800) / 1200;
                spinDegPerSec = 175 * (1 - uCool) + 34;
            } else if (t >= 5000 && t < 6250) {
                spinDegPerSec = 34;
            } else if (t >= 6250) {
                var uOut = Math.min(1, (t - 6250) / 750);
                spinDegPerSec = 34 - 16 * uOut;
            }
            state.rotDeg += spinDegPerSec * dt;

            // Final 750ms soft ritual wind-down (portrait & reveal title stay crisp until .is-finishing fade)
            var outroFade = t >= 6250 ? (1.0 - 0.36 * Math.min(1, (t - 6250) / 750)) : 1.0;

            // 1. Background radial glow aura
            var auraA = 0.34;
            var auraScale = 0.92;
            if (t < 1150) {
                var uA0 = t / 1150;
                auraA = 0.38 * uA0;
                auraScale = 0.72 + 0.24 * uA0;
            } else if (t < 3800) {
                var uA1 = (t - 1150) / 2650;
                auraA = 0.38 + 0.46 * uA1;
                auraScale = 0.96 + 0.18 * uA1;
            } else if (t < 4350) {
                var uA2 = (t - 3800) / 550;
                auraA = 0.96 - 0.38 * uA2;
                auraScale = 1.24 - 0.20 * uA2;
            } else {
                auraA = 0.56 + 0.08 * Math.sin((t - 4350) * 0.006);
                auraScale = 1.04 + 0.03 * Math.sin((t - 4350) * 0.005);
            }
            glowEl.style.opacity = (auraA * outroFade).toFixed(3);
            promoSetTransform(glowEl, "scale(" + auraScale.toFixed(3) + ")");

            // 2. Dual counter-rotating magic circle rings (+ T3 third inner core ring)
            var sigScale = 1.0;
            var sigAlpha = 0.96;
            if (t < 850) {
                var uIn = t / 850;
                var easeOut = 1 - Math.pow(1 - uIn, 3);
                sigScale = 0.58 + 0.42 * easeOut;
                sigAlpha = 0.96 * easeOut;
            } else if (t >= 3800 && t < 4240) {
                var uKick = (t - 3800) / 440;
                sigScale = 1.0 + 0.16 * Math.sin(uKick * Math.PI);
                sigAlpha = 1.0;
            } else if (t >= 4240) {
                sigScale = isT3 ? 1.06 : 1.02;
                sigAlpha = 0.88;
            }
            var ringAlpha = sigAlpha * outroFade;
            outerEl.style.opacity = ringAlpha.toFixed(3);
            promoSetTransform(outerEl, "rotate(" + state.rotDeg.toFixed(2) + "deg) scale(" + sigScale.toFixed(3) + ")");

            var innerScale = sigScale * (t < 3800 ? (0.98 + 0.03 * Math.sin(t * 0.011)) : 1.0);
            innerEl.style.opacity = Math.min(1.0, ringAlpha * 0.98).toFixed(3);
            promoSetTransform(innerEl, "rotate(" + (-state.rotDeg * 1.38).toFixed(2) + "deg) scale(" + innerScale.toFixed(3) + ")");

            if (coreEl) {
                coreEl.style.opacity = (ringAlpha * 0.72).toFixed(3);
                promoSetTransform(coreEl, "rotate(" + (state.rotDeg * 1.85).toFixed(2) + "deg) scale(" + (sigScale * 1.02).toFixed(3) + ")");
            }

            // 3. Portrait Old -> Progressive Flicker -> New choreography (DOM <img> nodes, zero offscreen canvases)
            state.flickerPulse = Math.max(0, state.flickerPulse - dt * 11.0);
            if (t < 1150) {
                var pIn = Math.min(1, t / 600);
                oldPortEl.style.opacity = "1";
                if (state.newPortEl) state.newPortEl.style.opacity = "0";
                promoSetTransform(oldPortEl, "scale(" + (0.93 + 0.07 * pIn).toFixed(3) + ")");
            } else if (t < 1650) {
                var uRamp = (t - 1150) / 500;
                oldPortEl.style.opacity = "1";
                if (state.newPortEl) state.newPortEl.style.opacity = "0";
                promoSetTransform(oldPortEl, "scale(" + (1.00 + 0.025 * uRamp).toFixed(3) + ")");
            } else if (t < 3800) {
                var uMorph = (t - 1650) / 2150;
                var cycles = 2.2 * uMorph + 5.3 * uMorph * uMorph;
                var wave = 0.5 - 0.5 * Math.cos(cycles * Math.PI * 2);
                var newDuty = 0.24 + 0.58 * uMorph;
                var showNew = !!(state.newReady && state.newPortEl && wave > (1.0 - newDuty));
                if (showNew !== state.lastShowNew) {
                    state.lastShowNew = showNew;
                    stats.flickerSwaps++;
                    state.flickerPulse = 1.0;
                    if (t < 3720 && (t - state.lastFlickerSfxAt) >= 120) {
                        state.lastFlickerSfxAt = t;
                        stats.flickerSfxCount++;
                        if (self.mSQHandle !== null) {
                            SQ.call(self.mSQHandle, "onPalePromoSound", (stats.flickerSfxCount % 2 === 1) ? "flicker_a" : "flicker_b");
                        }
                    }
                }
                var shake = (0.8 + 3.4 * uMorph) * (0.35 + 0.65 * state.flickerPulse);
                var jx = (Math.random() - 0.5) * shake;
                var jy = (Math.random() - 0.5) * shake;
                if (showNew) {
                    var pNew = 1.02 + 0.05 * uMorph + 0.035 * state.flickerPulse;
                    oldPortEl.style.opacity = "0";
                    state.newPortEl.style.opacity = "1";
                    promoSetTransform(state.newPortEl, "translate(" + jx.toFixed(1) + "px," + jy.toFixed(1) + "px) scale(" + pNew.toFixed(3) + ")");
                } else {
                    var pOld = 0.99 + 0.03 * uMorph + 0.025 * state.flickerPulse;
                    oldPortEl.style.opacity = "1";
                    if (state.newPortEl) state.newPortEl.style.opacity = "0";
                    promoSetTransform(oldPortEl, "translate(" + jx.toFixed(1) + "px," + jy.toFixed(1) + "px) scale(" + pOld.toFixed(3) + ")");
                }
            } else if (t < 4320) {
                var uReveal = (t - 3800) / 520;
                var settle = 1.13 - 0.11 * (1 - Math.pow(1 - uReveal, 3));
                if (state.newPortEl) {
                    oldPortEl.style.opacity = "0";
                    state.newPortEl.style.opacity = "1";
                    promoSetTransform(state.newPortEl, "scale(" + settle.toFixed(3) + ")");
                } else {
                    oldPortEl.style.opacity = "1";
                    promoSetTransform(oldPortEl, "scale(" + settle.toFixed(3) + ")");
                }
            } else {
                var bob = Math.sin((t - 4320) * 0.005) * 2.5;
                if (state.newPortEl) {
                    oldPortEl.style.opacity = "0";
                    state.newPortEl.style.opacity = "1";
                    promoSetTransform(state.newPortEl, "translate(0px," + bob.toFixed(2) + "px) scale(1.02)");
                } else {
                    oldPortEl.style.opacity = "1";
                    promoSetTransform(oldPortEl, "translate(0px," + bob.toFixed(2) + "px) scale(1.02)");
                }
            }

            // 4. Flash bloom: crisp flicker pulses during morph + climax burst at 3770-4360ms
            if (t >= 1650 && t < 3770) {
                var uMF = (t - 1650) / 2120;
                var fA = state.flickerPulse * (0.20 + 0.22 * uMF);
                flashEl.style.opacity = fA.toFixed(3);
                promoSetTransform(flashEl, "scale(" + (0.62 + 0.16 * state.flickerPulse).toFixed(3) + ")");
            } else if (t >= 3770 && t <= 4360) {
                var uF = (t - 3770) / 590;
                var flashA = Math.pow(1 - uF, 1.75) * (isT3 ? 0.98 : 0.85);
                var flashS = 0.72 + uF * (isT3 ? 0.58 : 0.45);
                flashEl.style.opacity = flashA.toFixed(3);
                promoSetTransform(flashEl, "scale(" + flashS.toFixed(3) + ")");
            } else {
                flashEl.style.opacity = "0";
            }

            // 5. Pure source-over canvas: arcane spinning arc segments, soul-fire particles & shockwaves
            ctx.clearRect(0, 0, PROMO_STAGE_W, PROMO_STAGE_H);

            // Thin rotating arcane dashed arcs echoing the dual circle motion
            if (t < 6100) {
                var arcFade = t < 550 ? (t / 550) : (t > 4750 ? Math.max(0, 1 - (t - 4750) / 1350) : 1.0);
                var radR = (isT3 ? 256 : 232) * sigScale;
                var rotRad = state.rotDeg * Math.PI / 180;
                ctx.strokeStyle = "rgba(" + pal.rgb + "," + (0.62 * arcFade).toFixed(3) + ")";
                ctx.lineWidth = isT3 ? 2.6 : 2.0;
                for (var aIdx = 0; aIdx < 4; ++aIdx) {
                    var startA = rotRad * 1.15 + aIdx * (Math.PI * 0.5);
                    ctx.beginPath();
                    ctx.arc(cx, cy, radR, startA, startA + 0.52);
                    ctx.stroke();
                }
            }

            // Soul-fire particles (solid source-over circles, zero gradients)
            for (var i = 0; i < particles.length; ++i) {
                var p = particles[i];
                var px, py, pAlpha, pSize;
                if (t < 3800) {
                    var prog = ((t / 1450) + p.phase) % 1.0;
                    var speedBoost = t > 1150 ? (1.0 + ((t - 1150) / 2650) * 0.95) : 1.0;
                    var rDist = p.startDist * (1.0 - prog);
                    var ang = p.angle + p.spin * prog * 2.2 * speedBoost;
                    px = cx + Math.cos(ang) * rDist;
                    py = cy + Math.sin(ang) * rDist * 0.90;
                    pAlpha = Math.sin(prog * Math.PI) * (0.50 + 0.46 * (t / 3800));
                    pSize = p.size * (0.58 + 0.68 * (1 - prog));
                } else {
                    var tb = (t - 3800) / 2350;
                    var drag = 1 - Math.exp(-tb * 2.4);
                    px = cx + Math.cos(p.burstAngle) * p.burstSpeed * drag + p.driftX * tb;
                    py = cy + Math.sin(p.burstAngle) * p.burstSpeed * drag * 0.88 + p.driftY * tb;
                    pAlpha = Math.max(0, 1.0 - tb * 0.88);
                    pSize = p.size * Math.max(0.35, 1.15 - tb * 0.55);
                }
                if (pAlpha > 0.02) {
                    ctx.fillStyle = p.bright
                        ? "rgba(255,255,255," + pAlpha.toFixed(3) + ")"
                        : "rgba(" + pal.rgb + "," + pAlpha.toFixed(3) + ")";
                    ctx.beginPath();
                    ctx.arc(px, py, pSize, 0, Math.PI * 2);
                    ctx.fill();
                }
            }

            // Climax shockwave rings (3800 - 4450ms)
            if (t >= 3800 && t <= 4450) {
                var uS = (t - 3800) / 650;
                var easeS = 1 - Math.pow(1 - uS, 3);
                var ringR = 28 + easeS * (isT3 ? 335 : 275);
                var ringA = Math.max(0, (1 - uS) * 0.94);
                ctx.strokeStyle = "rgba(" + pal.rgb + "," + ringA.toFixed(3) + ")";
                ctx.lineWidth = Math.max(1.5, (1 - uS) * (isT3 ? 10 : 7));
                ctx.beginPath();
                ctx.arc(cx, cy, ringR, 0, Math.PI * 2);
                ctx.stroke();

                if (uS > 0.07) {
                    var uS2 = (uS - 0.07) / 0.93;
                    var ringR2 = 18 + (1 - Math.pow(1 - uS2, 3)) * (isT3 ? 260 : 210);
                    var ringA2 = Math.max(0, (1 - uS2) * 0.85);
                    ctx.strokeStyle = "rgba(255,255,255," + ringA2.toFixed(3) + ")";
                    ctx.lineWidth = Math.max(1.0, (1 - uS2) * (isT3 ? 5 : 3.5));
                    ctx.beginPath();
                    ctx.arc(cx, cy, ringR2, 0, Math.PI * 2);
                    ctx.stroke();
                }
            }

            if (t >= PROMO_DURATION_MS) {
                self.stopPalePromotionAnim(false, false);
                return;
            }
            state.rafId = raf(tick);
        }

        state.rafId = raf(tick);
    };

    var origEventShow = WorldEventScreen.prototype.show;
    WorldEventScreen.prototype.show = function (_data) {
        if (this.mPaleHideTimer) {
            clearTimeout(this.mPaleHideTimer);
            this.mPaleHideTimer = null;
        }
        if (this.mPaleShowTimer) {
            clearTimeout(this.mPaleShowTimer);
            this.mPaleShowTimer = null;
        }
        this.mPaleCampClosing = false;
        if (this.mContainer) {
            this.mContainer.removeClass("is-pale-closing");
        }
        var rawTitle = (_data && typeof _data.title === "string") ? _data.title : "";
        if (PALE_UI_PREFIX_RE.test(rawTitle)) {
            this.loadEvent(_data);
            if (!this.mIsVisible && this.mContainer) {
                var self = this;
                this.mContainer.velocity("stop", true);
                this.mContainer.css({ opacity: 1, left: "0px", right: "0px" });
                this.mContainer.removeClass("display-none").addClass("display-block");
                this.notifyBackendOnAnimating();
                this.mPaleShowTimer = setTimeout(function () {
                    self.mPaleShowTimer = null;
                    self.mIsVisible = true;
                    self.notifyBackendOnShown();
                }, 16);
            }
            return;
        }
        return origEventShow.apply(this, arguments);
    };

    var origEventHide = WorldEventScreen.prototype.hide;
    WorldEventScreen.prototype.hide = function () {
        this.stopPalePromotionAnim(true, false);
        if (typeof this.hidePaleHubTooltip === "function") {
            this.hidePaleHubTooltip();
        }
        if (this.mPaleShowTimer) {
            clearTimeout(this.mPaleShowTimer);
            this.mPaleShowTimer = null;
        }
        if (this.mPaleCampEscHandler) {
            window.removeEventListener("keydown", this.mPaleCampEscHandler, false);
            this.mPaleCampEscHandler = null;
        }
        if (this.mContainer && this.mContainer.hasClass("pale-camp-mode")) {
            var self = this;
            if (this.mPaleHideTimer) {
                clearTimeout(this.mPaleHideTimer);
                this.mPaleHideTimer = null;
            }
            this.mPaleCampClosing = true;
            this.mContainer.addClass("is-pale-closing");
            this.mContainer.velocity("stop", true);
            this.mContainer.removeClass("is-center display-block").addClass("display-none");
            this.mContainer.css({ opacity: 0, left: "0px", right: "0px" });
            this.mIsVisible = false;
            this.exitPaleCampMode();
            this.notifyBackendOnAnimating();
            this.mPaleHideTimer = setTimeout(function () {
                self.mPaleHideTimer = null;
                self.mPaleCampClosing = false;
                if (self.mContainer) {
                    self.mContainer.removeClass("is-pale-closing");
                }
                self.notifyBackendOnHidden();
            }, 16);
            return;
        }
        return origEventHide.apply(this, arguments);
    };

    var origEventDestroy = WorldEventScreen.prototype.destroyDIV;
    WorldEventScreen.prototype.destroyDIV = function () {
        this.stopPalePromotionAnim(true, false);
        if (this.mPaleShowTimer) {
            clearTimeout(this.mPaleShowTimer);
            this.mPaleShowTimer = null;
        }
        if (this.mPaleHideTimer) {
            clearTimeout(this.mPaleHideTimer);
            this.mPaleHideTimer = null;
        }
        this.mPaleCampClosing = false;
        if (this.mPaleCampEscHandler) {
            window.removeEventListener("keydown", this.mPaleCampEscHandler, false);
            this.mPaleCampEscHandler = null;
        }
        if (this.mPalePromoPinBox && this.mPalePromoPinBox.parentNode) {
            this.mPalePromoPinBox.parentNode.removeChild(this.mPalePromoPinBox);
        }
        this.mPalePromoPinBox = null;
        this.mPalePromoCache = null;
        this.mPaleCampUI = null;
        this.mPaleInspectUI = null;
        this.mPaleHubUI = null;
        this.mPaleMountsUI = null;
        return origEventDestroy.apply(this, arguments);
    };

    // -------------------------------------------------------------------------
    // Pale Sovereign Two-Column Widescreen Management UI (9 items/page)
    // Activated ONLY when _data.title starts with "[[PALE_UI|group|hall]]".
    // -------------------------------------------------------------------------
    var PALE_UI_PREFIX_RE = /^\[\[PALE_UI\|([^|\]]+)\|([^|\]]+)(?:\|([^\]]*))?\]\]/;
    var PALE_DESC_TAG_RE = /\[\[DESC:([\s\S]*?)\]\]$/;
    var PALE_IMG_TAG_RE = /\[img\]([^\[]+)\[\/img\]/i;
    var PALE_BACK_BTN_RE = /^(合上账簿|合上油布|返回营地|返回上一页|回到亡者营地|回到亡灵古堡|回到盐窖|翻阅亡者账簿|稍后再决定|返回选择亡灵|返回选择分支|返回炼化名单|再想想)$/;
    var PALE_COST_HINT_RE = /(点|枚|条|金|克朗|工具|铜锭|金锭|恢复|移除|注入|换取|换\s*\d|伤势|封存|经验|生命|伤害|单名|全队|全体|物品栏|急修|拆解)/;
    var PALE_PAGE_SIZE = 9;

    var PALE_HOVER_KB = {
        "踏入古堡工事": { shortLabel: "踏入古堡工事", cost: "驻地设施", desc: "进入当前驻扎的亡灵古堡，调度魂炉、盐窖秘仪、缚魂锻台、勇士陵寝、亡者兵营与献祭深坑。" },
        "亡者之城 · 检阅死卒": { shortLabel: "亡者之城 · 检阅死卒", cost: "防腐尸骸", desc: "检阅当前受统治亡者之城的待选死卒名册，从中征召常驻亡灵入列；亡灵驻军达 3 级及以上时直接刷新中阶常驻亡灵。" },
        "处置营中异事": { shortLabel: "处置营中异事", cost: "营地事件", desc: "处理当前营地中待决的誓约、法杖蜕变、旧棺或古墓异动。" },
        "让候补换到导师身边": { shortLabel: "切换候补勇士出战", cost: "无消耗", desc: "将仓库中的候补棺椁换至导师饰品栏随军出战，原出战棺椁转入候补。" },
        "常驻亡灵升阶 · 重铸形骸": { shortLabel: "常驻亡灵升阶", cost: "魂玉 / 防腐尸骸", desc: "将达到 7 级的常驻骷髅、缝合行尸与无根幽魂送入重铸法阵，晋升中阶与高阶精锐分支。" },
        "坐骑整备": { shortLabel: "坐骑整备", cost: "名册 / 棺椁 / 仓库", desc: "打开「坐骑整备」独立面板：统一管理名册坐骑、亡灵棺椁配骑、仓库坐骑与鞍甲、步战/骑战切换，支持预览校验与「应用 / 取消」事务回滚。" },
        "检阅亡灵勇士 · 吞魂与装备": { shortLabel: "检阅亡灵勇士 · 吞魂与装备", cost: "只读查看", desc: "打开专属检阅界面，只读查看战团全部亡灵宠物的基础属性、已吞噬魂质、装备详情以及 25 项可缚之魂图鉴（不可替换装备）。" },
        "检阅锁魂者 · 职业与破限": { shortLabel: "检阅锁魂者 · 职业与破限", cost: "只读查看", desc: "打开锁魂者专属档案，只读查看战团锁魂者属性、天赋星、生前特技、破限与镣铐联动、穿戴装备，以及 5 职业完整特技树与可锁敌种表。" },
        "冥府总览 · 看板、图谱与军情": { shortLabel: "冥府总览 · 看板、图谱与军情", cost: "只读查看", desc: "打开统一只读典籍，按当前路线查看战团全局看板、专精图谱与圣教军情传奇清单。" },
        "魂玉铭刻与灵阶突破": { shortLabel: "魂玉铭刻与灵阶突破", cost: "古代魂玉", desc: "为出战亡灵勇士铭刻魂玉词条，或进行一阶玉髓重铸与二阶不朽玉壳突破。" },
        "册封魂玉统领": { shortLabel: "册封魂玉统领", cost: "古代魂玉", desc: "在亡灵天灾路线下册封高阶常驻亡灵为魂玉统领，赋予或切换军团统御光环。" },
        "锁魂者破限": { shortLabel: "锁魂者破限", cost: "1–2 枚古代魂玉", desc: "消耗古代魂玉为锁魂者补充魂火，或开启【玉魂不灭】破限强化。" },
        "打造缚魂镣铐": { shortLabel: "打造缚魂镣铐", cost: "战利品材料", desc: "利用特定怪物战利品锻造缚魂镣铐，用于在战场捕获强敌残魂与收编锁魂者。" },
        "炼化常驻亡灵 · 换取古代魂玉": { shortLabel: "炼化换玉", cost: "7 级以上常驻亡灵", desc: "将达到 7 级的常驻亡灵炼化凝结为古代魂玉。" },
        "双生魂链": { shortLabel: "双生魂链", cost: "缚魂锁链", desc: "以缚魂锁链锚定勇士与候补棺椁，开启借魂属性联动或危急替战。" },
        "生前契约仪式": { shortLabel: "生前契约仪式", cost: "受伤活人弟兄", desc: "与活人弟兄缔结【生前死契】（军饷减半、免疫亡灵恐慌），或将其直接转化为【旧日同袍】常驻亡灵。" },
        "魂炉": { shortLabel: "魂炉", cost: "魂玉 / 锭材", desc: "熔铸具名武器、传承候补棺椁灵魂、淬炼术法魂玉、镀铸亡灵骨甲及亵渎圣器（耗时 5 天，离城照常运转，随古堡等级支持 1–4 槽并行）。" },
        "盐窖": { shortLabel: "盐窖秘仪", cost: "2–8 尸骸 + 1–2 矿盐", desc: "防腐尸骸上限 +20，每 5 天产出 1 袋矿盐；停留古堡时每日免费修补全体常驻亡灵，并可施加六种防腐秘仪（5 场）。" },
        "勇士陵寝": { shortLabel: "勇士陵寝", cost: "免费寄存", desc: "妥善封存与领回多余的亡灵勇士棺椁，不占用战团随车仓库空间。" },
        "亡者兵营": { shortLabel: "亡者兵营", cost: "3 点防腐尸骸", desc: "勇士与天灾路线均可建造；每 7 天提供一批待选常驻亡灵名册，古堡升至 3 级及以上后直接刷新中阶常驻亡灵；升级兵营后新征召亡灵起始等级 +2。" },
        "献祭坑": { shortLabel: "献祭深坑", cost: "仓库俘虏", desc: "将捕获的活人俘虏投入深坑献祭，封存防腐尸骸或为导师汲取实战经验。" },
        "厚骨覆甲": { shortLabel: "厚骨覆甲", cost: "", desc: "开局头、身各 +40 临时护甲；受到攻击的穿甲比例 −15%；免疫爆头额外伤害（5 场）。" },
        "死气灌注": { shortLabel: "死气灌注", cost: "", desc: "开局获 3 层充盈死气；攻击命中消耗 1 层追加无视护甲伤害、目标疲劳 +10 并触发士气检定（持续 5 场）。" },
        "恶臭涂抹": { shortLabel: "恶臭涂抹", cost: "", desc: "攻击命中非亡灵敌人附加 2 回合【尸毒】：行动点 −2，每回合疲劳恢复 −5（持续 5 场）。" },
        "残忆拓印": { shortLabel: "残忆拓印", cost: "", desc: "战斗经验 +40%；1–6 级常驻亡灵额外 +20%，合计 +60%（持续 5 场）。" },
        "尸脂熏蒸": { shortLabel: "尸脂熏蒸", cost: "", desc: "远程防御 +15，免疫火焰与酸液，并在相邻非亡灵敌人脚下铺开【苍白冷焰】（持续 5 场）。" },
        "韧筋接驳": { shortLabel: "韧筋接驳", cost: "", desc: "获得探路者地形减耗（已有则再减 AP 与疲劳）、免疫击退抓取，挣脱网蔓 AP 减半（持续 5 场）。" }
    };

    function paleStripBBCode(s) {
        if (!s) return "";
        return String(s).replace(/\[\/?[a-zA-Z0-9_=,#\s]+\]/g, "").replace(/^\s+|\s+$/g, "");
    }

    function paleResolveIconUrl(rawPath) {
        if (typeof rawPath !== "string") return "";
        var p = rawPath.replace(/^\s+|\s+$/g, "");
        if (!p || p === "gfx" || p === "gfx/" || p === "coui://gfx" || p === "coui://gfx/" || p === "ui/items" || p === "ui/items/") {
            return "";
        }
        if (p.indexOf("coui://") === 0) return p;
        if (p.indexOf("gfx/") === 0) return "coui://" + p;
        return Path.GFX + p;
    }

    function paleResolveGfxUrl(rawPath) {
        var resolved = paleResolveIconUrl(rawPath);
        return resolved || (Path.GFX + "ui/events/pale/camp.jpg");
    }

    function paleSpacedChars(str) {
        var clean = String(str || "").replace(/\s+/g, "");
        if (clean.length >= 2 && clean.length <= 5) {
            return clean.split("").join(" ");
        }
        return str;
    }

    function paleExtractCandidateInfo(rawBody, idxNum) {
        if (!rawBody) return null;
        var re = new RegExp("(?:^|\\n)" + idxNum + "\\.\\s*([^\\n]+)\\n([\\s\\S]*?)(?=\\n\\n\\d+\\.\\s|$)");
        var m = rawBody.match(re);
        if (!m) return null;
        var lines = m[2].split(/\r?\n/);
        var compact = [];
        for (var i = 0; i < lines.length; ++i) {
            var ln = paleStripBBCode(lines[i]);
            if (ln) compact.push(ln);
        }
        return {
            header: paleStripBBCode(m[1]),
            summary: compact.join(" ｜ ")
        };
    }

    function paleExtractBranchInfo(rawBody, branchName) {
        if (!rawBody || !branchName) return null;
        var escaped = branchName.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
        var re = new RegExp("【" + escaped + "】([\\s\\S]*?)(?=\\n\\n【|\\n\\n升阶将|$)");
        var m = rawBody.match(re);
        if (!m) return null;
        var lines = m[1].split(/\r?\n/);
        var out = [];
        for (var i = 0; i < lines.length && out.length < 2; ++i) {
            var ln = paleStripBBCode(lines[i]);
            if (ln) out.push(ln);
        }
        return out.join(" ｜ ");
    }

    function paleParseOptionMeta(rawText, rawBodyText, hallName) {
        var explicitDesc = "";
        var text = String(rawText || "");
        var dm = text.match(PALE_DESC_TAG_RE);
        if (dm) {
            explicitDesc = dm[1];
            text = text.replace(PALE_DESC_TAG_RE, "");
        }
        var plain = paleStripBBCode(text);

        // 1) Exact match in knowledge base
        if (PALE_HOVER_KB.hasOwnProperty(plain)) {
            var kb = PALE_HOVER_KB[plain];
            return {
                shortLabel: kb.shortLabel,
                title: kb.shortLabel,
                cost: kb.cost ? ("消耗：" + kb.cost) : "",
                desc: explicitDesc || kb.desc
            };
        }

        // 2) Special long camp buttons
        if (plain.indexOf("坐骑整备") === 0) {
            return {
                shortLabel: plain,
                title: "坐骑整备",
                cost: "名册 / 棺椁 / 仓库",
                desc: explicitDesc || "打开「坐骑整备」独立面板：统一管理名册坐骑、亡灵棺椁配骑、仓库坐骑与鞍甲、步战/骑战切换，支持预览校验与「应用 / 取消」事务回滚。"
            };
        }
        if (plain.indexOf("尸骸工坊") === 0) {
            var subIdx = plain.indexOf(" · ");
            return {
                shortLabel: "尸骸工坊",
                title: "尸骸工坊",
                cost: "消耗：防腐尸骸 / 工具",
                desc: explicitDesc || (subIdx !== -1 ? ("包含项目：" + plain.slice(subIdx + 3) + "。") : "集中处理战地急修、特质拆解重组、急救骨髓膏、拆骨充备、加固尸车与宰杀俘虏。")
            };
        }
        if (plain.indexOf("用 2 枚古代魂玉将荒坟守卫晋升为尸妖王") === 0) {
            return {
                shortLabel: "晋升荒坟守卫为尸妖王",
                title: "晋升荒坟守卫为尸妖王",
                cost: "消耗：2 枚古代魂玉",
                desc: "荒坟守卫已达成并肩胜场，推入两枚古代魂玉晋升为【尸妖王】，大幅提升基础属性并获得【号令亡魂】【冢王威压】与护主减伤。"
            };
        }
        var petCureM = plain.match(/^宠物祛伤\s*·\s*(\d+\s*点防腐尸骸)移除宠物永久伤（(\d+)）$/);
        if (petCureM) {
            return {
                shortLabel: "宠物祛伤（" + petCureM[2] + "）",
                title: "宠物祛伤",
                cost: "消耗：" + petCureM[1],
                desc: "消耗防腐尸骸移除宠物 1 处永久伤。"
            };
        }
        var mendM = plain.match(/^战地急修\s*·\s*(单名|全队)\s*(\d+\s*点)[，,]\s*(.+)$/);
        if (mendM) {
            return {
                shortLabel: "战地急修（" + mendM[1] + "）",
                title: "战地急修 · " + mendM[1],
                cost: "消耗：" + mendM[2] + "防腐尸骸",
                desc: mendM[3] + "。"
            };
        }

        // 3) Recruit pool candidate ("征召 1 号 · 骷髅（3 点尸骸）")
        var recM = plain.match(/^征召\s*(\d+)\s*号\s*·\s*([^（(]+)(?:[（(]([^）)]+)[）)])?$/);
        if (recM) {
            var cand = paleExtractCandidateInfo(rawBodyText, recM[1]);
            return {
                shortLabel: "征召 " + recM[1] + " 号 · " + recM[2].replace(/\s+$/g, ""),
                title: cand ? (recM[1] + " 号 · " + cand.header) : ("征召 " + recM[1] + " 号 · " + recM[2]),
                cost: recM[3] ? ("消耗：" + recM[3]) : "",
                desc: explicitDesc || (cand ? cand.summary : "从待选名册中唤起该常驻亡灵加入战团。")
            };
        }

        // 4) Ascension branch ("选择古墓禁卫")
        var brM = plain.match(/^选择(.+)$/);
        if (brM && hallName === "升阶秘仪") {
            var bName = brM[1];
            var bSummary = paleExtractBranchInfo(rawBodyText, bName);
            return {
                shortLabel: "选择 · " + bName,
                title: "升阶分支 · 【" + bName + "】",
                cost: "点击进入确认页",
                desc: explicitDesc || bSummary || ("查看并确认晋升为【" + bName + "】的详细属性区间、专属技能与消耗。")
            };
        }

        // 5) "Prefix · Cost/Effect" pattern (preserve unit names like "老哈肯 · 骷髅卫士（7 级）")
        var dotIdx = plain.lastIndexOf(" · ");
        if (dotIdx !== -1) {
            var leftPart = plain.slice(0, dotIdx);
            var rightPart = plain.slice(dotIdx + 3);
            if (PALE_HOVER_KB.hasOwnProperty(leftPart)) {
                var kb2 = PALE_HOVER_KB[leftPart];
                return {
                    shortLabel: kb2.shortLabel,
                    title: kb2.shortLabel,
                    cost: "消耗：" + rightPart,
                    desc: explicitDesc || kb2.desc
                };
            }
            if (PALE_COST_HINT_RE.test(rightPart) && !/（\d+\s*级[^）]*）$/.test(rightPart)) {
                var colonIdx = rightPart.indexOf("：");
                if (colonIdx === -1) colonIdx = rightPart.indexOf("，");
                var costStr = "";
                var descStr = rightPart;
                if (colonIdx !== -1) {
                    costStr = "消耗：" + rightPart.slice(0, colonIdx);
                    descStr = rightPart.slice(colonIdx + 1);
                } else if (/^[\d\s点枚条金克朗工具铜锭块+、\/单名全体]+$/.test(rightPart) || rightPart.length <= 18) {
                    costStr = "消耗：" + rightPart;
                    descStr = "执行「" + leftPart + "」（" + rightPart + "）。";
                }
                return {
                    shortLabel: leftPart,
                    title: leftPart,
                    cost: costStr,
                    desc: explicitDesc || descStr
                };
            }
        }

        // 6) Trailing parentheses with cost (e.g. "征召常驻亡灵（6 点防腐尸骸）", "为全体 5 名常驻亡灵施加（6 点）")
        var parM = plain.match(/^(.+?)（([^）]+)）$/);
        if (parM && /(点|枚|条|金|克朗|现有)/.test(parM[2])) {
            return {
                shortLabel: parM[1],
                title: parM[1],
                cost: "消耗：" + parM[2],
                desc: explicitDesc || ("执行「" + parM[1] + "」，详情参见左侧账簿说明。")
            };
        }

        // 7) Clean default (unit roster items, pending counts like "锁魂召返（2）", etc.)
        var fallbackDesc = explicitDesc;
        if (!fallbackDesc) {
            if (plain.indexOf("锁魂者待收编") === 0) {
                fallbackDesc = "审阅并收编战后由缚魂镣铐捕获的强敌锁魂者入列。";
            } else if (plain.indexOf("锁魂召返") === 0) {
                fallbackDesc = "使用缚魂锁链将刚阵亡的常驻亡灵残魂强行拽回躯壳复生。";
            } else if (plain.indexOf("阵亡回收") === 0) {
                fallbackDesc = "回收刚阵亡的活人弟兄遗体，转化为保留等级与特质的常驻亡灵。";
            } else if (hallName === "升阶秘仪") {
                fallbackDesc = "选定该常驻亡灵，查看可选中阶/高阶晋升分支、属性区间与专属技能。";
            } else {
                fallbackDesc = "选定并执行「" + plain + "」，具体规则与数值见上方账簿正文。";
            }
        }
        return {
            shortLabel: plain,
            title: plain,
            cost: "",
            desc: fallbackDesc
        };
    }

    WorldEventScreen.prototype.ensurePaleCampUI = function () {
        if (this.mPaleCampUI) return this.mPaleCampUI;
        var self = this;
        var shell = $('<div class="pale-camp-shell"/>');
        var topbar = $('<div class="pale-camp-topbar title-font-big"/>');

        var leftCol = $('<div class="pale-camp-left"/>');
        var bannerBox = $('<div class="pale-camp-banner"/>');
        var bannerImg = $('<img class="pale-camp-banner-img"/>');
        var vignette = $('<div class="pale-camp-banner-vignette"/>');
        var crestImg = $('<img class="pale-camp-crest"/>').attr("src", Path.GFX + "ui/banners/banner_90.png");
        var hallTitle = $('<div class="pale-camp-hall-title title-font-big"/>');
        bannerBox.append(bannerImg).append(vignette).append(crestImg).append(hallTitle);

        var card = $('<div class="pale-camp-card"/>');
        var scrollBox = $('<div class="pale-camp-scroll text-font-medium"/>');
        var previewBox = $('<div class="pale-camp-preview"/>');
        var previewHead = $('<div class="pale-camp-preview-head"/>');
        var previewTitle = $('<div class="pale-camp-preview-title"/>');
        var previewCost = $('<div class="pale-camp-preview-cost"/>');
        var previewDesc = $('<div class="pale-camp-preview-desc"/>');
        previewHead.append(previewTitle);
        previewBox.append(previewHead).append(previewDesc).append(previewCost);
        card.append(scrollBox).append(previewBox);
        leftCol.append(bannerBox).append(card);

        var rightCol = $('<div class="pale-camp-right"/>');
        var slotsBox = $('<div class="pale-camp-slots"/>');
        var navBar = $('<div class="pale-camp-navbar"/>');
        var prevBtn = $('<div class="ui-control button pale-camp-btn pale-camp-nav-btn pale-camp-nav-prev">上页</div>');
        var pageInd = $('<div class="pale-camp-page-indicator">1 / 1</div>');
        var nextBtn = $('<div class="ui-control button pale-camp-btn pale-camp-nav-btn pale-camp-nav-next">下页</div>');
        var backBtn = $('<div class="ui-control button pale-camp-btn pale-camp-nav-btn pale-camp-nav-back">合上账簿</div>');
        navBar.append(prevBtn).append(pageInd).append(nextBtn).append(backBtn);
        rightCol.append(slotsBox).append(navBar);

        rightCol.on("wheel mousewheel", function (ev) {
            var ui = self.mPaleCampUI;
            if (!ui || ui.backendPaged || ui.totalPages <= 1) return;
            var oe = ev.originalEvent || ev;
            var delta = oe.deltaY !== undefined ? oe.deltaY : -(oe.wheelDelta || 0);
            if (delta > 0 && ui.curPage < ui.totalPages - 1) {
                ui.renderPage(ui.curPage + 1);
            } else if (delta < 0 && ui.curPage > 0) {
                ui.renderPage(ui.curPage - 1);
            }
        });

        shell.append(topbar).append(leftCol).append(rightCol);
        this.mDialogContainer.append(shell);

        this.mPaleCampUI = {
            shell: shell,
            topbar: topbar,
            bannerImg: bannerImg,
            hallTitle: hallTitle,
            scrollBox: scrollBox,
            previewTitle: previewTitle,
            previewCost: previewCost,
            previewDesc: previewDesc,
            slotsBox: slotsBox,
            prevBtn: prevBtn,
            pageInd: pageInd,
            nextBtn: nextBtn,
            backBtn: backBtn,
            curPage: 0,
            totalPages: 1,
            backendPaged: false,
            backActionId: null,
            renderPage: function () {}
        };
        return this.mPaleCampUI;
    };

    WorldEventScreen.prototype.exitPaleCampMode = function () {
        if (typeof this.hidePaleHubTooltip === "function") {
            this.hidePaleHubTooltip();
        }
        if (this.mContainer) {
            this.mContainer.removeClass("pale-camp-mode");
            this.mContainer.removeClass("pale-inspect-mode");
            this.mContainer.removeClass("pale-hub-mode");
            this.mContainer.removeClass("pale-mounts-mode");
        }
        if (this.mPaleMountsUI) {
            this.mPaleMountsUI.draft = null;
            this.mPaleMountsUI.applying = false;
        }
        if (this.mPaleCampEscHandler) {
            window.removeEventListener("keydown", this.mPaleCampEscHandler, false);
            this.mPaleCampEscHandler = null;
        }
    };

    // -------------------------------------------------------------------------
    // Champion-Route Read-Only Undead Pet Inspector UI (Souls, Stats & Gear)
    // Strictly read-only: no drag/drop, no equip/unequip buttons or mutations.
    // -------------------------------------------------------------------------
    function paleEscapeHtml(s) {
        return String(s === undefined || s === null ? "" : s)
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
            .replace(/"/g, "&quot;");
    }

    WorldEventScreen.prototype.ensurePaleInspectorUI = function () {
        if (this.mPaleInspectUI) return this.mPaleInspectUI;
        var shell = $('<div class="pale-inspect-shell"/>');

        var topbar = $('<div class="pale-inspect-topbar"/>');
        var topTitle = $('<div class="pale-inspect-title title-font-big">亡 者 营 地   ·   勇 士 检 阅</div>');
        var topBadge = $('<div class="pale-inspect-ro-badge">只读检阅 · 不可替换装备</div>');
        topbar.append(topTitle).append(topBadge);

        var tabsBar = $('<div class="pale-inspect-tabs"/>');

        var body = $('<div class="pale-inspect-body"/>');
        var leftCol = $('<div class="pale-inspect-left"/>');
        var rightCol = $('<div class="pale-inspect-right"/>');
        body.append(leftCol).append(rightCol);

        var footer = $('<div class="pale-inspect-footer"/>');
        var footHint = $('<div class="pale-inspect-foot-hint">仅用于检阅亡灵宠物基础属性、已吞噬魂质效果及穿戴装备详情，无法替换或卸下装备。</div>');
        var backBtn = $('<div class="ui-control button pale-camp-btn pale-inspect-back-btn">返回营地</div>');
        footer.append(footHint).append(backBtn);

        shell.append(topbar).append(tabsBar).append(body).append(footer);
        this.mDialogContainer.append(shell);

        this.mPaleInspectUI = {
            shell: shell,
            topTitle: topTitle,
            tabsBar: tabsBar,
            leftCol: leftCol,
            rightCol: rightCol,
            backBtn: backBtn,
            backActionId: null,
            selectedIdx: 0,
            lastData: null
        };
        return this.mPaleInspectUI;
    };

    WorldEventScreen.prototype.renderPaleInspectorPet = function (_ui, _data, _idx) {
        var pets = (_data && jQuery.isArray(_data.pets)) ? _data.pets : [];
        _ui.leftCol.empty();
        _ui.rightCol.empty();

        if (pets.length === 0) {
            _ui.leftCol.html('<div class="pale-inspect-empty">当前战团内没有任何亡灵宠物棺椁。<br/>将亡灵棺椁装备至导师饰品栏或收入仓库后，即可在此检阅其吞魂效果、基础属性与穿戴装备。</div>');
            _ui.rightCol.html('<div class="pale-inspect-empty">暂无可检阅的亡灵装备记录。</div>');
            return;
        }

        var idx = (_idx >= 0 && _idx < pets.length) ? _idx : 0;
        _ui.selectedIdx = idx;
        var pet = pets[idx];

        _ui.tabsBar.find(".pale-inspect-tab").removeClass("is-active");
        _ui.tabsBar.find('.pale-inspect-tab[data-pet-idx="' + idx + '"]').addClass("is-active");

        // --- LEFT COLUMN: Profile + 8 Base Stats + Devoured Souls + Progression ---
        var iconUrl = paleResolveIconUrl(pet.icon);
        var lichTag = pet.isLich ? '<span class="pale-inspect-pill is-gold">尸妖王</span>' : "";
        var roleClass = pet.roleKey === "main" ? "is-cyan" : (pet.roleKey === "reserve" ? "is-violet" : "");
        var woundHtml = pet.wounds > 0
            ? ('<span class="pale-inspect-pill is-red">伤势 ' + pet.wounds + '%</span>')
            : '<span class="pale-inspect-pill is-green">状态完好</span>';

        var attrs = pet.attrs || {};
        var statRows = [
            ["生命", attrs.Hitpoints || 0],
            ["疲劳", attrs.Stamina || 0],
            ["决心", attrs.Bravery || 0],
            ["主动值", attrs.Initiative || 0],
            ["近战技能", attrs.MeleeSkill || 0],
            ["远程技能", attrs.RangedSkill || 0],
            ["近战防御", attrs.MeleeDefense || 0],
            ["远程防御", attrs.RangedDefense || 0],
            ["行动点", pet.actionPoints || 9]
        ];
        var statCells = [];
        for (var st = 0; st < statRows.length; ++st) {
            statCells.push(
                '<div class="pale-inspect-stat-cell">' +
                    '<div class="pale-inspect-stat-k">' + statRows[st][0] + '</div>' +
                    '<div class="pale-inspect-stat-v">' + statRows[st][1] + '</div>' +
                '</div>'
            );
        }

        var profileHtml =
            '<div class="pale-inspect-profile">' +
                '<div class="pale-inspect-portrait-box">' +
                    (iconUrl ? ('<img class="pale-inspect-portrait-img" src="' + paleEscapeHtml(iconUrl) + '"/>') : '') +
                '</div>' +
                '<div class="pale-inspect-profile-meta">' +
                    '<div class="pale-inspect-pet-name">' + paleEscapeHtml(pet.name) + '</div>' +
                    '<div class="pale-inspect-pet-sub">' +
                        '<span class="pale-inspect-pill ' + roleClass + '">' + paleEscapeHtml(pet.role) + '</span>' +
                        '<span class="pale-inspect-pill">' + paleEscapeHtml(pet.speciesName) + ' · ' + (pet.level || 1) + ' 级</span>' +
                        lichTag + woundHtml +
                    '</div>' +
                '</div>' +
            '</div>' +
            '<div class="pale-inspect-sec-title">基础属性</div>' +
            '<div class="pale-inspect-stats-grid">' + statCells.join("") + '</div>';

        // Devoured souls list
        var souls = jQuery.isArray(pet.souls) ? pet.souls : [];
        var soulCards = [];
        if (souls.length === 0) {
            soulCards.push(
                '<div class="pale-inspect-note-box">' +
                    '尚未吞噬任何强敌残魂（' + (pet.devours || 0) + ' / ' + (pet.devourCap || 3) + '）。<br/>' +
                    '在战斗中由导师使用【缚魂锁链】标记濒死强敌并击杀，即可在战后选择【吞魂】注入永久魂质效果。' +
                '</div>'
            );
        } else {
            for (var s = 0; s < souls.length; ++s) {
                var sl = souls[s];
                var sIconUrl = paleResolveIconUrl(sl.icon);
                var extraBadge = "";
                if (sl.isTwinShared) {
                    extraBadge = '<span class="pale-inspect-pill is-violet">双生借魂</span>';
                } else if (sl.isBanner) {
                    extraBadge = '<span class="pale-inspect-pill is-gold">事件专属</span>';
                } else {
                    extraBadge = '<span class="pale-inspect-pill is-cyan">#' + sl.id + '</span>';
                }
                soulCards.push(
                    '<div class="pale-inspect-soul-card' + (sl.isTwinShared ? ' is-twin' : '') + '">' +
                        '<div class="pale-inspect-soul-icon-wrap">' +
                            (sIconUrl ? ('<img class="pale-inspect-soul-icon" src="' + paleEscapeHtml(sIconUrl) + '"/>') : '') +
                        '</div>' +
                        '<div class="pale-inspect-soul-body">' +
                            '<div class="pale-inspect-soul-head">' +
                                '<span class="pale-inspect-soul-name">' + paleEscapeHtml(sl.name) + '</span>' +
                                extraBadge +
                            '</div>' +
                            '<div class="pale-inspect-soul-desc">' + paleEscapeHtml(sl.desc) + '</div>' +
                        '</div>' +
                    '</div>'
                );
            }
        }

        // Progression & Enhancement summary (ChampionRacial, Inscriptions, Breakthrough, JadeShell, etc.)
        var progRows = [];
        if (pet.championRacial) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-gold">承誓冠军</span><span class="pale-inspect-prog-txt">' + paleEscapeHtml(pet.championRacialDesc) + '</span></div>');
        }
        if (pet.breakthrough > 0) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-cyan">玉髓重铸 ' + pet.breakthrough + '/' + pet.breakthroughCap + '</span><span class="pale-inspect-prog-txt">永久行动点 +' + pet.breakthrough + '、疲劳上限 +' + (pet.breakthrough * 5) + '。</span></div>');
        }
        if (pet.jadeShell) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-cyan">不朽玉壳</span><span class="pale-inspect-prog-txt">每场首次致命伤免死（锁血 20%），清除眩晕/定身/流血，1 回合受伤害 −50%。</span></div>');
        }
        var inscs = jQuery.isArray(pet.inscriptions) ? pet.inscriptions : [];
        for (var k = 0; k < inscs.length; ++k) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-cyan">铭刻·' + paleEscapeHtml(inscs[k].name) + '</span><span class="pale-inspect-prog-txt">' + paleEscapeHtml(inscs[k].desc) + '</span></div>');
        }
        if (pet.mastery) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag">武器专精</span><span class="pale-inspect-prog-txt">出战时自动获得当前主手武器的对应精通特技。</span></div>');
        }
        if (pet.gilded) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-gold">骨甲镀铸</span><span class="pale-inspect-prog-txt">头、身护甲耐久各 +20（空槽出战自动补镀金骸骨壳）。</span></div>');
        }
        if (pet.gemEyes) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-violet">宝石眼窝</span><span class="pale-inspect-prog-txt">视野 +3（主动值与远程防御加成已计入基础属性）。</span></div>');
        }
        if (pet.twinMode === 1) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-violet">双生魂链·借魂</span><span class="pale-inspect-prog-txt">出战时共享候补棺椁（' + paleEscapeHtml(_data.reserveName || "候补") + '）的已吞魂质。</span></div>');
        } else if (pet.twinMode === 2) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-violet">双生魂链·替战</span><span class="pale-inspect-prog-txt">主勇士战死时由候补棺椁顶替出战。</span></div>');
        }

        // Quirks & Permanent Injuries
        var quirks = jQuery.isArray(pet.quirks) ? pet.quirks : [];
        var injuries = jQuery.isArray(pet.injuries) ? pet.injuries : [];
        var quirkPills = [];
        for (var q = 0; q < quirks.length; ++q) {
            quirkPills.push('<span class="pale-inspect-pill">' + paleEscapeHtml(quirks[q].name) + '</span>');
        }
        for (var inj = 0; inj < injuries.length; ++inj) {
            quirkPills.push('<span class="pale-inspect-pill is-red">永久伤：' + paleEscapeHtml(injuries[inj].name) + '</span>');
        }

        var leftScrollHtml =
            '<div class="pale-inspect-scroll-pane">' +
                '<div class="pale-inspect-sec-title">已吞噬魂质 <span class="pale-inspect-sec-sub">（' + (pet.devours || 0) + ' / ' + (pet.devourCap || 3) + ' 槽）</span></div>' +
                soulCards.join("") +
                (progRows.length > 0 ? ('<div class="pale-inspect-sec-title">魂玉养成与强化 <span class="pale-inspect-sec-sub">（铭刻 ' + inscs.length + ' / ' + (pet.inscriptionCap || 3) + '）</span></div>' + progRows.join("")) : '') +
                (quirkPills.length > 0 ? ('<div class="pale-inspect-sec-title">成长特质与伤势</div><div class="pale-inspect-quirk-wrap">' + quirkPills.join("") + '</div>') : '') +
            '</div>';

        _ui.leftCol.html(profileHtml + leftScrollHtml);

        // --- RIGHT COLUMN: Read-Only Equipped Gear Cards (4 Primary Slots + Extra) ---
        var slots = jQuery.isArray(pet.slots) ? pet.slots : [];
        var extraGear = jQuery.isArray(pet.extraGear) ? pet.extraGear : [];

        function buildGearCardHtml(g) {
            var gIcon = paleResolveIconUrl(g.icon);
            var cardCls = "pale-inspect-gear-card" + (g.empty ? " is-empty" : "") + (g.isNamed ? " is-named" : "");
            var srcHtml = g.source ? ('<span class="pale-inspect-pill ' + (g.isNamed ? 'is-named-pill' : '') + '">' + paleEscapeHtml(g.source) + '</span>') : "";
            var tagsHtml = "";
            if (g.empty) {
                tagsHtml = '<div class="pale-inspect-gear-empty-note">' + paleEscapeHtml(g.occupiedNote || "无装备") + '</div>';
            } else {
                var tg = [];
                var arr = jQuery.isArray(g.tags) ? g.tags : [];
                for (var t = 0; t < arr.length; ++t) {
                    tg.push('<span class="pale-inspect-gear-tag">' + paleEscapeHtml(arr[t]) + '</span>');
                }
                tagsHtml = '<div class="pale-inspect-gear-tags">' + (tg.length > 0 ? tg.join("") : '<span class="pale-inspect-gear-tag">无额外数值</span>') + '</div>';
            }
            return (
                '<div class="' + cardCls + '">' +
                    '<div class="pale-inspect-gear-icon-box">' +
                        (gIcon ? ('<img class="pale-inspect-gear-icon" src="' + paleEscapeHtml(gIcon) + '"/>') : ('<div class="pale-inspect-gear-empty-slot">' + paleEscapeHtml(g.slot) + '</div>')) +
                    '</div>' +
                    '<div class="pale-inspect-gear-info">' +
                        '<div class="pale-inspect-gear-head">' +
                            '<span class="pale-inspect-gear-slot">' + paleEscapeHtml(g.slot) + '</span>' +
                            '<span class="pale-inspect-gear-name">' + paleEscapeHtml(g.name) + '</span>' +
                            srcHtml +
                        '</div>' +
                        tagsHtml +
                    '</div>' +
                '</div>'
            );
        }

        var gearCards = [];
        for (var gIdx = 0; gIdx < slots.length; ++gIdx) {
            gearCards.push(buildGearCardHtml(slots[gIdx]));
        }
        var extraHtml = "";
        if (extraGear.length > 0) {
            var exCards = [];
            for (var eIdx = 0; eIdx < extraGear.length; ++eIdx) {
                exCards.push(buildGearCardHtml(extraGear[eIdx]));
            }
            extraHtml = '<div class="pale-inspect-sec-title">弹药与随携背包</div>' + exCards.join("");
        }

        var rightHtml =
            '<div class="pale-inspect-right-head">' +
                '<span class="pale-inspect-sec-title" style="margin:0;border:none;padding:0;">穿戴装备情况</span>' +
                '<span class="pale-inspect-lock-hint">只读 · 不可替换</span>' +
            '</div>' +
            '<div class="pale-inspect-gear-scroll">' +
                gearCards.join("") +
                extraHtml +
            '</div>';

        _ui.rightCol.html(rightHtml);
    };

    WorldEventScreen.prototype.renderPalePetInspector = function (_data, _metaMatch) {
        var self = this;
        var ui = this.ensurePaleInspectorUI();
        this.mContainer.addClass("pale-camp-mode").addClass("pale-inspect-mode");
        ui.topTitle.text(paleSpacedChars(_metaMatch[1]) + "   ·   " + paleSpacedChars(_metaMatch[2]));

        var rawBtns = (_data && jQuery.isArray(_data.buttons)) ? _data.buttons : [];
        this.mButtons = rawBtns.slice(0);
        var backEntry = rawBtns.length > 0 ? rawBtns[rawBtns.length - 1] : null;

        ui.backBtn.off("click");
        if (backEntry !== null) {
            ui.backActionId = backEntry.id;
            ui.backBtn.removeClass("is-disabled").text("返回营地");
            ui.backBtn.on("click", function () {
                self.notifyBackendButtonPressed(backEntry.id);
            });
        } else {
            ui.backActionId = null;
            ui.backBtn.addClass("is-disabled").text("—");
        }

        if (this.mPaleCampEscHandler) {
            window.removeEventListener("keydown", this.mPaleCampEscHandler, false);
        }
        this.mPaleCampEscHandler = function (ev) {
            var code = ev.keyCode || ev.which;
            if (code !== 27) return;
            if (!self.mIsVisible || !self.mContainer || !self.mContainer.hasClass("pale-inspect-mode")) return;
            if (ui.backActionId !== null) {
                ev.preventDefault();
                ev.stopPropagation();
                self.notifyBackendButtonPressed(ui.backActionId);
            }
        };
        window.addEventListener("keydown", this.mPaleCampEscHandler, false);

        ui.tabsBar.empty();
        ui.leftCol.html('<div class="pale-inspect-empty">正在读取亡灵宠物吞魂与装备档案…</div>');
        ui.rightCol.empty();

        if (this.mSQHandle !== null) {
            SQ.call(this.mSQHandle, "onPaleGetPetInspector", null, function (resp) {
                if (!self.mContainer || !self.mContainer.hasClass("pale-inspect-mode")) return;
                ui.lastData = resp || { pets: [] };
                var pets = jQuery.isArray(ui.lastData.pets) ? ui.lastData.pets : [];
                ui.tabsBar.empty();
                for (var i = 0; i < pets.length; ++i) {
                    (function (p, pIdx) {
                        var roleShort = p.roleKey === "main" ? "主勇士" : (p.roleKey === "reserve" ? "候补" : p.role);
                        var tab = $('<div class="pale-inspect-tab" data-pet-idx="' + pIdx + '"/>');
                        tab.html(
                            '<span class="pale-inspect-tab-name">' + paleEscapeHtml(p.name) + '</span>' +
                            '<span class="pale-inspect-tab-role">' + paleEscapeHtml(roleShort) + ' · ' + (p.devours || 0) + '/' + (p.devourCap || 3) + '魂</span>'
                        );
                        tab.on("click", function () {
                            self.renderPaleInspectorPet(ui, ui.lastData, pIdx);
                        });
                        ui.tabsBar.append(tab);
                    }(pets[i], i));
                }
                self.renderPaleInspectorPet(ui, ui.lastData, 0);
            });
        }
    };

    WorldEventScreen.prototype.renderPaleCampEvent = function (_data, _metaMatch) {
        this._ensurePale4ChoiceAtlasPatch();
        var hint = _metaMatch[3] || "";
        if (hint === "MOUNTS" || hint.indexOf("MOUNTS:") === 0) {
            this.renderPaleMountsPanel(_data, _metaMatch);
            return;
        }
        if (hint === "INSPECT" || hint.indexOf("INSPECT:") === 0) {
            if (this.mContainer) {
                this.mContainer.removeClass("pale-mounts-mode");
            }
            if (typeof this.renderPaleReadonlyHub === "function") {
                this.renderPaleReadonlyHub(_data, _metaMatch);
            } else {
                this.renderPalePetInspector(_data, _metaMatch);
            }
            return;
        }
        if (this.mContainer) {
            this.mContainer.removeClass("pale-inspect-mode");
            this.mContainer.removeClass("pale-hub-mode");
            this.mContainer.removeClass("pale-mounts-mode");
        }
        var self = this;
        var groupName = _metaMatch[1];
        var hallName = _metaMatch[2];
        var backendPageHint = _metaMatch[3] || "";
        var ui = this.ensurePaleCampUI();

        this.mContainer.addClass("pale-camp-mode");
        ui.topbar.text(paleSpacedChars(groupName) + "   ·   " + paleSpacedChars(hallName));
        ui.hallTitle.text(paleSpacedChars(hallName));

        // Extract banner image & XBBCODE body from _data.content
        var contentList = (_data && jQuery.isArray(_data.content)) ? _data.content : [];
        var bannerPath = null;
        var rawBodyAccum = [];
        var htmlParts = [];

        for (var i = 0; i < contentList.length; ++i) {
            var entry = contentList[i];
            if (!entry) continue;
            if (entry.type === "image" && entry.image) {
                if (!bannerPath) bannerPath = entry.image;
                continue;
            }
            if (typeof entry.text === "string") {
                var txt = entry.text;
                if (!bannerPath) {
                    var im = txt.match(PALE_IMG_TAG_RE);
                    if (im) {
                        bannerPath = im[1];
                        txt = txt.replace(PALE_IMG_TAG_RE, "");
                    }
                }
                txt = txt.replace(/^\r?\n+/, "");
                if (txt.length > 0) {
                    rawBodyAccum.push(txt);
                    var parsed = XBBCODE.process({
                        text: txt,
                        removeMisalignedTags: false,
                        addInLineBreaks: true
                    });
                    htmlParts.push('<div class="pale-camp-paragraph">' + parsed.html + '</div>');
                }
            }
        }

        ui.bannerImg.attr("src", paleResolveGfxUrl(bannerPath));
        ui.scrollBox.html(htmlParts.join(""));
        ui.scrollBox.scrollTop(0);
        var rawBodyText = rawBodyAccum.join("\n\n");

        // Classify buttons: backend prev/next, trailing back/close, and action items
        var rawBtns = (_data && jQuery.isArray(_data.buttons)) ? _data.buttons : [];
        var backendPrev = null;
        var backendNext = null;
        var filtered = [];

        for (var b = 0; b < rawBtns.length; ++b) {
            var btnEntry = rawBtns[b];
            if (!btnEntry || btnEntry.id === undefined || btnEntry.id === null) continue;
            var cleanTxt = paleStripBBCode(String(btnEntry.text || "").replace(PALE_DESC_TAG_RE, ""));
            if (cleanTxt === "上一页") {
                backendPrev = btnEntry;
            } else if (cleanTxt === "下一页") {
                backendNext = btnEntry;
            } else {
                filtered.push(btnEntry);
            }
        }

        var backEntry = null;
        if (filtered.length > 0) {
            var lastCand = filtered[filtered.length - 1];
            var lastPlain = paleStripBBCode(String(lastCand.text || "").replace(PALE_DESC_TAG_RE, ""));
            if (PALE_BACK_BTN_RE.test(lastPlain)) {
                backEntry = filtered.pop();
            }
        }

        var actionItems = [];
        for (var a = 0; a < filtered.length; ++a) {
            var item = filtered[a];
            var meta = paleParseOptionMeta(item.text, rawBodyText, hallName);
            actionItems.push({
                id: item.id,
                tooltip: item.tooltip || null,
                shortLabel: meta.shortLabel,
                title: meta.title,
                cost: meta.cost,
                desc: meta.desc
            });
        }

        // Maintain mButtons compatibility for WorldEventScreen.getButtonSize()
        this.mButtons = rawBtns.slice(0);

        function setPreview(metaObj) {
            if (!metaObj) {
                ui.previewTitle.text("· 当前无可执行项目");
                ui.previewDesc.text("请查阅上方账簿条件说明，或点击右下角返回。");
                ui.previewCost.text("").hide();
                return;
            }
            ui.previewTitle.text("· " + metaObj.title);
            ui.previewDesc.text(metaObj.desc || "");
            if (metaObj.cost) {
                ui.previewCost.text(metaObj.cost).show();
            } else {
                ui.previewCost.text("").hide();
            }
        }

        // Bind pinned bottom-right back/close button
        ui.backBtn.off("click mouseenter");
        if (backEntry !== null) {
            var backPlain = paleStripBBCode(String(backEntry.text || "").replace(PALE_DESC_TAG_RE, ""));
            var isCloseBook = (backPlain === "合上账簿");
            ui.backActionId = backEntry.id;
            ui.backBtn.removeClass("is-disabled").text(backPlain);
            ui.backBtn.on("click", function () {
                if (self.mPaleCampClosing) return;
                if (isCloseBook) {
                    self.mPaleCampClosing = true;
                    if (self.mContainer) self.mContainer.addClass("is-pale-closing");
                }
                self.notifyBackendButtonPressed(backEntry.id);
            });
            ui.backBtn.on("mouseenter", function () {
                if (self.mPaleCampClosing) return;
                ui.slotsBox.find(".pale-camp-btn").removeClass("is-active-preview");
                setPreview({
                    title: backPlain,
                    cost: "快捷键：Esc",
                    desc: isCloseBook ? "合上亡者账簿并返回世界地图。" : "返回上一级营地或古堡管理界面。"
                });
            });
        } else {
            ui.backActionId = null;
            ui.backBtn.addClass("is-disabled").text("—");
        }

        // Bind Esc shortcut safely (yields to promotion animation if playing)
        if (this.mPaleCampEscHandler) {
            window.removeEventListener("keydown", this.mPaleCampEscHandler, false);
        }
        this.mPaleCampEscHandler = function (ev) {
            var code = ev.keyCode || ev.which;
            if (code !== 27) return;
            if (self.mPaleCampClosing) return;
            if (!self.mIsVisible || !self.mContainer || !self.mContainer.hasClass("pale-camp-mode")) return;
            if (self.mPalePromoState) return;
            if (ui.backActionId !== null) {
                ev.preventDefault();
                ev.stopPropagation();
                if (ui.backBtn && ui.backBtn.text() === "合上账簿") {
                    self.mPaleCampClosing = true;
                    self.mContainer.addClass("is-pale-closing");
                }
                self.notifyBackendButtonPressed(ui.backActionId);
            }
        };
        window.addEventListener("keydown", this.mPaleCampEscHandler, false);

        // Configure pagination (either backend-paged recruit pool or instant 9-item frontend paging)
        ui.backendPaged = !!(backendPrev || backendNext || backendPageHint);
        ui.totalPages = ui.backendPaged ? 2 : Math.max(1, Math.ceil(actionItems.length / PALE_PAGE_SIZE));
        ui.curPage = 0;

        ui.renderPage = function (pageIdx) {
            ui.curPage = Math.max(0, Math.min(pageIdx, ui.totalPages - 1));
            ui.slotsBox.empty();

            var start = ui.backendPaged ? 0 : (ui.curPage * PALE_PAGE_SIZE);
            var slice = actionItems.slice(start, start + PALE_PAGE_SIZE);

            for (var s = 0; s < PALE_PAGE_SIZE; ++s) {
                if (s < slice.length) {
                    (function (act, slotIdx) {
                        var btn = $('<div class="ui-control button pale-camp-btn"/>').text(act.shortLabel);
                        if (slotIdx === 0) btn.addClass("is-active-preview");
                        btn.on("mouseenter", function () {
                            if (self.mPaleCampClosing) return;
                            ui.slotsBox.find(".pale-camp-btn").removeClass("is-active-preview");
                            btn.addClass("is-active-preview");
                            setPreview(act);
                        });
                        btn.on("click", function () {
                            if (self.mPaleCampClosing) return;
                            self.notifyBackendButtonPressed(act.id);
                        });
                        ui.slotsBox.append(btn);
                    }(slice[s], s));
                } else {
                    ui.slotsBox.append($('<div class="pale-camp-slot-empty"/>'));
                }
            }

            setPreview(slice.length > 0 ? slice[0] : null);

            ui.prevBtn.off("click");
            ui.nextBtn.off("click");

            if (ui.backendPaged) {
                ui.pageInd.text(backendPageHint || ((backendPrev ? "2" : "1") + " / 2"));
                if (backendPrev) {
                    ui.prevBtn.removeClass("is-disabled").on("click", function () {
                        self.notifyBackendButtonPressed(backendPrev.id);
                    });
                } else {
                    ui.prevBtn.addClass("is-disabled");
                }
                if (backendNext) {
                    ui.nextBtn.removeClass("is-disabled").on("click", function () {
                        self.notifyBackendButtonPressed(backendNext.id);
                    });
                } else {
                    ui.nextBtn.addClass("is-disabled");
                }
            } else {
                ui.pageInd.text((ui.curPage + 1) + " / " + ui.totalPages);
                if (ui.curPage > 0) {
                    ui.prevBtn.removeClass("is-disabled").on("click", function () {
                        ui.renderPage(ui.curPage - 1);
                    });
                } else {
                    ui.prevBtn.addClass("is-disabled");
                }
                if (ui.curPage < ui.totalPages - 1) {
                    ui.nextBtn.removeClass("is-disabled").on("click", function () {
                        ui.renderPage(ui.curPage + 1);
                    });
                } else {
                    ui.nextBtn.addClass("is-disabled");
                }
            }
        };

        ui.renderPage(0);

        // 4-Choice Ghost T3 Promotion Compact Card Grid (activates ONLY when branch count === 4; 3-branch screens untouched)
        if (hallName === "升阶秘仪" && actionItems.length === 4) {
            var fourBranches = [];
            var allChoiceBtns = true;
            for (var fb = 0; fb < actionItems.length; ++fb) {
                var bm = actionItems[fb].shortLabel.match(/^选择\s*·\s*(.+)$/);
                if (!bm) {
                    allChoiceBtns = false;
                    break;
                }
                fourBranches.push({ name: bm[1], act: actionItems[fb], idx: fb });
            }
            if (allChoiceBtns) {
                this._renderPaleTierFourChoiceCards(ui, rawBodyText, fourBranches, setPreview);
            }
        }
    };

    var origLoadEvent = WorldEventScreen.prototype.loadEvent;
    WorldEventScreen.prototype.loadEvent = function (_data) {
        this.mPaleCampClosing = false;
        if (this.mContainer) {
            this.mContainer.removeClass("is-pale-closing");
        }
        var rawTitle = (_data && typeof _data.title === "string") ? _data.title : "";
        var metaMatch = rawTitle.match(PALE_UI_PREFIX_RE);
        if (metaMatch) {
            this.renderPaleCampEvent(_data, metaMatch);
            return;
        }
        this.exitPaleCampMode();
        return origLoadEvent.apply(this, arguments);
    };

    /* ----------------------------------------------------------------------
     * Campfire Hire Follower UI: flow + scroll wrapper for Effects & Requirements
     * Prevents multi-line follower effects from overlapping the absolute-positioned
     * Requirements header/rows while keeping the full 24.8rem middle zone usable.
     * ---------------------------------------------------------------------- */
    if (typeof WorldCampfireScreenHireDialogModule !== "undefined") {
        var origHireCreateDIV = WorldCampfireScreenHireDialogModule.prototype.createDIV;
        WorldCampfireScreenHireDialogModule.prototype.createDIV = function (_parentDiv) {
            origHireCreateDIV.call(this, _parentDiv);
            var details = this.mDetailsPanel && this.mDetailsPanel.Container;
            if (!details || details.length === 0) {
                return;
            }
            var ingRow = details.children(".row.is-ingredients-container");
            var reqRow = details.children(".row.is-requirements-container");
            if (ingRow.length > 0 && reqRow.length > 0) {
                var midScroll = $('<div class="pale-follower-mid-scroll"/>');
                midScroll.insertBefore(ingRow);
                midScroll.append(ingRow);
                midScroll.append(reqRow);
                this.mPaleFollowerMidScroll = midScroll;
            }
        };

        var origHireDestroyDIV = WorldCampfireScreenHireDialogModule.prototype.destroyDIV;
        WorldCampfireScreenHireDialogModule.prototype.destroyDIV = function () {
            this.mPaleFollowerMidScroll = null;
            origHireDestroyDIV.call(this);
        };

        var origHireUpdateDetails = WorldCampfireScreenHireDialogModule.prototype.updateDetailsPanel;
        WorldCampfireScreenHireDialogModule.prototype.updateDetailsPanel = function (_element) {
            origHireUpdateDetails.call(this, _element);
            if (this.mDetailsPanel) {
                if (this.mDetailsPanel.EffectsContainer) {
                    this.mDetailsPanel.EffectsContainer.find("td").attr("valign", "top");
                }
                if (this.mDetailsPanel.RequirementsContainer) {
                    this.mDetailsPanel.RequirementsContainer.find("td").attr("valign", "top");
                }
            }
            if (this.mPaleFollowerMidScroll && this.mPaleFollowerMidScroll.length > 0) {
                this.mPaleFollowerMidScroll.scrollTop(0);
            }
        };
    }

    // -------------------------------------------------------------------------
    // Dynamic Stylesheet Injection (pale_sovereign.css untouched; zero conflict)
    // Covers: Mount Prep Panel, 4-Choice Ghost Promotion, Tactical Charge HUD.
    // Strict Coherent GT Chrome 45 compatible CSS (no grid/gap/var/sticky).
    // -------------------------------------------------------------------------
    function ensurePaleMountsStyle() {
        if (document.getElementById("pale-mounts-ui-style")) return;
        var css = [
            /* --- Mount Prep Shell Activation --- */
            ".world-event-screen .pale-mounts-shell { display: none; }",
            ".world-event-screen.pale-camp-mode.pale-mounts-mode .pale-camp-shell,",
            ".world-event-screen.pale-camp-mode.pale-mounts-mode .pale-inspect-shell,",
            ".world-event-screen.pale-camp-mode.pale-mounts-mode .pale-hub-shell { display: none !important; }",
            ".world-event-screen.pale-camp-mode.pale-mounts-mode .pale-mounts-shell {",
            "  display: block; position: absolute; top: 0; left: 0; right: 0; bottom: 0;",
            "  overflow: hidden; background-color: #0a0c0d; color: #c8d2d0;",
            "  font-family: 'FreeUniversal', sans-serif; -webkit-user-select: none;",
            "}",
            /* Topbar + Primary Tabs */
            ".pale-mounts-topbar {",
            "  position: absolute; top: 0; left: 2.2rem; right: 2.2rem; height: 5.0rem;",
            "  border-bottom: 0.1rem solid #403728; box-sizing: border-box;",
            "}",
            ".pale-mounts-title {",
            "  position: absolute; left: 0; top: 0; height: 5.0rem; line-height: 5.0rem;",
            "  color: #dbc69c; font-size: 2.05rem; font-weight: bold; letter-spacing: 0.12em;",
            "  text-shadow: 0 0.2rem 0.6rem rgba(0,0,0,0.96);",
            "}",
            ".pale-mounts-tabs {",
            "  position: absolute; right: 0; top: 0.85rem; height: 3.3rem; font-size: 0;",
            "}",
            ".pale-mounts-tab {",
            "  display: inline-block; vertical-align: top; height: 3.3rem; line-height: 3.1rem;",
            "  padding: 0 1.6rem; margin-left: 0.6rem; box-sizing: border-box;",
            "  background-image: -webkit-linear-gradient(top, #231d17 0%, #14110e 100%);",
            "  border: 0.1rem solid #524532; color: #cfc2a6; font-size: 1.52rem; font-weight: bold;",
            "  cursor: pointer;",
            "}",
            ".pale-mounts-tab:hover { border-color: #c8a05e; color: #f4ebd2; }",
            ".pale-mounts-tab.is-active {",
            "  background-image: -webkit-linear-gradient(top, #52391c 0%, #291d13 100%);",
            "  border-color: #c8a05e; color: #f6eed8;",
            "  box-shadow: inset 0 0 1.0rem rgba(208,163,82,0.22);",
            "}",
            ".pale-mounts-badge {",
            "  display: inline-block; margin-left: 0.5rem; padding: 0.05rem 0.5rem;",
            "  font-size: 1.26rem; line-height: 1.8rem; border: 0.1rem solid #8c6a38;",
            "  background-color: rgba(46,32,14,0.85); color: #f2cf88; vertical-align: 0.08rem;",
            "}",
            ".pale-mounts-badge.is-warn { border-color: #a84848; background-color: rgba(62,18,18,0.85); color: #f6a4a4; }",
            /* Resource Strip */
            ".pale-mounts-resbar {",
            "  position: absolute; top: 5.1rem; left: 2.2rem; right: 2.2rem; height: 3.3rem;",
            "  line-height: 3.3rem; padding: 0 1.0rem; box-sizing: border-box;",
            "  background-color: #18120d; border: 0.1rem solid #2f3a3a; font-size: 1.38rem; color: #d3c4aa;",
            "  overflow: hidden; white-space: nowrap;",
            "}",
            ".pale-mounts-res-item { display: inline-block; margin-right: 1.5rem; }",
            ".pale-mounts-res-item b { color: #ecdebe; font-weight: bold; }",
            ".pale-mounts-res-item.is-cyan b { color: #86dcd3; }",
            ".pale-mounts-res-item.is-gold b { color: #ebc77a; }",
            ".pale-mounts-res-item.is-red b { color: #f08a8a; }",
            /* Body Columns */
            ".pale-mounts-body { position: absolute; top: 8.9rem; left: 2.2rem; right: 2.2rem; bottom: 5.6rem; }",
            ".pale-mounts-left {",
            "  position: absolute; top: 0; left: 0; width: 64.4rem; bottom: 0;",
            "  background-color: #0b1416; border: 0.1rem solid #444032; box-sizing: border-box;",
            "  overflow-y: auto; overflow-x: hidden; padding: 1.1rem 1.3rem;",
            "}",
            ".pale-mounts-right {",
            "  position: absolute; top: 0; right: 0; width: 45.6rem; bottom: 0;",
            "  background-color: #0b1214; border: 0.1rem solid #3e3528; box-sizing: border-box;",
            "  padding: 0.85rem 1.0rem;",
            "}",
            ".pale-mounts-left::-webkit-scrollbar { width: 0.5rem; }",
            ".pale-mounts-left::-webkit-scrollbar-track { background: rgba(8,12,14,0.65); }",
            ".pale-mounts-left::-webkit-scrollbar-thumb { background: rgba(154,136,102,0.48); }",
            /* Right Column Controls & 9-Slot List */
            ".pale-mounts-rhead { height: 3.1rem; margin-bottom: 0.5rem; font-size: 0; }",
            ".pale-mounts-rmode {",
            "  display: inline-block; vertical-align: top; height: 2.95rem; line-height: 2.75rem;",
            "  padding: 0 1.05rem; margin-right: 0.45rem; box-sizing: border-box;",
            "  background-color: #161412; border: 0.1rem solid #493e2e; color: #c7bba3;",
            "  font-size: 1.36rem; font-weight: bold; cursor: pointer;",
            "}",
            ".pale-mounts-rmode:hover { border-color: #c8a05e; color: #f2e8ce; }",
            ".pale-mounts-rmode.is-active { background-color: #52391c; border-color: #c8a05e; color: #f6eed8; }",
            ".pale-mounts-filters { height: 2.7rem; margin-bottom: 0.45rem; font-size: 0; white-space: nowrap; overflow: hidden; }",
            ".pale-mounts-fchip {",
            "  display: inline-block; vertical-align: top; height: 2.55rem; line-height: 2.35rem;",
            "  padding: 0 0.52rem; margin-right: 0.28rem; box-sizing: border-box;",
            "  background-color: #291d13; border: 0.1rem solid #61492e; color: #d3c4aa;",
            "  font-size: 1.26rem; cursor: pointer;",
            "}",
            ".pale-mounts-fchip:hover { border-color: #c8a05e; color: #f2d8a6; }",
            ".pale-mounts-fchip.is-active { background-color: #52391c; border-color: #c8a05e; color: #f2d8a6; font-weight: bold; }",
            ".pale-mounts-slots { position: absolute; top: 7.3rem; left: 1.0rem; right: 1.0rem; bottom: 4.9rem; overflow: hidden; }",
            ".pale-mounts-slots.is-no-filter { top: 4.3rem; }",
            ".pale-mounts-row {",
            "  position: relative; width: 100%; height: 4.55rem; margin-bottom: 0.48rem;",
            "  padding: 0.34rem 0.85rem; box-sizing: border-box;",
            "  background-image: -webkit-linear-gradient(top, #221c16 0%, #14110e 100%);",
            "  border: 0.1rem solid #524532; cursor: pointer; overflow: hidden;",
            "}",
            ".pale-mounts-row:hover { border-color: #c8a05e; background-image: -webkit-linear-gradient(top, #52391c 0%, #291d13 100%); }",
            ".pale-mounts-row.is-selected {",
            "  border-color: #c8a05e; background-image: -webkit-linear-gradient(top, #52391c 0%, #291d13 100%);",
            "  box-shadow: inset 0 0 1.0rem rgba(208,163,82,0.22);",
            "}",
            ".pale-mounts-row.is-dirty { border-left: 0.35rem solid #e5b862; }",
            ".pale-mounts-row.is-blocked { border-color: #5b3131; }",
            ".pale-mounts-row-empty {",
            "  width: 100%; height: 4.55rem; margin-bottom: 0.48rem; box-sizing: border-box;",
            "  background-color: rgba(14,15,16,0.58); border: 0.1rem solid #1f1c18;",
            "}",
            ".pale-mounts-row-icon {",
            "  position: absolute; left: 0.6rem; top: 0.45rem; width: 3.4rem; height: 3.4rem;",
            "  background-color: #18120d; border: 0.1rem solid #3a3428; overflow: hidden;",
            "}",
            ".pale-mounts-row-icon img { display: block; width: 100%; height: 100%; }",
            ".pale-mounts-row-main { margin-left: 4.1rem; margin-right: 0.2rem; }",
            ".pale-mounts-row-top { font-size: 1.44rem; font-weight: bold; color: #eee0c6; line-height: 1.98rem; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }",
            ".pale-mounts-row-sub { font-size: 1.28rem; color: #d3c4aa; line-height: 1.72rem; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }",
            ".pale-mounts-row-tag {",
            "  display: inline-block; padding: 0 0.42rem; margin-left: 0.4rem; font-size: 1.25rem;",
            "  line-height: 1.66rem; border: 0.1rem solid #61492e; background-color: #291d13; color: #f2d8a6;",
            "  font-weight: normal; vertical-align: 0.04rem;",
            "}",
            ".pale-mounts-row-tag.is-gold { border-color: #826a3d; background-color: #241d11; color: #edd08c; }",
            ".pale-mounts-row-tag.is-red { border-color: #873a3a; background-color: #2c1414; color: #f29a9a; }",
            ".pale-mounts-row-tag.is-green { border-color: #3d754b; background-color: #132618; color: #92e0a4; }",
            ".pale-mounts-row-tag.is-muted { border-color: #3d3a34; background-color: #191815; color: #a7a196; }",
            /* Right Pagination Bar */
            ".pale-mounts-nav { position: absolute; left: 1.0rem; right: 1.0rem; bottom: 0.75rem; height: 3.6rem; }",
            ".pale-mounts-nav-btn {",
            "  position: absolute; top: 0; width: 10.6rem; height: 3.6rem; line-height: 3.4rem;",
            "  text-align: center; box-sizing: border-box;",
            "  background-image: -webkit-linear-gradient(top, #261f18 0%, #15110e 100%);",
            "  border: 0.1rem solid #5c4e39; color: #e4d5b7; font-size: 1.46rem; font-weight: bold; cursor: pointer;",
            "}",
            ".pale-mounts-nav-btn:hover { border-color: #c8a05e; color: #f8efd8; }",
            ".pale-mounts-nav-btn.is-disabled { opacity: 0.42; pointer-events: none; cursor: default; }",
            ".pale-mounts-nav-prev { left: 0; }",
            ".pale-mounts-nav-next { right: 0; }",
            ".pale-mounts-page-ind {",
            "  position: absolute; left: 11.0rem; right: 11.0rem; top: 0; height: 3.6rem; line-height: 3.6rem;",
            "  text-align: center; color: #d8caa8; font-size: 1.48rem; font-weight: bold;",
            "}",
            /* Left Showcase & Preview */
            ".pale-m-card {",
            "  background-color: #291d13; border: 0.1rem solid #61492e; padding: 0.9rem 1.1rem;",
            "  margin-bottom: 0.85rem; box-sizing: border-box;",
            "}",
            ".pale-m-card.is-warn { border-color: #8c4040; background-color: #1b1011; }",
            ".pale-m-card.is-gold { border-color: #7c663d; background-color: #17140e; }",
            ".pale-m-head { position: relative; min-height: 6.4rem; padding-left: 6.8rem; }",
            ".pale-m-portrait {",
            "  position: absolute; left: 0; top: 0; width: 5.8rem; height: 5.8rem;",
            "  background-color: #18120d; border: 0.1rem solid #5c4e39; overflow: hidden;",
            "}",
            ".pale-m-portrait img { display: block; width: 100%; height: 100%; }",
            ".pale-m-name { font-size: 1.92rem; font-weight: bold; color: #f2e5c6; line-height: 2.45rem; }",
            ".pale-m-sub { font-size: 1.38rem; color: #d3c4aa; line-height: 2.02rem; margin-top: 0.15rem; }",
            ".pale-m-actions { margin-top: 0.65rem; font-size: 0; }",
            ".pale-m-btn {",
            "  display: inline-block; vertical-align: top; height: 3.1rem; line-height: 2.9rem;",
            "  padding: 0 1.1rem; margin: 0 0.5rem 0.45rem 0; box-sizing: border-box;",
            "  background-image: -webkit-linear-gradient(top, #272019 0%, #16120f 100%);",
            "  border: 0.1rem solid #63533b; color: #e8dac0; font-size: 1.36rem; font-weight: bold; cursor: pointer;",
            "}",
            ".pale-m-btn:hover { border-color: #c8a05e; color: #ffffff; background-image: -webkit-linear-gradient(top, #48351d 0%, #271b0f 100%); }",
            ".pale-m-btn.is-primary { border-color: #c29954; background-image: -webkit-linear-gradient(top, #664522 0%, #321f0c 100%); color: #fff0c4; }",
            ".pale-m-btn.is-danger { border-color: #8f4242; background-image: -webkit-linear-gradient(top, #341919 0%, #1f1010 100%); color: #f6b2b2; }",
            ".pale-m-btn.is-disabled { opacity: 0.42; pointer-events: none; cursor: default; }",
            ".pale-m-sec-title {",
            "  font-size: 1.50rem; font-weight: bold; color: #e6d4ae; letter-spacing: 0.05em;",
            "  border-bottom: 0.1rem solid #61492e; padding-bottom: 0.32rem; margin: 0.25rem 0 0.6rem 0;",
            "}",
            ".pale-m-split { font-size: 0; }",
            ".pale-m-half {",
            "  display: inline-block; vertical-align: top; width: 49%; box-sizing: border-box;",
            "  background-color: #18120d; border: 0.1rem solid #61492e; padding: 0.68rem 0.85rem;",
            "}",
            ".pale-m-half.is-right { margin-left: 2%; }",
            ".pale-m-bar-bg { width: 100%; height: 0.85rem; background-color: #18120d; border: 0.1rem solid #61492e; margin: 0.35rem 0; }",
            ".pale-m-bar-fill { height: 100%; background-color: #5fb8ae; }",
            ".pale-m-bar-fill.is-low { background-color: #d46565; }",
            ".pale-m-bar-fill.is-gold { background-color: #d6b267; }",
            ".pale-m-stats { font-size: 0; margin: 0.4rem 0 0.6rem 0; }",
            ".pale-m-stat {",
            "  display: inline-block; vertical-align: top; width: 32%; margin: 0 2% 0.5rem 0;",
            "  padding: 0.48rem 0.7rem; box-sizing: border-box;",
            "  background-color: #18120d; border: 0.1rem solid #61492e;",
            "}",
            ".pale-m-stat.is-col3 { margin-right: 0; }",
            ".pale-m-stat-k { font-size: 1.30rem; color: #d3c4aa; line-height: 1.72rem; }",
            ".pale-m-stat-v { font-size: 1.58rem; font-weight: bold; color: #f0e3c6; line-height: 2.08rem; }",
            ".pale-m-stat-v.is-pos { color: #83dfa0; }",
            ".pale-m-stat-v.is-neg { color: #f08e8e; }",
            ".pale-m-stat-v.is-cyan { color: #dac69e; }",
            ".pale-m-line { font-size: 1.38rem; line-height: 2.06rem; color: #d3c4aa; margin-bottom: 0.28rem; }",
            ".pale-m-line.is-warn { color: #f2a1a1; }",
            ".pale-m-line.is-pos { color: #94e2a8; }",
            ".pale-m-line.is-gold { color: #ebd08c; }",
            ".pale-m-line.is-muted { color: #c5b596; }",
            /* Footer Transaction Bar */
            ".pale-mounts-footer {",
            "  position: absolute; left: 2.2rem; right: 2.2rem; bottom: 0.9rem; height: 4.3rem;",
            "  background-color: #20170f; border: 0.1rem solid #634b32; box-sizing: border-box;",
            "  padding: 0 1.1rem;",
            "}",
            ".pale-mounts-foot-info {",
            "  position: absolute; left: 1.1rem; right: 35.0rem; top: 0.35rem; bottom: 0.3rem;",
            "  overflow: hidden; font-size: 1.36rem; line-height: 1.82rem; color: #d3c4aa;",
            "}",
            ".pale-mounts-foot-btns { position: absolute; right: 0.9rem; top: 0.55rem; font-size: 0; }",
            ".pale-mounts-foot-btn {",
            "  display: inline-block; vertical-align: top; height: 3.1rem; line-height: 2.9rem;",
            "  padding: 0 1.45rem; margin-left: 0.65rem; box-sizing: border-box;",
            "  background-image: -webkit-linear-gradient(top, #272019 0%, #16120f 100%);",
            "  border: 0.1rem solid #695840; color: #ecddbe; font-size: 1.46rem; font-weight: bold; cursor: pointer;",
            "}",
            ".pale-mounts-foot-btn:hover { border-color: #c8a05e; color: #ffffff; }",
            ".pale-mounts-foot-btn.is-apply {",
            "  background-image: -webkit-linear-gradient(top, #52391c 0%, #291d13 100%);",
            "  border-color: #c8a05e; color: #f2d8a6;",
            "}",
            ".pale-mounts-foot-btn.is-disabled { opacity: 0.4; pointer-events: none; cursor: default; }",
            /* --- 4-Choice Ghost T3 Promotion Compact Layout --- */
            ".pale-tier-4choice-head {",
            "  padding: 0.45rem 0.75rem; margin-bottom: 0.65rem;",
            "  background-color: #102024; border: 0.1rem solid #4b7e7c;",
            "  font-size: 1.38rem; color: #e8dcc2; line-height: 1.9rem;",
            "}",
            ".pale-tier-4choice-badge {",
            "  display: inline-block; margin-left: 0.65rem; padding: 0 0.55rem;",
            "  border: 0.1rem solid #82d6ce; background-color: #142f33; color: #9bf2ea;",
            "  font-size: 1.18rem; font-weight: bold;",
            "}",
            ".pale-tier-4choice-grid { font-size: 0; }",
            ".pale-tier-4choice-card {",
            "  display: inline-block; vertical-align: top; width: 49%; min-height: 12.6rem;",
            "  margin: 0 2% 0.65rem 0; padding: 0.62rem 0.78rem; box-sizing: border-box;",
            "  background-color: #0e191c; border: 0.1rem solid #3e4e4d; cursor: pointer;",
            "  overflow: hidden;",
            "}",
            ".pale-tier-4choice-card.is-even { margin-right: 0; }",
            ".pale-tier-4choice-card:hover, .pale-tier-4choice-card.is-active {",
            "  border-color: #84d6ce; background-color: #132529;",
            "  box-shadow: inset 0 0 1.2rem rgba(132,214,206,0.18);",
            "}",
            ".pale-tier-4choice-title { font-size: 1.44rem; font-weight: bold; color: #f2e4c2; line-height: 1.95rem; margin-bottom: 0.25rem; }",
            ".pale-tier-4choice-desc { font-size: 1.18rem; color: #aebfba; line-height: 1.6rem; margin-bottom: 0.35rem; }",
            ".pale-tier-4choice-stats { font-size: 1.14rem; color: #8ad8d0; line-height: 1.56rem; margin-bottom: 0.3rem; }",
            ".pale-tier-4choice-talent { font-size: 1.14rem; color: #dfc690; line-height: 1.54rem; }",
            /* Atlas 4-choice T3 override (only applies when .is-tier-4choice-grid is added) */
            ".pale-tier-grid.is-tier-4choice-grid { font-size: 0; }",
            ".pale-tier-grid.is-tier-4choice-grid > .pale-tier-card {",
            "  display: inline-block !important; vertical-align: top !important; width: 49% !important;",
            "  margin: 0 2% 0.8rem 0 !important; box-sizing: border-box !important;",
            "}",
            ".pale-tier-grid.is-tier-4choice-grid > .pale-tier-card.is-4even { margin-right: 0 !important; }",
            /* --- Universal Tactical Charge Preview HUD (Compact, High-Readability, Safe Zone) --- */
            ".pale-charge-hud {",
            "  position: fixed; top: 9.6rem; left: 30%; width: 45.0rem; max-width: 43%;",
            "  z-index: 6500; background-color: rgba(10,16,18,0.95);",
            "  border: 0.15rem solid #6d5b40; box-shadow: 0 0.6rem 2.2rem rgba(0,0,0,0.85);",
            "  padding: 0.85rem 1.05rem; box-sizing: border-box; color: #d6e2e0;",
            "  font-family: 'FreeUniversal', sans-serif; -webkit-user-select: none;",
            "}",
            ".pale-charge-hud.is-danger { border-color: #b84b4b; }",
            ".pale-charge-hud.is-caution { border-color: #c29648; }",
            ".pale-charge-hud.is-clear { border-color: #5ca89f; }",
            ".pale-charge-head { position: relative; padding-right: 3.2rem; margin-bottom: 0.55rem; }",
            ".pale-charge-title { font-size: 1.82rem; font-weight: bold; color: #f4e6c6; line-height: 2.45rem; }",
            ".pale-charge-risk {",
            "  display: inline-block; margin-left: 0.55rem; padding: 0.05rem 0.65rem; font-size: 1.44rem;",
            "  line-height: 2.05rem; font-weight: bold; border: 0.1rem solid #558a82; background-color: #12282a; color: #8ee5dc;",
            "  vertical-align: 0.06rem;",
            "}",
            ".pale-charge-risk.is-danger { border-color: #c25151; background-color: #361515; color: #ffb3b3; }",
            ".pale-charge-risk.is-caution { border-color: #c49746; background-color: #302412; color: #f5d38e; }",
            ".pale-charge-close {",
            "  position: absolute; right: 0; top: 0; width: 2.6rem; height: 2.6rem; line-height: 2.4rem;",
            "  text-align: center; border: 0.1rem solid #524532; background-color: #1a1612; color: #dfd0b0;",
            "  font-size: 1.7rem; cursor: pointer;",
            "}",
            ".pale-charge-close:hover { border-color: #84d6ce; color: #ffffff; }",
            ".pale-charge-landings { margin-bottom: 0.55rem; font-size: 0; }",
            ".pale-charge-lbtn {",
            "  display: inline-block; vertical-align: top; height: 2.85rem; line-height: 2.65rem;",
            "  padding: 0 0.78rem; margin: 0 0.4rem 0.3rem 0; box-sizing: border-box;",
            "  background-color: #141c1e; border: 0.1rem solid #3e4e4e; color: #c4d5d3;",
            "  font-size: 1.46rem; cursor: pointer;",
            "}",
            ".pale-charge-lbtn:hover { border-color: #84d6ce; color: #ffffff; }",
            ".pale-charge-lbtn.is-active { background-color: #1c393d; border-color: #86dfd6; color: #f6fffd; font-weight: bold; }",
            ".pale-charge-lbtn.is-danger { border-color: #9e4444; color: #f6b0b0; }",
            ".pale-charge-lbtn.is-caution { border-color: #9e7d3c; color: #f0d494; }",
            ".pale-charge-hint { display: inline-block; vertical-align: top; line-height: 2.85rem; margin-left: 0.35rem; font-size: 1.38rem; color: #aac0bd; }",
            ".pale-charge-metrics { font-size: 0; margin-bottom: 0.1rem; }",
            ".pale-charge-metric {",
            "  display: inline-block; vertical-align: top; width: 32.4%; margin-right: 1.4%;",
            "  padding: 0.5rem 0.65rem; box-sizing: border-box; background-color: #0e181b; border: 0.1rem solid #2f4242;",
            "}",
            ".pale-charge-metric.is-last { margin-right: 0; }",
            ".pale-charge-mk { font-size: 1.34rem; color: #b6ccc9; line-height: 1.76rem; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }",
            ".pale-charge-mv { font-size: 1.72rem; font-weight: bold; color: #f6ead0; line-height: 2.22rem; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }",
            ".pale-charge-mv.is-danger { color: #ff9e9e; }",
            ".pale-charge-mv.is-caution { color: #f3d692; }",
            ".pale-charge-mv.is-pos { color: #8ce6a6; }",
            ".pale-charge-ms { font-size: 1.28rem; color: #a8c0bd; line-height: 1.78rem; margin-top: 0.16rem; }",
            ".pale-charge-tag {",
            "  display: inline-block; padding: 0 0.38rem; margin: 0.08rem 0.32rem 0.04rem 0; font-size: 1.25rem;",
            "  line-height: 1.68rem; border: 0.1rem solid #3e6958; background-color: #11241c; color: #92e6aa;",
            "  font-weight: bold;",
            "}",
            ".pale-charge-tag.is-gold { border-color: #826a3d; background-color: #241d11; color: #f2d58f; }",
            ".pale-charge-tag.is-danger { border-color: #9e4444; background-color: #2c1414; color: #ff9f9f; }",
            ".pale-charge-tmount { margin-top: 0.45rem; padding: 0.3rem 0.65rem; background-color: #142224; border: 0.1rem solid #38585a; border-radius: 0.3rem; font-size: 1.38rem; line-height: 2.0rem; color: #d6ebe8; }",
            ".pale-charge-tmount-lbl { color: #9fc2be; margin-right: 0.35rem; }",
            ".pale-charge-tmount-val { color: #f6ead0; font-weight: bold; }",
            ".pale-charge-alerts { margin-top: 0.5rem; padding-top: 0.38rem; border-top: 0.1rem solid #263435; font-size: 1.46rem; line-height: 2.12rem; }",
            ".pale-charge-alert { margin-top: 0.16rem; }",
            ".pale-charge-alert.is-danger { color: #ff9f9f; font-weight: bold; }",
            ".pale-charge-alert.is-caution { color: #f3d692; }",
            ".world-event-screen.pale-mounts-mode .pale-mounts-shell { background: #231911 url(coui://gfx/ui/skin/dialog_background_02.png) center/100% 100% no-repeat; box-shadow: inset 0 0 2.4rem #100b06; }",
            ".pale-mounts-resbar, .pale-mounts-left, .pale-mounts-right { background: #20170f url(coui://gfx/ui/skin/dialog_panel_01.png) center/100% 100% no-repeat; border-color: #66523a; box-shadow: inset 0 0 1.25rem #110c07; }",
            ".pale-mounts-shell .pale-m-card { position: relative; box-shadow: inset 0 0 1.2rem #110b07, 0 .15rem .3rem #130c06; outline: .1rem dashed rgba(193,151,91,.23); outline-offset: -.45rem; padding: 1.12rem 1.3rem; }",
            ".pale-m-card:before,.pale-m-card:after { content: ''; position: absolute; top: .28rem; width: .5rem; height: .5rem; border-radius: 50%; background: radial-gradient(circle at 32% 24%, #dfb974, #806239 54%, #24180e 83%); box-shadow: 0 .12rem .16rem #100b08; }",
            ".pale-m-card:before { left: .25rem; } .pale-m-card:after { right: .25rem; }",
            ".pale-m-head.has-fit { min-height: 18.2rem; padding-left: 18.8rem; }",
            ".has-fit .pale-m-actions { border-top: .1rem solid #61492e; padding-top: .75rem; margin-top: 1rem; }",
            ".has-fit .pale-m-btn { padding: 0 .8rem; }",
            ".has-fit .pale-m-portrait { z-index: 2; top: 4rem; left: 5.4rem; }",
            ".pale-fit { position: absolute; top: 0; left: 0; width: 17.6rem; height: 16.2rem; background: radial-gradient(ellipse at 52% 45%, #766044, #342518 74%,#191109); box-shadow: inset 0 0 0 .14rem #493827, inset 0 0 0 .25rem #977746, inset 0 0 1.8rem #130c06; border: .15rem solid #140f0b; }",
            ".pale-fit:before { content: ''; position: absolute; left: 3.1rem; width: 10.1rem; bottom: 2.25rem; height: 2.35rem; border-radius: 50%; background: linear-gradient(#594c3c,#211e1b); border: .16rem solid #140e09; box-shadow: inset 0 -.35rem .18rem #776853,0 .35rem .6rem #17110d; }",
            ".pale-fit.is-undead { background: radial-gradient(ellipse at 52% 45%,#50625b,#282720 74%,#14120f); }",
            ".pale-fit.is-soul { box-shadow: inset 0 0 0 .14rem #746445, inset 0 0 2.6rem #387c78; }",
            ".pale-fit.is-soul .fit-label, .pale-mounts-row-tag.is-undead { color: #a7ded3; }",
            ".pale-fit-art { position: absolute; width: 17.2rem; height: 14.8rem; left: .2rem; top: -.2rem; pointer-events: none; }",
            ".pale-fit-art img,.fit-piece { position: absolute; left: 0; top: 0; width: 100%; height: 100%; }",
            ".fit-piece { background: url(coui://gfx/ui/mounts/preview/riding_layers.png) no-repeat; background-size: 900% 1200%; }",
            ".pale-fit-art .fit-rider { width: 10.4rem; height: 14.2rem; left: 2.6rem; top: -1.65rem; }",
            ".pale-fit { top:1.3rem; }",
            ".pale-fit-art.is-foot .fit-rider { top: .45rem; left: 2.8rem; }",
            ".pale-fit-art .fit-icon { width: 8rem; height: 8rem; top: 3.5rem; left: 4.5rem; }",
            ".fit-label { position: absolute; bottom: .28rem; left: .3rem; right: .3rem; text-align: center; color: #efd6a6; background: rgba(22,14,8,.88); line-height: 1.82rem; font-size: 1.3rem; overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }",
            ".pale-gauge { position: relative; margin-top: .32rem; padding: .17rem 6.6rem .17rem 0; height: 1.55rem; font-size: 1.25rem; line-height: 1.65rem; color: #e8d8b6; }",
            ".pale-gauge span { position:absolute; right:0; }",
            ".pale-gauge.grade-1,.pale-gauge.grade-0 { color:#ffaca2; }",
            ".pale-gauge .pale-m-bar-bg { position:relative; border-color:#735e41; background:#100d09; }",
            ".pale-gauge .pale-m-bar-bg:after { content:''; position:absolute; left:50%; top:0; bottom:0; border-left:.12rem solid rgba(20,12,8,.76); }",
            ".pale-gauge .pale-m-bar-fill { background:#607d3e; box-shadow: inset 0 .18rem .2rem rgba(255,248,203,.32),inset 0 -.22rem .22rem rgba(34,16,7,.38); }",
            ".pale-gauge.is-armor .pale-m-bar-fill { background:#9aa1a3; }",
            ".pale-gauge.grade-3 .pale-m-bar-fill { background:#a7ad4c; }",
            ".pale-gauge.grade-3.is-armor .pale-m-bar-fill { background:#bd9146; }",
            ".pale-gauge.grade-2 .pale-m-bar-fill { background:#e69728; }",
            ".pale-gauge.grade-2.is-armor .pale-m-bar-fill { background:#be5e28; }",
            ".pale-gauge.grade-1 .pale-m-bar-fill { background:#a6382b; }",
            ".pale-mounts-filters { height:5.65rem; }",
            ".pale-mounts-filters .fit-cycle { min-width:9.6rem; text-align:center; margin-top:.28rem; }",
            ".pale-mounts-slots { top:10rem; bottom:4.45rem; overflow-y:auto; }",
            ".pale-mounts-slots:not(.is-no-filter) .pale-mounts-row,.pale-mounts-slots:not(.is-no-filter) .pale-mounts-row-empty { margin-bottom:.18rem; }",
            ".pale-mounts-row-icon { background:#1e160e url(coui://gfx/ui/skin/inventory_slot.png) center/100% 100%; }",
            ".fit-owner { float:right; max-width:12rem; overflow:hidden; text-overflow:ellipsis; font-size:1.26rem; color:#e4bd76; }",
            ".fit-owner.is-blocked,.pale-mounts-row.is-blocked .pale-mounts-row-sub { color:#f4aaa0; }",
            ".pale-mounts-row.is-blocked { border-left:.33rem solid #963e30; }",
            ".pale-charge-hud { background-color:rgba(30,22,15,.97); }",
            ".pale-charge-hud.is-clear,.pale-charge-lbtn.is-clear { border-color:#799347; }",
            ".pale-charge-risk.is-clear,.pale-charge-lbtn.is-clear { background-color:#24301b; color:#c1e79c; }",
            ".pale-charge-lbtn.is-danger { background-color:#3d1812; color:#ffaaa1; }",
            ".pale-charge-lbtn.is-caution { background-color:#42280d; color:#ffc37a; }",
            ".pale-charge-lbtn.is-active { box-shadow:inset 0 0 0 .14rem #f1d39b; }",
            ".pale-charge-landings .pale-charge-lbtn { font-size:1.34rem; padding:0 .5rem; margin-right:.28rem; }",
            ".pale-charge-lbtn img { width:1.1rem; height:1.44rem; margin-right:.4rem; vertical-align:-.16rem; }",
            ".pale-charge-hud .pale-charge-metric, .pale-charge-hud .pale-charge-tmount { background:#1c150e; border-color:#5f492d; }",
            ".pale-charge-hud .pale-charge-mk,.pale-charge-hud .pale-charge-ms,.pale-charge-hud .pale-charge-tmount-lbl { color:#d4c4a6; }",
            ".pale-charge-alert img { width:2rem; height:2rem; margin:0 .38rem 0 .15rem; vertical-align:-.47rem; }",
            ".pale-charge-alert .impact-horse { display:inline-block; width:2rem; height:2rem; vertical-align:-.5rem; margin-right:.45rem; background:url(coui://gfx/ui/items/mounts/pale_mount_wreck_overlay_70x70.png) center/contain no-repeat, url(coui://gfx/ui/items/mounts/pale_mount_warhorse_70x70.png) center/contain no-repeat; }",
            ".pale-charge-alert.is-pos { color: #92e6aa; }"
        ].join("\n");
        var styleEl = document.createElement("style");
        styleEl.id = "pale-mounts-ui-style";
        styleEl.type = "text/css";
        styleEl.appendChild(document.createTextNode(css));
        (document.head || document.getElementsByTagName("head")[0] || document.documentElement).appendChild(styleEl);
    }

    ensurePaleMountsStyle();

    // -------------------------------------------------------------------------
    // 4-Choice Ghost T3 Promotion Layout Support (Camp Rite + Promotion Atlas)
    // Leaves all 3-branch families completely unchanged.
    // -------------------------------------------------------------------------
    WorldEventScreen.prototype._ensurePale4ChoiceAtlasPatch = function () {
        var origDraw = WorldEventScreen.prototype.drawHubTierTab;
        if (typeof origDraw !== "function" || origDraw._pale4ChoiceWrapped) return;
        var wrapped = function (_ui, _data) {
            origDraw.call(this, _ui, _data);
            if (!_ui || !_ui.body) return;
            _ui.body.find(".pale-tier-grid").each(function () {
                var grid = $(this);
                var cards = grid.children(".pale-tier-card");
                if (cards.length === 4) {
                    grid.addClass("is-tier-4choice-grid");
                    cards.each(function (idx) {
                        $(this).toggleClass("is-4even", idx % 2 === 1);
                    });
                    var prevSec = grid.prev(".pale-hub-sec");
                    if (prevSec.length > 0) {
                        var secTxt = prevSec.text();
                        if (secTxt.indexOf("4 选 1") === -1) {
                            if (secTxt.indexOf("3 选 1") !== -1) {
                                prevSec.text(secTxt.replace("3 选 1", "4 选 1"));
                            } else if (secTxt.indexOf("T3") !== -1) {
                                prevSec.text(secTxt.replace("T3 · ", "T3 · 4 选 1 · "));
                            }
                        }
                    }
                }
            });
        };
        wrapped._pale4ChoiceWrapped = true;
        WorldEventScreen.prototype.drawHubTierTab = wrapped;
    };

    WorldEventScreen.prototype._renderPaleTierFourChoiceCards = function (_ui, _rawBodyText, _branches, _setPreview) {
        var self = this;
        var firstLine = String(_rawBodyText || "").split(/\r?\n/)[0] || "";
        var headerHtml =
            '<div class="pale-tier-4choice-head">' +
                '<span>' + paleEscapeHtml(paleStripBBCode(firstLine)) + '</span>' +
                '<span class="pale-tier-4choice-badge">高阶分支 · 4 选 1</span>' +
            '</div>';
        var grid = $('<div class="pale-tier-4choice-grid"/>');

        for (var i = 0; i < _branches.length; ++i) {
            (function (bObj, idx) {
                var escaped = bObj.name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
                var re = new RegExp("【" + escaped + "】([\\s\\S]*?)(?=\\n\\n【|\\n\\n升阶将|$)");
                var m = String(_rawBodyText || "").match(re);
                var lines = m ? m[1].split(/\r?\n/) : [];
                var descLine = lines.length > 0 ? paleStripBBCode(lines[0]) : "";
                var statLine = lines.length > 1 ? paleStripBBCode(lines[1]) : "";
                var talentLines = [];
                for (var t = 2; t < lines.length; ++t) {
                    var tl = paleStripBBCode(lines[t]);
                    if (tl) talentLines.push(tl);
                }
                var card = $('<div class="pale-tier-4choice-card' + (idx % 2 === 1 ? ' is-even' : '') + (idx === 0 ? ' is-active' : '') + '"/>');
                card.html(
                    '<div class="pale-tier-4choice-title">【' + paleEscapeHtml(bObj.name) + '】</div>' +
                    (descLine ? ('<div class="pale-tier-4choice-desc">' + paleEscapeHtml(descLine) + '</div>') : '') +
                    (statLine ? ('<div class="pale-tier-4choice-stats">' + paleEscapeHtml(statLine) + '</div>') : '') +
                    (talentLines.length > 0 ? ('<div class="pale-tier-4choice-talent">' + paleEscapeHtml(talentLines.join(" ｜ ")) + '</div>') : '')
                );
                card.on("mouseenter", function () {
                    if (self.mPaleCampClosing) return;
                    grid.find(".pale-tier-4choice-card").removeClass("is-active");
                    card.addClass("is-active");
                    _ui.slotsBox.find(".pale-camp-btn").removeClass("is-active-preview").eq(idx).addClass("is-active-preview");
                    _setPreview(bObj.act);
                });
                card.on("click", function () {
                    if (self.mPaleCampClosing) return;
                    self.notifyBackendButtonPressed(bObj.act.id);
                });
                grid.append(card);
            }(_branches[i], i));
        }

        _ui.scrollBox.empty().append(headerHtml).append(grid);
        _ui.slotsBox.find(".pale-camp-btn").each(function (btnIdx) {
            $(this).on("mouseenter", function () {
                grid.find(".pale-tier-4choice-card").removeClass("is-active").eq(btnIdx).addClass("is-active");
            });
        });
    };

    // -------------------------------------------------------------------------
    // Pale Sovereign Camp Mount Prep Panel (§4.10)
    // Two-column widescreen layout, strictly 9 items/page, 3 tabs (名册/棺椁/仓库),
    // full draft transaction preview + atomic Apply / zero-side-effect Cancel.
    // -------------------------------------------------------------------------
    // The sheet uses three 172 x 148 cells per mount, aligned at (80, 74).
    function mpGauge(value, max, armor) {
        var ratio = max > 0 ? Math.max(0, Math.min(1, value / max)) : 0;
        var grade = ratio === 0 ? 0 : Math.ceil(ratio * 4);
        var names = armor ? ["破甲", "危急", "破损", "磨损", "完好"] : ["残骸 · 禁骑", "危急", "受伤", "轻伤", "良好"];
        return '<div class="pale-gauge' + (armor ? ' is-armor' : '') + ' grade-' + grade + '">' +
            '<span>' + names[grade] + '</span><div class="pale-m-bar-bg"><div class="pale-m-bar-fill" style="width:' +
            (100 * ratio) + '%"></div></div></div>';
    }

    function mpBoundArmor(rec) {
        if (!rec || !rec.armorID) return null;
        return { uid: rec.armorUID, armorID: rec.armorID, classKey: rec.armorClass, className: rec.armorClassName,
            name: rec.armorName, val: rec.armorVal, maxVal: rec.armorMax, condition: rec.armorCondition,
            shortUid: rec.armorShortUid, locked: rec.armorLocked };
    }

    function mpCoffinFit(cof, edit, maps) {
        var rec = cof.boundMount;
        if (edit && edit.MountUID) rec = maps.mounts[edit.MountUID] ? maps.mounts[edit.MountUID].rec : null;
        if (edit && edit.Action) rec = null;
        return { rec: rec, armor: edit && edit.ArmorUID ? maps.armors[edit.ArmorUID] : mpBoundArmor(rec),
            rides: edit && typeof edit.Rides === "boolean" ? edit.Rides : cof.rides };
    }

    function mpShowcase(card, snap, rec, armor, rides, portrait, spectral) {
        var mounted = rec && rides && !rec.wreck && rec.dur > 0;
        var spirit = mounted && spectral && rec.family === "horse";
        var ids = Object.keys(snap.mountCatalog || {}).sort();
        var idx = spirit ? 34 : (mounted ? ids.indexOf(rec.mountID) : -1);
        var root = "coui://gfx/ui/mounts/preview/";
        var frame = $('<div class="pale-fit"/>');
        var head = card.find(".pale-m-head").addClass("has-fit");
        var fallback = head.find(".pale-m-portrait").hide();
        var art = $('<div class="pale-fit-art"/>').appendTo(frame);
        if (mounted) {
            // 74 px preview origin minus 71 px portrait origin minus seat Y.
            var seatY = spirit ? 26 : ({horse:27, camel:28, wolf:17, boar:21})[rec.family] || 20;
            art.addClass("is-mounted");
        }
        if (mounted && rec.undead) frame.addClass("is-undead");
        if (mounted && rec.undead && snap.resources && snap.resources.IsPaleOrigin) frame.addClass("is-soul");
        function image(path, cls) {
            if (!path) return;
            var img = $('<img/>').addClass(cls);
            if (cls === "fit-rider" && mounted) img.css("top", ((3 - seatY) / 10) + "rem");
            img.on("error", function () {
                $(this).remove();
                if (cls === "fit-rider") fallback.show();
            }).attr("src", path).appendTo(art);
        }
        function piece(i) {
            var col = 3 * (idx % 3) + i;
            var row = Math.floor(idx / 3);
            $('<div class="fit-piece"/>').css("background-position", (col * 100 / 8) + "% " + (row * 100 / 11) + "%").appendTo(art);
        }
        function barding(side) {
            if (!armor || spirit || !armor.armorID || !/^[a-z0-9_]+$/.test(armor.armorID)) return;
            var id = armor.armorID;
            if (/beast_armor$/.test(id) && /^(wolf|hyena|hellhound)$/.test(rec.family)) id += "_" + rec.family;
            var broken = armor.maxVal > 0 && armor.val * 2 <= armor.maxVal;
            image(root + id + "_" + side + (broken ? "_damaged" : "") + ".png", "fit-armor");
        }
        if (mounted && idx >= 0 && ids.length === 34) {
            piece(0);
            barding("back");
            image(portrait, "fit-rider");
            piece(1);
            barding("front");
            if (!spirit && rec.dur * 2 <= rec.durMax) piece(2);
        } else if (mounted) {
            image(paleResolveIconUrl(rec.icon), "fit-icon");
        } else if (portrait) {
            art.addClass("is-foot");
            image(portrait, "fit-rider");
        } else {
            image(rec ? paleResolveIconUrl(rec.icon) : fallback.find("img").attr("src"), "fit-icon");
            if (rec && (rec.wreck || rec.dur <= 0)) image("coui://gfx/ui/items/mounts/pale_mount_wreck_overlay_70x70.png", "fit-icon");
        }
        var label = mounted ? (spirit ? "幽灵战马" : rec.name) : (rec && (rec.wreck || rec.dur <= 0) ? "残骸 · 禁骑" : "步战");
        frame.append($('<div class="fit-label"/>').text(label));
        head.prepend(frame);
        if (!portrait && rec) {
            head.append(mpGauge(rec.dur, rec.durMax, false));
            if (armor) head.append(mpGauge(armor.val, armor.maxVal, true));
        }
    }

    function mpListRow(row, rec, armor, holder, reason, rider, families) {
        var mode = "";
        for (var i = 0; i < families.length; ++i) {
            var family = families[i];
            if (family.id !== rec.family) continue;
            if (family.light === "always") mode = "轻骑";
            else if (family.light === "never" || (armor && armor.classKey !== "light")) mode = "重骑";
            else mode = rider ? (rider.weight > 30 ? "重骑" : "轻骑") : "依骑手甲重";
        }
        var rank = ["", "Ⅰ", "Ⅱ", "Ⅲ", "Ⅳ"][rec.tier] || rec.tier;
        var status = reason ? (rec.wreck ? "残骸" : "不可骑") : (holder || "未分配");
        row.mount = rec;
        row.assigned = !!holder;
        row.repair = rec.wreck || rec.dur < rec.durMax || !!(armor && armor.val < armor.maxVal);
        row.top = '<span class="fit-owner' + (reason ? ' is-blocked' : '') + '">' + paleEscapeHtml(status) + '</span>' +
            paleEscapeHtml(rec.name) + '<span class="pale-mounts-row-tag' + (rec.undead ? ' is-undead' : '') + '">' +
            paleEscapeHtml(rec.familyName + " " + rank) + '</span>';
        row.sub = reason || ("耐久 " + rec.dur + "/" + rec.durMax + " · " + (armor ? armor.name : "无甲") + " · " + mode +
            (rec.isPetOrigin ? " · 宠物" : ""));
        row.tip = rec.name + " · " + status + " · " + row.sub + " · " + rec.shortUid;
        return row;
    }

    function mpFilterRows(rows, ui) {
        var result = rows.filter(function (r) {
            var m = r.mount;
            if (!m) return true;
            if (ui.life === "undead" && !m.undead || ui.life === "living" && m.undead) return false;
            if (ui.assignment === "busy") return r.assigned;
            if (ui.assignment === "free") return !r.assigned;
            return ui.assignment !== "repair" || r.repair;
        });
        if (ui.order !== "default") result.sort(function (a, b) {
            var x = a.mount, y = b.mount, diff;
            if (ui.order === "tier") diff = y.tier - x.tier;
            if (ui.order === "dur") diff = x.dur / Math.max(1, x.durMax) - y.dur / Math.max(1, y.durMax);
            if (ui.order === "family") diff = x.familyName.localeCompare(y.familyName) || y.tier - x.tier;
            return diff || String(x.uid).localeCompare(String(y.uid));
        });
        return result;
    }

    function mpCycleFilter(ui, key, options, refresh) {
        var pos = 0;
        for (var i = 0; i < options.length; ++i) if (options[i][0] === ui[key]) pos = i;
        var el = $('<div class="pale-mounts-fchip fit-cycle"/>').toggleClass("is-active", pos !== 0);
        el.text(options[pos][1] + "  ▸").on("click", function () {
            ui[key] = options[(pos + 1) % options.length][0];
            ui.page = 0;
            refresh();
        });
        ui.rFilters.append(el);
    }


    function mpCheckArmorCompat(mountDef, armorDef) {
        if (!mountDef || !armorDef) return "数据不完整";
        if (armorDef.families && armorDef.families.indexOf(mountDef.family) === -1) {
            return "不适配" + mountDef.familyName + "坐骑";
        }
        if (mountDef.tier < (armorDef.minTier || 1)) {
            return "至少需要 " + armorDef.minTier + " 阶坐骑";
        }
        if (armorDef.undeadOnly && !mountDef.undead) {
            return "仅限亡灵坐骑使用";
        }
        if (armorDef.consecrated && mountDef.undead) {
            return "圣光鞍甲无法装在亡灵坐骑上";
        }
        return null;
    }

    WorldEventScreen.prototype.ensurePaleMountsUI = function () {
        if (this.mPaleMountsUI) return this.mPaleMountsUI;
        ensurePaleMountsStyle();
        var self = this;

        var shell = $('<div class="pale-mounts-shell"/>');

        var topbar = $('<div class="pale-mounts-topbar"/>');
        var titleEl = $('<div class="pale-mounts-title title-font-big">亡 者 营 地   ·   坐 骑 整 备</div>');
        var tabsEl = $('<div class="pale-mounts-tabs"/>');
        topbar.append(titleEl).append(tabsEl);

        var resbar = $('<div class="pale-mounts-resbar"/>');

        var body = $('<div class="pale-mounts-body"/>');
        var leftCol = $('<div class="pale-mounts-left"/>');
        var rightCol = $('<div class="pale-mounts-right"/>');
        var rHead = $('<div class="pale-mounts-rhead"/>');
        var rFilters = $('<div class="pale-mounts-filters"/>');
        var rSlots = $('<div class="pale-mounts-slots"/>');
        var rNav = $('<div class="pale-mounts-nav"/>');
        var prevBtn = $('<div class="pale-mounts-nav-btn pale-mounts-nav-prev">上页</div>');
        var pageInd = $('<div class="pale-mounts-page-ind">1 / 1</div>');
        var nextBtn = $('<div class="pale-mounts-nav-btn pale-mounts-nav-next">下页</div>');
        rNav.append(prevBtn).append(pageInd).append(nextBtn);
        rightCol.append(rHead).append(rFilters).append(rSlots).append(rNav);
        body.append(leftCol).append(rightCol);

        var footer = $('<div class="pale-mounts-footer"/>');
        var footInfo = $('<div class="pale-mounts-foot-info"/>');
        var footBtns = $('<div class="pale-mounts-foot-btns"/>');
        var resetBtn = $('<div class="pale-mounts-foot-btn">重置草稿</div>');
        var applyBtn = $('<div class="pale-mounts-foot-btn is-apply">应用</div>');
        var cancelBtn = $('<div class="pale-mounts-foot-btn">取消</div>');
        footBtns.append(resetBtn).append(applyBtn).append(cancelBtn);
        footer.append(footInfo).append(footBtns);

        shell.append(topbar).append(resbar).append(body).append(footer);
        this.mDialogContainer.append(shell);

        var ui = {
            shell: shell,
            titleEl: titleEl,
            tabsEl: tabsEl,
            resbar: resbar,
            leftCol: leftCol,
            rightCol: rightCol,
            rHead: rHead,
            rFilters: rFilters,
            rSlots: rSlots,
            prevBtn: prevBtn,
            pageInd: pageInd,
            nextBtn: nextBtn,
            footInfo: footInfo,
            resetBtn: resetBtn,
            applyBtn: applyBtn,
            cancelBtn: cancelBtn,
            backActionId: null,
            snapshot: null,
            draft: null,
            txPreview: null,
            broPreviewCache: {},
            activeTab: "roster",       // "roster" | "coffin" | "stash"
            rightMode: "list",         // "list" | "pick_mount" | "pick_armor" | "armors" | "queue"
            familyFilter: "all",
            onlyEligible: false,
            life: "all", assignment: "all", order: "default",
            selectedBroId: null,
            selectedCoffinKey: null,
            selectedStashMountUid: null,
            page: 0,
            totalPages: 1,
            applying: false,
            toast: "",
            toastError: false,
            previewSeq: 0
        };

        rightCol.on("wheel mousewheel", function (ev) {
            if (ui.totalPages <= 1) return;
            var oe = ev.originalEvent || ev;
            var delta = oe.deltaY !== undefined ? oe.deltaY : -(oe.wheelDelta || 0);
            if (delta > 0 && ui.page < ui.totalPages - 1) {
                ui.page += 1;
                self._mpRenderRight(ui);
            } else if (delta < 0 && ui.page > 0) {
                ui.page -= 1;
                self._mpRenderRight(ui);
            }
        });

        resetBtn.on("click", function () {
            if (ui.applying || !ui.snapshot) return;
            self._mpResetDraft(ui);
            ui.toast = "已重置所有未应用的草稿变更。";
            ui.toastError = false;
            self._mpRenderAll(ui);
        });

        cancelBtn.on("click", function () {
            if (ui.applying) return;
            self._mpCancelAndBack(ui);
        });

        applyBtn.on("click", function () {
            if (ui.applying || !ui.snapshot || !ui.draft) return;
            self._mpApplyDraft(ui);
        });

        this.mPaleMountsUI = ui;
        return ui;
    };

    WorldEventScreen.prototype._mpResetDraft = function (_ui) {
        _ui.draft = { bros: {}, coffins: {}, stashMounts: {} };
        ++_ui.previewSeq;
        _ui.txPreview = null;
        _ui.broPreviewCache = {};
    };

    WorldEventScreen.prototype._mpCancelAndBack = function (_ui) {
        this._mpResetDraft(_ui);
        _ui.applying = false;
        if (_ui.backActionId !== null) {
            this.notifyBackendButtonPressed(_ui.backActionId);
        } else {
            this.exitPaleCampMode();
        }
    };

    WorldEventScreen.prototype._mpBuildMaps = function (_snap) {
        var mounts = {};
        var armors = {};
        var bros = {};
        var coffins = {};
        var i, item;
        var broList = (_snap && jQuery.isArray(_snap.brothers)) ? _snap.brothers : [];
        for (i = 0; i < broList.length; ++i) {
            item = broList[i];
            bros[item.id] = item;
            if (item.boundMount && item.boundMount.uid) {
                mounts[item.boundMount.uid] = { rec: item.boundMount, loc: "bro", ownerBroId: item.id, ownerName: item.name };
                if (item.boundMount.armorUID) {
                    armors[item.boundMount.armorUID] = {
                        uid: item.boundMount.armorUID, shortUid: item.boundMount.armorShortUid,
                        armorID: item.boundMount.armorID, name: item.boundMount.armorName,
                        classKey: item.boundMount.armorClass, className: item.boundMount.armorClassName,
                        val: item.boundMount.armorVal, maxVal: item.boundMount.armorMax,
                        condition: item.boundMount.armorCondition, icon: item.boundMount.armorIcon,
                        loc: "mount", hostMountUid: item.boundMount.uid, locked: !!item.boundMount.armorLocked
                    };
                }
            }
        }
        var smList = (_snap && jQuery.isArray(_snap.stashMounts)) ? _snap.stashMounts : [];
        for (i = 0; i < smList.length; ++i) {
            item = smList[i];
            if (item && item.uid && !mounts[item.uid]) {
                mounts[item.uid] = { rec: item, loc: "stash", ownerBroId: 0, ownerName: "仓库" };
                if (item.armorUID && !armors[item.armorUID]) {
                    armors[item.armorUID] = {
                        uid: item.armorUID, shortUid: item.armorShortUid,
                        armorID: item.armorID, name: item.armorName,
                        classKey: item.armorClass, className: item.armorClassName,
                        val: item.armorVal, maxVal: item.armorMax,
                        condition: item.armorCondition, icon: item.armorIcon,
                        loc: "mount", hostMountUid: item.uid, locked: !!item.armorLocked
                    };
                }
            }
        }
        var saList = (_snap && jQuery.isArray(_snap.stashArmors)) ? _snap.stashArmors : [];
        for (i = 0; i < saList.length; ++i) {
            item = saList[i];
            if (item && item.uid && !armors[item.uid]) {
                armors[item.uid] = {
                    uid: item.uid, shortUid: item.shortUid,
                    armorID: item.armorID, name: item.name,
                    classKey: item.classKey, className: item.className,
                    val: item.val, maxVal: item.maxVal,
                    condition: item.condition, icon: item.icon,
                    loc: "stash", hostMountUid: "", locked: false
                };
            }
        }
        var cList = (_snap && jQuery.isArray(_snap.coffins)) ? _snap.coffins : [];
        for (i = 0; i < cList.length; ++i) {
            coffins[cList[i].coffinKey] = cList[i];
        }
        return { mounts: mounts, armors: armors, bros: bros, coffins: coffins };
    };

    WorldEventScreen.prototype._mpGetBroEffective = function (_ui, _bro) {
        var origMountUid = (_bro.boundMount && _bro.boundMount.uid) ? _bro.boundMount.uid : "";
        var origArmorUid = (_bro.boundMount && _bro.boundMount.armorUID) ? _bro.boundMount.armorUID : "";
        var origRides = _bro.boundMount ? !!_bro.rides : true;
        var ed = (_ui.draft && _ui.draft.bros) ? _ui.draft.bros[String(_bro.id)] : null;
        if (!ed) {
            return {
                mountUid: origMountUid,
                rides: origRides,
                armorUid: origArmorUid,
                keepOldArmorOnOldMount: true,
                dirty: false
            };
        }
        var dirty = (ed.mountUid !== origMountUid) || (ed.rides !== origRides) || (ed.mountUid !== "" && ed.armorUid !== origArmorUid);
        return {
            mountUid: ed.mountUid,
            rides: ed.rides,
            armorUid: ed.armorUid,
            keepOldArmorOnOldMount: ed.keepOldArmorOnOldMount !== false,
            dirty: dirty
        };
    };

    WorldEventScreen.prototype._mpGetStashMountArmorEffective = function (_ui, _sm) {
        var ed = (_ui.draft && _ui.draft.stashMounts) ? _ui.draft.stashMounts[_sm.uid] : null;
        if (!ed) return { armorUid: _sm.armorUID || "", dirty: false };
        return { armorUid: ed.armorUid || "", dirty: (ed.armorUid || "") !== (_sm.armorUID || "") };
    };

    WorldEventScreen.prototype._mpBuildPayload = function (_ui) {
        var brosArr = [];
        var stashArr = [];
        var cofArr = [];
        var k;
        if (_ui.draft) {
            for (k in _ui.draft.bros) {
                if (_ui.draft.bros.hasOwnProperty(k)) {
                    var b = _ui.draft.bros[k];
                    brosArr.push({
                        BroID: b.broId,
                        MountUID: b.mountUid || "",
                        Rides: !!b.rides,
                        ArmorUID: b.armorUid || "",
                        KeepOldArmorOnOldMount: b.keepOldArmorOnOldMount !== false
                    });
                }
            }
            for (k in _ui.draft.stashMounts) {
                if (_ui.draft.stashMounts.hasOwnProperty(k)) {
                    var sm = _ui.draft.stashMounts[k];
                    stashArr.push({ MountUID: sm.mountUid, ArmorUID: sm.armorUid || "" });
                }
            }
            for (k in _ui.draft.coffins) {
                if (_ui.draft.coffins.hasOwnProperty(k)) {
                    cofArr.push(_ui.draft.coffins[k]);
                }
            }
        }
        return {
            Epoch: _ui.snapshot ? _ui.snapshot.epoch : 0,
            Bros: brosArr,
            StashMounts: stashArr,
            Coffins: cofArr
        };
    };

    WorldEventScreen.prototype._mpRefreshServerPreview = function (_ui) {
        var self = this;
        if (!this.mSQHandle || !_ui.snapshot) return;
        var seq = ++_ui.previewSeq;
        _ui.txPreview = null;
        var payload = this._mpBuildPayload(_ui);
        SQ.call(this.mSQHandle, "onPaleMountsPreview", payload, function (resp) {
            if (_ui.previewSeq !== seq) return;
            _ui.txPreview = resp || null;
            self._mpRenderResbar(_ui);
            self._mpRenderFooter(_ui);
        });
        if (_ui.activeTab === "roster" && _ui.selectedBroId !== null) {
            var maps = this._mpBuildMaps(_ui.snapshot);
            var bro = maps.bros[_ui.selectedBroId];
            if (bro) {
                var eff = this._mpGetBroEffective(_ui, bro);
                var cacheKey = bro.id + "|" + eff.mountUid + "|" + eff.armorUid + "|" + (eff.rides ? "1" : "0");
                if (!_ui.broPreviewCache[cacheKey]) {
                    var cache = _ui.broPreviewCache;
                    SQ.call(this.mSQHandle, "onPaleMountsBroPreview", {
                        broId: bro.id, mountUid: eff.mountUid, armorUid: eff.armorUid, rides: eff.rides
                    }, function (pResp) {
                        if (!pResp) return;
                        if (_ui.broPreviewCache !== cache) return;
                        _ui.broPreviewCache[cacheKey] = pResp;
                        if (_ui.activeTab === "roster" && _ui.selectedBroId === bro.id) {
                            self._mpRenderLeft(_ui);
                        }
                    });
                }
            }
        }
    };

    WorldEventScreen.prototype._mpMutateBroDraft = function (_ui, _bro, _mutator) {
        var eff = this._mpGetBroEffective(_ui, _bro);
        var next = {
            broId: _bro.id,
            mountUid: eff.mountUid,
            rides: eff.rides,
            armorUid: eff.armorUid,
            keepOldArmorOnOldMount: eff.keepOldArmorOnOldMount
        };
        _mutator(next);
        var origMountUid = (_bro.boundMount && _bro.boundMount.uid) ? _bro.boundMount.uid : "";
        var origArmorUid = (_bro.boundMount && _bro.boundMount.armorUID) ? _bro.boundMount.armorUID : "";
        var origRides = _bro.boundMount ? !!_bro.rides : true;
        if (next.mountUid === origMountUid && next.rides === origRides && (next.mountUid === "" || next.armorUid === origArmorUid)) {
            delete _ui.draft.bros[String(_bro.id)];
        } else {
            _ui.draft.bros[String(_bro.id)] = next;
        }
        _ui.toast = "";
        this._mpRefreshServerPreview(_ui);
        this._mpRenderAll(_ui);
    };

    WorldEventScreen.prototype._mpMutateStashArmor = function (_ui, _sm, _newArmorUid) {
        if ((_newArmorUid || "") === (_sm.armorUID || "")) {
            delete _ui.draft.stashMounts[_sm.uid];
        } else {
            _ui.draft.stashMounts[_sm.uid] = { mountUid: _sm.uid, armorUid: _newArmorUid || "" };
        }
        _ui.toast = "";
        this._mpRefreshServerPreview(_ui);
        this._mpRenderAll(_ui);
    };

    WorldEventScreen.prototype._mpApplyDraft = function (_ui) {
        var self = this;
        if (!this.mSQHandle || _ui.applying) return;
        var payload = this._mpBuildPayload(_ui);
        if (payload.Bros.length === 0 && payload.StashMounts.length === 0 && payload.Coffins.length === 0) {
            _ui.toast = "当前没有待应用的变更。";
            _ui.toastError = false;
            this._mpRenderFooter(_ui);
            return;
        }
        _ui.applying = true;
        _ui.toast = "正在校验并原子应用坐骑整备…";
        _ui.toastError = false;
        this._mpRenderFooter(_ui);
        SQ.call(this.mSQHandle, "onPaleMountsApply", payload, function (resp) {
            _ui.applying = false;
            if (!self.mContainer || !self.mContainer.hasClass("pale-mounts-mode")) return;
            if (resp && resp.ok) {
                if (resp.snapshot) _ui.snapshot = resp.snapshot;
                self._mpResetDraft(_ui);
                _ui.rightMode = "list";
                _ui.toast = resp.message || "坐骑整备已应用。";
                _ui.toastError = false;
                self._mpRenderAll(_ui);
            } else {
                _ui.toast = (resp && resp.error) ? resp.error : "应用失败，未作任何改动。";
                _ui.toastError = true;
                self._mpRenderFooter(_ui);
            }
        });
    };

    WorldEventScreen.prototype._mpRunImmediateAction = function (_ui, _sqMethod, _arg) {
        var self = this;
        if (!this.mSQHandle || _ui.applying) return;
        _ui.applying = true;
        _ui.toast = "正在执行操作…";
        _ui.toastError = false;
        this._mpRenderFooter(_ui);
        SQ.call(this.mSQHandle, _sqMethod, _arg, function (resp) {
            _ui.applying = false;
            if (!self.mContainer || !self.mContainer.hasClass("pale-mounts-mode")) return;
            if (resp && resp.snapshot) {
                _ui.snapshot = resp.snapshot;
                self._mpResetDraft(_ui);
            }
            _ui.toast = (resp && (resp.message || resp.error)) ? (resp.message || resp.error) : "操作已返回。";
            _ui.toastError = !(resp && resp.ok);
            self._mpRenderAll(_ui);
        });
    };

    WorldEventScreen.prototype._mpRenderTabs = function (_ui) {
        var self = this;
        var snap = _ui.snapshot || {};
        var pendCnt = (snap.pending && snap.pending.length) ? snap.pending.length : 0;
        var carCnt = (snap.carrion && snap.carrion.length) ? snap.carrion.length : 0;
        var defs = [
            { key: "roster", label: "名册", count: (snap.brothers || []).length },
            { key: "coffin", label: "棺椁", count: (snap.coffins || []).length },
            { key: "stash", label: "仓库", count: (snap.stashMounts || []).length + (snap.stashArmors || []).length, extra: (pendCnt + carCnt) }
        ];
        _ui.tabsEl.empty();
        for (var i = 0; i < defs.length; ++i) {
            (function (d) {
                var btn = $('<div class="pale-mounts-tab' + (_ui.activeTab === d.key ? ' is-active' : '') + '"/>');
                var h = d.label + '（' + d.count + '）';
                if (d.key === "stash" && pendCnt > 0) {
                    h += '<span class="pale-mounts-badge">待领 ' + pendCnt + '</span>';
                }
                if (d.key === "stash" && carCnt > 0) {
                    h += '<span class="pale-mounts-badge is-warn">待收殓 ' + carCnt + '</span>';
                }
                btn.html(h);
                btn.on("click", function () {
                    if (_ui.activeTab === d.key) return;
                    _ui.activeTab = d.key;
                    _ui.rightMode = "list";
                    _ui.page = 0;
                    self._mpRenderAll(_ui);
                });
                _ui.tabsEl.append(btn);
            }(defs[i]));
        }
    };

    WorldEventScreen.prototype._mpRenderResbar = function (_ui) {
        var res = (_ui.snapshot && _ui.snapshot.resources) ? _ui.snapshot.resources : {};
        var tx = _ui.txPreview;
        var emptyNow = res.EmptySlots || 0;
        var emptyHtml = String(emptyNow) + " / " + (res.StashCap || 0);
        var emptyCls = "";
        if (tx && typeof tx.emptySlotsAfter === "number" && tx.netStashDelta !== 0) {
            emptyHtml = emptyNow + " → " + tx.emptySlotsAfter + " / " + (res.StashCap || 0);
            emptyCls = tx.emptySlotsAfter < 0 ? " is-red" : " is-cyan";
        }
        var parts = [
            '<span class="pale-mounts-res-item' + emptyCls + '">仓库空位 <b>' + emptyHtml + '</b></span>',
            '<span class="pale-mounts-res-item is-gold">克朗 <b>' + (res.Money || 0) + '</b></span>',
            '<span class="pale-mounts-res-item is-cyan">古代魂玉 <b>' + (res.Jade || 0) + '</b></span>',
            '<span class="pale-mounts-res-item is-gold">缚魂锁链 <b>' + (res.Chains || 0) + '</b></span>'
        ];
        if (res.IsPaleOrigin) {
            parts.push('<span class="pale-mounts-res-item">防腐尸骸 <b>' + (res.Reserve || 0) + ' / ' + (res.ReserveCap || 0) + '</b></span>');
        }
        if (res.PendingCount > 0) {
            parts.push('<span class="pale-mounts-res-item is-gold">满仓待领 <b>' + res.PendingCount + '</b></span>');
        }
        if (res.CarrionCount > 0) {
            parts.push('<span class="pale-mounts-res-item is-red">待收殓 <b>' + res.CarrionCount + '</b></span>');
        }
        _ui.resbar.html(parts.join(""));
    };

    WorldEventScreen.prototype._mpRenderPreviewCardHtml = function (prev) {
        if (!prev) return "";
        var modeCls = prev.modeKey === "wreck" ? "is-red" : (prev.riding ? (prev.light ? "is-cyan" : "is-gold") : "is-muted");
        var ramTxt = "—";
        if (prev.ramSteps && prev.ramSteps.length > 0) {
            var rParts = [];
            for (var r = 0; r < prev.ramSteps.length; ++r) {
                rParts.push(prev.ramSteps[r].dist + "格 " + prev.ramSteps[r].total);
            }
            ramTxt = rParts.join(" · ");
        }
        var statsHtml =
            '<div class="pale-m-stats">' +
                '<div class="pale-m-stat"><div class="pale-m-stat-k">触及加成</div><div class="pale-m-stat-v ' + (prev.reachBonus > 0 ? 'is-pos' : '') + '">' + (prev.reachBonus > 0 ? ('+' + prev.reachBonus) : '0') + '</div></div>' +
                '<div class="pale-m-stat"><div class="pale-m-stat-k">远程防御</div><div class="pale-m-stat-v ' + (prev.rdefDelta < 0 ? 'is-neg' : '') + '">' + (prev.rdefDelta < 0 ? prev.rdefDelta : '0') + '</div></div>' +
                '<div class="pale-m-stat is-col3"><div class="pale-m-stat-k">近战防御 / 主动</div><div class="pale-m-stat-v is-cyan">' + (prev.mdefDelta > 0 ? ('+' + prev.mdefDelta) : '0') + ' / ' + (prev.initDelta >= 0 ? ('+' + prev.initDelta) : prev.initDelta) + '</div></div>' +
                '<div class="pale-m-stat"><div class="pale-m-stat-k">承伤分摊</div><div class="pale-m-stat-v">' + (prev.share > 0 ? (prev.share + '%') : '—') + '</div></div>' +
                '<div class="pale-m-stat"><div class="pale-m-stat-k">冲锋距离 / 耗费</div><div class="pale-m-stat-v">' + (prev.chargeRange > 0 ? (prev.chargeRange + '格 · ' + prev.chargeAP + 'AP/' + prev.chargeFatigue + '疲') : '无冲锋') + '</div></div>' +
                '<div class="pale-m-stat is-col3"><div class="pale-m-stat-k">坐骑预计耐久</div><div class="pale-m-stat-v is-cyan">' + (prev.durMax > 0 ? (prev.dur + ' / ' + prev.durMax) : '—') + '</div></div>' +
            '</div>';

        var lines = [];
        lines.push('<div class="pale-m-line">当前形态：<span class="pale-mounts-row-tag ' + modeCls + '">' + paleEscapeHtml(prev.modeLabel || "") + '</span>　' + paleEscapeHtml(prev.modeReason || "") + '</div>');
        if (prev.riding && prev.ramSteps && prev.ramSteps.length > 0) {
            lines.push('<div class="pale-m-line is-gold">冲撞必中预估：' + paleEscapeHtml(ramTxt) + '</div>');
        }
        lines.push('<div class="pale-m-line">机动：' + paleEscapeHtml(prev.moveNote || "") + '</div>');
        lines.push('<div class="pale-m-line">行动点税：' + paleEscapeHtml(prev.taxNote || "") + '</div>');
        if (prev.gainedSkills && prev.gainedSkills.length > 0) {
            lines.push('<div class="pale-m-line is-pos">骑乘获得：' + paleEscapeHtml(prev.gainedSkills.join("；")) + '</div>');
        }
        if (prev.disabledSkills && prev.disabledSkills.length > 0) {
            lines.push('<div class="pale-m-line is-muted">骑乘禁用：' + paleEscapeHtml(prev.disabledSkills.join("、")) + '</div>');
        }
        if (!prev.riding && prev.footRestored && prev.footRestored.length > 0) {
            lines.push('<div class="pale-m-line is-pos">步战反骑与技能恢复：' + paleEscapeHtml(prev.footRestored.join("；")) + '</div>');
        }
        if (prev.warnings && prev.warnings.length > 0) {
            for (var w = 0; w < prev.warnings.length; ++w) {
                lines.push('<div class="pale-m-line is-warn">⚠ ' + paleEscapeHtml(prev.warnings[w]) + '</div>');
            }
        }
        return '<div class="pale-m-card"><div class="pale-m-sec-title">战斗属性与技能变化对比（预览态）</div>' + statsHtml + lines.join("") + '</div>';
    };

    WorldEventScreen.prototype._mpRenderLeft = function (_ui) {
        var self = this;
        var snap = _ui.snapshot;
        _ui.leftCol.empty();
        if (!snap) {
            _ui.leftCol.html('<div class="pale-m-card">正在加载坐骑整备数据…</div>');
            return;
        }
        var maps = this._mpBuildMaps(snap);

        if (_ui.activeTab === "roster") {
            var bros = snap.brothers || [];
            if (bros.length === 0) {
                _ui.leftCol.html('<div class="pale-m-card">当前战团名册为空。</div>');
                return;
            }
            var bro = maps.bros[_ui.selectedBroId] || bros[0];
            _ui.selectedBroId = bro.id;
            var eff = this._mpGetBroEffective(_ui, bro);
            var mEntry = eff.mountUid ? maps.mounts[eff.mountUid] : null;
            var mRec = mEntry ? mEntry.rec : null;
            var aEntry = (eff.mountUid && eff.armorUid) ? maps.armors[eff.armorUid] : null;
            var cacheKey = bro.id + "|" + eff.mountUid + "|" + eff.armorUid + "|" + (eff.rides ? "1" : "0");
            if (!aEntry && mRec && mRec.armorLocked) aEntry = mpBoundArmor(mRec);
            var prev = _ui.broPreviewCache[cacheKey] || (eff.dirty ? null : bro.preview);
            if (prev && prev.durMax && mRec) mRec = $.extend({}, mRec, { dur: prev.dur, durMax: prev.durMax });

            var portUrl = bro.portrait ? (Path.PROCEDURAL + bro.portrait) : "";
            var weightOver = bro.weight > 30;
            var perks = [];
            if (bro.hasCombat) perks.push("骑战");
            if (bro.hasArchery) perks.push("骑射");
            if (bro.hasTrample) perks.push("践踏");
            if (bro.hasWheel) perks.push("回马");
            if (bro.hasHooves) perks.push("铁蹄冲阵");

            var headCard = $('<div class="pale-m-card"/>');
            headCard.html(
                '<div class="pale-m-head">' +
                    '<div class="pale-m-portrait">' + (portUrl ? ('<img src="' + paleEscapeHtml(portUrl) + '" onerror="this.style.display=\'none\'"/>') : '') + '</div>' +
                    '<div class="pale-m-name">' + paleEscapeHtml(bro.name) + (bro.title ? (' · ' + paleEscapeHtml(bro.title)) : '') + (eff.dirty ? '<span class="pale-mounts-row-tag is-gold">草稿待应用</span>' : '') + '</div>' +
                    '<div class="pale-m-sub">' +
                        paleEscapeHtml(bro.bgName || "兄弟") + ' · ' + bro.level + ' 级 ｜ 主手：' + paleEscapeHtml(bro.weaponName || "空手") +
                        ' ｜ <span style="color:' + (weightOver ? '#f49a9a' : '#e9cd95') + ';font-weight:bold;">甲重 ' + bro.weight + ' / 30' + (weightOver ? '（轻型兽超重）' : '') + '</span>' +
                    '</div>' +
                    '<div class="pale-m-sub">骑术特技：' + (perks.length > 0 ? paleEscapeHtml(perks.join("、")) : "无") + (bro.isSpectral ? ' ｜ <span style="color:#96f0ff;">缚灵骑士（灵体穿行保留）</span>' : (bro.isGhost ? ' ｜ 灵体骑手（实体马暂停穿行）' : '')) + '</div>' +
                '</div>'
            );

            mpShowcase(headCard, snap, mRec, aEntry, eff.rides && (!prev || prev.riding), portUrl, bro.isSpectral || bro.isGhost);
            var acts = $('<div class="pale-m-actions"/>');
            var pickMBtn = $('<div class="pale-m-btn is-primary">' + (mRec ? '更换坐骑' : '选配坐骑') + '</div>');
            pickMBtn.on("click", function () { _ui.rightMode = "pick_mount"; _ui.page = 0; self._mpRenderRight(_ui); });
            acts.append(pickMBtn);

            if (mRec) {
                var toggleRideBtn = $('<div class="pale-m-btn">' + (eff.rides ? '改为步战' : '恢复骑乘') + '</div>');
                toggleRideBtn.on("click", function () {
                    self._mpMutateBroDraft(_ui, bro, function (d) { d.rides = !d.rides; });
                });
                acts.append(toggleRideBtn);

                var pickABtn = $('<div class="pale-m-btn">' + (aEntry ? '更换鞍甲' : '装上鞍甲') + '</div>');
                if (mRec.armorLocked) pickABtn.addClass("is-disabled");
                pickABtn.on("click", function () { _ui.rightMode = "pick_armor"; _ui.page = 0; self._mpRenderRight(_ui); });
                acts.append(pickABtn);

                if (aEntry && !mRec.armorLocked) {
                    var stripABtn = $('<div class="pale-m-btn">卸下鞍甲</div>');
                    stripABtn.on("click", function () {
                        self._mpMutateBroDraft(_ui, bro, function (d) { d.armorUid = ""; });
                    });
                    acts.append(stripABtn);
                }

                var unbindBtn = $('<div class="pale-m-btn is-danger">解绑退回仓库</div>');
                unbindBtn.on("click", function () {
                    self._mpMutateBroDraft(_ui, bro, function (d) { d.mountUid = ""; d.armorUid = ""; d.rides = true; });
                });
                acts.append(unbindBtn);

                // Keep vs move old armor toggle when swapping to another mount
                if (bro.boundMount && bro.boundMount.armorUID && eff.mountUid && eff.mountUid !== bro.boundMount.uid) {
                    var keepToggle = $('<div class="pale-m-btn">' + (eff.keepOldArmorOnOldMount ? '原甲随旧马（点此改移装新马）' : '原甲移装新马（点此改随旧马）') + '</div>');
                    keepToggle.on("click", function () {
                        var oldArmorUid = bro.boundMount.armorUID;
                        self._mpMutateBroDraft(_ui, bro, function (d) {
                            d.keepOldArmorOnOldMount = !d.keepOldArmorOnOldMount;
                            if (!d.keepOldArmorOnOldMount) {
                                d.armorUid = oldArmorUid;
                            } else if (d.armorUid === oldArmorUid) {
                                d.armorUid = (mRec && mRec.armorUID) ? mRec.armorUID : "";
                            }
                        });
                    });
                    acts.append(keepToggle);
                }

                // Pet-origin unsaddle immediate action (only when unmodified bound mount)
                if (!eff.dirty && mRec.isPetOrigin && snap.hasPetAPI) {
                    var unsadBtn = $('<div class="pale-m-btn">解鞍还原宠物</div>');
                    unsadBtn.on("click", function () {
                        self._mpRunImmediateAction(_ui, "onPaleMountsUnsaddlePet", { mountUid: mRec.uid, broId: bro.id });
                    });
                    acts.append(unsadBtn);
                }
            }
            headCard.find(".pale-m-head").append(acts);
            _ui.leftCol.append(headCard);

            // Layered Mount & Armor Detail Box
            var gearCard = $('<div class="pale-m-card' + (mRec && mRec.wreck ? ' is-warn' : '') + '"/>');
            var mHtml = '<div class="pale-m-sec-title">当前坐骑与鞍甲</div><div class="pale-m-split">';
            if (mRec) {
                var durPct = mRec.durMax > 0 ? Math.max(0, Math.min(100, Math.round(mRec.dur * 100 / mRec.durMax))) : 0;
                mHtml +=
                    '<div class="pale-m-half">' +
                        '<div class="pale-m-line" style="font-weight:bold;color:#f0e2c2;">' + paleEscapeHtml(mRec.name) + ' <span class="pale-mounts-row-tag">' + paleEscapeHtml(mRec.familyName) + ' ' + mRec.tier + '阶</span></div>' +
                        '<div class="pale-m-line">耐久：<b>' + mRec.dur + ' / ' + mRec.durMax + '</b>（' + durPct + '%）' + (mRec.wreck ? ' <span style="color:#f58a8a;font-weight:bold;">【残骸 · 禁骑】</span>' : '') + '</div>' +
                        mpGauge(mRec.dur, mRec.durMax, false) +
                        '<div class="pale-m-line is-muted">唯一号 ' + paleEscapeHtml(mRec.shortUid) + ' ｜ ' + paleEscapeHtml((mRec.traits || []).join("；") || "常规特性") + '</div>' +
                    '</div>';
            } else {
                mHtml += '<div class="pale-m-half"><div class="pale-m-line is-muted">未绑定坐骑：点击上方「选配坐骑」从右侧仓库挑选。</div></div>';
            }
            if (aEntry) {
                mHtml +=
                    '<div class="pale-m-half is-right">' +
                        '<div class="pale-m-line" style="font-weight:bold;color:#ecd69e;">' + paleEscapeHtml(aEntry.name) + ' <span class="pale-mounts-row-tag is-gold">' + paleEscapeHtml(aEntry.className) + '甲</span></div>' +
                        '<div class="pale-m-line">甲值：<b>' + aEntry.val + ' / ' + aEntry.maxVal + '</b>（' + Math.round(100 * aEntry.val / Math.max(1, aEntry.maxVal)) + '%）' + (aEntry.locked ? ' <span style="color:#e5bd73;">[原生锁定]</span>' : '') + '</div>' +
                        mpGauge(aEntry.val, aEntry.maxVal, true) +
                        '<div class="pale-m-line is-muted">唯一号 ' + paleEscapeHtml(aEntry.shortUid) + '</div>' +
                    '</div>';
            } else {
                mHtml += '<div class="pale-m-half is-right"><div class="pale-m-line is-muted">' + (mRec ? '未披挂鞍甲：可点击「装上鞍甲」从仓库选配。' : '未绑定坐骑，无法装配鞍甲。') + '</div></div>';
            }
            mHtml += '</div>';
            gearCard.html(mHtml);
            _ui.leftCol.append(gearCard);
            _ui.leftCol.append(this._mpRenderPreviewCardHtml(prev));
            return;
        }

        if (_ui.activeTab === "coffin") {
            var coffins = snap.coffins || [];
            if (coffins.length === 0) {
                _ui.leftCol.html('<div class="pale-m-card">当前战团内未发现亡灵棺椁或可上鞍宠物。</div>');
                return;
            }
            var cof = maps.coffins[_ui.selectedCoffinKey] || coffins[0];
            _ui.selectedCoffinKey = cof.coffinKey;
            var cEdit = (_ui.draft && _ui.draft.coffins) ? _ui.draft.coffins[cof.coffinKey] : null;
            var cFit = mpCoffinFit(cof, cEdit, maps);
            var cIcon = paleResolveIconUrl(cof.icon);

            var cCard = $('<div class="pale-m-card"/>');
            cCard.html(
                '<div class="pale-m-head">' +
                    '<div class="pale-m-portrait">' + (cIcon ? ('<img src="' + paleEscapeHtml(cIcon) + '" onerror="this.style.display=\'none\'"/>') : '') + '</div>' +
                    '<div class="pale-m-name">' + paleEscapeHtml(cof.name) + (cof.isLich ? '<span class="pale-mounts-row-tag is-gold">尸妖王</span>' : '') + (cEdit ? '<span class="pale-mounts-row-tag is-gold">草稿待应用</span>' : '') + '</div>' +
                    '<div class="pale-m-sub">' + paleEscapeHtml(cof.role || "") + ' ｜ ' + paleEscapeHtml(cof.speciesName || "") + ' · ' + (cof.level || 1) + ' 级 ｜ 甲重 ' + (cof.weight || 0) + ' ｜ 耐久按 60% 缩放</div>' +
                    '<div class="pale-m-sub">' + (cof.canRide ? ('可配坐骑（最高 ' + (cof.maxTier || 3) + ' 阶）') : paleEscapeHtml(cof.rideBlockReason || "当前不可配骑")) + '</div>' +
                '</div>'
            );

            var cActs = $('<div class="pale-m-actions"/>');
            if (cFit.rec) {
                mpShowcase(cCard, snap, cFit.rec, cFit.armor, cFit.rides, "", false);
                cCard.find(".pale-m-head").append($('<div class="pale-m-sub"/>').text(cFit.rec.name + " · " + (cFit.armor ? cFit.armor.name : "无甲")));
            }
            if (cof.coffinAPIReady && cof.canRide) {
                var cPickM = $('<div class="pale-m-btn is-primary">为棺椁选坐骑</div>');
                cPickM.on("click", function () { _ui.rightMode = "pick_mount"; _ui.page = 0; self._mpRenderRight(_ui); });
                cActs.append(cPickM);
                if (cFit.rec) {
                    var cToggle = $('<div class="pale-m-btn">' + (cFit.rides ? '棺椁改为步战' : '棺椁恢复骑乘') + '</div>');
                    cToggle.on("click", function () {
                        _ui.draft.coffins[cof.coffinKey] = $.extend({}, cEdit, { CoffinKey: cof.coffinKey, Rides: !cFit.rides });
                        self._mpRefreshServerPreview(_ui);
                        self._mpRenderAll(_ui);
                    });
                    cActs.append(cToggle);
                    var cPickA = $('<div class="pale-m-btn">为棺椁选鞍甲</div>');
                    cPickA.on("click", function () { _ui.rightMode = "pick_armor"; _ui.page = 0; self._mpRenderRight(_ui); });
                    cActs.append(cPickA);
                    if (!cof.originalMountLocked) {
                        var cUnequip = $('<div class="pale-m-btn is-danger">卸下棺椁坐骑</div>');
                        cUnequip.on("click", function () {
                            _ui.draft.coffins[cof.coffinKey] = { CoffinKey: cof.coffinKey, Action: "unequip" };
                            self._mpRefreshServerPreview(_ui);
                            self._mpRenderAll(_ui);
                        });
                        cActs.append(cUnequip);
                    } else {
                        var cPark = $('<div class="pale-m-btn">寄存原骑</div>');
                        cPark.on("click", function () {
                            _ui.draft.coffins[cof.coffinKey] = { CoffinKey: cof.coffinKey, Action: "park" };
                            self._mpRefreshServerPreview(_ui);
                            self._mpRenderAll(_ui);
                        });
                        cActs.append(cPark);
                    }
                }
                if (cof.isLich && cof.hasLichSteed) {
                    var actLichBtn = $('<div class="pale-m-btn">启用冢王旧骑</div>');
                    actLichBtn.on("click", function () {
                        _ui.draft.coffins[cof.coffinKey] = { CoffinKey: cof.coffinKey, Action: "activate_lich" };
                        self._mpRefreshServerPreview(_ui);
                        self._mpRenderAll(_ui);
                    });
                    cActs.append(actLichBtn);
                }
            }
            if (cof.petAPIReady && cof.saddleTargetName) {
                var sadBtn = $('<div class="pale-m-btn is-primary' + (cof.canSaddleAsMount ? '' : ' is-disabled') + '">宠物上鞍 → ' + paleEscapeHtml(cof.saddleTargetName) + '</div>');
                sadBtn.on("click", function () {
                    self._mpRunImmediateAction(_ui, "onPaleMountsSaddlePet", { coffinKey: cof.coffinKey, broId: cof.holderBroID || null });
                });
                cActs.append(sadBtn);
            }
            cCard.find(".pale-m-head").append(cActs);
            if (cof.saddleTargetName) {
                cCard.append('<div class="pale-m-line is-gold">上鞍转化目标：' + paleEscapeHtml(cof.saddleTargetName) + ' ｜ 费用：' + paleEscapeHtml(cof.saddleCostText || "见规则") + (cof.saddleBlockReason ? (' ｜ 受阻：' + paleEscapeHtml(cof.saddleBlockReason)) : '') + '</div>');
            }
            if (!cof.coffinAPIReady) {
                cCard.append('<div class="pale-m-line is-warn">提示：棺椁配骑模块（M.Coffins）尚未载入，当前仅提供信息只读展示。</div>');
            }
            _ui.leftCol.append(cCard);

            // Lich King Grave-Goods Recall (§4.9: 5 distinct item IDs, manual choice)
            if (cof.isLich && cof.lichRecallOptions && cof.lichRecallOptions.length > 0) {
                var lichCard = $('<div class="pale-m-card is-gold"/>');
                lichCard.append('<div class="pale-m-sec-title">尸妖王专属 · 冢王归鞍（5 种古帝国随葬品手动五选一，互不混算）</div>');
                if (!cof.lichRecallAvailable && cof.hasLichSteed) {
                    lichCard.append('<div class="pale-m-line is-pos">冢王旧骑（不死战马）已归鞍，可在上方切换启用。</div>');
                } else {
                    var lActs = $('<div class="pale-m-actions"/>');
                    for (var lo = 0; lo < cof.lichRecallOptions.length; ++lo) {
                        (function (opt) {
                            var favNote = opt.needsFavConfirm ? " [含收藏品]" : "";
                            var ob = $('<div class="pale-m-btn' + (opt.canPay && cof.coffinAPIReady ? ' is-primary' : ' is-disabled') + '">' +
                                paleEscapeHtml(opt.name) + ' ×' + opt.need + '（现有 ' + opt.held + '）' + favNote + '</div>');
                            ob.on("click", function () {
                                self._mpRunImmediateAction(_ui, "onPaleMountsLichRecall", {
                                    coffinKey: cof.coffinKey,
                                    groupKey: opt.key,
                                    includeFavorites: !!opt.needsFavConfirm
                                });
                            });
                            lActs.append(ob);
                        }(cof.lichRecallOptions[lo]));
                    }
                    lichCard.append(lActs);
                }
                _ui.leftCol.append(lichCard);
            }

            if (cof.parkedMount || cof.parkedArmorFmt) {
                var pCard = $('<div class="pale-m-card"/>');
                pCard.html(
                    '<div class="pale-m-sec-title">棺椁寄存位（防丢失托管）</div>' +
                    (cof.parkedMount ? ('<div class="pale-m-line">寄存原骑：<b>' + paleEscapeHtml(cof.parkedMount.name) + '</b>（耐久 ' + cof.parkedMount.dur + '/' + cof.parkedMount.durMax + '）</div>') : '') +
                    (cof.parkedArmorFmt ? ('<div class="pale-m-line">寄存鞍甲：<b>' + paleEscapeHtml(cof.parkedArmorFmt.name) + '</b>（' + cof.parkedArmorFmt.val + '/' + cof.parkedArmorFmt.maxVal + '）</div>') : '')
                );
                _ui.leftCol.append(pCard);
            }
            if (!cEdit) _ui.leftCol.append(this._mpRenderPreviewCardHtml(cof.preview));
            return;
        }

        // STASH TAB LEFT PANEL: Pending / Carrion + Selected Stash Mount Armor Editor
        var pend = snap.pending || [];
        var carr = snap.carrion || [];
        if (pend.length > 0) {
            var pBox = $('<div class="pale-m-card is-gold"/>');
            pBox.append('<div class="pale-m-sec-title">满仓待领取队列（共 ' + pend.length + ' 件）</div>');
            for (var pi = 0; pi < Math.min(pend.length, 5); ++pi) {
                pBox.append('<div class="pale-m-line">· <b>' + paleEscapeHtml(pend[pi].name) + '</b> — ' + paleEscapeHtml(pend[pi].summary || "") + '</div>');
            }
            var claimBtn = $('<div class="pale-m-btn is-primary">一键领取至仓库</div>');
            claimBtn.on("click", function () { self._mpRunImmediateAction(_ui, "onPaleMountsClaimPending", null); });
            pBox.append($('<div class="pale-m-actions"/>').append(claimBtn));
            _ui.leftCol.append(pBox);
        }
        if (carr.length > 0) {
            var caBox = $('<div class="pale-m-card is-warn"/>');
            caBox.append('<div class="pale-m-sec-title">待收殓动物遗骸（3 天内未处理将腐烂）</div>');
            for (var ci = 0; ci < carr.length; ++ci) {
                (function (cItem) {
                    var row = $('<div class="pale-m-line"/>');
                    row.append('<span>· <b>' + paleEscapeHtml(cItem.name) + '</b>（' + paleEscapeHtml(cItem.familyName) + ' ' + cItem.tier + '阶 · 剩余 ' + cItem.daysLeft + ' 天） </span>');
                    var bBury = $('<span class="pale-m-btn is-primary" style="height:2.7rem;line-height:2.5rem;padding:0 0.75rem;margin:0 0.35rem;">提交收殓</span>');
                    var bAbandon = $('<span class="pale-m-btn is-danger" style="height:2.7rem;line-height:2.5rem;padding:0 0.75rem;margin:0;">放弃折算</span>');
                    bBury.on("click", function () { self._mpRunImmediateAction(_ui, "onPaleMountsCarrionResolve", { uid: cItem.uid, choice: "bury" }); });
                    bAbandon.on("click", function () { self._mpRunImmediateAction(_ui, "onPaleMountsCarrionResolve", { uid: cItem.uid, choice: "abandon" }); });
                    row.append(bBury).append(bAbandon);
                    caBox.append(row);
                }(carr[ci]));
            }
            _ui.leftCol.append(caBox);
        }

        var stMounts = snap.stashMounts || [];
        var selSM = null;
        for (var si = 0; si < stMounts.length; ++si) {
            if (stMounts[si].uid === _ui.selectedStashMountUid) { selSM = stMounts[si]; break; }
        }
        if (!selSM && stMounts.length > 0) {
            selSM = stMounts[0];
            _ui.selectedStashMountUid = selSM.uid;
        }
        if (selSM) {
            var smEff = this._mpGetStashMountArmorEffective(_ui, selSM);
            var smArmor = smEff.armorUid ? maps.armors[smEff.armorUid] : null;
            var smIcon = paleResolveIconUrl(selSM.icon);
            var smCard = $('<div class="pale-m-card' + (selSM.wreck ? ' is-warn' : '') + '"/>');
            smCard.html(
                '<div class="pale-m-head">' +
                    '<div class="pale-m-portrait">' + (smIcon ? ('<img src="' + paleEscapeHtml(smIcon) + '" onerror="this.style.display=\'none\'"/>') : '') + '</div>' +
                    '<div class="pale-m-name">' + paleEscapeHtml(selSM.name) + (smEff.dirty ? '<span class="pale-mounts-row-tag is-gold">草稿待应用</span>' : '') + '</div>' +
                    '<div class="pale-m-sub">' + paleEscapeHtml(selSM.familyName) + ' ' + selSM.tier + '阶 ｜ 耐久 ' + selSM.dur + ' / ' + selSM.durMax + ' ｜ 估值 ' + selSM.value + ' 克朗 ｜ 唯一号 ' + paleEscapeHtml(selSM.shortUid) + '</div>' +
                    '<div class="pale-m-sub">当前鞍甲：' + (smArmor ? (paleEscapeHtml(smArmor.name) + '（' + smArmor.val + '/' + smArmor.maxVal + ' · ' + paleEscapeHtml(smArmor.condition) + '）') : '无鞍甲') + '</div>' +
                '</div>'
            );
            mpShowcase(smCard, snap, selSM, smArmor, true, "", false);
            var smActs = $('<div class="pale-m-actions"/>');
            var smPickA = $('<div class="pale-m-btn is-primary">' + (smArmor ? '更换此马鞍甲' : '为此马装鞍甲') + '</div>');
            smPickA.on("click", function () { _ui.rightMode = "pick_armor"; _ui.page = 0; self._mpRenderRight(_ui); });
            smActs.append(smPickA);
            if (smArmor) {
                var smStrip = $('<div class="pale-m-btn">卸下鞍甲回仓</div>');
                smStrip.on("click", function () { self._mpMutateStashArmor(_ui, selSM, ""); });
                smActs.append(smStrip);
            }
            if (selSM.canUnsaddle && !smEff.dirty) {
                var smUnsad = $('<div class="pale-m-btn">解鞍还原宠物</div>');
                smUnsad.on("click", function () { self._mpRunImmediateAction(_ui, "onPaleMountsUnsaddlePet", { mountUid: selSM.uid, broId: null }); });
                smActs.append(smUnsad);
            }
            smCard.find(".pale-m-head").append(smActs);
            if (selSM.wreck) {
                smCard.append('<div class="pale-m-line is-warn">⚠ 残骸状态：无法绑定或骑乘，请通过补给/修复流程修复后再分配。</div>');
            }
            if (selSM.traits && selSM.traits.length > 0) {
                smCard.append('<div class="pale-m-line is-muted">坐骑特性：' + paleEscapeHtml(selSM.traits.join("；")) + '</div>');
            }
            _ui.leftCol.append(smCard);
        } else {
            _ui.leftCol.append('<div class="pale-m-card">仓库中暂无闲置坐骑。可通过右侧切换查看仓库中的独立鞍甲或待领物品。</div>');
        }
    };

    WorldEventScreen.prototype._mpRenderRight = function (_ui) {
        var self = this;
        var snap = _ui.snapshot || {};
        var maps = this._mpBuildMaps(snap);

        // Mode Header Tabs on Right Column
        _ui.rHead.empty();
        var rModes = [];
        if (_ui.activeTab === "roster") {
            rModes = [
                { key: "list", label: "战团名册" },
                { key: "pick_mount", label: "挑选坐骑" },
                { key: "pick_armor", label: "挑选鞍甲" }
            ];
        } else if (_ui.activeTab === "coffin") {
            rModes = [
                { key: "list", label: "棺椁与宠物" },
                { key: "pick_mount", label: "挑选坐骑" },
                { key: "pick_armor", label: "挑选鞍甲" }
            ];
        } else {
            rModes = [
                { key: "list", label: "仓库坐骑" },
                { key: "armors", label: "独立鞍甲" },
                { key: "pick_armor", label: "选鞍甲" }
            ];
        }
        for (var rm = 0; rm < rModes.length; ++rm) {
            (function (mObj) {
                var mb = $('<div class="pale-mounts-rmode' + (_ui.rightMode === mObj.key ? ' is-active' : '') + '"/>').text(mObj.label);
                mb.on("click", function () {
                    _ui.rightMode = mObj.key;
                    _ui.page = 0;
                    self._mpRenderRight(_ui);
                });
                _ui.rHead.append(mb);
            }(rModes[rm]));
        }

        // Family + Eligible Filters (shown when picking mounts or browsing stash mounts)
        var showFilters = (_ui.rightMode === "pick_mount") || (_ui.activeTab === "stash" && _ui.rightMode === "list");
        _ui.rFilters.empty();
        if (showFilters) {
            _ui.rFilters.show();
            _ui.rSlots.removeClass("is-no-filter");
            var fList = [{ id: "all", name: "全部" }].concat(snap.families || []);
            for (var fi = 0; fi < fList.length; ++fi) {
                (function (fObj) {
                    var ch = $('<div class="pale-mounts-fchip' + (_ui.familyFilter === fObj.id ? ' is-active' : '') + '"/>').text(fObj.name);
                    ch.on("click", function () { _ui.familyFilter = fObj.id; _ui.page = 0; self._mpRenderRight(_ui); });
                    _ui.rFilters.append(ch);
                }(fList[fi]));
            }
            _ui.rFilters.append("<br/>");
            var redraw = function () { self._mpRenderRight(_ui); };
            mpCycleFilter(_ui, "life", [["all", "全部类型"], ["living", "活物"], ["undead", "亡灵"]], redraw);
            mpCycleFilter(_ui, "assignment", [["all", "全部状态"], ["free", "未分配"], ["busy", "已分配"], ["repair", "需要修复"]], redraw);
            mpCycleFilter(_ui, "order", [["default", "原排序"], ["tier", "高阶优先"], ["dur", "低耐久优先"], ["family", "按家族"]], redraw);
            if (_ui.rightMode === "pick_mount") {
                var elCh = $('<div class="pale-mounts-fchip' + (_ui.onlyEligible ? ' is-active' : '') + '"/>').text("仅看可骑");
                elCh.on("click", function () { _ui.onlyEligible = !_ui.onlyEligible; _ui.page = 0; self._mpRenderRight(_ui); });
                _ui.rFilters.append(elCh);
            }
        } else {
            _ui.rFilters.hide();
            _ui.rSlots.addClass("is-no-filter");
        }

        // Build row items for the active rightMode
        var rows = [];
        var i, item;

        // Track draft allocations so we highlight already-assigned UIDs
        var draftMountOwner = {};
        var draftArmorHost = {};
        var allBros = snap.brothers || [];
        var armorByMount = {};
        for (i = 0; i < allBros.length; ++i) {
            var be = this._mpGetBroEffective(_ui, allBros[i]);
            if (be.mountUid) armorByMount[be.mountUid] = be.armorUid;
            if (be.mountUid) draftMountOwner[be.mountUid] = allBros[i].name;
            if (be.mountUid && be.armorUid) draftArmorHost[be.armorUid] = allBros[i].name + "的坐骑";
        }
        var allSM = snap.stashMounts || [];
        for (i = 0; i < allSM.length; ++i) {
            var se = this._mpGetStashMountArmorEffective(_ui, allSM[i]);
            if (se.armorUid && !draftArmorHost[se.armorUid]) draftArmorHost[se.armorUid] = allSM[i].name;
        }
        var allCoffins = snap.coffins || [];
        for (i = 0; i < allCoffins.length; ++i) {
            var co = allCoffins[i], edit = _ui.draft.coffins[co.coffinKey];
            var fitted = mpCoffinFit(co, edit, maps);
            if (!fitted.rec) continue;
            draftMountOwner[fitted.rec.uid] = co.name;
            armorByMount[fitted.rec.uid] = fitted.armor ? fitted.armor.uid : "";
            if (fitted.armor) draftArmorHost[fitted.armor.uid] = co.name + "的坐骑";
        }

        if (_ui.activeTab === "roster" && _ui.rightMode === "list") {
            for (i = 0; i < allBros.length; ++i) {
                (function (b) {
                    var eff = self._mpGetBroEffective(_ui, b);
                    var mE = eff.mountUid ? maps.mounts[eff.mountUid] : null;
                    var tagTxt = mE ? (eff.rides ? mE.rec.name : ("步战·" + mE.rec.name)) : "步战";
                    var tagCls = mE ? (mE.rec.wreck ? "is-red" : (eff.rides ? "" : "is-muted")) : "is-muted";
                    rows.push({
                        icon: b.portrait ? (Path.PROCEDURAL + b.portrait) : "",
                        top: b.name + ' <span class="pale-mounts-row-tag ' + tagCls + '">' + paleEscapeHtml(tagTxt) + '</span>',
                        sub: (b.bgName || "兄弟") + " · " + b.level + "级 ｜ 甲重 " + b.weight + "/30" + (mE ? (" ｜ 耐久 " + mE.rec.dur + "/" + mE.rec.durMax) : ""),
                        selected: _ui.selectedBroId === b.id,
                        dirty: eff.dirty,
                        blocked: false,
                        onClick: function () {
                            _ui.selectedBroId = b.id;
                            self._mpRefreshServerPreview(_ui);
                            self._mpRenderAll(_ui);
                        }
                    });
                }(allBros[i]));
            }
        } else if (_ui.activeTab === "coffin" && _ui.rightMode === "list") {
            var allCof = snap.coffins || [];
            for (i = 0; i < allCof.length; ++i) {
                (function (c) {
                    var hasEd = !!(_ui.draft && _ui.draft.coffins && _ui.draft.coffins[c.coffinKey]);
                    var tag = c.boundMount ? c.boundMount.name : (c.saddleTargetName ? ("可上鞍→" + c.saddleTargetName) : "未配骑");
                    rows.push({
                        icon: paleResolveIconUrl(c.icon),
                        top: c.name + ' <span class="pale-mounts-row-tag ' + (c.isLich ? 'is-gold' : '') + '">' + paleEscapeHtml(tag) + '</span>',
                        sub: (c.role || "") + " ｜ " + (c.speciesName || "") + " · " + (c.level || 1) + "级 ｜ 甲重 " + (c.weight || 0),
                        selected: _ui.selectedCoffinKey === c.coffinKey,
                        dirty: hasEd,
                        blocked: false,
                        onClick: function () { _ui.selectedCoffinKey = c.coffinKey; self._mpRenderAll(_ui); }
                    });
                }(allCof[i]));
            }
        } else if (_ui.activeTab === "stash" && _ui.rightMode === "list") {
            for (i = 0; i < allSM.length; ++i) {
                (function (sm) {
                    if (_ui.familyFilter !== "all" && sm.family !== _ui.familyFilter) return;
                    var smEff = self._mpGetStashMountArmorEffective(_ui, sm);
                    var aE = smEff.armorUid ? maps.armors[smEff.armorUid] : null;
                    rows.push(mpListRow({
                        icon: paleResolveIconUrl(sm.icon),
                        selected: _ui.selectedStashMountUid === sm.uid,
                        dirty: smEff.dirty,
                        blocked: !!sm.wreck,
                        onClick: function () { _ui.selectedStashMountUid = sm.uid; self._mpRenderAll(_ui); }
                    }, sm, aE, draftMountOwner[sm.uid], sm.wreck ? "残骸 · 修复后可骑" : "", null, snap.families));
                }(allSM[i]));
            }
        } else if (_ui.activeTab === "stash" && _ui.rightMode === "armors") {
            var allSA = snap.stashArmors || [];
            for (i = 0; i < allSA.length; ++i) {
                item = allSA[i];
                rows.push({
                    icon: paleResolveIconUrl(item.icon),
                    top: item.name + ' <span class="pale-mounts-row-tag is-gold">' + paleEscapeHtml(item.className) + '甲</span>',
                    sub: "甲值 " + item.val + "/" + item.maxVal + "（" + item.condition + "）｜ 适配：" + (item.familyNames || []).join("/") + " " + item.minTier + "阶+",
                    selected: false,
                    dirty: false,
                    blocked: false,
                    onClick: function () {}
                });
            }
        } else if (_ui.rightMode === "pick_mount") {
            var selBro = (_ui.activeTab === "roster") ? maps.bros[_ui.selectedBroId] : null;
            var selCof = (_ui.activeTab === "coffin") ? maps.coffins[_ui.selectedCoffinKey] : null;
            var uidKey;
            for (uidKey in maps.mounts) {
                if (!maps.mounts.hasOwnProperty(uidKey)) continue;
                (function (mObj) {
                    var rec = mObj.rec;
                    if (_ui.familyFilter !== "all" && rec.family !== _ui.familyFilter) return;
                    var reason = "";
                    if (rec.wreck || rec.dur <= 0) {
                        reason = "残骸状态，修复前不能骑乘";
                    } else if (selBro && selBro.rideChecks && selBro.rideChecks[rec.mountID] && !selBro.rideChecks[rec.mountID].ok) {
                        reason = selBro.rideChecks[rec.mountID].reason || "不满足骑乘条件";
                    }
                    if (!reason && selCof) {
                        var chk = selCof.rideChecks && selCof.rideChecks[rec.uid];
                        if (!chk || !chk.ok) reason = chk && chk.reason || selCof.rideBlockReason || "当前棺椁不可配骑";
                    }
                    var armorUID = armorByMount.hasOwnProperty(rec.uid) ? armorByMount[rec.uid] : self._mpGetStashMountArmorEffective(_ui, rec).armorUid;
                    var displayedArmor = maps.armors[armorUID] || (rec.armorLocked ? mpBoundArmor(rec) : null);
                    if (_ui.onlyEligible && reason !== "") return;
                    var holder = draftMountOwner[rec.uid] || "";
                    var selected = selBro ? self._mpGetBroEffective(_ui, selBro).mountUid === rec.uid :
                        !!(selCof && _ui.draft.coffins[selCof.coffinKey] && _ui.draft.coffins[selCof.coffinKey].MountUID === rec.uid);
                    if (selected) holder = "当前已选";
                    rows.push(mpListRow({
                        icon: paleResolveIconUrl(rec.icon),
                        selected: selected,
                        dirty: false,
                        blocked: reason !== "",
                        onClick: function () {
                            if (reason !== "") return;
                            if (selBro) {
                                // Clear previous draft owner if reassigning from another brother
                                for (var bIdx = 0; bIdx < allBros.length; ++bIdx) {
                                    var otherB = allBros[bIdx];
                                    if (otherB.id === selBro.id) continue;
                                    var oEff = self._mpGetBroEffective(_ui, otherB);
                                    if (oEff.mountUid === rec.uid) {
                                        self._mpMutateBroDraft(_ui, otherB, function (od) { od.mountUid = ""; od.armorUid = ""; od.rides = true; });
                                    }
                                }
                                self._mpMutateBroDraft(_ui, selBro, function (d) {
                                    d.mountUid = rec.uid;
                                    d.rides = true;
                                    d.armorUid = armorUID || "";
                                    d.keepOldArmorOnOldMount = true;
                                });
                            } else if (selCof) {
                                // Detach mount from any brother currently holding it in draft so Bro->Coffin handoff stays UID-unique.
                                for (var bc = 0; bc < allBros.length; ++bc) {
                                    var obc = allBros[bc];
                                    var oec = self._mpGetBroEffective(_ui, obc);
                                    if (oec.mountUid === rec.uid) {
                                        self._mpMutateBroDraft(_ui, obc, function (od) { od.mountUid = ""; od.armorUid = ""; od.rides = true; });
                                    }
                                }
                                _ui.draft.coffins[selCof.coffinKey] = { CoffinKey: selCof.coffinKey, MountUID: rec.uid, Rides: true };
                                self._mpRefreshServerPreview(_ui);
                                self._mpRenderAll(_ui);
                            }
                        }
                    }, rec, displayedArmor, holder, reason, selBro || selCof, snap.families));
                }(maps.mounts[uidKey]));
            }
        } else if (_ui.rightMode === "pick_armor") {
            var targetMountRec = null;
            var targetBro = null;
            var targetCof = null;
            var targetSM = null;
            if (_ui.activeTab === "roster") {
                targetBro = maps.bros[_ui.selectedBroId];
                if (targetBro) {
                    var tbEff = this._mpGetBroEffective(_ui, targetBro);
                    if (tbEff.mountUid && maps.mounts[tbEff.mountUid]) targetMountRec = maps.mounts[tbEff.mountUid].rec;
                }
            } else if (_ui.activeTab === "coffin") {
                targetCof = maps.coffins[_ui.selectedCoffinKey];
                if (targetCof) targetMountRec = mpCoffinFit(targetCof, _ui.draft.coffins[targetCof.coffinKey], maps).rec;
            } else {
                var smE = maps.mounts[_ui.selectedStashMountUid];
                if (smE) { targetMountRec = smE.rec; targetSM = smE.rec; }
            }
            var mDef = (targetMountRec && snap.mountCatalog) ? snap.mountCatalog[targetMountRec.mountID] : null;
            var aKey;
            for (aKey in maps.armors) {
                if (!maps.armors.hasOwnProperty(aKey)) continue;
                (function (aObj) {
                    if (aObj.locked) return;
                    var aDef = (snap.armorCatalog && aObj.armorID) ? snap.armorCatalog[aObj.armorID] : null;
                    var compatErr = mDef && aDef ? mpCheckArmorCompat(mDef, aDef) : (targetMountRec ? null : "请先选定坐骑");
                    if (targetMountRec && targetMountRec.armorLocked) compatErr = "原生鞍甲已锁定";
                    var hostLabel = draftArmorHost[aObj.uid] || "";
                    var currentArmor = targetMountRec && (armorByMount.hasOwnProperty(targetMountRec.uid)
                        ? armorByMount[targetMountRec.uid] : self._mpGetStashMountArmorEffective(_ui, targetMountRec).armorUid);
                    rows.push({
                        icon: paleResolveIconUrl(aObj.icon),
                        top: aObj.name + ' <span class="pale-mounts-row-tag ' + (compatErr ? 'is-red' : 'is-gold') + '">' + paleEscapeHtml(aObj.className + "甲") + '</span>' +
                            (hostLabel ? (' <span class="pale-mounts-row-tag">' + paleEscapeHtml(hostLabel) + '</span>') : ''),
                        sub: compatErr ? ("不适配：" + compatErr) : ("甲值 " + aObj.val + "/" + aObj.maxVal + "（" + aObj.condition + "）｜ " + aObj.shortUid),
                        selected: currentArmor === aObj.uid,
                        dirty: false,
                        blocked: !!compatErr,
                        onClick: function () {
                            if (compatErr || currentArmor === aObj.uid) return;
                            if (targetBro) {
                                // Detach this armor from any other brother/stash mount in draft to preserve strict UID uniqueness
                                for (var b2 = 0; b2 < allBros.length; ++b2) {
                                    var ob2 = allBros[b2];
                                    if (ob2.id === targetBro.id) continue;
                                    var oe2 = self._mpGetBroEffective(_ui, ob2);
                                    if (oe2.armorUid === aObj.uid) {
                                        self._mpMutateBroDraft(_ui, ob2, function (od) { od.armorUid = ""; });
                                    }
                                }
                                for (var s2 = 0; s2 < allSM.length; ++s2) {
                                    if (self._mpGetStashMountArmorEffective(_ui, allSM[s2]).armorUid === aObj.uid) {
                                        self._mpMutateStashArmor(_ui, allSM[s2], "");
                                    }
                                }
                                self._mpMutateBroDraft(_ui, targetBro, function (d) { d.armorUid = aObj.uid; });
                            } else if (targetCof) {
                                // Detach armor from any brother/stash mount in draft so Bro/Stash->Coffin armor move stays UID-unique.
                                for (var b2c = 0; b2c < allBros.length; ++b2c) {
                                    var ob2c = allBros[b2c];
                                    var oe2c = self._mpGetBroEffective(_ui, ob2c);
                                    if (oe2c.armorUid === aObj.uid) {
                                        self._mpMutateBroDraft(_ui, ob2c, function (od) { od.armorUid = ""; });
                                    }
                                }
                                for (var s2c = 0; s2c < allSM.length; ++s2c) {
                                    if (self._mpGetStashMountArmorEffective(_ui, allSM[s2c]).armorUid === aObj.uid) {
                                        self._mpMutateStashArmor(_ui, allSM[s2c], "");
                                    }
                                }
                                _ui.draft.coffins[targetCof.coffinKey] = $.extend({}, _ui.draft.coffins[targetCof.coffinKey], { CoffinKey: targetCof.coffinKey, ArmorUID: aObj.uid });
                                self._mpRefreshServerPreview(_ui);
                                self._mpRenderAll(_ui);
                            } else if (targetSM) {
                                for (var b3 = 0; b3 < allBros.length; ++b3) {
                                    var oe3 = self._mpGetBroEffective(_ui, allBros[b3]);
                                    if (oe3.armorUid === aObj.uid) {
                                        self._mpMutateBroDraft(_ui, allBros[b3], function (od) { od.armorUid = ""; });
                                    }
                                }
                                for (var s3 = 0; s3 < allSM.length; ++s3) {
                                    if (allSM[s3].uid !== targetSM.uid && self._mpGetStashMountArmorEffective(_ui, allSM[s3]).armorUid === aObj.uid) {
                                        self._mpMutateStashArmor(_ui, allSM[s3], "");
                                    }
                                }
                                self._mpMutateStashArmor(_ui, targetSM, aObj.uid);
                            }
                        }
                    });
                }(maps.armors[aKey]));
            }
        }

        if (showFilters) rows = mpFilterRows(rows, _ui);
        // Strict 9 items per page pagination
        _ui.totalPages = Math.max(1, Math.ceil(rows.length / PALE_PAGE_SIZE));
        if (_ui.page >= _ui.totalPages) _ui.page = _ui.totalPages - 1;
        if (_ui.page < 0) _ui.page = 0;

        var start = _ui.page * PALE_PAGE_SIZE;
        var slice = rows.slice(start, start + PALE_PAGE_SIZE);
        _ui.rSlots.empty();

        for (var s = 0; s < PALE_PAGE_SIZE; ++s) {
            if (s < slice.length) {
                (function (rItem) {
                    var cls = "pale-mounts-row" + (rItem.selected ? " is-selected" : "") + (rItem.dirty ? " is-dirty" : "") + (rItem.blocked ? " is-blocked" : "");
                    var el = $('<div class="' + cls + '"/>');
                    if (rItem.tip) el.attr("title", rItem.tip);
                    el.html(
                        '<div class="pale-mounts-row-icon">' + (rItem.icon ? ('<img src="' + paleEscapeHtml(rItem.icon) + '" onerror="this.style.display=\'none\'"/>') : '') + '</div>' +
                        '<div class="pale-mounts-row-main">' +
                            '<div class="pale-mounts-row-top">' + rItem.top + '</div>' +
                            '<div class="pale-mounts-row-sub">' + paleEscapeHtml(rItem.sub) + '</div>' +
                        '</div>'
                    );
                    el.on("click", rItem.onClick);
                    _ui.rSlots.append(el);
                }(slice[s]));
            } else {
                _ui.rSlots.append('<div class="pale-mounts-row-empty"/>');
            }
        }

        _ui.pageInd.text((_ui.page + 1) + " / " + _ui.totalPages);
        if (!rows.length && showFilters) _ui.rSlots.html('<div class="pale-m-card pale-m-line">没有符合条件的坐骑。可切换家族、状态或骑乘限制。</div>');
        _ui.prevBtn.off("click").toggleClass("is-disabled", _ui.page <= 0);
        if (_ui.page > 0) {
            _ui.prevBtn.on("click", function () { _ui.page -= 1; self._mpRenderRight(_ui); });
        }
        _ui.nextBtn.off("click").toggleClass("is-disabled", _ui.page >= _ui.totalPages - 1);
        if (_ui.page < _ui.totalPages - 1) {
            _ui.nextBtn.on("click", function () { _ui.page += 1; self._mpRenderRight(_ui); });
        }
    };

    WorldEventScreen.prototype._mpRenderFooter = function (_ui) {
        var payload = this._mpBuildPayload(_ui);
        var dirtyCnt = payload.Bros.length + payload.StashMounts.length + payload.Coffins.length;
        var tx = _ui.txPreview;
        var hasErr = !!(tx && tx.ok === false && tx.errors && tx.errors.length > 0);
        var line1 = "";
        if (dirtyCnt === 0) {
            line1 = '更换坐骑与鞍甲后点击「应用」保存，按 Esc 或「取消」放弃草稿。';
        } else if (hasErr) {
            line1 = '<span style="color:#f49a9a;font-weight:bold;">校验阻断：' + paleEscapeHtml(tx.errors[0]) + '</span>';
        } else {
            var deltaTxt = tx ? (" ｜ 仓库净变化 " + (tx.netStashDelta > 0 ? ("+" + tx.netStashDelta) : tx.netStashDelta) + " 格") : "";
            line1 = '<span style="color:#92e6a8;font-weight:bold;">待应用草稿 ' + dirtyCnt + (tx ? ' 项 · 校验通过' : ' 项 · 校验中') + deltaTxt + '</span>';
        }
        var line2 = _ui.toast ? ('<div style="color:' + (_ui.toastError ? '#f49a9a' : '#8ae0d6') + ';">' + paleEscapeHtml(_ui.toast) + '</div>') : '';
        _ui.footInfo.html('<div>' + line1 + '</div>' + line2);

        _ui.resetBtn.toggleClass("is-disabled", _ui.applying || dirtyCnt === 0);
        _ui.applyBtn.toggleClass("is-disabled", _ui.applying || dirtyCnt === 0 || hasErr);
        _ui.cancelBtn.toggleClass("is-disabled", _ui.applying);
    };

    WorldEventScreen.prototype._mpRenderAll = function (_ui) {
        this._mpRenderTabs(_ui);
        this._mpRenderResbar(_ui);
        this._mpRenderLeft(_ui);
        this._mpRenderRight(_ui);
        this._mpRenderFooter(_ui);
    };

    WorldEventScreen.prototype.renderPaleMountsPanel = function (_data, _metaMatch) {
        var self = this;
        var ui = this.ensurePaleMountsUI();
        this.mContainer.addClass("pale-camp-mode").addClass("pale-mounts-mode")
            .removeClass("pale-inspect-mode").removeClass("pale-hub-mode");
        ui.titleEl.text(paleSpacedChars(_metaMatch[1]) + "   ·   " + paleSpacedChars(_metaMatch[2]));

        var rawBtns = (_data && jQuery.isArray(_data.buttons)) ? _data.buttons : [];
        this.mButtons = rawBtns.slice(0);
        var backEntry = rawBtns.length > 0 ? rawBtns[rawBtns.length - 1] : null;
        ui.backActionId = backEntry !== null ? backEntry.id : null;

        this._mpResetDraft(ui);
        ui.activeTab = "roster";
        ui.rightMode = "list";
        ui.life = ui.assignment = "all"; ui.order = "default";
        ui.familyFilter = "all";
        ui.onlyEligible = false;
        ui.page = 0;
        ui.applying = false;
        ui.toast = "";
        ui.toastError = false;

        // Bind Esc to zero-side-effect Cancel
        if (this.mPaleCampEscHandler) {
            window.removeEventListener("keydown", this.mPaleCampEscHandler, false);
        }
        this.mPaleCampEscHandler = function (ev) {
            var code = ev.keyCode || ev.which;
            if (code !== 27) return;
            if (!self.mIsVisible || !self.mContainer || !self.mContainer.hasClass("pale-mounts-mode")) return;
            ev.preventDefault();
            ev.stopPropagation();
            if (!ui.applying) {
                self._mpCancelAndBack(ui);
            }
        };
        window.addEventListener("keydown", this.mPaleCampEscHandler, false);

        ui.leftCol.html('<div class="pale-m-card">正在读取战团名册、亡灵棺椁与仓库坐骑档案…</div>');
        ui.rSlots.empty();
        this._mpRenderFooter(ui);

        if (this.mSQHandle !== null) {
            SQ.call(this.mSQHandle, "onPaleMountsGetState", null, function (resp) {
                if (!self.mContainer || !self.mContainer.hasClass("pale-mounts-mode")) return;
                ui.snapshot = resp || { epoch: 0, brothers: [], coffins: [], stashMounts: [], stashArmors: [], pending: [], carrion: [] };
                if (ui.snapshot.brothers && ui.snapshot.brothers.length > 0) {
                    ui.selectedBroId = ui.snapshot.brothers[0].id;
                }
                if (ui.snapshot.coffins && ui.snapshot.coffins.length > 0) {
                    ui.selectedCoffinKey = ui.snapshot.coffins[0].coffinKey;
                }
                if (ui.snapshot.stashMounts && ui.snapshot.stashMounts.length > 0) {
                    ui.selectedStashMountUid = ui.snapshot.stashMounts[0].uid;
                }
                self._mpRenderAll(ui);
            });
        }
    };

    // -------------------------------------------------------------------------
    // Universal Tactical Charge Preview HUD & Candidate Landing Switcher (§3.8)
    // Active in ALL campaigns (NOT gated by Pale Sovereign origin!).
    // -------------------------------------------------------------------------
    if (typeof TacticalScreen !== "undefined") {
        TacticalScreen.prototype.ensurePaleChargeHud = function () {
            if (this.mPaleChargeHud && this.mPaleChargeHud.parent().length > 0) {
                return this.mPaleChargeHud;
            }
            ensurePaleMountsStyle();
            var self = this;
            var hud = $('<div class="pale-charge-hud display-none"/>');
            hud.on("mouseenter", function () {
                if (self.mSQHandle !== null) {
                    try { SQ.call(self.mSQHandle, "onPaleChargeHudHover", true); } catch (e) {}
                }
            });
            hud.on("mouseleave", function () {
                if (self.mSQHandle !== null) {
                    try { SQ.call(self.mSQHandle, "onPaleChargeHudHover", false); } catch (e) {}
                }
            });
            $("body").append(hud);
            this.mPaleChargeHud = hud;
            return hud;
        };

        TacticalScreen.prototype._bindPaleChargeKeys = function () {
            if (this.mPaleChargeKeyHandler) return;
            var self = this;
            this.mPaleChargeKeyHandler = function (ev) {
                if (!self.mPaleChargeVisible || !self.mSQHandle) return;
                var code = ev.keyCode || ev.which;
                var delta = 0;
                if (code === 9) {
                    delta = ev.shiftKey ? -1 : 1;
                } else if (code === 219) {
                    delta = -1;
                } else if (code === 221) {
                    delta = 1;
                } else {
                    return;
                }
                ev.preventDefault();
                ev.stopImmediatePropagation();
                SQ.call(self.mSQHandle, "onPaleChargeCycleLanding", delta);
            };
            window.addEventListener("keydown", this.mPaleChargeKeyHandler, true);
        };

        TacticalScreen.prototype._unbindPaleChargeKeys = function () {
            if (this.mPaleChargeKeyHandler) {
                window.removeEventListener("keydown", this.mPaleChargeKeyHandler, true);
                this.mPaleChargeKeyHandler = null;
            }
        };

        TacticalScreen.prototype.paleChargePreviewHide = function () {
            this.mPaleChargeVisible = false;
            this._unbindPaleChargeKeys();
            if (this.mPaleChargeHud) {
                this.mPaleChargeHud.addClass("display-none").empty();
            }
        };

        TacticalScreen.prototype.paleChargePreview = function (_data) {
            if (!_data) {
                this.paleChargePreviewHide();
                return;
            }
            var self = this;
            var hud = this.ensurePaleChargeHud();
            hud.removeClass("display-none is-clear is-caution is-danger").empty();
            this.mPaleChargeVisible = true;
            this._bindPaleChargeKeys();

            if (!_data.valid || !_data.active) {
                hud.addClass("is-danger");
                var bTitle = _data.skillName || (_data.isSpectralPhase ? "灵体贯阵" : "亡骑冲锋");
                var bHead = $('<div class="pale-charge-head"/>');
                bHead.html(
                    '<div class="pale-charge-title">' + paleEscapeHtml(bTitle) +
                    '<span class="pale-charge-risk is-danger">不可冲锋</span></div>'
                );
                var bClose = $('<div class="pale-charge-close">×</div>');
                bClose.on("click", function () {
                    self.paleChargePreviewHide();
                    if (self.mSQHandle !== null) {
                        try { SQ.call(self.mSQHandle, "onPaleChargeClearHover", null); } catch (e) {}
                    }
                });
                bHead.append(bClose);
                hud.append(bHead);
                hud.append('<div class="pale-charge-alerts"><div class="pale-charge-alert is-danger">⚠ ' + paleEscapeHtml(_data.blockReason || "无合法冲锋路线") + '</div></div>');
                return;
            }

            var act = _data.active;
            var plans = jQuery.isArray(_data.plans) ? _data.plans : [];
            var rTier = act.riskTier || "clear";
            var skillTitle = _data.skillName || (_data.isSpectralPhase ? "灵体贯阵" : "亡骑冲锋");
            hud.addClass("is-" + rTier);

            // 1. Concise Header (skill name + status badge only; AP/Fatigue omitted per user request)
            var head = $('<div class="pale-charge-head"/>');
            head.html(
                '<div class="pale-charge-title">' +
                    paleEscapeHtml(skillTitle) +
                    '<span class="pale-charge-risk is-' + rTier + '">' + paleEscapeHtml(act.riskLabel || "畅通") + '</span>' +
                '</div>'
            );
            var closeBtn = $('<div class="pale-charge-close">×</div>');
            closeBtn.on("click", function () {
                self.paleChargePreviewHide();
                if (self.mSQHandle !== null) {
                    try { SQ.call(self.mSQHandle, "onPaleChargeClearHover", null); } catch (e) {}
                }
            });
            head.append(closeBtn);
            hud.append(head);

            // 2. Candidate Landing Selector (Tab / [ ] or direct click -> PreferredLanding writeback)
            var lBar = $('<div class="pale-charge-landings"/>');
            if (plans.length > 1) {
                var prevL = $('<div class="pale-charge-lbtn">◀</div>');
                prevL.on("click", function () {
                    if (self.mSQHandle !== null) SQ.call(self.mSQHandle, "onPaleChargeCycleLanding", -1);
                });
                lBar.append(prevL);
            }
            for (var pIdx = 0; pIdx < plans.length; ++pIdx) {
                (function (pl, idx) {
                    var cls = "pale-charge-lbtn is-" + pl.riskTier + (idx === _data.activeIndex ? " is-active" : "");
                    var warnMark = pl.riskTier === "danger" ? " !" : (pl.riskTier === "caution" ? " ·险" : "");
                    var chip = $('<div class="' + cls + '"/>').text(pl.landingLabel.replace(/侧$/, "") + "·" + pl.distance + "格" + warnMark);
                    if (typeof pl.attackDirection === "number") {
                        var degrees = pl.attackDirection * 60 - 90;
                        chip.prepend($('<img src="coui://gfx/ui/skin/arrow_right.png"/>').css("-webkit-transform", "rotate(" + degrees + "deg)"));
                    }
                    chip.on("click", function () {
                        if (self.mSQHandle !== null) SQ.call(self.mSQHandle, "onPaleChargeSelectLanding", pl.landingId);
                    });
                    lBar.append(chip);
                }(plans[pIdx], pIdx));
            }
            if (plans.length > 1) {
                var nextL = $('<div class="pale-charge-lbtn">▶</div>');
                nextL.on("click", function () {
                    if (self.mSQHandle !== null) SQ.call(self.mSQHandle, "onPaleChargeCycleLanding", 1);
                });
                lBar.append(nextL);
                lBar.append('<span class="pale-charge-hint">Tab 切换</span>');
            }
            hud.append(lBar);

            // 3. Three Core Metrics Cards: Ram/Soul Damage | Weapon Damage & Bonuses | Landing Situation
            var ram = act.ram || { total: 0, distance: 0, tier: 0, weight: 0 };
            var bRam = act.bracedRam || { total: 0 };
            var m1Title = _data.isSpectralPhase ? "贯阵冲魂伤害" : "必中冲撞伤害";
            var m1Val = _data.isSpectralPhase
                ? ((act.spectralSoulImpact || 0) + " 点")
                : (act.brace ? (ram.total + "→" + bRam.total + " 点") : (ram.total + " 点"));
            var m1Cls = act.brace ? " is-danger" : " is-pos";
            var m1Sub = "";
            if (_data.isSpectralPhase) {
                m1Sub = act.spectralPassed > 0
                    ? ("穿敌×" + act.spectralPassed + " 各" + (act.spectralPassDmg || 0) + "魂伤")
                    : "命中追加无视护甲魂伤";
            } else {
                m1Sub = "距" + ram.distance + "+阶" + ram.tier + "+重" + ram.weight + (act.wheelBonus ? " ·回马" : "") + (act.turnDowngrade ? " ·降档" : "");
            }

            var wMin = (typeof act.estWeaponDmgMin === "number") ? act.estWeaponDmgMin : ((typeof _data.estWeaponDmgMin === "number") ? _data.estWeaponDmgMin : 0);
            var wMax = (typeof act.estWeaponDmgMax === "number") ? act.estWeaponDmgMax : ((typeof _data.estWeaponDmgMax === "number") ? _data.estWeaponDmgMax : 0);
            var m2Title = "武器伤害" + (_data.weaponName ? (" · " + _data.weaponName) : "");
            var m2Val = (wMax > 0) ? (wMin + "–" + wMax) : "随武器";
            var hasWBonus = (_data.antiCavBonusPct > 0) || (_data.isSpectralPhase && act.spectralWeaponBonus > 0);
            var m2Cls = hasWBonus ? " is-pos" : "";
            var wTags = [];
            if (_data.antiCavBonusPct > 0) {
                wTags.push('<span class="pale-charge-tag">反骑 +' + _data.antiCavBonusPct + '%</span>');
            }
            if (_data.spearHitBonus > 0) {
                wTags.push('<span class="pale-charge-tag">矛命中 +' + _data.spearHitBonus + '%</span>');
            }
            if (_data.isSpectralPhase && act.spectralWeaponBonus > 0) {
                wTags.push('<span class="pale-charge-tag">贯阵 +' + act.spectralWeaponBonus + '</span>');
            }
            if (_data.armorDmgBonusPct > 0) {
                wTags.push('<span class="pale-charge-tag is-gold">破甲 +' + _data.armorDmgBonusPct + '%</span>');
            }
            if (act.pincer) {
                wTags.push('<span class="pale-charge-tag">夹击 +5%</span>');
            }
            if (act.huntBonus > 0) {
                wTags.push('<span class="pale-charge-tag">追猎 +5%</span>');
            }
            var hitVal = (typeof act.estHitChance === "number") ? act.estHitChance : ((typeof _data.estHitChance === "number") ? _data.estHitChance : -1);
            var hitLabel = (hitVal >= 0) ? ("命中 " + hitVal + "%") : "命中随武器";
            var m2SubHtml = wTags.join("") + '<span>' + paleEscapeHtml(hitLabel) + '</span>';

            var bogLv = act.bogLevel || 0;
            var bogDef = act.bogDefense || 0;
            var m3Val = bogLv > 0
                ? ("陷阵" + bogLv + "级" + (bogDef < 0 ? ("(" + bogDef + "防)") : ""))
                : ("邻敌 " + (act.landingHostiles || 0) + " · 无陷阵");
            var m3Cls = bogLv >= 2 ? " is-danger" : (bogLv === 1 ? " is-caution" : "");
            var reachTxt = act.ignoreReach ? "无视触及" : ("触及 +" + (act.appliedReach || 0));
            var m3Sub = (bogLv > 0 ? ("邻敌 " + (act.landingHostiles || 0) + " · ") : "") + reachTxt + (act.startled ? " · 惊马" : "");

            hud.append(
                '<div class="pale-charge-metrics">' +
                    '<div class="pale-charge-metric">' +
                        '<div class="pale-charge-mk">' + paleEscapeHtml(m1Title) + '</div>' +
                        '<div class="pale-charge-mv' + m1Cls + '">' + paleEscapeHtml(m1Val) + '</div>' +
                        '<div class="pale-charge-ms">' + paleEscapeHtml(m1Sub) + '</div>' +
                    '</div>' +
                    '<div class="pale-charge-metric">' +
                        '<div class="pale-charge-mk">' + paleEscapeHtml(m2Title) + '</div>' +
                        '<div class="pale-charge-mv' + m2Cls + '">' + paleEscapeHtml(m2Val) + '</div>' +
                        '<div class="pale-charge-ms">' + m2SubHtml + '</div>' +
                    '</div>' +
                    '<div class="pale-charge-metric is-last">' +
                        '<div class="pale-charge-mk">落点态势</div>' +
                        '<div class="pale-charge-mv' + m3Cls + '">' + paleEscapeHtml(m3Val) + '</div>' +
                        '<div class="pale-charge-ms">' + paleEscapeHtml(m3Sub) + '</div>' +
                    '</div>' +
                '</div>'
            );

            if (_data.targetMounted) {
                var tmName = _data.targetMountName ? _data.targetMountName : "坐骑";
                var tmDur = (typeof _data.targetMountDur === "number" ? _data.targetMountDur : 0) + "/" + (typeof _data.targetMountDurMax === "number" ? _data.targetMountDurMax : 0);
                var tmText = tmName + " · 耐久 " + tmDur;
                var tmArmMax = (typeof _data.targetArmorMax === "number") ? _data.targetArmorMax : 0;
                var tmArmVal = (typeof _data.targetArmorVal === "number") ? _data.targetArmorVal : 0;
                if (tmArmMax > 0 || tmArmVal > 0) {
                    tmText += " · 鞍甲 " + tmArmVal + "/" + (tmArmMax > 0 ? tmArmMax : tmArmVal);
                }
                hud.append(
                    '<div class="pale-charge-tmount">' +
                        '<span class="pale-charge-tmount-lbl">目标坐骑：</span>' +
                        '<span class="pale-charge-tmount-val">' + paleEscapeHtml(tmText) + '</span>' +
                    '</div>'
                );
            }

            // 4. Compact Triggered Risk & Effect Alerts (deduplicated; zero filler lines)
            var alerts = [];
            if (act.mayDismountOnRam) {
                alerts.push('<div class="pale-charge-alert is-caution"><span class="impact-horse"></span>冲撞可能导致坠马，武器段按步兵重判。</div>');
            }
            if (act.pushDismount && !act.mayDismountOnRam) {
                alerts.push('<div class="pale-charge-alert is-caution"><span class="impact-horse"></span>命中击退可能触发坠马。</div>');
            }
            if (act.pushStop) {
                alerts.push('<div class="pale-charge-alert is-caution"><img src="coui://gfx/skills/pale_mounted_bogged.png"/>击退路线受阻，预计撞停。</div>');
            }
            if (act.brace) {
                var braceTxt = _data.isSpectralPhase
                    ? "迎刺警戒：命中后主攻距离与阶值加成清零"
                    : ("迎刺警戒：命中后冲撞伤害降至 " + bRam.total + " 点");
                alerts.push('<div class="pale-charge-alert is-danger">⚠ ' + paleEscapeHtml(braceTxt) + '</div>');
            }
            if (act.hazard > 0) {
                var hSrc = (act.hazardSources && act.hazardSources.length > 0) ? ("（" + act.hazardSources.join("、") + "）") : "";
                alerts.push('<div class="pale-charge-alert is-danger">⚠ 落点 ' + act.hazard + ' 道矛墙拦截' + paleEscapeHtml(hSrc) + '</div>');
            }
            if (act.startled) {
                alerts.push('<div class="pale-charge-alert is-caution">⚠ 骆驼惊马：距离伤害减半，骑乘触及 −1</div>');
            }
            if (act.zones > 0) {
                alerts.push('<div class="pale-charge-alert is-caution">⚠ 途经 ' + act.zones + ' 格敌方控制区</div>');
            }
            if (act.terrainHazards && act.terrainHazards.length > 0) {
                alerts.push('<div class="pale-charge-alert is-caution">⚠ 地形风险：' + paleEscapeHtml(act.terrainHazards.join("；")) + '</div>');
            }
            if (act.trampleMax > 0) {
                alerts.push('<div class="pale-charge-alert is-pos">✓ 践踏附加 ' + act.trampleMin + '–' + act.trampleMax + '（30% 穿甲）</div>');
            }
            if (act.hitEffects && act.hitEffects.length > 0) {
                var nonDupEffects = [];
                for (var he = 0; he < act.hitEffects.length; ++he) {
                    if (_data.armorDmgBonusPct > 0 && act.hitEffects[he].indexOf("破甲") === 0) continue;
                    if (act.hitEffects[he].indexOf("流血") === 0 && act.inflictsBleed === false) continue;
                    nonDupEffects.push(act.hitEffects[he]);
                }
                if (nonDupEffects.length > 0) {
                    var mark = act.inflictsBleed ? '<img src="coui://gfx/skills/pale_mounted_bleed.png"/>' : "✓ ";
                    alerts.push('<div class="pale-charge-alert is-pos">' + mark + '命中附加：' + paleEscapeHtml(nonDupEffects.join("、")) + '</div>');
                }
            }
            if (alerts.length > 0) {
                hud.append('<div class="pale-charge-alerts">' + alerts.join("") + '</div>');
            }
        };

        var origTactHide = TacticalScreen.prototype.hide;
        TacticalScreen.prototype.hide = function () {
            this.paleChargePreviewHide();
            return origTactHide.apply(this, arguments);
        };

        var origTactDestroy = TacticalScreen.prototype.destroyDIV;
        TacticalScreen.prototype.destroyDIV = function () {
            this.paleChargePreviewHide();
            if (this.mPaleChargeHud) {
                this.mPaleChargeHud.remove();
                this.mPaleChargeHud = null;
            }
            return origTactDestroy.apply(this, arguments);
        };
    }

    // Defensive guard against empty icon/image requests ("Unable to open file \"gfx/\"") in TooltipModule
    if (typeof TooltipModule !== "undefined" && TooltipModule.prototype && typeof TooltipModule.prototype.buildFromData === "function" && !TooltipModule.prototype._paleEmptyIconGuarded) {
        var origTooltipBuildFromData = TooltipModule.prototype.buildFromData;
        TooltipModule.prototype.buildFromData = function (_data, _shouldBeUpdated, _contentType) {
            var sanitizeEntry = function (entry) {
                if (!entry || typeof entry !== "object") return;
                if ("icon" in entry) {
                    if (typeof entry.icon !== "string" || entry.icon.replace(/^\s+|\s+$/g, "") === "") {
                        delete entry.icon;
                    }
                }
                if (entry.type === "rf_image" && (typeof entry.image !== "string" || entry.image.replace(/^\s+|\s+$/g, "") === "")) {
                    entry.type = "pale_skip_empty_image";
                }
                if (typeof entry.text === "string" && entry.text.indexOf("coui://gfx/") !== -1) {
                    entry.text = entry.text
                        .replace(/<img\b[^>]*\bsrc\s*=\s*(?:"coui:\/\/gfx\/"|'coui:\/\/gfx\/')[^>]*>/gi, "")
                        .replace(/&lt;img\b[^&]*\bsrc\s*=\s*(?:"coui:\/\/gfx\/"|'coui:\/\/gfx\/'|&quot;coui:\/\/gfx\/&quot;)[^&]*&gt;/gi, "");
                }
                if ("children" in entry) {
                    if (!jQuery.isArray(entry.children) || entry.children.length === 0) {
                        if (entry.type === "headerText") {
                            delete entry.children;
                        }
                    } else {
                        for (var ci = 0; ci < entry.children.length; ++ci) {
                            sanitizeEntry(entry.children[ci]);
                        }
                    }
                }
            };
            if (_data && jQuery.isArray(_data)) {
                for (var ti = 0; ti < _data.length; ++ti) {
                    sanitizeEntry(_data[ti]);
                }
            }
            return origTooltipBuildFromData.apply(this, arguments);
        };
        TooltipModule.prototype._paleEmptyIconGuarded = true;
    }
}());
