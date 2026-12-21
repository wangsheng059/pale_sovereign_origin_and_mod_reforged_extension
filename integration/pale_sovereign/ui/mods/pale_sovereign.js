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
        if (this.mBanners && this.mBanners.length) {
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

    function paleResolveGfxUrl(rawPath) {
        if (!rawPath) return Path.GFX + "ui/events/pale/camp.jpg";
        if (rawPath.indexOf("coui://") === 0) return rawPath;
        if (rawPath.indexOf("gfx/") === 0) return "coui://" + rawPath;
        return Path.GFX + rawPath;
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
        var iconUrl = pet.icon ? paleResolveGfxUrl(pet.icon) : "";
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
                var sIconUrl = sl.icon ? paleResolveGfxUrl(sl.icon) : "";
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
            var gIcon = g.icon ? paleResolveGfxUrl(g.icon) : "";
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
        var hint = _metaMatch[3] || "";
        if (hint === "INSPECT" || hint.indexOf("INSPECT:") === 0) {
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
}());
