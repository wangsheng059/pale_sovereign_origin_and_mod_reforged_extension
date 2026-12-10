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
        this.mPaleCampButton = this.mContainer.createTextButton("亡者的营地", function () {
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
    // Plan-A Permanent Undead Promotion Animation (+ hand-painted rotating sigil)
    // 3-second skippable prototype, ES5 / Coherent GT Chrome 45 compatible.
    // -------------------------------------------------------------------------
    var PROMO_DURATION_MS = 3000;
    var PROMO_STAGE_W = 760;
    var PROMO_STAGE_H = 620;
    var PROMO_SIGIL_URL = Path.GFX + "ui/events/pale_promo_sigil.png";

    function promoPalette(family, branchKey, tier) {
        if (family === "ghost") {
            if (branchKey === "soul_reaver" || branchKey === "nether_reaper") {
                return { primary: "#b86eff", rgb: "184,110,255", core: "#f5e3ff", ring: "#c98eff", badge: "#d3a6ff" };
            }
            if (branchKey === "mourning_banshee") {
                return { primary: "#bce2ff", rgb: "188,226,255", core: "#ffffff", ring: "#d8efff", badge: "#e2f3ff" };
            }
            if (branchKey === "void_walker") {
                return { primary: "#70e6dc", rgb: "112,230,220", core: "#fff7d6", ring: "#e8c86e", badge: "#f0d486" };
            }
            return { primary: "#5ce2ee", rgb: "92,226,238", core: "#e6feff", ring: "#86f0fa", badge: "#9cf2fa" };
        }
        if (family === "zombie") {
            return { primary: "#6cd478", rgb: "108,212,120", core: "#ddffd6", ring: "#8be684", badge: "#9ee898" };
        }
        if (family === "ranged") {
            return { primary: "#58d4ca", rgb: "88,212,202", core: "#e2fffb", ring: "#84e8dc", badge: "#9eece2" };
        }
        // skeleton melee default
        return {
            primary: tier >= 3 ? "#f0c96e" : "#dfc07c",
            rgb: tier >= 3 ? "240,201,110" : "223,192,124",
            core: "#fff7db",
            ring: "#edd18b",
            badge: "#f2d896"
        };
    }

    function promoMakeCanvas(w, h) {
        var c = document.createElement("canvas");
        c.width = Math.max(1, w | 0);
        c.height = Math.max(1, h | 0);
        return c;
    }

    function promoSnapshotDrawable(src, w, h) {
        var c = promoMakeCanvas(w, h);
        c.getContext("2d").drawImage(src, 0, 0, c.width, c.height);
        return c;
    }

    // Pure GPU white silhouette via source-atop (verified supported in Coherent GT Chrome 45; avoids getImageData).
    function promoMakeWhiteSilhouette(srcCanvas) {
        var c = promoMakeCanvas(srcCanvas.width, srcCanvas.height);
        var ctx = c.getContext("2d");
        ctx.drawImage(srcCanvas, 0, 0);
        ctx.globalCompositeOperation = "source-atop";
        ctx.fillStyle = "#ffffff";
        ctx.fillRect(0, 0, c.width, c.height);
        ctx.globalCompositeOperation = "source-over";
        return c;
    }

    function promoMakeTintedSigil(sigilImg, tintColor, coreColor) {
        var sz = 512;
        var c = promoMakeCanvas(sz, sz);
        var ctx = c.getContext("2d");
        ctx.drawImage(sigilImg, 0, 0, sz, sz);
        ctx.globalCompositeOperation = "source-atop";
        ctx.fillStyle = tintColor;
        ctx.globalAlpha = 0.78;
        ctx.fillRect(0, 0, sz, sz);
        if (coreColor) {
            ctx.globalCompositeOperation = "lighter";
            ctx.globalAlpha = 0.22;
            ctx.drawImage(sigilImg, 0, 0, sz, sz);
        }
        ctx.globalAlpha = 1.0;
        ctx.globalCompositeOperation = "source-over";
        return c;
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
            var dist = 125 + Math.random() * (isTier3 ? 175 : 135);
            list.push({
                angle: angle,
                startDist: dist,
                spin: (Math.random() < 0.5 ? 1 : -1) * (0.9 + Math.random() * 1.4),
                size: 2.0 + Math.random() * (isTier3 ? 4.2 : 3.2),
                phase: Math.random(),
                burstAngle: angle + (Math.random() - 0.5) * 0.55,
                burstSpeed: 120 + Math.random() * (isTier3 ? 250 : 190),
                driftX: (Math.random() - 0.5) * 26,
                driftY: -(26 + Math.random() * 58),
                bright: Math.random() > 0.42
            });
        }
        return list;
    }

    WorldEventScreen.prototype.palePromoPreload = function (_oldPath) {
        var self = this;
        if (!_oldPath) return;
        if (!this.mPalePromoSigilImg) {
            promoLoadImage(PROMO_SIGIL_URL, 2000, function (im) {
                if (im) self.mPalePromoSigilImg = im;
            });
        }
        promoLoadImage(Path.PROCEDURAL + _oldPath, 1800, function (im) {
            if (!im || !im.naturalWidth || !im.naturalHeight) return;
            self.mPalePromoCache = {
                path: _oldPath,
                canvas: promoSnapshotDrawable(im, im.naturalWidth, im.naturalHeight),
                w: im.naturalWidth,
                h: im.naturalHeight
            };
        });
    };

    WorldEventScreen.prototype.stopPalePromotionAnim = function (_immediate, _skipped) {
        var state = this.mPalePromoState;
        if (!state) return;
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
                ov.addClass("is-closing");
                setTimeout(function () {
                    ov.remove();
                }, 200);
            }
        }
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
            newLv: parseInt(parts[9], 10) || 1
        };

        this.stopPalePromotionAnim(true, false);

        var runToken = (this.mPalePromoToken || 0) + 1;
        this.mPalePromoToken = runToken;

        var cachedOld = (this.mPalePromoCache && this.mPalePromoCache.path === cfg.oldPath) ? this.mPalePromoCache.canvas : null;
        var pending = 3;
        var oldCanvas = cachedOld;
        var newCanvas = null;
        var sigilImg = this.mPalePromoSigilImg || null;

        function onPartLoaded() {
            if (--pending > 0) return;
            if (self.mPalePromoToken !== runToken) return;
            self._startPalePromotionStage(cfg, oldCanvas, newCanvas, sigilImg);
        }

        if (cachedOld) {
            onPartLoaded();
        } else {
            promoLoadImage(cfg.oldPath ? (Path.PROCEDURAL + cfg.oldPath) : "", 1400, function (im) {
                if (im && im.naturalWidth && im.naturalHeight) {
                    oldCanvas = promoSnapshotDrawable(im, im.naturalWidth, im.naturalHeight);
                }
                onPartLoaded();
            });
        }

        promoLoadImage(cfg.newPath ? (Path.PROCEDURAL + cfg.newPath) : "", 1600, function (im) {
            if (im && im.naturalWidth && im.naturalHeight) {
                newCanvas = promoSnapshotDrawable(im, im.naturalWidth, im.naturalHeight);
            }
            onPartLoaded();
        });

        if (sigilImg) {
            onPartLoaded();
        } else {
            promoLoadImage(PROMO_SIGIL_URL, 1600, function (im) {
                if (im) {
                    sigilImg = im;
                    self.mPalePromoSigilImg = im;
                }
                onPartLoaded();
            });
        }
    };

    WorldEventScreen.prototype._startPalePromotionStage = function (cfg, oldCanvas, newCanvas, sigilImg) {
        var self = this;
        if (!newCanvas && !oldCanvas) return;
        if (!oldCanvas) oldCanvas = newCanvas;
        if (!newCanvas) newCanvas = oldCanvas;

        var pal = promoPalette(cfg.family, cfg.branchKey, cfg.tier);
        var isT3 = cfg.tier >= 3;

        var oldWhite = promoMakeWhiteSilhouette(oldCanvas);
        var newWhite = promoMakeWhiteSilhouette(newCanvas);
        var sigilOuter = sigilImg ? promoMakeTintedSigil(sigilImg, pal.ring, pal.core) : null;
        var sigilInner = (sigilImg && isT3) ? promoMakeTintedSigil(sigilImg, pal.core, "#ffffff") : null;

        // Uniform pixel magnification so larger T3 portraits naturally look grander than T1 without stretching.
        var maxH = Math.max(oldCanvas.height, newCanvas.height, 120);
        var mag = Math.min(2.35, 290 / maxH);
        var cx = PROMO_STAGE_W * 0.5;
        var cy = 286;
        var anchorY = 408;

        var overlay = $('<div class="pale-promo-overlay"/>');
        var stage = $('<div class="pale-promo-stage"/>');
        var canvas = document.createElement("canvas");
        canvas.className = "pale-promo-canvas";
        canvas.width = PROMO_STAGE_W;
        canvas.height = PROMO_STAGE_H;
        stage.append(canvas);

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

        // Trigger smooth fade-in on next frame
        setTimeout(function () {
            overlay.addClass("is-visible");
        }, 16);

        var particles = promoCreateParticles(isT3 ? 66 : 38, cx, cy, isT3);
        var ctx = canvas.getContext("2d");
        var raf = window.requestAnimationFrame || window.webkitRequestAnimationFrame || function (fn) { return setTimeout(fn, 16); };

        var stats = {
            started: true,
            finished: false,
            skipped: false,
            frames: 0,
            elapsedMs: 0,
            oldW: oldCanvas.width,
            oldH: oldCanvas.height,
            newW: newCanvas.width,
            newH: newCanvas.height,
            sigilLoaded: !!sigilOuter,
            sigilW: sigilImg ? sigilImg.naturalWidth : 0,
            sigilH: sigilImg ? sigilImg.naturalHeight : 0,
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
            chargeCueSent: false,
            burstCueSent: false,
            revealShown: false,
            rotAngle: 0,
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

        function drawPortrait(baseC, whiteC, scale, whiteAlpha, jitterX, jitterY) {
            var dw = baseC.width * mag * scale;
            var dh = baseC.height * mag * scale;
            var dx = cx - dw * 0.5 + (jitterX || 0);
            var dy = anchorY - dh + (jitterY || 0);
            if (whiteAlpha < 0.995) {
                ctx.globalAlpha = 1.0;
                ctx.drawImage(baseC, dx, dy, dw, dh);
            }
            if (whiteAlpha > 0.005) {
                ctx.globalAlpha = Math.min(1.0, whiteAlpha);
                ctx.drawImage(whiteC, dx, dy, dw, dh);
                ctx.globalAlpha = 1.0;
            }
        }

        function tick() {
            if (self.mPalePromoState !== state) return;
            var now = Date.now();
            var dt = Math.min(0.05, Math.max(0.001, (now - state.lastNow) / 1000));
            state.lastNow = now;
            var t = now - state.wallStart;
            stats.frames++;

            // Synchronized Squirrel SFX cues
            if (!state.chargeCueSent && t >= 900) {
                state.chargeCueSent = true;
                if (self.mSQHandle !== null) {
                    SQ.call(self.mSQHandle, "onPalePromoSound", cfg.family === "ghost" ? "charge_ghost" : "charge");
                }
            }
            if (!state.burstCueSent && t >= 1750) {
                state.burstCueSent = true;
                if (self.mSQHandle !== null) {
                    SQ.call(self.mSQHandle, "onPalePromoSound", isT3 ? "burst_t3" : "burst_t2");
                }
                header.addClass("is-hidden");
            }
            if (!state.revealShown && t >= 1980) {
                state.revealShown = true;
                reveal.addClass("is-shown");
            }

            // Compute rotation speed curve (accelerates during morph, calms after burst)
            var spinSpeed = 0.65;
            if (t >= 550 && t < 1750) {
                var uSpin = (t - 550) / 1200;
                spinSpeed = 0.65 + uSpin * uSpin * (isT3 ? 3.8 : 2.9);
            } else if (t >= 1750 && t < 2300) {
                var uCool = (t - 1750) / 550;
                spinSpeed = 2.6 * (1 - uCool) + 0.38;
            } else if (t >= 2300) {
                spinSpeed = 0.38;
            }
            state.rotAngle += spinSpeed * dt;

            ctx.clearRect(0, 0, PROMO_STAGE_W, PROMO_STAGE_H);

            // 1. Back radial energy aura
            var auraIntensity = 0.28;
            if (t < 550) {
                auraIntensity = 0.28 * (t / 550);
            } else if (t < 1750) {
                auraIntensity = 0.28 + 0.42 * ((t - 550) / 1200);
            } else if (t < 2150) {
                auraIntensity = 0.85 - 0.35 * ((t - 1750) / 400);
            } else {
                auraIntensity = 0.48 + 0.06 * Math.sin((t - 2150) * 0.006);
            }
            var auraR = isT3 ? 255 : 215;
            var grad = ctx.createRadialGradient(cx, cy, 18, cx, cy, auraR);
            grad.addColorStop(0, "rgba(" + pal.rgb + "," + (auraIntensity * 0.85).toFixed(3) + ")");
            grad.addColorStop(0.55, "rgba(" + pal.rgb + "," + (auraIntensity * 0.26).toFixed(3) + ")");
            grad.addColorStop(1, "rgba(" + pal.rgb + ",0)");
            ctx.save();
            ctx.globalCompositeOperation = "lighter";
            ctx.fillStyle = grad;
            ctx.beginPath();
            ctx.arc(cx, cy, auraR, 0, Math.PI * 2);
            ctx.fill();
            ctx.restore();

            // 2. Hand-painted rotating necromantic magic circle PNG
            if (sigilOuter) {
                var sigScale = 1.0;
                var sigAlpha = 0.88;
                if (t < 480) {
                    var uIn = t / 480;
                    var easeOut = 1 - Math.pow(1 - uIn, 3);
                    sigScale = 0.62 + 0.38 * easeOut;
                    sigAlpha = 0.88 * easeOut;
                } else if (t >= 1750 && t < 2050) {
                    var uKick = (t - 1750) / 300;
                    sigScale = 1.0 + 0.14 * Math.sin(uKick * Math.PI);
                    sigAlpha = 1.0;
                } else if (t >= 2050) {
                    sigScale = isT3 ? 1.06 : 1.0;
                    sigAlpha = 0.78;
                }
                var outerDraw = (isT3 ? 458 : 408) * sigScale;
                ctx.save();
                ctx.translate(cx, cy);
                ctx.rotate(state.rotAngle);
                ctx.globalAlpha = sigAlpha;
                ctx.drawImage(sigilOuter, -outerDraw * 0.5, -outerDraw * 0.5, outerDraw, outerDraw);
                ctx.restore();

                // T3 grand dual counter-rotating inner rune ring
                if (sigilInner) {
                    var innerDraw = 312 * sigScale;
                    ctx.save();
                    ctx.translate(cx, cy);
                    ctx.rotate(-state.rotAngle * 1.45);
                    ctx.globalCompositeOperation = "lighter";
                    ctx.globalAlpha = sigAlpha * 0.52;
                    ctx.drawImage(sigilInner, -innerDraw * 0.5, -innerDraw * 0.5, innerDraw, innerDraw);
                    ctx.restore();
                }
            }

            // 3. T3 Climax vertical soul-fire pillar behind portrait
            if (isT3 && t >= 1700 && t <= 2280) {
                var uBeam = (t - 1700) / 580;
                var beamAlpha = Math.sin(uBeam * Math.PI) * 0.72;
                var beamW = 90 + 130 * Math.sin(uBeam * Math.PI);
                var bGrad = ctx.createLinearGradient(cx - beamW, 0, cx + beamW, 0);
                bGrad.addColorStop(0, "rgba(" + pal.rgb + ",0)");
                bGrad.addColorStop(0.35, "rgba(" + pal.rgb + "," + (beamAlpha * 0.55).toFixed(3) + ")");
                bGrad.addColorStop(0.5, "rgba(255,255,255," + beamAlpha.toFixed(3) + ")");
                bGrad.addColorStop(0.65, "rgba(" + pal.rgb + "," + (beamAlpha * 0.55).toFixed(3) + ")");
                bGrad.addColorStop(1, "rgba(" + pal.rgb + ",0)");
                ctx.save();
                ctx.globalCompositeOperation = "lighter";
                ctx.fillStyle = bGrad;
                ctx.fillRect(cx - beamW, 0, beamW * 2, PROMO_STAGE_H);
                ctx.restore();
            }

            // 4. Portrait morph choreography (Old -> White Silhouette Oscillation -> Burst -> New)
            if (t < 550) {
                var pIn = Math.min(1, t / 300);
                drawPortrait(oldCanvas, oldWhite, 0.94 + 0.06 * pIn, 0, 0, 0);
            } else if (t < 850) {
                var uRamp = (t - 550) / 300;
                drawPortrait(oldCanvas, oldWhite, 1.0 + 0.03 * uRamp, uRamp, 0, 0);
            } else if (t < 1750) {
                // Accelerating Pokemon-style silhouette alternation!
                var uMorph = (t - 850) / 900;
                var phase = Math.PI * (3.5 * uMorph + 9.0 * uMorph * uMorph);
                var showNew = Math.sin(phase) < 0;
                var pulse = 1.02 + 0.09 * uMorph + 0.03 * Math.abs(Math.cos(phase));
                var shake = uMorph > 0.55 ? (uMorph - 0.55) * 4.5 : 0;
                var jx = shake ? (Math.random() - 0.5) * shake : 0;
                var jy = shake ? (Math.random() - 0.5) * shake : 0;
                if (showNew) {
                    drawPortrait(newCanvas, newWhite, pulse, 1.0, jx, jy);
                } else {
                    drawPortrait(oldCanvas, oldWhite, pulse, 1.0, jx, jy);
                }
            } else if (t < 2120) {
                var uReveal = (t - 1750) / 370;
                var settle = 1.18 - 0.13 * (1 - Math.pow(1 - uReveal, 3));
                var remWhite = Math.max(0, 1.0 - uReveal * 1.35);
                drawPortrait(newCanvas, newWhite, settle, remWhite, 0, 0);
            } else {
                var bob = Math.sin((t - 2120) * 0.005) * 2.5;
                drawPortrait(newCanvas, newWhite, 1.05, 0, 0, bob);
            }

            // 5. Soul-fire particles (converging inward before 1750ms, exploding outward after 1750ms)
            ctx.save();
            ctx.globalCompositeOperation = "lighter";
            for (var i = 0; i < particles.length; ++i) {
                var p = particles[i];
                var px, py, pAlpha, pSize;
                if (t < 1750) {
                    var prog = ((t / 1150) + p.phase) % 1.0;
                    var speedBoost = t > 550 ? (1.0 + ((t - 550) / 1200) * 0.8) : 1.0;
                    var rDist = p.startDist * (1.0 - prog);
                    var ang = p.angle + p.spin * prog * 2.2 * speedBoost;
                    px = cx + Math.cos(ang) * rDist;
                    py = cy + Math.sin(ang) * rDist * 0.88;
                    pAlpha = Math.sin(prog * Math.PI) * (0.45 + 0.45 * (t / 1750));
                    pSize = p.size * (0.55 + 0.65 * (1 - prog));
                } else {
                    var tb = (t - 1750) / 1000;
                    var drag = 1 - Math.exp(-tb * 2.4);
                    px = cx + Math.cos(p.burstAngle) * p.burstSpeed * drag + p.driftX * tb;
                    py = cy + Math.sin(p.burstAngle) * p.burstSpeed * drag * 0.85 + p.driftY * tb;
                    pAlpha = Math.max(0, 1.0 - tb * 0.82);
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
            ctx.restore();

            // 6. Climax shockwave ring(s) & full flash bloom (1750 - 2160ms)
            if (t >= 1750 && t <= 2200) {
                var uS = (t - 1750) / 450;
                var easeS = 1 - Math.pow(1 - uS, 3);
                ctx.save();
                ctx.globalCompositeOperation = "lighter";

                // Primary expanding ring
                var ringR = 24 + easeS * (isT3 ? 330 : 265);
                var ringA = Math.max(0, (1 - uS) * 0.92);
                ctx.strokeStyle = "rgba(" + pal.rgb + "," + ringA.toFixed(3) + ")";
                ctx.lineWidth = Math.max(1.5, (1 - uS) * (isT3 ? 11 : 7));
                ctx.beginPath();
                ctx.arc(cx, cy, ringR, 0, Math.PI * 2);
                ctx.stroke();

                // Secondary crisp white ring for T3
                if (isT3 && uS > 0.08) {
                    var uS2 = (uS - 0.08) / 0.92;
                    var ringR2 = 16 + (1 - Math.pow(1 - uS2, 3)) * 255;
                    var ringA2 = Math.max(0, (1 - uS2) * 0.85);
                    ctx.strokeStyle = "rgba(255,255,255," + ringA2.toFixed(3) + ")";
                    ctx.lineWidth = Math.max(1, (1 - uS2) * 5);
                    ctx.beginPath();
                    ctx.arc(cx, cy, ringR2, 0, Math.PI * 2);
                    ctx.stroke();
                }

                // Bright radial flash bloom right at climax peak
                if (uS < 0.72) {
                    var flashA = Math.pow(1 - uS / 0.72, 1.8) * (isT3 ? 0.95 : 0.78);
                    var fGrad = ctx.createRadialGradient(cx, cy, 8, cx, cy, isT3 ? 340 : 270);
                    fGrad.addColorStop(0, "rgba(255,255,255," + flashA.toFixed(3) + ")");
                    fGrad.addColorStop(0.45, "rgba(" + pal.rgb + "," + (flashA * 0.55).toFixed(3) + ")");
                    fGrad.addColorStop(1, "rgba(" + pal.rgb + ",0)");
                    ctx.fillStyle = fGrad;
                    ctx.beginPath();
                    ctx.arc(cx, cy, isT3 ? 340 : 270, 0, Math.PI * 2);
                    ctx.fill();
                }
                ctx.restore();
            }

            if (t >= PROMO_DURATION_MS) {
                self.stopPalePromotionAnim(false, false);
                return;
            }
            state.rafId = raf(tick);
        }

        state.rafId = raf(tick);
    };

    var origEventHide = WorldEventScreen.prototype.hide;
    WorldEventScreen.prototype.hide = function () {
        this.stopPalePromotionAnim(true, false);
        return origEventHide.apply(this, arguments);
    };

    var origEventDestroy = WorldEventScreen.prototype.destroyDIV;
    WorldEventScreen.prototype.destroyDIV = function () {
        this.stopPalePromotionAnim(true, false);
        this.mPalePromoCache = null;
        return origEventDestroy.apply(this, arguments);
    };
}());
