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
        if (this.mPaleCampEscHandler) {
            window.removeEventListener("keydown", this.mPaleCampEscHandler, false);
            this.mPaleCampEscHandler = null;
        }
        return origEventHide.apply(this, arguments);
    };

    var origEventDestroy = WorldEventScreen.prototype.destroyDIV;
    WorldEventScreen.prototype.destroyDIV = function () {
        this.stopPalePromotionAnim(true, false);
        if (this.mPaleCampEscHandler) {
            window.removeEventListener("keydown", this.mPaleCampEscHandler, false);
            this.mPaleCampEscHandler = null;
        }
        this.mPalePromoCache = null;
        this.mPaleCampUI = null;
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
        "亡者之城 · 检阅死卒": { shortLabel: "亡者之城 · 检阅死卒", cost: "防腐尸骸", desc: "检阅当前受统治亡者之城的待选死卒名册，从中征召常驻亡灵入列。" },
        "处置营中异事": { shortLabel: "处置营中异事", cost: "营地事件", desc: "处理当前营地中待决的誓约、法杖蜕变、旧棺或古墓异动。" },
        "让候补换到导师身边": { shortLabel: "切换候补勇士出战", cost: "无消耗", desc: "将仓库中的候补棺椁换至导师饰品栏随军出战，原出战棺椁转入候补。" },
        "常驻亡灵升阶 · 重铸形骸": { shortLabel: "常驻亡灵升阶", cost: "魂玉 / 防腐尸骸", desc: "将达到 7 级的常驻骷髅、缝合行尸与无根幽魂送入重铸法阵，晋升中阶与高阶精锐分支。" },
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
        "亡者兵营": { shortLabel: "亡者兵营", cost: "3 点防腐尸骸", desc: "每 7 天提供一批待选常驻亡灵名册；升级兵营后新征召亡灵起始等级直接 +2。" },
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
        if (this.mContainer) {
            this.mContainer.removeClass("pale-camp-mode");
        }
        if (this.mPaleCampEscHandler) {
            window.removeEventListener("keydown", this.mPaleCampEscHandler, false);
            this.mPaleCampEscHandler = null;
        }
    };

    WorldEventScreen.prototype.renderPaleCampEvent = function (_data, _metaMatch) {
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
            ui.backActionId = backEntry.id;
            ui.backBtn.removeClass("is-disabled").text(backPlain);
            ui.backBtn.on("click", function () {
                self.notifyBackendButtonPressed(backEntry.id);
            });
            ui.backBtn.on("mouseenter", function () {
                ui.slotsBox.find(".pale-camp-btn").removeClass("is-active-preview");
                setPreview({
                    title: backPlain,
                    cost: "快捷键：Esc",
                    desc: backPlain === "合上账簿" ? "合上亡者账簿并返回世界地图。" : "返回上一级营地或古堡管理界面。"
                });
            });
        } else {
            ui.backActionId = null;
            ui.backBtn.addClass("is-disabled").text("—");
        }

        // Bind Esc shortcut safely (yields to 3s promotion animation if playing)
        if (this.mPaleCampEscHandler) {
            window.removeEventListener("keydown", this.mPaleCampEscHandler, false);
        }
        this.mPaleCampEscHandler = function (ev) {
            var code = ev.keyCode || ev.which;
            if (code !== 27) return;
            if (!self.mIsVisible || !self.mContainer || !self.mContainer.hasClass("pale-camp-mode")) return;
            if (self.mPalePromoState) return;
            if (ui.backActionId !== null) {
                ev.preventDefault();
                ev.stopPropagation();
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
                            ui.slotsBox.find(".pale-camp-btn").removeClass("is-active-preview");
                            btn.addClass("is-active-preview");
                            setPreview(act);
                        });
                        btn.on("click", function () {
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
