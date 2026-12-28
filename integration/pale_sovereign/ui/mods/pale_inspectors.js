(function () {
    "use strict";

    // Unified Read-Only Hub for Pale Sovereign camp UI (route-aware, Coherent GT Chrome 45 ES5).
    // Strictly ES5 strict-mode compliant: ZERO nested block function declarations.
    // Strictly read-only: exposes zero equipment-swap, recruit, or save-mutation controls.

    function cleanBBCode(s) {
        if (s === undefined || s === null) return "";
        var t = String(s);
        t = t.replace(/<br\s*\/?>|\[br\]/gi, "\n");
        t = t.replace(/\[img\][\s\S]*?\[\/img\]/gi, "");
        t = t.replace(/\[105109103116111111108116105112[^\]]*\][\s\S]*?\[\/105109103116111111108116105112\]/g, "");
        t = t.replace(/\[([^|\[\]=/][^|\[\]=]*)\|[^\[\]]+\]/g, function (_, disp) {
            return disp.indexOf("Img/") === 0 ? "" : disp;
        });
        t = t.replace(/\[\/?[a-zA-Z0-9_]+(?:=[^\]]*)?\]/g, "");
        t = t.replace(/\r/g, "").replace(/\n{3,}/g, "\n\n").replace(/^\s+|\s+$/g, "");
        return t;
    }

    function esc(s) {
        return String(s === undefined || s === null ? "" : s)
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
            .replace(/"/g, "&quot;");
    }

    function escClean(s) {
        return esc(cleanBBCode(s));
    }

    function resolveGfx(rawPath) {
        if (!rawPath) return "";
        var p = String(rawPath);
        if (p.indexOf("coui://") === 0) return p;
        if (p.indexOf("gfx/") === 0) return "coui://" + p;
        return Path.GFX + p;
    }

    function pill(text, cls) {
        return '<span class="pale-inspect-pill' + (cls ? (" " + cls) : "") + '">' + esc(text) + "</span>";
    }

    function hoverPill(text, cls, title, desc, tone) {
        var extra = (cls ? (cls + " ") : "") + "is-hoverable";
        return (
            '<span class="pale-inspect-pill ' + extra + '"' +
                ' data-tt-title="' + escClean(title || text) + '"' +
                ' data-tt-desc="' + escClean(desc || "暂无额外说明") + '"' +
                ' data-tt-tone="' + esc(tone || "cyan") + '">' +
                esc(text) +
            "</span>"
        );
    }

    function isTabAllowedForOath(tabKey, oath) {
        if (tabKey === "dashboard" || tabKey === "intel") return true;
        if (oath === 1) return (tabKey === "pet" || tabKey === "tier");
        if (oath === 2) return (tabKey === "soulbound");
        return false;
    }

    function getDashboardFooterHint(oath) {
        if (oath === 1) {
            return "战团全局状态看板：防腐秘仪、魂炉并行队列、周期倒计时与专属随从。";
        }
        if (oath === 2) {
            return "战团全局状态看板：防腐秘仪、魂炉并行队列、周期倒计时、术法淬玉、死灵精炼、魂玉统领与专属随从。";
        }
        return "战团全局状态看板：防腐秘仪、魂炉并行队列、周期倒计时与专属随从。";
    }

    function renderGearCard(g) {
        var gIcon = g.icon ? resolveGfx(g.icon) : "";
        var gFallback = g.iconFallback ? resolveGfx(g.iconFallback) : "";
        var cardCls = "pale-inspect-gear-card" + (g.empty ? " is-empty" : "") + (g.isNamed ? " is-named" : "");
        var srcHtml = g.source ? pill(g.source, g.isNamed ? "is-named-pill" : "is-cyan") : "";
        var iconBoxHtml = "";
        if (gIcon) {
            iconBoxHtml =
                '<img class="pale-inspect-gear-icon" src="' + esc(gIcon) + '"' +
                    (gFallback ? (' data-fb="' + esc(gFallback) + '"') : "") +
                    ' onerror="var fb=this.getAttribute(\'data-fb\');if(fb){this.removeAttribute(\'data-fb\');this.src=fb;return;}this.style.display=\'none\';if(this.nextSibling){this.nextSibling.style.display=\'block\';}"/>' +
                '<div class="pale-inspect-gear-empty-slot" style="display:none;">' + esc(g.slot) + "</div>";
        } else {
            iconBoxHtml = '<div class="pale-inspect-gear-empty-slot">' + esc(g.slot) + "</div>";
        }

        var tagsHtml = "";
        if (g.empty) {
            tagsHtml = '<div class="pale-inspect-gear-empty-note">' + esc(g.occupiedNote || "无装备") + "</div>";
        } else {
            var tg = [];
            if (srcHtml) {
                tg.push(srcHtml);
            }
            var arr = jQuery.isArray(g.tags) ? g.tags : [];
            for (var t = 0; t < arr.length; ++t) {
                tg.push('<span class="pale-inspect-gear-tag">' + esc(arr[t]) + "</span>");
            }
            tagsHtml = '<div class="pale-inspect-gear-tags">' + (tg.length > 0 ? tg.join("") : '<span class="pale-inspect-gear-tag">无额外数值</span>') + "</div>";
        }
        return (
            '<div class="' + cardCls + '">' +
                '<div class="pale-inspect-gear-icon-box">' + iconBoxHtml + "</div>" +
                '<div class="pale-inspect-gear-info">' +
                    '<div class="pale-inspect-gear-head">' +
                        '<span class="pale-inspect-gear-slot">' + esc(g.slot) + "</span>" +
                        '<span class="pale-inspect-gear-name">' + esc(g.name) + "</span>" +
                    "</div>" +
                    tagsHtml +
                "</div>" +
            "</div>"
        );
    }

    function renderTierBranchGrid(list, isT3) {
        var cards = [];
        for (var idx = 0; idx < list.length; ++idx) {
            var b = list[idx];
            var bIcon = b.icon ? resolveGfx(b.icon) : "";
            var st = b.stats || {};
            var msList = [
                ["生命", st.hp], ["疲劳", st.sta], ["行动点", st.ap],
                ["近攻", st.matk], ["远攻", st.ratk], ["近防", st.mdef],
                ["远防", st.rdef], ["主动", st.init], ["决心", st.brv]
            ];
            var msHtml = [];
            for (var m = 0; m < msList.length; ++m) {
                msHtml.push('<span class="pale-tier-ms' + (m % 3 === 2 ? " is-last3" : "") + '">' + msList[m][0] + "<b>" + esc(msList[m][1]) + "</b></span>");
            }
            var skHtml = [];
            var sks = jQuery.isArray(b.skills) ? b.skills : [];
            for (var sIdx = 0; sIdx < sks.length; ++sIdx) {
                var sk = sks[sIdx];
                skHtml.push(
                    '<div class="pale-tier-skill-box' + (isT3 ? " is-t3" : "") + '">' +
                        '<div class="pale-tier-skill-name">' + esc(sk.name) + "</div>" +
                        '<div class="pale-card-pills">' + pill(sk.isActive ? "主动技" : "专属被动", sk.isActive ? "is-gold" : "is-cyan") + "</div>" +
                        "<div>" + escClean(sk.desc) + "</div>" +
                    "</div>"
                );
            }
            var nextHtml = "";
            if (jQuery.isArray(b.nextBranches) && b.nextBranches.length > 0) {
                nextHtml = '<div class="pale-tier-next">定向高阶路径 → ' + esc(b.nextBranches.join(" / ")) + "</div>";
            }
            var allowHtml = b.allowedWeapons ? pill("限定：" + b.allowedWeapons, "is-violet") : "";
            var cavPill = b.cavalry ? pill("骑兵 · 必得骑术" + (b.giftMountName ? (" · 赠【" + b.giftMountName + "】") : ""), "is-gold") : "";
            var cavCostLine = (b.cavalry && b.costText) ? ('<div class="pale-tier-next">骑兵升阶消耗：' + esc(b.costText) + "</div>") : "";
            cards.push(
                '<div class="pale-hub-card-2' + (isT3 ? " is-t3" : "") + (idx % 2 === 1 ? " is-even" : "") + '">' +
                    '<div class="pale-tier-head">' +
                        (bIcon ? ('<img class="pale-tier-icon" src="' + esc(bIcon) + '"/>') : "") +
                        '<div class="pale-tier-head-meta">' +
                            '<div class="pale-tier-name">' + esc(b.name) + "</div>" +
                            '<div class="pale-card-pills">' +
                                pill(isT3 ? "T3 高阶" : "T2 中阶", isT3 ? "is-gold" : "is-cyan") +
                                pill("在编 " + (b.count || 0) + " 名", b.count > 0 ? "is-green" : "") +
                                cavPill +
                                allowHtml +
                            "</div>" +
                        "</div>" +
                    "</div>" +
                    '<div class="pale-tier-mini-stats">' + msHtml.join("") + "</div>" +
                    skHtml.join("") +
                    cavCostLine +
                    nextHtml +
                "</div>"
            );
        }
        return '<div class="pale-hub-grid-2">' + cards.join("") + "</div>";
    }

    function starStr(n) {
        var c = parseInt(n, 10) || 0;
        if (c <= 0) return "";
        if (c === 1) return '<span class="pale-sb-star">★</span>';
        if (c === 2) return '<span class="pale-sb-star">★★</span>';
        return '<span class="pale-sb-star">★★★</span>';
    }

    var PRIMARY_TABS = [
        { key: "dashboard", label: "冥府总览", sq: "onPaleGetDashboard", hint: "战团全局状态看板：防腐秘仪、魂炉并行队列、周期倒计时与专属随从。" },
        { key: "pet", label: "勇士与魂典", sq: "onPaleGetPetInspector", hint: "只读检阅战团全部亡灵宠物基础属性、已吞噬魂质与装备（特质/伤势可悬停查看效果），以及 30 项可缚之魂图鉴。" },
        { key: "tier", label: "升阶图谱", sq: "onPaleGetTierAtlas", hint: "常驻亡灵 4 系 27 升阶分支总览、属性浮动区间、专属技能、定向路径与升阶保留专属特技组。" },
        { key: "soulbound", label: "锁魂档案", sq: "onPaleGetSoulboundArchive", hint: "天灾路线锁魂者档案、导师疲劳占用、破限与缚魂镣铐联动、只读装备（特质/特技可悬停查看效果）及 5 职业完整树与敌种表。" },
        { key: "intel", label: "军情传奇", sq: "onPaleGetMilitaryIntel", hint: "古堡与亡城驻防实况、随军部队状态、净世圣教军全局态势及 3 大 Boss × 9 件传奇圣器收集清单。" }
    ];

    WorldEventScreen.prototype.hidePaleHubTooltip = function () {
        if (this.mPaleHubUI && this.mPaleHubUI.tooltip) {
            this.mPaleHubUI.tooltip.removeClass("is-visible is-red is-gold is-violet");
        }
    };

    // Anchor tooltip cleanly to the hovered element once on mouseenter (no mousemove dragging).
    // Prevents Coherent GT dirty-rect repaint artifacts on rapid cursor movement.
    WorldEventScreen.prototype.positionPaleHubTooltipForElement = function ($el) {
        var ui = this.mPaleHubUI;
        if (!ui || !ui.tooltip || !ui.tooltip.hasClass("is-visible") || !$el || $el.length === 0) return;
        var shellOff = ui.shell.offset();
        var elOff = $el.offset();
        if (!shellOff || !elOff) return;

        var shellW = ui.shell.outerWidth() || 1160;
        var shellH = ui.shell.outerHeight() || 720;
        var elW = $el.outerWidth() || 80;
        var elH = $el.outerHeight() || 28;
        var ttW = ui.tooltip.outerWidth() || 420;
        var ttH = ui.tooltip.outerHeight() || 140;

        var elLeft = elOff.left - shellOff.left;
        var elTop = elOff.top - shellOff.top;

        var left = elLeft;
        if (left + ttW > shellW - 18) {
            left = elLeft + elW - ttW;
        }
        if (left + ttW > shellW - 18) {
            left = shellW - ttW - 18;
        }
        if (left < 14) left = 14;

        var top = elTop - ttH - 10;
        if (top < 14) {
            top = elTop + elH + 10;
        }
        if (top + ttH > shellH - 14) {
            top = shellH - ttH - 14;
        }
        if (top < 14) top = 14;

        ui.tooltip.css({ left: Math.round(left) + "px", top: Math.round(top) + "px" });
    };

    WorldEventScreen.prototype.syncPaleHubOathTabs = function (_ui, _oath) {
        if (!_ui) return;
        var o = (typeof _oath === "number") ? _oath : _ui.oath;
        if (o === undefined || o === null) o = 0;
        _ui.oath = o;
        for (var i = 0; i < PRIMARY_TABS.length; ++i) {
            var tk = PRIMARY_TABS[i].key;
            var allowed = isTabAllowedForOath(tk, o);
            _ui.mainTabs.find('.pale-hub-nav-tab[data-hub-tab="' + tk + '"]').toggleClass("is-hidden", !allowed);
        }
    };

    WorldEventScreen.prototype.ensurePaleHubUI = function () {
        if (this.mPaleHubUI) return this.mPaleHubUI;
        var self = this;
        var shell = $('<div class="pale-hub-shell"/>');

        var topbar = $('<div class="pale-hub-topbar"/>');
        var brand = $('<div class="pale-hub-brand title-font-big">亡者营地 · 冥府典籍</div>');
        var mainTabs = $('<div class="pale-hub-main-tabs"/>');
        var roBadge = $('<div class="pale-hub-ro-badge">只读 · 不可修改</div>');
        topbar.append(brand).append(mainTabs).append(roBadge);

        for (var i = 0; i < PRIMARY_TABS.length; ++i) {
            (function (tabDef) {
                var el = $('<div class="pale-hub-nav-tab" data-hub-tab="' + tabDef.key + '"/>').text(tabDef.label);
                el.on("click", function () {
                    self.switchPaleHubTab(tabDef.key, null);
                });
                mainTabs.append(el);
            }(PRIMARY_TABS[i]));
        }

        var subbar = $('<div class="pale-hub-subbar"/>');
        var subtabs = $('<div class="pale-hub-subtabs"/>');
        var kpi = $('<div class="pale-hub-kpi"/>');
        subbar.append(subtabs).append(kpi);

        var body = $('<div class="pale-hub-body"/>');

        var footer = $('<div class="pale-hub-footer"/>');
        var footHint = $('<div class="pale-hub-foot-hint"/>');
        var backBtn = $('<div class="ui-control button pale-camp-btn pale-hub-back-btn">返回营地</div>');
        footer.append(footHint).append(backBtn);

        var tooltip = $('<div class="pale-hub-tooltip"><div class="pale-hub-tt-title"></div><div class="pale-hub-tt-body"></div></div>');
        shell.append(topbar).append(subbar).append(body).append(footer).append(tooltip);
        this.mDialogContainer.append(shell);

        // Element-anchored delegated hover handlers (no mousemove storm)
        body.on("mouseenter", ".is-hoverable, .pale-sb-perk-chip[data-tt-desc]", function () {
            var $el = $(this);
            var title = $el.attr("data-tt-title") || "";
            var desc = $el.attr("data-tt-desc") || "";
            var tone = $el.attr("data-tt-tone") || "cyan";
            if (!title && !desc) return;
            tooltip.removeClass("is-red is-gold is-violet");
            if (tone === "red") tooltip.addClass("is-red");
            else if (tone === "gold") tooltip.addClass("is-gold");
            else if (tone === "violet") tooltip.addClass("is-violet");
            tooltip.find(".pale-hub-tt-title").text(title);
            tooltip.find(".pale-hub-tt-body").text(desc || "暂无额外说明");
            tooltip.addClass("is-visible");
            self.positionPaleHubTooltipForElement($el);
        });
        body.on("mouseleave", ".is-hoverable, .pale-sb-perk-chip[data-tt-desc]", function () {
            self.hidePaleHubTooltip();
        });
        body.on("wheel mousewheel scroll", function () {
            self.hidePaleHubTooltip();
        });

        this.mPaleHubUI = {
            shell: shell,
            mainTabs: mainTabs,
            subtabs: subtabs,
            kpi: kpi,
            body: body,
            footHint: footHint,
            backBtn: backBtn,
            tooltip: tooltip,
            backActionId: null,
            oath: 0,
            activeTab: "dashboard",
            subState: {
                dashboard: "overview",
                pet: "profile",
                tier: "skeleton",
                soulbound: "roster",
                intel: "garrison"
            },
            selectedPetIdx: 0,
            codexFilter: "all",
            selectedSbIdx: 0,
            selectedSbClass: "legion",
            cache: {},
            requestSeq: 0
        };
        return this.mPaleHubUI;
    };

    WorldEventScreen.prototype.renderPaleReadonlyHub = function (_data, _metaMatch) {
        var self = this;
        var ui = this.ensurePaleHubUI();
        this.hidePaleHubTooltip();
        this.mContainer.addClass("pale-camp-mode").addClass("pale-hub-mode").removeClass("pale-inspect-mode");

        ui.cache = {};
        ui.selectedPetIdx = 0;
        ui.codexFilter = "all";
        ui.selectedSbIdx = 0;

        var rawBtns = (_data && jQuery.isArray(_data.buttons)) ? _data.buttons : [];
        this.mButtons = rawBtns.slice(0);
        var backEntry = rawBtns.length > 0 ? rawBtns[rawBtns.length - 1] : null;

        ui.backBtn.off("click");
        if (backEntry !== null) {
            ui.backActionId = backEntry.id;
            ui.backBtn.removeClass("is-disabled").text("返回营地");
            ui.backBtn.on("click", function () {
                self.hidePaleHubTooltip();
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
            if (!self.mIsVisible || !self.mContainer || !self.mContainer.hasClass("pale-hub-mode")) return;
            if (ui.backActionId !== null) {
                ev.preventDefault();
                ev.stopPropagation();
                self.hidePaleHubTooltip();
                self.notifyBackendButtonPressed(ui.backActionId);
            }
        };
        window.addEventListener("keydown", this.mPaleCampEscHandler, false);

        var hint = _metaMatch[3] || "INSPECT:dashboard:0";
        var initialTab = "dashboard";
        var parsedOath = 0;
        if (hint.indexOf("INSPECT:") === 0) {
            var hParts = hint.split(":");
            var tKey = hParts[1] || "dashboard";
            if (tKey === "dashboard" || tKey === "pet" || tKey === "tier" || tKey === "soulbound" || tKey === "intel") {
                initialTab = tKey;
            }
            if (hParts.length >= 3) {
                var oNum = parseInt(hParts[2], 10);
                if (!isNaN(oNum)) parsedOath = oNum;
            } else if (tKey === "pet" || tKey === "tier") {
                parsedOath = 1;
            } else if (tKey === "soulbound") {
                parsedOath = 2;
            }
        }
        this.syncPaleHubOathTabs(ui, parsedOath);
        if (!isTabAllowedForOath(initialTab, ui.oath)) {
            initialTab = "dashboard";
        }

        ui.subState.dashboard = "overview";
        ui.subState.pet = "profile";
        ui.subState.tier = "skeleton";
        ui.subState.soulbound = "roster";
        ui.subState.intel = "garrison";

        // INSPECT:<页>:<路线>:<子页>：从账簿首页进来时直接落到对应子页
        this.switchPaleHubTab(initialTab, initialTab === hint.split(":")[1] ? hint.split(":")[3] || null : null);
    };

    WorldEventScreen.prototype.switchPaleHubTab = function (_tabKey, _subKey) {
        var self = this;
        var ui = this.mPaleHubUI;
        if (!ui) return;
        this.hidePaleHubTooltip();

        var targetKey = isTabAllowedForOath(_tabKey, ui.oath) ? _tabKey : "dashboard";
        var def = null;
        for (var i = 0; i < PRIMARY_TABS.length; ++i) {
            if (PRIMARY_TABS[i].key === targetKey) {
                def = PRIMARY_TABS[i];
                break;
            }
        }
        if (!def) def = PRIMARY_TABS[0];

        ui.activeTab = def.key;
        if (_subKey) {
            ui.subState[def.key] = _subKey;
        }
        ui.mainTabs.find(".pale-hub-nav-tab").removeClass("is-active");
        ui.mainTabs.find('.pale-hub-nav-tab[data-hub-tab="' + def.key + '"]').addClass("is-active");
        ui.footHint.text(def.key === "dashboard" ? getDashboardFooterHint(ui.oath) : def.hint);

        if (ui.cache.hasOwnProperty(def.key)) {
            this.drawPaleHubTab(ui, def.key, ui.cache[def.key]);
            return;
        }

        ui.subtabs.empty();
        ui.kpi.text("读取中…");
        ui.body.html('<div class="pale-hub-scroll"><div class="pale-inspect-empty">正在读取【' + esc(def.label) + "】实时档案…</div></div>");

        var seq = ++ui.requestSeq;
        if (this.mSQHandle !== null) {
            SQ.call(this.mSQHandle, def.sq, null, function (resp) {
                if (!self.mContainer || !self.mContainer.hasClass("pale-hub-mode")) return;
                var dataObj = resp || {};
                if (typeof dataObj.oath === "number") {
                    self.syncPaleHubOathTabs(ui, dataObj.oath);
                }
                ui.cache[def.key] = dataObj;
                if (ui.requestSeq !== seq || ui.activeTab !== def.key) return;
                if (!isTabAllowedForOath(def.key, ui.oath)) {
                    self.switchPaleHubTab("dashboard", null);
                    return;
                }
                if (def.key === "dashboard") {
                    ui.footHint.text(getDashboardFooterHint(ui.oath));
                }
                self.drawPaleHubTab(ui, def.key, ui.cache[def.key]);
            });
        }
    };

    WorldEventScreen.prototype.setHubSubtabs = function (_ui, _tabKey, _items, _activeKey, _kpiText) {
        var self = this;
        _ui.subtabs.empty();
        for (var i = 0; i < _items.length; ++i) {
            (function (it) {
                var btn = $('<div class="pale-hub-subtab"/>').text(it.label);
                if (it.key === _activeKey) btn.addClass("is-active");
                btn.on("click", function () {
                    self.hidePaleHubTooltip();
                    _ui.subState[_tabKey] = it.key;
                    self.drawPaleHubTab(_ui, _tabKey, _ui.cache[_tabKey]);
                });
                _ui.subtabs.append(btn);
            }(_items[i]));
        }
        _ui.kpi.text(_kpiText || "");
    };

    WorldEventScreen.prototype.drawPaleHubTab = function (_ui, _tabKey, _data) {
        this.hidePaleHubTooltip();
        if (_tabKey === "pet") {
            this.drawHubPetTab(_ui, _data || {});
        } else if (_tabKey === "tier") {
            this.drawHubTierTab(_ui, _data || {});
        } else if (_tabKey === "dashboard") {
            this.drawHubDashboardTab(_ui, _data || {});
        } else if (_tabKey === "soulbound") {
            this.drawHubSoulboundTab(_ui, _data || {});
        } else if (_tabKey === "intel") {
            this.drawHubIntelTab(_ui, _data || {});
        }
    };

    // =========================================================================
    // TAB 1: PET INSPECTOR + 30-SOUL CODEX (CHAMPION ROUTE)
    // =========================================================================
    WorldEventScreen.prototype.drawHubPetTab = function (_ui, _data) {
        var pets = jQuery.isArray(_data.pets) ? _data.pets : [];
        var codex = _data.soulCodex || { total: 30, ownedCount: 0, mainCount: 0, markThreshold: 25, chainCount: 0, souls: [] };
        var sub = _ui.subState.pet || "profile";

        this.setHubSubtabs(_ui, "pet", [
            { key: "profile", label: "宠物档案 (" + pets.length + ")" },
            { key: "codex", label: "可缚之魂图鉴 (" + (codex.ownedCount || 0) + "/" + (codex.total || 30) + ")" }
        ], sub, "标记阈值 ≤" + (codex.markThreshold || 25) + "% · 锁链 " + (codex.chainCount || 0) + " 条");

        if (sub === "codex") {
            this.drawHubSoulCodex(_ui, codex);
        } else {
            this.drawHubPetProfile(_ui, _data, pets);
        }
    };

    WorldEventScreen.prototype.drawHubPetProfile = function (_ui, _data, _pets) {
        var self = this;
        _ui.body.empty();
        if (_pets.length === 0) {
            _ui.body.html(
                '<div class="pale-hub-scroll">' +
                    '<div class="pale-inspect-empty">当前战团内没有任何亡灵宠物棺椁。<br/>将亡灵棺椁装备至导师饰品栏或收入仓库后，即可在此检阅其基础属性、吞魂效果与穿戴装备；您也可以点击上方【可缚之魂图鉴】浏览全部 30 项可缚魂质。</div>' +
                "</div>"
            );
            return;
        }

        if (_ui.selectedPetIdx < 0 || _ui.selectedPetIdx >= _pets.length) {
            _ui.selectedPetIdx = 0;
        }
        var pet = _pets[_ui.selectedPetIdx];

        var unitBar = $('<div class="pale-hub-unit-bar"/>');
        for (var i = 0; i < _pets.length; ++i) {
            (function (p, idx) {
                var roleShort = p.roleKey === "main" ? "勇士" : (p.roleKey === "reserve" ? "候补" : p.role);
                var btn = $('<div class="pale-hub-unit-pill"/>');
                if (idx === _ui.selectedPetIdx) btn.addClass("is-active");
                btn.html(
                    '<span class="pale-hub-unit-pill-name">' + esc(p.name) + "</span>" +
                    '<span class="pale-hub-unit-pill-sub">' + esc(roleShort) + " · " + (p.level || 1) + "级 · " + (p.devours || 0) + "/" + (p.devourCap || 3) + "魂</span>"
                );
                btn.on("click", function () {
                    self.hidePaleHubTooltip();
                    _ui.selectedPetIdx = idx;
                    self.drawHubPetProfile(_ui, _data, _pets);
                });
                unitBar.append(btn);
            }(_pets[i], i));
        }

        var split = $('<div class="pale-hub-split"/>');
        var leftCol = $('<div class="pale-hub-col-left"/>');
        var rightCol = $('<div class="pale-hub-col-right"/>');

        var iconUrl = pet.icon ? resolveGfx(pet.icon) : "";
        var lichTag = pet.isLich ? pill("尸妖王", "is-gold") : "";
        var roleCls = pet.roleKey === "main" ? "is-cyan" : (pet.roleKey === "reserve" ? "is-violet" : "");
        var woundHtml = pet.wounds > 0 ? pill("伤势 " + pet.wounds + "%", "is-red") : pill("状态完好", "is-green");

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
                    '<div class="pale-inspect-stat-k">' + statRows[st][0] + "</div>" +
                    '<div class="pale-inspect-stat-v">' + statRows[st][1] + "</div>" +
                "</div>"
            );
        }

        var souls = jQuery.isArray(pet.souls) ? pet.souls : [];
        var soulCards = [];
        if (souls.length === 0) {
            soulCards.push(
                '<div class="pale-inspect-note-box">尚未吞噬任何强敌残魂（' + (pet.devours || 0) + " / " + (pet.devourCap || 3) + "）。<br/>战斗中用【缚魂锁链】标记濒死强敌并击杀，即可在战后选择【吞魂】注入永久魂质。</div>"
            );
        } else {
            for (var s = 0; s < souls.length; ++s) {
                var sl = souls[s];
                var sIconUrl = sl.icon ? resolveGfx(sl.icon) : "";
                var badge = sl.isTwinShared ? pill("双生借魂", "is-violet")
                    : (sl.isBanner ? pill("事件专属", "is-gold") : pill("#" + sl.id, "is-cyan"));
                soulCards.push(
                    '<div class="pale-inspect-soul-card' + (sl.isTwinShared ? " is-twin" : "") + '">' +
                        '<div class="pale-inspect-soul-icon-wrap">' +
                            (sIconUrl ? ('<img class="pale-inspect-soul-icon" src="' + esc(sIconUrl) + '" onerror="this.style.display=\'none\'"/>') : "") +
                        "</div>" +
                        '<div class="pale-inspect-soul-body">' +
                            '<div class="pale-card-title is-sm">' + esc(sl.name) + "</div>" +
                            '<div class="pale-card-pills">' + badge + "</div>" +
                            '<div class="pale-inspect-soul-desc">' + escClean(sl.desc) + "</div>" +
                        "</div>" +
                    "</div>"
                );
            }
        }

        var progRows = [];
        if (pet.championRacial) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-gold">承誓冠军</span><br/><span class="pale-inspect-prog-txt">' + escClean(pet.championRacialDesc) + "</span></div>");
        }
        if (pet.breakthrough > 0) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-cyan">玉髓重铸 ' + pet.breakthrough + "/" + pet.breakthroughCap + '</span><br/><span class="pale-inspect-prog-txt">永久行动点 +' + pet.breakthrough + "、疲劳值上限 +" + (pet.breakthrough * 5) + "。</span></div>");
        }
        if (pet.jadeShell) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-cyan">不朽玉壳</span><br/><span class="pale-inspect-prog-txt">每场首次致命伤免死（锁血 20%），清除眩晕/定身/流血，1 回合受伤害 −50%。</span></div>');
        }
        var inscs = jQuery.isArray(pet.inscriptions) ? pet.inscriptions : [];
        for (var k = 0; k < inscs.length; ++k) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-cyan">铭刻 · ' + esc(inscs[k].name) + '</span><br/><span class="pale-inspect-prog-txt">' + escClean(inscs[k].desc) + "</span></div>");
        }
        if (pet.mastery) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag">武器专精</span><br/><span class="pale-inspect-prog-txt">出战时自动获得当前主手武器的对应精通特技。</span></div>');
        }
        if (pet.gilded) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-gold">骨甲镀铸</span><br/><span class="pale-inspect-prog-txt">头、身护甲耐久各 +20（空槽出战自动补镀金骸骨壳）。</span></div>');
        }
        if (pet.gemEyes) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-violet">宝石眼窝</span><br/><span class="pale-inspect-prog-txt">视野 +3（主动值与远程防御加成已计入基础属性）。</span></div>');
        }
        if (pet.twinMode === 1) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-violet">双生魂链 · 借魂</span><br/><span class="pale-inspect-prog-txt">出战时共享候补棺椁（' + esc(_data.reserveName || "候补") + "）的已吞魂质。</span></div>");
        } else if (pet.twinMode === 2) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-violet">双生魂链 · 替战</span><br/><span class="pale-inspect-prog-txt">勇士战死时由候补棺椁顶替出战。</span></div>');
        }

        // Hoverable Quirks & Permanent Injuries with concrete effect tooltips
        var quirks = jQuery.isArray(pet.quirks) ? pet.quirks : [];
        var injuries = jQuery.isArray(pet.injuries) ? pet.injuries : [];
        var quirkPills = [];
        for (var q = 0; q < quirks.length; ++q) {
            quirkPills.push(hoverPill(quirks[q].name, "", quirks[q].name + "（成长特质）", quirks[q].desc, "cyan"));
        }
        for (var inj = 0; inj < injuries.length; ++inj) {
            quirkPills.push(hoverPill("永久伤：" + injuries[inj].name, "is-red", "永久伤 · " + injuries[inj].name, injuries[inj].desc, "red"));
        }

        var flyerHtml = "";
        if (pet.isFlyer) {
            var saddleWarn = pet.cannotSaddle ? (' ' + pill(pet.saddleNote || "不能上鞍", "is-red")) : "";
            flyerHtml =
                '<div class="pale-inspect-sec-title">飞行特性</div>' +
                '<div class="pale-inspect-note-box">' +
                    '<strong>' + esc(pet.flyerSummary || "") + '</strong>' + saddleWarn +
                    '<br/>' + esc(pet.flyerRule || "不会力竭，也不会等待") +
                "</div>";
        }

        var soulSectionHtml = (pet.isCoffin === false)
            ? ""
            : ('<div class="pale-inspect-sec-title">已吞噬魂质 <span class="pale-inspect-sec-sub">（' + (pet.devours || 0) + " / " + (pet.devourCap || 3) + " 槽）</span></div>" + soulCards.join(""));

        leftCol.html(
            '<div class="pale-inspect-profile">' +
                '<div class="pale-inspect-portrait-box">' +
                    (iconUrl ? ('<img class="pale-inspect-portrait-img" src="' + esc(iconUrl) + '"/>') : "") +
                "</div>" +
                '<div class="pale-inspect-profile-meta">' +
                    '<div class="pale-inspect-pet-name">' + esc(pet.name) + "</div>" +
                    '<div class="pale-inspect-pet-sub">' + pill(pet.role, roleCls) + pill(pet.speciesName + " · " + (pet.level || 1) + " 级", "") + (pet.isFlyer ? pill("飞宠", "is-cyan") : "") + (pet.cannotSaddle ? pill("不能上鞍", "is-red") : "") + lichTag + woundHtml + "</div>" +
                "</div>" +
            "</div>" +
            '<div class="pale-inspect-sec-title">基础属性</div>' +
            '<div class="pale-inspect-stats-grid">' + statCells.join("") + "</div>" +
            '<div class="pale-hub-col-scroll">' +
                flyerHtml +
                soulSectionHtml +
                (progRows.length > 0 ? ('<div class="pale-inspect-sec-title">魂玉养成与强化 <span class="pale-inspect-sec-sub">（铭刻 ' + inscs.length + " / " + (pet.inscriptionCap || 3) + "）</span></div>" + progRows.join("")) : "") +
                (quirkPills.length > 0 ? ('<div class="pale-inspect-sec-title">成长特质与伤势 <span class="pale-inspect-sec-sub">（鼠标悬停查看效果）</span></div><div class="pale-inspect-quirk-wrap">' + quirkPills.join("") + "</div>") : "") +
            "</div>"
        );

        var slots = jQuery.isArray(pet.slots) ? pet.slots : [];
        var extraGear = jQuery.isArray(pet.extraGear) ? pet.extraGear : [];
        var gearHtml = [];
        for (var gIdx = 0; gIdx < slots.length; ++gIdx) gearHtml.push(renderGearCard(slots[gIdx]));
        var extraHtml = "";
        if (extraGear.length > 0) {
            var ex = [];
            for (var eIdx = 0; eIdx < extraGear.length; ++eIdx) ex.push(renderGearCard(extraGear[eIdx]));
            extraHtml = '<div class="pale-inspect-sec-title">弹药与随携背包</div>' + ex.join("");
        }

        rightCol.html(
            '<div class="pale-inspect-right-head">' +
                '<span class="pale-inspect-sec-title" style="margin:0;border:none;padding:0;">穿戴装备情况</span>' +
                '<span class="pale-inspect-lock-hint">只读 · 不可替换</span>' +
            "</div>" +
            '<div class="pale-hub-col-scroll is-high">' + gearHtml.join("") + extraHtml + "</div>"
        );

        split.append(leftCol).append(rightCol);
        _ui.body.append(unitBar).append(split);
    };

    WorldEventScreen.prototype.drawHubSoulCodex = function (_ui, _codex) {
        var self = this;
        var allSouls = jQuery.isArray(_codex.souls) ? _codex.souls : [];
        var filter = _ui.codexFilter || "all";

        var filterDefs = [
            { key: "all", label: "全部 (" + allSouls.length + ")" },
            { key: "main", label: "勇士已持有 (" + (_codex.mainCount || 0) + ")" },
            { key: "reserve", label: "仅候补持有 (" + (_codex.reserveOnlyCount || 0) + ")" },
            { key: "other", label: "其他棺椁持有 (" + (_codex.otherOnlyCount || 0) + ")" },
            { key: "missing", label: "未获取 (" + Math.max(0, allSouls.length - (_codex.ownedCount || 0)) + ")" }
        ];

        var scroll = $('<div class="pale-hub-scroll"/>');
        var filterBar = $('<div class="pale-hub-pill-bar"/>');
        for (var f = 0; f < filterDefs.length; ++f) {
            (function (fd) {
                var btn = $('<div class="pale-hub-filter-btn"/>').text(fd.label);
                if (fd.key === filter) btn.addClass("is-active");
                btn.on("click", function () {
                    _ui.codexFilter = fd.key;
                    self.drawHubSoulCodex(_ui, _codex);
                });
                filterBar.append(btn);
            }(filterDefs[f]));
        }
        scroll.append(filterBar);

        var shown = [];
        for (var i = 0; i < allSouls.length; ++i) {
            var sl = allSouls[i];
            if (filter === "all" || sl.status === filter) {
                shown.push(sl);
            }
        }

        if (shown.length === 0) {
            scroll.append('<div class="pale-inspect-empty">当前筛选分类下没有魂质条目。</div>');
        } else {
            var grid = $('<div class="pale-hub-grid-2"/>');
            var cards = [];
            for (var j = 0; j < shown.length; ++j) {
                var s = shown[j];
                var iconUrl = s.icon ? resolveGfx(s.icon) : "";
                var stCls = "is-missing";
                var stBadge = pill("未获取", "");
                if (s.status === "main") {
                    stCls = "is-owned-main";
                    stBadge = pill("勇士已持有", "is-cyan");
                } else if (s.status === "reserve") {
                    stCls = "is-owned-reserve";
                    stBadge = pill("候补已持有", "is-violet");
                } else if (s.status === "other") {
                    stCls = "is-owned-other";
                    stBadge = pill("其他棺椁持有", "is-gold");
                }
                var enemies = jQuery.isArray(s.enemies) ? s.enemies : [];
                var enemyLine = "";
                if (s.isBanner) {
                    enemyLine = "获取方式：" + esc(s.wildcardNote || "事件专属授予");
                } else {
                    enemyLine = "可缚敌种：" + esc(enemies.join("、")) + (s.wildcardNote ? (" " + esc(s.wildcardNote)) : "");
                }
                var holders = jQuery.isArray(s.holders) ? s.holders : [];
                var holderHtml = "";
                if (holders.length > 0) {
                    var hParts = [];
                    for (var h = 0; h < holders.length; ++h) {
                        hParts.push(holders[h].name + "（" + holders[h].role + "）");
                    }
                    holderHtml = '<div class="pale-codex-holders">当前持有：' + esc(hParts.join(" ｜ ")) + "</div>";
                }
                cards.push(
                    '<div class="pale-hub-card-2 pale-codex-card ' + stCls + (j % 2 === 1 ? " is-even" : "") + '">' +
                        '<div class="pale-codex-icon-wrap">' +
                            (iconUrl ? ('<img class="pale-codex-icon" src="' + esc(iconUrl) + '" onerror="this.style.display=\'none\'"/>') : "") +
                        "</div>" +
                        '<div class="pale-codex-body">' +
                            '<div class="pale-card-title"><span class="pale-codex-id">#' + s.id + "</span>" + esc(s.name) + "</div>" +
                            '<div class="pale-card-pills">' + stBadge + (s.isBanner ? pill("事件专属", "is-gold") : "") + "</div>" +
                            '<div class="pale-codex-desc">' + escClean(s.desc) + "</div>" +
                            '<div class="pale-codex-enemies">' + enemyLine + "</div>" +
                            holderHtml +
                        "</div>" +
                    "</div>"
                );
            }
            grid.html(cards.join(""));
            scroll.append(grid);
        }

        _ui.body.empty().append(scroll);
    };

    // =========================================================================
    // TAB 2: PERMANENT UNDEAD PROMOTION ATLAS (24 BRANCHES, CHAMPION ROUTE)
    // =========================================================================
    WorldEventScreen.prototype.drawHubTierTab = function (_ui, _data) {
        var families = jQuery.isArray(_data.families) ? _data.families : [];
        var sub = _ui.subState.tier || "skeleton";
        var subItems = [];
        var activeFam = null;
        var shortNames = { skeleton: "常驻骷髅", archer: "骷髅弓手", zombie: "缝合行尸", ghost: "无根幽魂" };

        for (var i = 0; i < families.length; ++i) {
            var fm = families[i];
            var sn = shortNames[fm.key] || fm.name;
            subItems.push({
                key: fm.key,
                label: sn + " (" + (fm.totalCount || 0) + (fm.readyCount > 0 ? ("·升" + fm.readyCount) : "") + ")"
            });
            if (fm.key === sub) activeFam = fm;
        }
        if (!activeFam && families.length > 0) {
            activeFam = families[0];
            sub = activeFam.key;
            _ui.subState.tier = sub;
        }

        var stock = _data.stock || {};
        var kpiTxt = (_data.costLevel || 7) + "级→" + (_data.startLevelAfter || 1) + "级 · 玉" + (stock.jade || 0) + " · 骸" + (stock.reserve || 0) + " · 泪" + (stock.geistTear || 0);

        this.setHubSubtabs(_ui, "tier", subItems, sub, kpiTxt);

        var scroll = $('<div class="pale-hub-scroll"/>');
        var htmlParts = [];

        if (activeFam) {
            var t1Icon = activeFam.t1Icon ? resolveGfx(activeFam.t1Icon) : "";
            var t1s = activeFam.t1Stats || {};
            htmlParts.push(
                '<div class="pale-tier-t1-box">' +
                    (t1Icon ? ('<img class="pale-tier-t1-icon" src="' + esc(t1Icon) + '"/>') : "") +
                    '<div class="pale-tier-t1-body">' +
                        '<div class="pale-card-title">' + esc(activeFam.t1Name) + "</div>" +
                        '<div class="pale-card-pills">' +
                            pill("初阶在编 " + (activeFam.t1Count || 0) + " 名", "is-cyan") +
                            pill("本系合计 " + (activeFam.totalCount || 0) + " 名", "") +
                            (activeFam.readyCount > 0 ? pill("可立即升阶 " + activeFam.readyCount + " 名", "is-green") : "") +
                        "</div>" +
                        '<div class="pale-card-text is-cyan" style="margin-bottom:0.35rem;">' +
                            "T1 基础区间：生命 <b>" + esc(t1s.hp) + "</b> ｜ 疲劳 <b>" + esc(t1s.sta) + "</b> ｜ 近攻 <b>" + esc(t1s.matk) +
                            "</b> ｜ 远攻 <b>" + esc(t1s.ratk) + "</b> ｜ 近防 <b>" + esc(t1s.mdef) + "</b> ｜ 远防 <b>" + esc(t1s.rdef) +
                            "</b> ｜ 主动 <b>" + esc(t1s.init) + "</b> ｜ 决心 <b>" + esc(t1s.brv) + "</b> ｜ AP <b>" + esc(t1s.ap) + "</b>" +
                        "</div>" +
                        '<div class="pale-card-text is-gold" style="margin-bottom:0.25rem;">升阶消耗（每次）：' + esc(activeFam.costText) + "</div>" +
                        '<div class="pale-card-text is-muted">' + escClean(activeFam.ruleText) + "</div>" +
                    "</div>" +
                "</div>"
            );

            htmlParts.push('<div class="pale-hub-sec">中阶分支（T2 · 3 选 1）</div>');
            htmlParts.push(renderTierBranchGrid(jQuery.isArray(activeFam.t2) ? activeFam.t2 : [], false));

            htmlParts.push('<div class="pale-hub-sec">高阶分支（T3 · 保留 T2 专属技能 + 免费获【恐惧之容】）</div>');
            htmlParts.push(renderTierBranchGrid(jQuery.isArray(activeFam.t3) ? activeFam.t3 : [], true));

            var pg = activeFam.perkGroup;
            if (pg && jQuery.isArray(pg.tiers) && pg.tiers.length > 0) {
                htmlParts.push('<div class="pale-hub-sec">升阶永久保留特技组 · 【' + esc(pg.name) + '】<span class="pale-hub-sec-note">' + escClean(pg.desc) + "</span></div>");
                var pgCards = [];
                for (var p = 0; p < pg.tiers.length; ++p) {
                    var pk = pg.tiers[p];
                    var pIcon = pk.icon ? resolveGfx(pk.icon) : "";
                    pgCards.push(
                        '<div class="pale-pg-item' + (p % 2 === 1 ? " is-even" : "") + '">' +
                            (pIcon ? ('<img class="pale-pg-icon" src="' + esc(pIcon) + '" onerror="this.style.display=\'none\'"/>') : "") +
                            '<div class="pale-pg-body">' +
                                '<div class="pale-card-title is-sm">' + esc(pk.name) + "</div>" +
                                '<div class="pale-card-pills">' + pill("第 " + pk.tier + " 阶", "is-cyan") + "</div>" +
                                '<div class="pale-card-text">' + escClean(pk.desc) + "</div>" +
                            "</div>" +
                        "</div>"
                    );
                }
                htmlParts.push('<div class="pale-pg-row">' + pgCards.join("") + "</div>");
            }
        }

        scroll.html(htmlParts.join(""));
        _ui.body.empty().append(scroll);
    };

    // =========================================================================
    // TAB 3: COMPANY GLOBAL STATUS DASHBOARD (ROUTE-ISOLATED SUBTABS)
    // =========================================================================
    WorldEventScreen.prototype.drawHubDashboardTab = function (_ui, _data) {
        var oath = (typeof _data.oath === "number") ? _data.oath : _ui.oath;
        var isScourge = (oath === 2);
        var isChampion = (oath === 1);
        var sub = _ui.subState.dashboard || "overview";
        if (sub === "scourge" && !isScourge) {
            sub = "overview";
            _ui.subState.dashboard = "overview";
        }

        var res = _data.resources || {};
        var rites = _data.rites || { totalUndead: 0, coveredCount: 0, summary: [], units: [] };
        var ft = _data.forgeTotals || { active: 0, cap: 0 };

        var lcList = jQuery.isArray(_data.livingCrafts) ? _data.livingCrafts : [], lcOn = 0;
        for (var lcn = 0; lcn < lcList.length; ++lcn) if (lcList[lcn].active) ++lcOn;
        if (sub === "crafts" && !lcList.length) sub = _ui.subState.dashboard = "overview";

        var subItems = [
            { key: "overview", label: "全局概览" },
            { key: "rites", label: "防腐秘仪 (" + (rites.coveredCount || 0) + "/" + (rites.totalUndead || 0) + ")" },
            { key: "forge", label: "魂炉 (" + (ft.active || 0) + "/" + (ft.cap || 0) + ") 与倒计时" }
        ];
        if (lcList.length) subItems.push({ key: "crafts", label: "活人专长 (" + lcOn + "/" + lcList.length + ")" });
        if (isScourge) {
            subItems.push({ key: "scourge", label: "术法·精炼·统领" });
        }

        var routeShort = isChampion ? "勇士路线" : (isScourge ? "天灾路线" : "未立誓");
        var kpiStr = "第" + (_data.day || 1) + "天 · " + routeShort + " · 骸" + (res.reserve || 0) + "/" + (res.reserveCap || 0) + " · 玉" + (res.jade || 0);
        this.setHubSubtabs(_ui, "dashboard", subItems, sub, kpiStr);

        var scroll = $('<div class="pale-hub-scroll"/>');
        var html = [];

        if (sub === "overview") {
            var undeadTileLabel = isScourge ? "常驻亡灵 / 锁魂" : "常驻亡灵";
            var undeadTileVal = isScourge
                ? ((_data.undeadCount || 0) + " / " + (_data.soulboundCount || 0))
                : String(_data.undeadCount || 0);

            // 尸骸、魂玉、锁链这些材料顶上的铁条已经写着，这里只列铁条上没有的
            var tiles = [
                ["名册 / 出战上限", (_data.rosterSize || 0) + "/" + (_data.rosterMax || 24) + " · 战" + (_data.combatMax || 12), ""],
                [undeadTileLabel, undeadTileVal, "is-cyan"],
                ["活人弟兄", _data.humanCount || 0, ""],
                ["秘仪生效人数", (rites.coveredCount || 0) + " / " + (rites.totalUndead || 0), "is-green"],
                ["古堡魂炉槽位", (ft.active || 0) + " / " + (ft.cap || 0), ft.active > 0 ? "is-gold" : ""],
                ["活人专长", lcOn + " / " + lcList.length, lcOn > 0 ? "is-green" : ""],
                ["工具", res.tools || 0, ""],
                ["飞升状态", _data.ascended ? "已飞升" : "未飞升", _data.ascended ? "is-gold" : ""]
            ];
            var tHtml = [];
            for (var ti = 0; ti < tiles.length; ++ti) {
                tHtml.push(
                    '<div class="pale-kpi-tile' + (ti % 4 === 3 ? " is-last4" : "") + '">' +
                        '<div class="pale-kpi-k">' + tiles[ti][0] + "</div>" +
                        '<div class="pale-kpi-v ' + tiles[ti][2] + '">' + esc(tiles[ti][1]) + "</div>" +
                    "</div>"
                );
            }
            html.push('<div class="pale-kpi-strip">' + tHtml.join("") + "</div>");

            var asc = _data.ascension || { legends: [] };
            var legRows = [];
            var lgs = jQuery.isArray(asc.legends) ? asc.legends : [];
            for (var l = 0; l < lgs.length; ++l) {
                legRows.push(
                    '<div class="pale-row-item ' + (lgs[l].done ? "is-green" : "") + '">' +
                        '<div class="pale-card-pills is-side">' + pill(lgs[l].done ? "已通关" : "未通关", lgs[l].done ? "is-green" : "") + "</div>" +
                        '<div class="pale-card-title is-sm is-flush">' + esc(lgs[l].name) + "</div>" +
                    "</div>"
                );
            }
            legRows.push(
                '<div class="pale-row-item is-gold">法杖蜕变：' + (asc.staffEvolved ? "已完成" : "未完成") +
                "<br/>次级传奇地点已通关：" + (asc.minorDone || 0) + " 处</div>"
            );

            var mTimers = jQuery.isArray(_data.mentorTimers) ? _data.mentorTimers : [];
            var mtHtml = [];
            if (mTimers.length === 0) {
                mtHtml.push('<div class="pale-row-item is-green">当前无导师虚弱期、缝合台腐臭或代铸冷却。</div>');
            } else {
                for (var mt = 0; mt < mTimers.length; ++mt) {
                    var tObj = mTimers[mt];
                    mtHtml.push(
                        '<div class="pale-row-item is-' + esc(tObj.tone || "gold") + '">' +
                            '<div class="pale-card-title is-sm">' + esc(tObj.label) + "</div>" +
                            '<div class="pale-card-pills">' + pill(tObj.value, tObj.tone === "red" ? "is-red" : "is-gold") + "</div>" +
                            '<div class="pale-card-text is-muted">' + escClean(tObj.desc) + "</div>" +
                        "</div>"
                    );
                }
            }

            var routeHtml = "";
            if (isChampion) {
                var cs = _data.championSummary || {};
                var twinTxt = cs.twinMode === 1 ? "借魂联动" : (cs.twinMode === 2 ? "替战保险" : "未启用");
                routeHtml =
                    '<div class="pale-hub-sec">勇士路线速览</div>' +
                    '<div class="pale-row-item">' +
                        '<div class="pale-card-title is-sm">勇士：' + esc(cs.mainName || "未装备") + "</div>" +
                        (cs.mainName
                            ? ('<div class="pale-card-pills is-flush">' + pill((cs.mainLevel || 1) + " 级", "is-cyan") + pill("已吞 " + (cs.mainDevours || 0) + "/" + (cs.mainDevourCap || 3) + " 魂", "is-gold") + "</div>")
                            : "") +
                    "</div>" +
                    '<div class="pale-row-item">' +
                        "候补棺椁：<span class=\"pale-row-val\">" + esc(cs.reserveName || "未登记") + "</span>" +
                        "<br/>双生魂链：" + esc(twinTxt) + " ｜ 标记阈值 ≤ " + (cs.markThreshold || 25) + "%" +
                    "</div>";
            } else if (isScourge) {
                var enc = _data.enchants || { activeCount: 0, cap: 1 };
                var ldr = _data.leaders || { count: 0, cap: 3 };
                routeHtml =
                    '<div class="pale-hub-sec">天灾路线速览</div>' +
                    '<div class="pale-row-item">术法淬玉生效：<span class="pale-row-val">' + enc.activeCount + " / " + enc.cap + '</span><br/>魂玉统领：<span class="pale-row-val">' + ldr.count + " / " + ldr.cap + "</span> 名</div>" +
                    '<div class="pale-row-item">锁魂者在编：<span class="pale-row-val">' + (_data.soulboundCount || 0) + '</span> 名 ｜ 常驻亡灵：<span class="pale-row-val">' + (_data.undeadCount || 0) + "</span> 名</div>";
            }

            var flist = jQuery.isArray(_data.followers) ? _data.followers : [];
            var fCards = [];
            for (var fi = 0; fi < flist.length; ++fi) {
                var fl = flist[fi];
                var curLv = (typeof fl.level === "number") ? fl.level : (fl.rank || 0);
                var maxLv = fl.maxLevel || 6;
                var effHtml = "";
                if (fl.hired && jQuery.isArray(fl.activeEffects)) {
                    for (var ef = 0; ef < fl.activeEffects.length; ++ef) {
                        effHtml += '<div class="pale-follower-eff">· ' + (ef + 1) + " 级：" + escClean(fl.activeEffects[ef]) + "</div>";
                    }
                }
                if (fl.nextEffect) {
                    effHtml += '<div class="pale-follower-next">下一级（' + (curLv + 1) + " 级）：" + escClean(fl.nextEffect) + "</div>";
                }
                var xpTxt = fl.hired ? (curLv >= maxLv ? ("满级 " + maxLv + " / " + maxLv + " 级") : ("Lv " + curLv + " / " + maxLv + " · 经验 " + (fl.xp || 0) + (fl.nextXp > 0 ? ("/" + fl.nextXp) : ""))) : "尚未雇佣";
                fCards.push(
                    '<div class="pale-row-item ' + (fl.hired ? "is-green" : "") + '">' +
                        '<div class="pale-card-pills is-side">' + pill(xpTxt, fl.hired ? "is-cyan" : "") + "</div>" +
                        '<div class="pale-card-title is-sm">' + esc(fl.name) + "</div>" +
                        effHtml +
                    "</div>"
                );
            }

            html.push(
                '<div class="pale-hub-grid-2">' +
                    '<div class="pale-hub-card-2">' +
                        '<div class="pale-hub-sec is-first">飞升三传奇进度（' + (asc.majorDone || 0) + " / " + (asc.majorTotal || 3) + "）</div>" +
                        legRows.join("") +
                        '<div class="pale-hub-sec">导师与营地倒计时</div>' +
                        mtHtml.join("") +
                        routeHtml +
                    "</div>" +
                    '<div class="pale-hub-card-2 is-even">' +
                        '<div class="pale-hub-sec is-first">亡灵专属随从（5 名）</div>' +
                        fCards.join("") +
                    "</div>" +
                "</div>"
            );
        } else if (sub === "crafts") {
            var lcActive = [];
            var lcInactive = [];
            for (var lci = 0; lci < lcList.length; ++lci) {
                if (lcList[lci].active) {
                    lcActive.push(lcList[lci]);
                } else {
                    lcInactive.push(lcList[lci]);
                }
            }
            html.push(
                '<div class="pale-hub-sec is-first">已激活（' + lcActive.length + " / " + lcList.length + '）' +
                '<span class="pale-hub-sec-note">招募特定活人背景即可激活，转为常驻亡灵后仍保留「生前旧艺」</span></div>'
            );
            if (lcActive.length === 0) {
                html.push(
                    '<div class="pale-hub-card-full">' +
                        '<div class="pale-card-text is-muted">当前战团暂无生效的活人后勤专长。招募盗墓贼、解剖师、铁匠、邪教徒、屠夫、裁缝、历史学家、矿工、石匠、行商、贵族、刽子手、捕奴人或马夫等背景即可激活对应联动效果。</div>' +
                    "</div>"
                );
            } else {
                var lcActiveCards = [];
                for (var lai = 0; lai < lcActive.length; ++lai) {
                    var ac = lcActive[lai];
                    var hList = jQuery.isArray(ac.holders) ? ac.holders : [];
                    var hText = hList.length > 0 ? hList.join("、") : "队内生效";
                    lcActiveCards.push(
                        '<div class="pale-hub-card-2 is-owned-main' + (lai % 2 === 1 ? " is-even" : "") + '">' +
                            '<div class="pale-card-title is-sm">' + esc(ac.name) + "</div>" +
                            '<div class="pale-card-pills is-corner">' +
                                pill("生效 " + (ac.count || 1) + " / " + (ac.cap || 1), "is-green") +
                                (ac.inheritedCount > 0 ? pill("含生前旧艺", "is-violet") : "") +
                            "</div>" +
                            '<div class="pale-card-text is-cyan">成员：' + esc(hText) + "</div>" +
                            '<div class="pale-card-text">' + escClean(ac.effect) + "</div>" +
                        "</div>"
                    );
                }
                html.push('<div class="pale-hub-grid-2">' + lcActiveCards.join("") + "</div>");
            }

            if (lcInactive.length > 0) {
                var lcMissCards = [];
                for (var lmi = 0; lmi < lcInactive.length; ++lmi) {
                    var mc = lcInactive[lmi];
                    lcMissCards.push(
                        '<div class="pale-hub-card-2 is-missing' + (lmi % 2 === 1 ? " is-even" : "") + '">' +
                            '<div class="pale-card-title is-sm">' + esc(mc.name) + "</div>" +
                            '<div class="pale-card-pills is-corner">' + pill("未激活 · 上限 " + (mc.cap || 1), "") + "</div>" +
                            '<div class="pale-card-text is-muted">' + escClean(mc.effect) + "</div>" +
                        "</div>"
                    );
                }
                html.push('<div class="pale-hub-sec">还没激活（' + lcInactive.length + '）</div>');
                html.push('<div class="pale-hub-grid-2">' + lcMissCards.join("") + "</div>");
            }
        } else if (sub === "rites") {
            var rSum = jQuery.isArray(rites.summary) ? rites.summary : [];
            var rCards = [];
            for (var r = 0; r < rSum.length; ++r) {
                var rt = rSum[r];
                var rIcon = rt.icon ? resolveGfx(rt.icon) : "";
                var stTxt = rt.activeUnits > 0
                    ? ("生效 " + rt.activeUnits + " 名 · 剩 " + (rt.minLeft === rt.maxLeft ? rt.maxLeft : (rt.minLeft + "–" + rt.maxLeft)) + "/" + rt.maxBattles + " 场")
                    : "当前未生效";
                rCards.push(
                    '<div class="pale-hub-card-2 pale-codex-card ' + (rt.activeUnits > 0 ? "is-owned-main" : "is-missing") + (r % 2 === 1 ? " is-even" : "") + '">' +
                        '<div class="pale-codex-icon-wrap">' +
                            (rIcon ? ('<img class="pale-codex-icon" src="' + esc(rIcon) + '"/>') : "") +
                        "</div>" +
                        '<div class="pale-codex-body">' +
                            '<div class="pale-card-title">' + esc(rt.name) + "</div>" +
                            '<div class="pale-card-pills">' + pill(stTxt, rt.activeUnits > 0 ? "is-cyan" : "") + "</div>" +
                            '<div class="pale-codex-desc">' + escClean(rt.effect) + "</div>" +
                            '<div class="pale-codex-enemies">单体：' + esc(rt.costSingle) + " ｜ 全体：" + esc(rt.costAll) + "</div>" +
                        "</div>" +
                    "</div>"
                );
            }
            html.push('<div class="pale-hub-sec is-first">古堡盐窖 · 六大防腐秘仪总览</div>');
            html.push('<div class="pale-hub-grid-2">' + rCards.join("") + "</div>");

            html.push('<div class="pale-hub-sec">当前携带秘仪的常驻亡灵明细（' + (rites.coveredCount || 0) + " / " + (rites.totalUndead || 0) + " 名）</div>");
            var rUnits = jQuery.isArray(rites.units) ? rites.units : [];
            if (rUnits.length === 0) {
                html.push('<div class="pale-inspect-empty">当前没有任何常驻亡灵携带防腐秘仪。在建有【盐窖】的亡灵古堡中可消耗尸骸与矿盐施加（持续 5 场战斗）。</div>');
            } else {
                var uRows = [];
                for (var u = 0; u < rUnits.length; ++u) {
                    var ru = rUnits[u];
                    var rp = [];
                    for (var k = 0; k < ru.rites.length; ++k) {
                        var rk = ru.rites[k];
                        rp.push(pill(rk.name + " " + rk.left + "/" + rk.max + "场", rk.left <= 1 ? "is-red" : "is-cyan"));
                    }
                    uRows.push(
                        '<div class="pale-hub-card-2' + (u % 2 === 1 ? " is-even" : "") + '">' +
                            '<div class="pale-card-title">' + esc(ru.name) + "</div>" +
                            '<div class="pale-card-pills">' + pill(ru.bgName + " · " + ru.level + " 级", ru.isSoulbound ? "is-violet" : "") + "</div>" +
                            '<div class="pale-card-pills is-flush">' + rp.join("") + "</div>" +
                        "</div>"
                    );
                }
                html.push('<div class="pale-hub-grid-2">' + uRows.join("") + "</div>");
            }
        } else if (sub === "forge") {
            var castles = jQuery.isArray(_data.castles) ? _data.castles : [];
            html.push('<div class="pale-hub-sec is-first">亡灵古堡 · 魂炉队列与周期倒计时（' + castles.length + " 座）</div>");
            if (castles.length === 0) {
                html.push('<div class="pale-inspect-empty">当前尚未建成任何亡灵古堡。建造要塞（Stronghold）后，可在此追踪 1–4 槽魂炉队列、地窖魂玉、盐窖矿盐、缚魂锻台与兵营刷新倒计时。</div>');
            } else {
                for (var c = 0; c < castles.length; ++c) {
                    var ca = castles[c];
                    var slotsHtml = "";
                    if (!ca.hasFurnace) {
                        slotsHtml = '<div class="pale-row-item">尚未建造【魂炉】。</div>';
                    } else {
                        var fSlots = jQuery.isArray(ca.forgeSlots) ? ca.forgeSlots : [];
                        var sParts = [];
                        for (var si = 0; si < fSlots.length; ++si) {
                            var sl = fSlots[si];
                            sParts.push(
                                '<div class="pale-row-item ' + (sl.ready ? "is-green" : "is-gold") + '">' +
                                    '<div class="pale-card-title is-sm">' + esc(sl.recipeName) + " → " + esc(sl.targetLabel) + "</div>" +
                                    '<div class="pale-card-pills">' +
                                        pill("槽位 #" + sl.slot, "is-cyan") +
                                        pill(sl.ready ? "已完成 · 可领取" : ("剩 " + sl.hoursText + "（" + sl.pct + "%）"), sl.ready ? "is-green" : "is-gold") +
                                    "</div>" +
                                    '<div class="pale-prog-track"><div class="pale-prog-fill' + (sl.ready ? " is-done" : "") + '" style="width:' + sl.pct + '%;"></div></div>' +
                                "</div>"
                            );
                        }
                        if (fSlots.length === 0) {
                            sParts.push('<div class="pale-row-item">魂炉空闲（可用槽位 0 / ' + ca.forgeCap + "）。</div>");
                        } else if (fSlots.length < ca.forgeCap) {
                            sParts.push('<div class="pale-card-text is-muted">另有 ' + (ca.forgeCap - fSlots.length) + " 个并行魂炉槽位空闲。</div>");
                        }
                        if (ca.forgeNotice) {
                            sParts.push('<div class="pale-row-item is-green">魂炉待读完工通知：' + esc(ca.forgeNotice) + "</div>");
                        }
                        slotsHtml = sParts.join("");
                    }

                    var tParts = [];
                    var tmList = jQuery.isArray(ca.timers) ? ca.timers : [];
                    for (var tmi = 0; tmi < tmList.length; ++tmi) {
                        var tItem = tmList[tmi];
                        tParts.push(
                            '<div class="pale-row-item is-' + esc(tItem.tone || "cyan") + '">' +
                                '<span class="pale-row-label">' + esc(tItem.label) + "：</span>" +
                                '<span class="pale-row-val">' + esc(tItem.value) + "</span>" +
                            "</div>"
                        );
                    }

                    html.push(
                        '<div class="pale-hub-card-full">' +
                            '<div class="pale-card-title is-lg">' + esc(ca.name) + "</div>" +
                            '<div class="pale-card-pills">' +
                                pill("古堡 Lv " + ca.tier + (ca.upgrading ? "（扩建中）" : ""), "is-gold") +
                                (ca.hasFurnace ? pill("魂炉槽 " + (ca.forgeSlots ? ca.forgeSlots.length : 0) + "/" + ca.forgeCap, "is-cyan") : "") +
                                (isChampion && ca.hasMausoleum ? pill("陵寝棺椁 " + ca.mausoleumCount + "/3", "is-violet") : "") +
                            "</div>" +
                            '<div class="pale-hub-grid-2">' +
                                '<div class="pale-forge-col-l">' + slotsHtml + "</div>" +
                                '<div class="pale-forge-col-r">' + tParts.join("") + "</div>" +
                            "</div>" +
                        "</div>"
                    );
                }
            }

            var ctList = jQuery.isArray(_data.cityTimers) ? _data.cityTimers : [];
            if (ctList.length > 0) {
                html.push('<div class="pale-hub-sec">征服城镇与亡者之城周期状态</div>');
                var ctCards = [];
                for (var ci = 0; ci < ctList.length; ++ci) {
                    var ct = ctList[ci];
                    ctCards.push(
                        '<div class="pale-hub-card-2' + (ci % 2 === 1 ? " is-even" : "") + '">' +
                            '<div class="pale-card-title">' + esc(ct.name) + "</div>" +
                            '<div class="pale-card-pills">' +
                                pill(ct.modeLabel, ct.mode === 2 ? "is-violet" : "is-gold") +
                                (ct.freeUpkeep ? pill("本周免维护", "is-green") : "") +
                                (ct.siegeDelayDays > 0 ? pill("缓围免扰剩 " + ct.siegeDelayDays + " 天", "is-cyan") : "") +
                            "</div>" +
                            '<div class="pale-card-text">' +
                                "附属墓园：<b>" + ct.cemeteries + "</b> 处（每处每日 +4 尸骸" + (isScourge ? "、10% 产 1 魂玉" : "") + "）" +
                                (ct.mode === 2 ? ("\n待选死卒名单：" + (ct.recruitRefreshDays > 0 ? ("剩 " + ct.recruitRefreshDays + " 天刷新（第 " + ct.recruitRefreshDay + " 天）") : "可随时刷新")) : "") +
                            "</div>" +
                        "</div>"
                    );
                }
                html.push('<div class="pale-hub-grid-2">' + ctCards.join("") + "</div>");
            }
        } else if (sub === "scourge" && isScourge) {
            var encData = _data.enchants || { cap: 1, activeCount: 0, list: [] };
            html.push('<div class="pale-hub-sec is-first">天灾 · 术法淬玉（已激活 ' + encData.activeCount + " / " + encData.cap + "）</div>");
            var enCards = [];
            for (var ei = 0; ei < encData.list.length; ++ei) {
                var en = encData.list[ei];
                enCards.push(
                    '<div class="pale-hub-card-3 ' + (en.active ? "is-owned-main" : "is-missing") + (ei % 3 === 2 ? " is-last3" : "") + '">' +
                        '<div class="pale-card-title">' + esc(en.name) + "</div>" +
                        '<div class="pale-card-pills">' + pill(en.active ? "生效中" : "未激活", en.active ? "is-cyan" : "") + "</div>" +
                        '<div class="pale-card-text">' + escClean(en.desc) + "</div>" +
                    "</div>"
                );
            }
            html.push('<div class="pale-hub-grid-3">' + enCards.join("") + "</div>");

            var ldrData = _data.leaders || { cap: 3, count: 0, commonAura: "", list: [] };
            html.push('<div class="pale-hub-sec">天灾 · 魂玉统领（' + ldrData.count + " / " + ldrData.cap + ' 名）<span class="pale-hub-sec-note">' + esc(ldrData.commonAura) + "</span></div>");
            if (ldrData.list.length === 0) {
                html.push('<div class="pale-inspect-empty">当前尚未册封任何魂玉统领（需 7 级以上非锁魂常驻亡灵，2 枚魂玉 + 300 克朗）。</div>');
            } else {
                var ldCards = [];
                for (var li = 0; li < ldrData.list.length; ++li) {
                    var ld = ldrData.list[li];
                    ldCards.push(
                        '<div class="pale-hub-card-2 is-owned-main' + (li % 2 === 1 ? " is-even" : "") + '">' +
                            '<div class="pale-card-title">' + esc(ld.name) + "</div>" +
                            '<div class="pale-card-pills">' +
                                pill(ld.bgName + " · " + ld.level + " 级", "") +
                                pill(ld.deployed ? "在出战编队" : "后备席", ld.deployed ? "is-green" : "") +
                                pill("光环 · " + ld.auraName, "is-cyan") +
                            "</div>" +
                            '<div class="pale-card-text">' + escClean(ld.auraDesc) + "</div>" +
                            (ld.auraId === 1 ? ('<div class="pale-card-text is-gold" style="margin-top:0.35rem;">执念共鸣共享特质：' + (ld.sharedTraitName ? ("【" + esc(ld.sharedTraitName) + "】" + escClean(ld.sharedTraitDesc)) : "无正面亡灵专属特质（将转为伤害 +8%）") + "</div>") : "") +
                        "</div>"
                    );
                }
                html.push('<div class="pale-hub-grid-2">' + ldCards.join("") + "</div>");
            }

            var sr = _data.scourgeRefine || { costText: "", byKind: [], units: [] };
            html.push('<div class="pale-hub-sec">天灾 · 死灵精炼进度（最高 3 阶）<span class="pale-hub-sec-note">' + esc(sr.costText) + "</span></div>");
            var bkCards = [];
            for (var bi = 0; bi < sr.byKind.length; ++bi) {
                var bk = sr.byKind[bi];
                bkCards.push(
                    '<div class="pale-hub-card-2' + (bi % 2 === 1 ? " is-even" : "") + '">' +
                        '<div class="pale-card-title">' + esc(bk.label) + "</div>" +
                        '<div class="pale-card-pills">' +
                            pill("共 " + bk.total + " 名", "is-cyan") +
                            (bk.ready > 0 ? pill("可立即精炼 " + bk.ready + " 名", "is-green") : "") +
                        "</div>" +
                        '<div class="pale-card-text is-muted" style="margin-bottom:0.45rem;">' + esc(bk.gainText) + "</div>" +
                        '<div class="pale-card-pills is-flush">' +
                            pill("0 阶：" + bk.s0, "") + pill("1 阶：" + bk.s1, "is-cyan") + pill("2 阶：" + bk.s2, "is-violet") + pill("3 阶满：" + bk.s3, "is-gold") +
                        "</div>" +
                    "</div>"
                );
            }
            html.push('<div class="pale-hub-grid-2">' + bkCards.join("") + "</div>");

            if (sr.units.length > 0) {
                var ruCards = [];
                for (var ui = 0; ui < sr.units.length; ++ui) {
                    var uo = sr.units[ui];
                    var uCardCls = "pale-refine-unit-card" + (uo.stage >= 3 ? " is-max" : (uo.canRefineNow ? " is-ready" : "")) + (ui % 2 === 1 ? " is-even" : "");
                    var stageCls = uo.stage >= 3 ? "is-gold" : (uo.stage > 0 ? "is-cyan" : "");
                    ruCards.push(
                        '<div class="' + uCardCls + '">' +
                            '<div class="pale-card-title is-sm">' + esc(uo.name) + "</div>" +
                            '<div class="pale-card-pills is-flush">' +
                                pill(uo.kindLabel + " · " + uo.level + " 级", "") +
                                pill(uo.stage + " / 3 阶", stageCls) +
                                (uo.canRefineNow ? pill("可立即精炼", "is-green") : "") +
                            "</div>" +
                        "</div>"
                    );
                }
                html.push('<div class="pale-hub-card-full"><div class="pale-hub-grid-2">' + ruCards.join("") + "</div></div>");
            }
        }

        scroll.html(html.join(""));
        _ui.body.empty().append(scroll);
    };

    // =========================================================================
    // TAB 4: SOULBOUND 5-CLASS ARCHIVE & LIMIT-BREAK INSPECTOR (SCOURGE ROUTE)
    // =========================================================================
    WorldEventScreen.prototype.drawHubSoulboundTab = function (_ui, _data) {
        var units = jQuery.isArray(_data.units) ? _data.units : [];
        var classes = jQuery.isArray(_data.classes) ? _data.classes : [];
        var sub = _ui.subState.soulbound || "roster";

        var perFatTop = (typeof _data.fatigueCostPerUnit === "number") ? _data.fatigueCostPerUnit : 10;
        var drainTopTxt = perFatTop <= 0 ? "飞升免疲" : ("疲−" + (_data.totalFatigueDrain || 0));
        var kpiTxt = "上阵" + (_data.deployedCount || 0) + "名(" + drainTopTxt + ") · 待编" + (_data.pendingCount || 0) + " · 玉" + (_data.jadeCount || 0) + " · 镣铐" + (_data.shackleInStash || 0);

        this.setHubSubtabs(_ui, "soulbound", [
            { key: "roster", label: "战团锁魂者 (" + units.length + ")" },
            { key: "compendium", label: "5 职业树与敌种表" }
        ], sub, kpiTxt);

        if (sub === "compendium") {
            this.drawHubSoulboundCompendium(_ui, classes);
        } else {
            this.drawHubSoulboundRoster(_ui, _data, units);
        }
    };

    WorldEventScreen.prototype.drawHubSoulboundRoster = function (_ui, _data, _units) {
        var self = this;
        _ui.body.empty();

        if (_units.length === 0) {
            var pending = jQuery.isArray(_data.pending) ? _data.pending : [];
            var pendMsg = pending.length > 0
                ? ("<br/>当前另有 <b>" + pending.length + "</b> 名待收编锁魂者在亡者营地等候裁决。")
                : "";
            _ui.body.html(
                '<div class="pale-hub-scroll">' +
                    '<div class="pale-inspect-empty">当前战团名册中没有已收编的锁魂者。' + pendMsg + "<br/>天灾导师在战斗中对强敌尸体施放【锁魂复生】（消耗 1 条缚魂锁链）并携其取胜，即可在战后收编入列。</div>" +
                "</div>"
            );
            return;
        }

        if (_ui.selectedSbIdx < 0 || _ui.selectedSbIdx >= _units.length) {
            _ui.selectedSbIdx = 0;
        }
        var u = _units[_ui.selectedSbIdx];

        var unitBar = $('<div class="pale-hub-unit-bar"/>');
        for (var i = 0; i < _units.length; ++i) {
            (function (sb, idx) {
                var btn = $('<div class="pale-hub-unit-pill"/>');
                if (idx === _ui.selectedSbIdx) btn.addClass("is-active");
                btn.html(
                    '<span class="pale-hub-unit-pill-name">' + esc(sb.name) + "</span>" +
                    '<span class="pale-hub-unit-pill-sub">' + esc(sb.className) + " " + sb.level + "级 · " +
                    (sb.deployed ? "上阵" : "后备") + " · 破限" + sb.limitBreak + "/2</span>"
                );
                btn.on("click", function () {
                    self.hidePaleHubTooltip();
                    _ui.selectedSbIdx = idx;
                    self.drawHubSoulboundRoster(_ui, _data, _units);
                });
                unitBar.append(btn);
            }(_units[i], i));
        }

        var split = $('<div class="pale-hub-split"/>');
        var leftCol = $('<div class="pale-hub-col-left"/>');
        var rightCol = $('<div class="pale-hub-col-right"/>');

        var cIcon = u.classIcon ? resolveGfx(u.classIcon) : "";
        var st = u.stats || {};
        var stars = u.stars || {};
        var statRows = [
            ["生命", st.Hitpoints || 0, stars.Hitpoints],
            ["疲劳", st.Stamina || 0, stars.Stamina],
            ["决心", st.Bravery || 0, stars.Bravery],
            ["主动值", st.Initiative || 0, stars.Initiative],
            ["近战技能", st.MeleeSkill || 0, stars.MeleeSkill],
            ["远程技能", st.RangedSkill || 0, stars.RangedSkill],
            ["近战防御", st.MeleeDefense || 0, stars.MeleeDefense],
            ["远程防御", st.RangedDefense || 0, stars.RangedDefense],
            ["行动点", st.ActionPoints || 9, 0]
        ];
        var statCells = [];
        for (var s = 0; s < statRows.length; ++s) {
            statCells.push(
                '<div class="pale-inspect-stat-cell">' +
                    '<div class="pale-inspect-stat-k">' + statRows[s][0] + starStr(statRows[s][2]) + "</div>" +
                    '<div class="pale-inspect-stat-v">' + statRows[s][1] + "</div>" +
                "</div>"
            );
        }

        var lbText = "";
        if (u.limitBreak === 0) {
            lbText = '<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag">破限 0 / 2</span><br/><span class="pale-inspect-prog-txt">一阶【补魂】需 1 魂玉（8 属性 +3、生命再 +15、特技点 +1）；二阶【玉魂不灭】需 9 级 + 2 魂玉。</span></div>';
        } else if (u.limitBreak === 1) {
            lbText = '<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-cyan">破限 1 / 2 · 已补魂</span><br/><span class="pale-inspect-prog-txt">已完成一阶补魂；达 9 级后可消耗 2 枚魂玉开启二阶【玉魂不灭】。</span></div>';
        } else {
            lbText = '<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-gold">破限 2 / 2 · 玉魂不灭</span><br/><span class="pale-inspect-prog-txt">' +
                (u.shackleMergeActive
                    ? "已佩戴【缚魂镣铐】触发融合强化：首次被击倒且导师在场时以 50% 生命复起、回 25 疲劳、2 回合受伤害 −50%！"
                    : "首次被击倒且导师在场时以 35% 生命复起（若同时佩戴【缚魂镣铐】可升级为 50% 生命 + 回 25 疲劳 + 2 回合 −50% 伤害）。") +
                "</span></div>";
        }
        var extraProg = "";
        if (u.legacyName) {
            extraProg += '<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-violet">生前特技 · ' + esc(u.legacyName) + '</span><br/><span class="pale-inspect-prog-txt">' + escClean(u.legacyDesc || "保留自生前强敌本体，不可洗点退还。") + "</span></div>";
        }
        if (u.hasDarkflight) {
            extraProg += '<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-gold">血族天生 · 暗夜飞行</span><br/><span class="pale-inspect-prog-txt">血族锁魂者天生掌握瞬移突袭技【暗夜飞行（Darkflight）】。</span></div>';
        }

        // Hoverable Traits
        var traitPills = [];
        var trs = jQuery.isArray(u.traits) ? u.traits : [];
        for (var ti = 0; ti < trs.length; ++ti) {
            traitPills.push(hoverPill(trs[ti].name, trs[ti].isNegative ? "is-red" : "is-cyan", trs[ti].name + (trs[ti].isNegative ? "（负面特质）" : "（正面特质）"), trs[ti].desc, trs[ti].isNegative ? "red" : "cyan"));
        }

        // Hoverable 7-Tier class perk tree
        var treeRows = [];
        var tree = jQuery.isArray(u.tree) ? u.tree : [];
        for (var r = 0; r < tree.length; ++r) {
            var row = tree[r];
            var chips = [];
            for (var p = 0; p < row.perks.length; ++p) {
                var pk = row.perks[p];
                var pIcon = pk.icon ? resolveGfx(pk.icon) : "";
                chips.push(
                    '<span class="pale-sb-perk-chip' + (pk.learned ? " is-learned" : "") + (pk.isSignature ? " is-sig" : "") + '"' +
                        ' data-tt-title="' + escClean(pk.name + (pk.learned ? "（已学会）" : "（未学会）")) + '"' +
                        ' data-tt-desc="' + escClean(pk.desc || "该特技暂无额外说明。") + '"' +
                        ' data-tt-tone="' + (pk.isSignature ? "gold" : "cyan") + '">' +
                        (pIcon ? ('<img class="pale-sb-perk-mini-icon" src="' + esc(pIcon) + '" onerror="this.style.display=\'none\'"/>') : "") +
                        esc(pk.name) + (pk.learned ? " ✓" : "") +
                    "</span>"
                );
            }
            treeRows.push('<div class="pale-sb-tree-row"><span class="pale-sb-tier-lbl">第 ' + row.tier + " 阶</span>" + chips.join("") + "</div>");
        }

        var extraPerksHtml = "";
        if (jQuery.isArray(u.extraPerks) && u.extraPerks.length > 0) {
            var ep = [];
            for (var e = 0; e < u.extraPerks.length; ++e) {
                ep.push(hoverPill(u.extraPerks[e].name, "is-violet", u.extraPerks[e].name + "（其他特技）", u.extraPerks[e].desc || "已学会的其他特技", "violet"));
            }
            extraPerksHtml = '<div class="pale-inspect-sec-title">其他已学特技 <span class="pale-inspect-sec-sub">（悬停查看效果）</span></div><div class="pale-inspect-quirk-wrap">' + ep.join("") + "</div>";
        }

        var perFatUnit = (typeof _data.fatigueCostPerUnit === "number") ? _data.fatigueCostPerUnit : 10;
        var deployPillTxt = u.deployed
            ? (perFatUnit <= 0 ? "出战编队（飞升免疲劳）" : ("出战编队（导师疲劳 −" + perFatUnit + "）"))
            : "后备席（0 消耗）";
        var deployPillTone = u.deployed ? (perFatUnit <= 0 ? "is-cyan" : "is-gold") : "is-green";

        leftCol.html(
            '<div class="pale-inspect-profile">' +
                '<div class="pale-inspect-portrait-box">' +
                    (cIcon ? ('<img class="pale-inspect-portrait-img" src="' + esc(cIcon) + '"/>') : "") +
                "</div>" +
                '<div class="pale-inspect-profile-meta">' +
                    '<div class="pale-inspect-pet-name">' + esc(u.name) + (u.title && String(u.name).indexOf(u.title) < 0 ? (" · " + esc(u.title)) : "") + "</div>" +
                    '<div class="pale-inspect-pet-sub">' +
                        pill(u.className + " · " + u.level + " 级", "is-violet") +
                        pill(deployPillTxt, deployPillTone) +
                        pill("生命 " + u.hp + "/" + u.hpMax, u.hp < u.hpMax ? "is-red" : "is-green") +
                        (u.perkPoints > 0 ? pill("待分配特技点 " + u.perkPoints, "is-cyan") : "") +
                    "</div>" +
                "</div>" +
            "</div>" +
            '<div class="pale-inspect-sec-title">基础属性与天赋星</div>' +
            '<div class="pale-inspect-stats-grid">' + statCells.join("") + "</div>" +
            '<div class="pale-hub-col-scroll">' +
                '<div class="pale-inspect-sec-title">破限、生前特技与天赋</div>' +
                lbText + extraProg +
                (traitPills.length > 0 ? ('<div class="pale-inspect-sec-title">亡灵特质 <span class="pale-inspect-sec-sub">（悬停查看效果）</span></div><div class="pale-inspect-quirk-wrap">' + traitPills.join("") + "</div>") : "") +
                '<div class="pale-inspect-sec-title">本职业 7 阶专属特技树 <span class="pale-inspect-sec-sub">（已学 ' + (u.learnedClassPerks || 0) + " 项 · 悬停查看效果）</span></div>" +
                treeRows.join("") +
                extraPerksHtml +
            "</div>"
        );

        var slots = jQuery.isArray(u.slots) ? u.slots : [];
        var bagGear = jQuery.isArray(u.bagGear) ? u.bagGear : [];
        var gCards = [];
        for (var g = 0; g < slots.length; ++g) gCards.push(renderGearCard(slots[g]));
        var bagHtml = "";
        if (bagGear.length > 0) {
            var bc = [];
            for (var b = 0; b < bagGear.length; ++b) bc.push(renderGearCard(bagGear[b]));
            bagHtml = '<div class="pale-inspect-sec-title">随身背包</div>' + bc.join("");
        }

        rightCol.html(
            '<div class="pale-inspect-right-head">' +
                '<span class="pale-inspect-sec-title" style="margin:0;border:none;padding:0;">穿戴装备情况</span>' +
                '<span class="pale-inspect-lock-hint">只读 · 不可替换</span>' +
            "</div>" +
            '<div class="pale-hub-col-scroll is-high">' + gCards.join("") + bagHtml + "</div>"
        );

        split.append(leftCol).append(rightCol);
        _ui.body.append(unitBar).append(split);
    };

    WorldEventScreen.prototype.drawHubSoulboundCompendium = function (_ui, _classes) {
        var self = this;
        var selKey = _ui.selectedSbClass || "legion";
        var activeCls = null;

        var scroll = $('<div class="pale-hub-scroll"/>');
        var bar = $('<div class="pale-hub-pill-bar"/>');
        for (var i = 0; i < _classes.length; ++i) {
            (function (c) {
                if (c.key === selKey) activeCls = c;
                var btn = $('<div class="pale-hub-filter-btn"/>').text(c.name + "（在编 " + (c.rosterCount || 0) + "）");
                if (c.key === selKey) btn.addClass("is-active");
                btn.on("click", function () {
                    _ui.selectedSbClass = c.key;
                    self.drawHubSoulboundCompendium(_ui, _classes);
                });
                bar.append(btn);
            }(_classes[i]));
        }
        if (!activeCls && _classes.length > 0) activeCls = _classes[0];
        scroll.append(bar);

        if (activeCls) {
            var cIcon = activeCls.icon ? resolveGfx(activeCls.icon) : "";
            var enemyPills = [];
            var enList = jQuery.isArray(activeCls.enemies) ? activeCls.enemies : [];
            for (var e = 0; e < enList.length; ++e) {
                enemyPills.push(pill(enList[e], "is-cyan"));
            }

            var html = [];
            html.push(
                '<div class="pale-tier-t1-box">' +
                    (cIcon ? ('<img class="pale-tier-t1-icon" src="' + esc(cIcon) + '"/>') : "") +
                    '<div class="pale-tier-t1-body">' +
                        '<div class="pale-card-title">' + esc(activeCls.name) + "</div>" +
                        '<div class="pale-card-pills">' +
                            pill(activeCls.skeleton ? "骷髅系加成" : (activeCls.key === "blood" ? "血族系加成" : "僵尸系加成"), "is-violet") +
                            pill("在编 " + (activeCls.rosterCount || 0) + " 名", activeCls.rosterCount > 0 ? "is-green" : "") +
                            (activeCls.innateSkill ? pill("天生：" + activeCls.innateSkill, "is-gold") : "") +
                        "</div>" +
                        '<div class="pale-card-text" style="margin-bottom:0.35rem;">' + escClean(activeCls.desc) + "</div>" +
                        '<div class="pale-card-text is-gold">属性重随规则：' + esc(activeCls.statRule) + "</div>" +
                    "</div>" +
                "</div>"
            );

            html.push('<div class="pale-hub-sec">可锁魂复生敌种一览（' + enList.length + " 种）</div>");
            html.push('<div class="pale-hub-card-full"><div class="pale-card-pills is-flush">' + enemyPills.join("") + "</div></div>");

            html.push('<div class="pale-hub-sec">完整 7 阶职业特技树（金框为锁魂者专属特技）</div>');
            var tree = jQuery.isArray(activeCls.tree) ? activeCls.tree : [];
            for (var r = 0; r < tree.length; ++r) {
                var row = tree[r];
                var pCards = [];
                for (var p = 0; p < row.perks.length; ++p) {
                    var pk = row.perks[p];
                    var pIcon = pk.icon ? resolveGfx(pk.icon) : "";
                    pCards.push(
                        '<div class="pale-sb-comp-perk' + (pk.isSignature ? " is-sig" : "") + (p % 2 === 1 ? " is-even" : "") + '">' +
                            '<div class="pale-card-title is-sm" style="color:' + (pk.isSignature ? "#ffe29a" : "#eee2c8") + ';">' +
                                (pIcon ? ('<img class="pale-sb-perk-mini-icon" src="' + esc(pIcon) + '" onerror="this.style.display=\'none\'"/>') : "") +
                                esc(pk.name) +
                            "</div>" +
                            (pk.isSignature ? ('<div class="pale-card-pills">' + pill("锁魂专属", "is-gold") + "</div>") : "") +
                            (pk.desc ? ('<div class="pale-card-text">' + escClean(pk.desc) + "</div>") : "") +
                        "</div>"
                    );
                }
                html.push('<div class="pale-sb-tree-row"><span class="pale-sb-tier-lbl">第 ' + row.tier + " 阶</span>" + pCards.join("") + "</div>");
            }
            scroll.append(html.join(""));
        }

        _ui.body.empty().append(scroll);
    };

    // =========================================================================
    // TAB 5: STRONGHOLD GARRISON, CONQUEST CITIES & CRUSADER MILITARY INTEL
    // =========================================================================
    WorldEventScreen.prototype.drawHubIntelTab = function (_ui, _data) {
        var oath = (typeof _data.oath === "number") ? _data.oath : _ui.oath;
        var isChampion = (oath === 1);
        var castles = jQuery.isArray(_data.castles) ? _data.castles : [];
        var cities = jQuery.isArray(_data.cities) ? _data.cities : [];
        var cr = _data.crusaders || {};
        var leg = _data.legendaries || { ownedTotal: 0, fallenTotal: 0, totalCount: 9, bosses: [] };
        var ret = _data.retinue || { cap: 1, hotkey: "Ctrl + K", active: [] };
        var sub = _ui.subState.intel || "garrison";

        var kpiTxt = "随军" + (ret.active ? ret.active.length : 0) + "/" + ret.cap + " · 圣教阶段" + (cr.stage || 0) + " · 传奇" + (leg.ownedTotal || 0) + "/9";

        this.setHubSubtabs(_ui, "intel", [
            { key: "garrison", label: "古堡与亡城 (" + castles.length + "堡·" + cities.length + "城)" },
            { key: "crusaders", label: "圣教军情与 9 传奇 (" + (leg.ownedTotal || 0) + "/9)" }
        ], sub, kpiTxt);

        var scroll = $('<div class="pale-hub-scroll"/>');
        var html = [];

        if (sub === "garrison") {
            var retHtml = "";
            if (jQuery.isArray(ret.active) && ret.active.length > 0) {
                var rp = [];
                for (var r = 0; r < ret.active.length; ++r) {
                    var a = ret.active[r];
                    rp.push("<b>" + esc(a.name) + "</b>（" + esc(a.kindLabel) + " · 归属 " + esc(a.homeCastle) + " · " + a.troops + " 具亡灵 / 真冠军 " + a.champions + " 名 / 战力 " + a.strength + "）");
                }
                retHtml = '<div class="pale-hub-banner">当前随军出征（' + ret.active.length + " / " + ret.cap + " · 快捷键 " + esc(ret.hotkey) + " · 维持 " + esc(ret.dailyCost) + "）：" + rp.join(" ｜ ") + "</div>";
            } else {
                retHtml = '<div class="pale-hub-banner">随军部队：当前无古堡巡逻队/冥卫团随军（上限 ' + ret.cap + " 队，靠近友军巡逻队按 <b>" + esc(ret.hotkey) + "</b> 可就地征调或归建，维持 " + esc(ret.dailyCost) + "）。</div>";
            }
            html.push(retHtml);
            if (ret.hireText) html.push('<div class="pale-hub-banner">' + esc(ret.hireText) + '</div>');

            html.push('<div class="pale-hub-sec is-first">亡灵古堡驻防与外勤部队（Stronghold · ' + castles.length + " 座）</div>");
            if (castles.length === 0) {
                html.push('<div class="pale-inspect-empty">当前尚未建成亡灵古堡。</div>');
            } else {
                for (var c = 0; c < castles.length; ++c) {
                    var ca = castles[c];
                    var bPills = [];
                    var blds = jQuery.isArray(ca.buildings) ? ca.buildings : [];
                    for (var bi = 0; bi < blds.length; ++bi) bPills.push(pill(blds[bi], "is-cyan"));
                    if (bPills.length === 0) bPills.push(pill("尚无苍白专属建筑", ""));

                    var g = ca.guards || { count: 0, troops: 0, champions: 0, strength: 0 };
                    var pList = jQuery.isArray(ca.parties) ? ca.parties : [];
                    var pRows = [];
                    if (pList.length === 0) {
                        pRows.push('<div class="pale-row-item">当前没有在外巡弋的古堡外勤部队。</div>');
                    } else {
                        for (var pi = 0; pi < pList.length; ++pi) {
                            var pt = pList[pi];
                            pRows.push(
                                '<div class="pale-row-item ' + (pt.following ? "is-gold" : "") + '">' +
                                    '<div class="pale-card-title is-sm">' + esc(pt.name) + "</div>" +
                                    '<div class="pale-card-pills">' + pill(pt.kindLabel, "is-cyan") + pill(pt.statusLabel, pt.following ? "is-gold" : "") + "</div>" +
                                    "<div>" + pt.troops + " 具亡灵 ｜ 真冠军 " + pt.champions + " 名 ｜ 战力 " + pt.strength + "</div>" +
                                "</div>"
                            );
                        }
                    }

                    var mausTxt = (isChampion && ca.mausoleum && ca.mausoleum.built)
                        ? ("勇士陵寝：" + ca.mausoleum.count + "/" + ca.mausoleum.cap + (ca.mausoleum.names.length > 0 ? ("（" + esc(ca.mausoleum.names.join("、")) + "）") : "（空）"))
                        : "";
                    var siegeBanner = "";
                    if (ca.activeSiege) {
                        siegeBanner = '<div class="pale-row-item is-red"><b>正在遭受讨伐围城！</b>目标等级 Lv ' + ca.activeSiege.targetLevel + " · 已守波次 " + ca.activeSiege.held + " / " + ca.activeSiege.totalWaves + "</div>";
                    }

                    html.push(
                        '<div class="pale-hub-card-full">' +
                            '<div class="pale-card-title is-lg">' + esc(ca.name) + "</div>" +
                            '<div class="pale-card-pills">' +
                                pill("Lv " + ca.tier + (ca.upgrading ? " 扩建中" : ""), "is-gold") +
                                pill(ca.biomeLabel, "is-violet") +
                                (ca.raidImmuneDays > 0 ? pill("前哨免袭剩 " + ca.raidImmuneDays + " 天", "is-green") : "") +
                            "</div>" +
                            '<div class="pale-card-pills">' + bPills.join("") + "</div>" +
                            siegeBanner +
                            '<div class="pale-row-item is-green">' +
                                "<b>守备卫队：</b>" + (g.count > 0 ? (g.count + " 队 · " + g.troops + " 具亡灵 · 真冠军 " + g.champions + " 名 · 战力 " + g.strength) : "暂无常驻守军实体") +
                                (mausTxt ? (" ｜ " + mausTxt) : "") +
                            "</div>" +
                            '<div class="pale-card-text is-muted" style="margin:0.3rem 0 0.5rem 0;">' + esc(ca.tierNote) + "</div>" +
                            pRows.join("") +
                        "</div>"
                    );
                }
            }

            html.push('<div class="pale-hub-sec">征服城镇与亡者之城驻防（Conquest · ' + cities.length + " 座）</div>");
            if (cities.length === 0) {
                html.push('<div class="pale-inspect-empty">当前尚未占领任何征服城镇或亡者之城。</div>');
            } else {
                var cCards = [];
                for (var ci = 0; ci < cities.length; ++ci) {
                    var ct = cities[ci];
                    var ldrTxt = ct.leaderType === "governor" ? ("勇士总督 · " + ct.leaderName)
                        : (ct.leaderType === "overlord" ? ("天灾督军 · " + ct.leaderName) : "未派驻统领");
                    var siegeTags = "";
                    if (ct.besieged) {
                        siegeTags += pill(ct.isHolySiege ? "圣教军围城中！" : "正在遭围攻！", "is-red");
                        if (ct.siegeWeakened) siegeTags += pill("围城已被削弱 −20%", "is-green");
                    } else if (ct.siegeDelayDays > 0) {
                        siegeTags += pill("缓围免袭剩 " + ct.siegeDelayDays + " 天", "is-cyan");
                    }
                    cCards.push(
                        '<div class="pale-hub-card-2' + (ct.besieged ? " is-owned-other" : "") + (ci % 2 === 1 ? " is-even" : "") + '">' +
                            '<div class="pale-card-title">' + esc(ct.name) + "</div>" +
                            '<div class="pale-card-pills">' +
                                pill(ct.modeLabel, ct.mode === 2 ? "is-violet" : "is-gold") +
                                pill("防腐尸骸上限 +" + ct.reserveBonus, "") +
                                siegeTags +
                            "</div>" +
                            '<div class="pale-row-item">' +
                                "有效驻军：<b>Lv " + ct.garrisonLevel + "</b>（基础 Lv " + ct.baseGarrison + "）<br/>坐镇统领：<b>" + esc(ldrTxt) + "</b>" +
                            "</div>" +
                            '<div class="pale-row-item is-' + esc(ct.upkeepTone || "cyan") + '">' +
                                "每周维护：<b>" + esc(ct.upkeepStatus) + "</b><br/>附属墓园：<b>" + ct.cemeteries + "</b> 处" +
                            "</div>" +
                        "</div>"
                    );
                }
                html.push('<div class="pale-hub-grid-2">' + cCards.join("") + "</div>");
            }
        } else {
            if (!cr.enabled) {
                html.push('<div class="pale-hub-banner is-warn">净世圣教军模块当前已在模组设置中关闭。</div>');
            } else {
                var stageBannerCls = cr.stage === 1 ? "is-danger" : (cr.stage >= 2 ? "" : "is-warn");
                html.push('<div class="pale-hub-banner ' + stageBannerCls + '"><b>净世圣教军态势：</b>' + esc(cr.stageLabel || "") + "</div>");

                var camps = cr.camps || {};
                var cCaps = cr.campCaps || {};
                var pCaps = cr.partyCaps || {};
                var hq = cr.hq || {};
                var crTiles = [
                    ["活跃圣教营地", (camps.total || 0) + " / " + (cCaps.maxTotal || 8), "is-gold"],
                    ["哨站 / 圣堡", (camps.small || 0) + "/" + (cCaps.maxSmall || 5) + " · " + (camps.large || 0) + "/" + (cCaps.maxLarge || 4), ""],
                    ["大地图巡逻队", (cr.patrols || 0) + " / " + (pCaps.maxUnits || 6), "is-cyan"],
                    ["审讯追猎团", (cr.inquisitionActive || 0) + "/" + (pCaps.maxHunters || 0) + "（已歼 " + (cr.inquisitionDefeated || 0) + "）", cr.inquisitionActive > 0 ? "is-red" : ""],
                    ["强度 / 后期倍率", (cr.intensityPct || 100) + "% / " + (cr.lateGamePct || 100) + "%", ""],
                    ["报仇雪恨半价", cr.avengeSanctumDone ? "已生效" : "未完成", cr.avengeSanctumDone ? "is-green" : ""]
                ];
                var ctHtml = [];
                for (var t = 0; t < crTiles.length; ++t) {
                    ctHtml.push(
                        '<div class="pale-kpi-tile is-col3' + (t % 3 === 2 ? " is-last3" : "") + '">' +
                            '<div class="pale-kpi-k">' + crTiles[t][0] + "</div>" +
                            '<div class="pale-kpi-v ' + crTiles[t][2] + '">' + esc(crTiles[t][1]) + "</div>" +
                        "</div>"
                    );
                }
                html.push('<div class="pale-kpi-strip">' + ctHtml.join("") + "</div>");
                html.push(
                    '<div class="pale-row-item ' + (hq.alive ? (hq.discovered ? "is-red" : "is-gold") : "is-green") + '">' +
                        "<b>核心圣地 · " + esc(hq.name || "净世圣廷") + "：</b>" + esc(hq.statusText || "") +
                    "</div>"
                );
            }

            var fallenNoteLabel = isChampion ? "已堕圣或熔铸勇士 " : "已堕圣 ";
            html.push(
                '<div class="pale-hub-sec">三大圣教 Boss × 9 件传奇圣器收集与堕圣清单' +
                    '<span class="pale-hub-sec-note">已获取 ' + (leg.ownedTotal || 0) + " / 9 ｜ " + fallenNoteLabel + (leg.fallenTotal || 0) + " / 9</span>" +
                "</div>"
            );

            var bosses = jQuery.isArray(leg.bosses) ? leg.bosses : [];
            for (var b = 0; b < bosses.length; ++b) {
                var bs = bosses[b];
                html.push(
                    '<div style="margin:0.95rem 0 0.45rem 0;">' +
                        '<div class="pale-card-title" style="color:#f4dca6;">' + esc(bs.bossName) + "</div>" +
                        '<div class="pale-card-pills">' +
                            pill(bs.bossTitle, "") +
                            pill("收集 " + bs.ownedCount + " / " + bs.totalCount, bs.ownedCount === bs.totalCount ? "is-green" : "is-cyan") +
                        "</div>" +
                    "</div>"
                );
                var iCards = [];
                var items = jQuery.isArray(bs.items) ? bs.items : [];
                for (var ii = 0; ii < items.length; ++ii) {
                    var it = items[ii];
                    var iIcon = it.icon ? resolveGfx(it.icon) : "";
                    var stCls = "is-missing";
                    var stPill = pill("未获取", "");
                    if (it.status === "desecrated") {
                        stCls = "is-desecrated";
                        stPill = pill("已堕圣", "is-violet");
                    } else if (it.status === "fused") {
                        stCls = "is-fused";
                        stPill = pill("已熔铸勇士", "is-gold");
                    } else if (it.status === "forging") {
                        stCls = "is-forging";
                        stPill = pill("魂炉亵渎中", "is-cyan");
                    } else if (it.status === "consecrated") {
                        stCls = "is-consecrated";
                        stPill = pill("祝圣未亵渎", "is-red");
                    }
                    iCards.push(
                        '<div class="pale-hub-card-3 pale-leg-card ' + stCls + (ii % 3 === 2 ? " is-last3" : "") + '">' +
                            '<div class="pale-leg-head">' +
                                '<div class="pale-leg-icon-box">' +
                                    (iIcon ? ('<img class="pale-leg-icon" src="' + esc(iIcon) + '" onerror="this.style.display=\'none\'"/>') : "") +
                                "</div>" +
                                '<div class="pale-leg-head-meta">' +
                                    '<div class="pale-card-title is-sm" style="color:#f8e4b6;">' + esc(it.name) + "</div>" +
                                    '<div class="pale-card-pills is-flush">' + stPill + pill(it.slot, "") + "</div>" +
                                "</div>" +
                            "</div>" +
                            '<div class="pale-leg-stats">' + esc(it.stats) + "</div>" +
                            '<div class="pale-leg-effect">' + escClean(it.effect) + "</div>" +
                            '<div class="pale-leg-loc">状态：' + esc(it.location) + "</div>" +
                        "</div>"
                    );
                }
                html.push('<div class="pale-hub-grid-3">' + iCards.join("") + "</div>");
            }
        }

        scroll.html(html.join(""));
        _ui.body.empty().append(scroll);
    };
}());
