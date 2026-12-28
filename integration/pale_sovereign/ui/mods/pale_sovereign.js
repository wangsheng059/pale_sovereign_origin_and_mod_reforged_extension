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

    // Keep Pale Sovereign 2K loading paintings fully visible above the footer bar (no top-bar cropping).
    var fitPaleLoadingArt = function (screen) {
        if (!screen || !screen.mContainer || !screen.mBackgroundImage) return;
        if (!screen.mContainer.hasClass("pale-loading-art")) return;
        var img = screen.mBackgroundImage;
        var el = img[0];
        if (!el || !el.naturalWidth || !el.naturalHeight) return;
        var pw = screen.mContainer.innerWidth() || $(window).width() || 1920;
        var ph = screen.mContainer.innerHeight() || $(window).height() || 1080;
        var footer = screen.mContainer.children(".screen-footer");
        var fh = footer.length ? footer.outerHeight() : 0;
        if (!fh || fh <= 0) {
            var rem = parseFloat($("html").css("font-size")) || 10;
            fh = Math.round(rem * 10);
        }
        var availH = Math.max(120, ph - fh);
        var scale = Math.min(pw / el.naturalWidth, availH / el.naturalHeight);
        var w = Math.round(el.naturalWidth * scale);
        var h = Math.round(el.naturalHeight * scale);
        var left = Math.round((pw - w) / 2);
        var top = Math.round((availH - h) / 2);
        img.css({
            "width": w + "px",
            "height": h + "px",
            "left": left + "px",
            "top": top + "px",
            "margin-left": "0px",
            "margin-top": "0px"
        });
    };

    var createLoadingScreen = LoadingScreen.prototype.createDIV;
    LoadingScreen.prototype.createDIV = function (parent) {
        createLoadingScreen.call(this, parent);
        this.mPaleDefaultLoadingTitle = this.mTipOfTheDayLabel.siblings(".title").text();
        var self = this;
        if (this.mBackgroundImage) {
            this.mBackgroundImage.load(function () {
                fitPaleLoadingArt(self);
                setTimeout(function () { fitPaleLoadingArt(self); }, 30);
            });
            $(window).off("resize.paleLoading").on("resize.paleLoading", function () {
                fitPaleLoadingArt(self);
            });
        }
    };

    var showLoadingScreen = LoadingScreen.prototype.show;
    LoadingScreen.prototype.show = function (data) {
        var imgPath = data && data.imagePath ? String(data.imagePath) : "";
        var isPaleArt = imgPath.indexOf("ui/screens/pale_sovereign_") === 0
            || imgPath.indexOf("ui/screens/pale_flight_") === 0
            || imgPath.indexOf("ui/screens/loading/pale_flight_") === 0;
        if (this.mContainer) {
            this.mContainer.toggleClass("pale-loading-art", isPaleArt);
        }
        if (!isPaleArt && this.mBackgroundImage) {
            this.mBackgroundImage.css({ "left": "", "top": "" });
        }
        showLoadingScreen.call(this, data);
        if (this.mTipOfTheDayLabel !== null) {
            this.mTipOfTheDayLabel.siblings(".title").text(
                data && data.PaleSovereignTitle ? data.PaleSovereignTitle : this.mPaleDefaultLoadingTitle
            );
        }
        if (isPaleArt) {
            var self = this;
            fitPaleLoadingArt(self);
            setTimeout(function () { fitPaleLoadingArt(self); }, 30);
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
        this.mPaleCampButton.children(".label").wrapInner('<span class="pale-camp-caption"></span>');
        this.mPaleMountsButton = this.mContainer.createTextButton("坐骑整备", function () {
            if (optionsBar.mSQHandle !== null) {
                SQ.call(optionsBar.mSQHandle, "onPaleMountsButtonPressed");
            }
        }, "pale-mounts-button display-none", 1);
    };

    var destroyOptionsBar = WorldScreenTopbarOptionsModule.prototype.destroyDIV;
    WorldScreenTopbarOptionsModule.prototype.destroyDIV = function () {
        destroyOptionsBar.call(this);
        this.mPaleCampButton = null;
        this.mPaleMountsButton = null;
    };

    var updateOptionsBar = WorldScreenTopbarOptionsModule.prototype.onAssetsInformation;
    WorldScreenTopbarOptionsModule.prototype.onAssetsInformation = function (source, data) {
        updateOptionsBar.call(this, source, data);
        if (this.mPaleCampButton && data && data.current) {
            this.mPaleCampButton.toggleClass("display-none", !data.current.PaleCampVisible);
            this.mPaleMountsButton.toggleClass("display-none", !data.current.PaleMountsVisible);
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
            warning = "“枯骨重铸王冠，万魂归于一躯。”\n\n确认立下亡灵勇士誓约，开放缚魂锁链注魂、魂玉铭刻、灵阶突破、常驻亡灵升阶与候补管理；名册上限 24 人、每场最多部署 9 人，常驻亡灵数量只受名册限制。亡灵天灾独有特技永久锁定，洗点后仍遵守誓约。";
        } else if (scourge.indexOf(perk.ID) !== -1) {
            warning = "“生者皆为柴薪，万物终归死寂。”\n\n确认立下亡灵天灾誓约，开放尸弹、锁魂复生、魂玉统领与炼化换玉；名册上限 24 人、每场最多部署 13 人（完成「禁忌的初窥」后 14 人，飞升后 16 人），常驻亡灵数量只受名册限制（不可升阶）。亡灵勇士独有特技永久锁定，洗点后仍遵守誓约。";
        }
        if (warning !== null) {
            content.find(".right-column").append(
                $('<div class="description description-font-small font-color-title"/>').css({ "margin-top": "0.7em", "white-space": "pre-line" }).text(warning)
            );
        }
        return content;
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
    var PALE_BACK_BTN_RE = /^(合上账簿|合上油布|返回营地|返回上一页|回到亡者营地|回到亡灵古堡|回到盐窖|翻阅亡者账簿|稍后再决定|返回选择亡灵|返回选择分支|返回炼化名单|返回亡灵名册|再想想)$/;
    var PALE_COST_HINT_RE = /(点|枚|条|金|克朗|工具|铜锭|金锭|恢复|移除|注入|换取|换\s*\d|伤势|封存|经验|生命|伤害|单名|全队|全体|物品栏|急修|拆解)/;
    var PALE_PAGE_SIZE = 9;

    var PALE_HOVER_KB = {
        "踏入古堡工事": { shortLabel: "踏入古堡工事", cost: "驻地设施", desc: "进入当前驻扎的亡灵古堡，调度魂炉、盐窖秘仪、缚魂锻台、勇士陵寝、亡者兵营与献祭深坑。" },
        "亡者之城 · 检阅死卒": { shortLabel: "亡者之城 · 检阅死卒", cost: "防腐尸骸", desc: "检阅当前受统治亡者之城的待选死卒名册，从中征召常驻亡灵入列；亡灵驻军达 3 级及以上时直接刷新中阶常驻亡灵。" },
        "处置营中异事": { shortLabel: "处置营中异事", cost: "营地事件", desc: "处理当前营地中待决的誓约、法杖蜕变、旧棺或古墓异动。" },
        "让候补换到导师身边": { shortLabel: "切换候补勇士出战", cost: "无消耗", desc: "将仓库中的候补棺椁换至导师饰品栏随军出战，原出战棺椁转入候补。" },
        "常驻亡灵升阶 · 重铸形骸": { shortLabel: "常驻亡灵升阶", cost: "魂玉 / 防腐尸骸", desc: "将达到 7 级的常驻骷髅、缝合行尸与无根幽魂送入重铸法阵，晋升中阶与高阶精锐分支。" },
        "坐骑整备": { shortLabel: "坐骑整备", cost: "名册 / 棺椁 / 仓库", desc: "打开「坐骑整备」独立面板：统一管理名册坐骑、亡灵棺椁配骑、仓库坐骑与鞍甲、步战/骑战切换，支持预览校验与「应用 / 取消」事务回滚。" },
        "检阅亡灵勇士 · 吞魂与装备": { shortLabel: "检阅亡灵勇士 · 吞魂与装备", cost: "只读查看", desc: "打开专属检阅界面，只读查看战团全部亡灵宠物的基础属性、已吞噬魂质、装备详情以及 完整的可缚之魂图鉴（不可替换装备）。" },
        "检阅锁魂者 · 职业与破限": { shortLabel: "检阅锁魂者 · 职业与破限", cost: "只读查看", desc: "打开锁魂者专属档案，只读查看战团锁魂者属性、天赋星、生前特技、破限与镣铐联动、穿戴装备，以及 5 职业完整特技树与可锁敌种表。" },
        "冥府总览 · 看板、图谱与军情": { shortLabel: "冥府总览 · 看板、图谱与军情", cost: "只读查看", desc: "打开统一只读典籍，按当前路线查看战团全局看板、专精图谱与圣教军情传奇清单。" },
        "魂玉铭刻与灵阶突破": { shortLabel: "魂玉铭刻与灵阶突破", cost: "古代魂玉", desc: "为出战亡灵勇士铭刻魂玉词条，或进行一阶玉髓重铸与二阶不朽玉壳突破。" },
        "册封魂玉统领": { shortLabel: "册封魂玉统领", cost: "古代魂玉", desc: "在亡灵天灾路线下册封高阶常驻亡灵为魂玉统领，赋予或切换军团统御光环。" },
        "锁魂者破限": { shortLabel: "锁魂者破限", cost: "1–2 枚古代魂玉", desc: "消耗古代魂玉为锁魂者补充魂火，或开启【玉魂不灭】破限强化。" },
        "打造缚魂镣铐": { shortLabel: "打造缚魂镣铐", cost: "战利品材料", desc: "利用特定怪物战利品锻造缚魂镣铐，用于在战场捕获强敌残魂与收编锁魂者。" },
        "炼化常驻亡灵 · 换取古代魂玉": { shortLabel: "炼化换玉", cost: "7 级以上常驻亡灵", desc: "将达到 7 级的常驻亡灵炼化凝结为古代魂玉。" },
        "双生魂链": { shortLabel: "双生魂链", cost: "缚魂锁链", desc: "以缚魂锁链锚定勇士与候补棺椁，开启借魂属性联动或危急替战。" },
        "生前契约仪式": { shortLabel: "生前契约仪式", cost: "受伤活人弟兄", desc: "与活人弟兄缔结【生前死契】（军饷减半、免疫亡灵恐慌），或将其直接转化为【旧日同袍】常驻亡灵。" },
        "魂炉": { shortLabel: "魂炉", cost: "魂玉 / 锭材", desc: "熔铸具名武器、传承候补棺椁灵魂、淬炼术法魂玉、镀铸亡灵骨甲、亵渎圣器，以及亡灵坐骑锻造升级、缚骨与冥铁骑枪（耗时 5 天，离城照常运转，随古堡等级支持 1–4 槽并行）。" },
        "盐窖": { shortLabel: "盐窖秘仪", cost: "2–8 尸骸 + 1–2 矿盐", desc: "防腐尸骸上限 +20，每 5 天产出 1 袋矿盐；停留古堡时每日免费修补全体常驻亡灵，并可施加六种防腐秘仪（5 场）。" },
        "勇士陵寝": { shortLabel: "勇士陵寝", cost: "免费寄存", desc: "妥善封存与领回多余的亡灵勇士棺椁，不占用战团随车仓库空间。" },
        "亡者兵营": { shortLabel: "亡者兵营", cost: "3 点防腐尸骸", desc: "勇士与天灾路线均可建造；每 7 天提供一批待选常驻亡灵名册，古堡升至 3 级及以上后直接刷新中阶常驻亡灵；升级兵营后新征召亡灵起始等级 +2。" },
        "献祭坑": { shortLabel: "献祭深坑", cost: "仓库俘虏", desc: "每日自动产出 2 点防腐尸骸；亦可将捕获的活人俘虏投入深坑献祭，封存防腐尸骸或为导师汲取实战经验。" },
        "厚骨覆甲": { shortLabel: "厚骨覆甲", cost: "", desc: "开局头、身各 +40 临时护甲；受到攻击的穿甲比例 −15%；免疫爆头额外伤害（5 场）。" },
        "死气灌注": { shortLabel: "死气灌注", cost: "", desc: "开局获 3 层充盈死气；攻击命中消耗 1 层追加无视护甲伤害、目标疲劳 +10 并触发士气检定（持续 5 场）。" },
        "恶臭涂抹": { shortLabel: "恶臭涂抹", cost: "", desc: "攻击命中非亡灵敌人附加 2 回合【尸毒】：行动点 −2，每回合疲劳恢复 −5（持续 5 场）。" },
        "残忆拓印": { shortLabel: "残忆拓印", cost: "", desc: "战斗经验 +40%；1–6 级常驻亡灵额外 +20%，合计 +60%（持续 5 场）。" },
        "尸脂熏蒸": { shortLabel: "尸脂熏蒸", cost: "", desc: "远程防御 +15，免疫火焰与酸液，并在相邻非亡灵敌人脚下铺开【苍白冷焰】（持续 5 场）。" },
        "韧筋接驳": { shortLabel: "韧筋接驳", cost: "", desc: "获得探路者地形减耗（已有则再减 AP 与疲劳）、免疫击退抓取，挣脱网蔓 AP 减半（持续 5 场）。" }
    };

    // 「只读查看」一类说明不是消耗，不加「消耗：」前缀
    function paleCostLine(cost) {
        if (!cost) return "";
        return /^(只读查看|无消耗|驻地设施|营地事件|免费寄存)$/.test(cost) ? cost : "消耗：" + cost;
    }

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

    // 条目自带的图标与“现在办不了”的原因（S.option 的 _icon、_off）
    function paleParseOptionMeta(rawText, rawBodyText, hallName) {
        var icon = "", off = "";
        var text = String(rawText || "").replace(/\[\[(ICON|OFF):([\s\S]*?)\]\]/g, function (_all, kind, value) {
            if (kind === "ICON") icon = value; else off = value;
            return "";
        });
        var meta = paleParseOptionText(text, rawBodyText, hallName);
        meta.icon = icon;
        meta.off = off;
        return meta;
    }

    function paleParseOptionText(text, rawBodyText, hallName) {
        var explicitDesc = "";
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
                cost: paleCostLine(kb.cost),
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
        // 三种拆骨充备只差换来的东西，名称里要写明
        var salvM = plain.match(/^拆骨充备\s*·\s*(.+?)换\s*(.+)$/);
        if (salvM) {
            return {
                shortLabel: "拆骨充备 · 换 " + salvM[2],
                title: "拆骨充备 · 换 " + salvM[2],
                cost: "消耗：" + salvM[1].replace(/\s+$/, "") + "防腐尸骸",
                desc: explicitDesc || ("把防腐尸骸拆成 " + salvM[2] + "。")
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
                desc: explicitDesc || (cand ? cand.summary : "从待选名册中征召该常驻亡灵加入战团。")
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
                } else if (/^[\d\s点枚条金克朗工具铜锭块+、\/单名全体]+$/.test(rightPart) || rightPart.length <= 18 || explicitDesc) {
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
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-cyan">玉髓重铸 ' + pet.breakthrough + '/' + pet.breakthroughCap + '</span><span class="pale-inspect-prog-txt">永久行动点 +' + pet.breakthrough + '、疲劳值上限 +' + (pet.breakthrough * 5) + '。</span></div>');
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
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-violet">宝石眼窝</span><span class="pale-inspect-prog-txt">视野 +2（主动值 +6、远程防御 +3 已计入基础属性）。</span></div>');
        }
        if (pet.twinMode === 1) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-violet">双生魂链·借魂</span><span class="pale-inspect-prog-txt">出战时共享候补棺椁（' + paleEscapeHtml(_data.reserveName || "候补") + '）的已吞魂质。</span></div>');
        } else if (pet.twinMode === 2) {
            progRows.push('<div class="pale-inspect-prog-row"><span class="pale-inspect-prog-tag is-violet">双生魂链·替战</span><span class="pale-inspect-prog-txt">勇士战死时由候补棺椁顶替出战。</span></div>');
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
                        var roleShort = p.roleKey === "main" ? "勇士" : (p.roleKey === "reserve" ? "候补" : p.role);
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
                desc: meta.desc,
                icon: meta.icon,
                off: meta.off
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
            ui.previewCost.toggleClass("is-off", !!metaObj.off).parents(".pale-camp-left").toggleClass("has-spec", !!metaObj.icon);
            if (metaObj.cost) {
                ui.previewCost.text(metaObj.cost + (metaObj.off ? "　" + metaObj.off : "")).show();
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
                        var btn = $('<div class="ui-control button pale-camp-btn"/>').text(act.shortLabel).attr("data-icon", act.icon).toggleClass("is-off", !!act.off);
                        if (slotIdx === 0) btn.addClass("is-active-preview");
                        btn.on("mouseenter", function () {
                            if (self.mPaleCampClosing) return;
                            ui.slotsBox.find(".pale-camp-btn").removeClass("is-active-preview");
                            btn.addClass("is-active-preview");
                            setPreview(act);
                        });
                        btn.on("click", function () {
                            if (self.mPaleCampClosing || act.off) return;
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
    // Covers: rider preview art, 4-Choice Ghost Promotion, Tactical Charge HUD.
    // Strict Coherent GT Chrome 45 compatible CSS (no grid/gap/var/sticky).
    // -------------------------------------------------------------------------
    function ensurePaleMountsStyle() {
        if (document.getElementById("pale-mounts-ui-style")) return;
        var css = [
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
            ".pale-fit { position: absolute; top: 0; left: 0; width: 17.6rem; height: 16.2rem; background: radial-gradient(ellipse at 52% 45%, #766044, #342518 74%,#191109); box-shadow: inset 0 0 0 .14rem #493827, inset 0 0 0 .25rem #977746, inset 0 0 1.8rem #130c06; border: .15rem solid #140f0b; }",
            ".pale-fit .fit-pedestal { position: absolute; left: 2.6rem; width: 11.1rem; bottom: 2.15rem; height: 2.55rem; border-radius: 50%; background: linear-gradient(#594c3c,#211e1b); border: .16rem solid #140e09; box-shadow: inset 0 -.35rem .18rem #776853,0 .35rem .6rem #17110d; pointer-events: none; }",
            ".pale-fit.is-undead { background: radial-gradient(ellipse at 52% 45%,#50625b,#282720 74%,#14120f); }",
            ".pale-fit.is-soul { box-shadow: inset 0 0 0 .14rem #746445, inset 0 0 2.6rem #387c78; }",
            ".pale-fit-art { position: absolute; width: 17.2rem; height: 14.8rem; left: .2rem; top: -.2rem; pointer-events: none; }",
            ".pale-fit-art img,.fit-piece { position: absolute; left: 0; top: 0; width: 100%; height: 100%; }",
            ".fit-piece { background: url(coui://gfx/ui/mounts/preview/riding_layers.png) no-repeat; background-size: 900% 1300%; }",
            ".fit-piece.fit-tack { background-image: url(coui://gfx/ui/mounts/preview/riding_tack.png); background-size: 900% 600%; }",
            ".pale-fit-art.is-mounted { -webkit-transform: translate(0, 1.3rem) scale(.86); -webkit-transform-origin: 8rem 0; }",
            ".pale-fit { top:1.3rem; }",
            ".pale-fit-art .fit-icon { width: 8rem; height: 8rem; top: 3.5rem; left: 4.5rem; }",
            ".fit-label { position: absolute; bottom: .28rem; left: .3rem; right: .3rem; text-align: center; color: #efd6a6; background: rgba(22,14,8,.88); line-height: 1.82rem; font-size: 1.3rem; overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }",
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

    // 整备面板（pale_mounts.js）里的骑手与坐骑合成图。
    // The sheet uses three 172 x 148 cells per mount, aligned at (80, 74).
    // snap.poses holds the battle seat of each rider build on each mount, so the preview keeps the battle proportions.
    WorldEventScreen.prototype.mpShowcase = function (card, snap, rec, armor, rides, portrait, spectral, hand, lift, pose, uiState) {
        var cat = (snap && snap.mountCatalog) || {};
        var isFlyingRec = !!(rec && ((cat[rec.mountID] && cat[rec.mountID].flying) || rec.flying));
        if (isFlyingRec && typeof this.mpFlightShowcase === "function") {
            return this.mpFlightShowcase(card, snap, rec, armor, rides, portrait, spectral, hand, lift, pose, uiState);
        }
        var mounted = rec && rides && !rec.wreck && rec.dur > 0;
        var spirit = mounted && spectral && rec.family === "horse";
        var ids = [];
        for (var mk in cat) {
            if (cat.hasOwnProperty(mk) && !cat[mk].flying && mk !== "giant_spider" && mk !== "undead_giant_spider") {
                ids.push(mk);
            }
        }
        ids.sort();
        var idx = spirit ? 37 : (mounted ? ids.indexOf(rec.mountID) : -1);
        var root = "coui://gfx/ui/mounts/preview/";
        var frame = $('<div class="pale-fit"/>');
        var head = card.find(".pale-m-head").addClass("has-fit");
        var fallback = head.find(".pale-m-portrait").hide();

        // [rider X, rider Y, mount scale, socket scale, hand lift]
        var poses = snap.poses || {};
        var seat = mounted && (poses[pose] || poses.mount || {})[spirit ? "spectral_warhorse" : rec.mountID] || [0, -1, 1, 1];
        var mScale = seat[2];
        var art = $('<div class="pale-fit-art"/>').appendTo(frame);
        var pedW = 8.8 * seat[3];
        $('<div class="fit-pedestal"/>').css({
            width: pedW.toFixed(2) + "rem",
            height: (2.02 * seat[3]).toFixed(2) + "rem",
            left: (8.0 - pedW * 0.5).toFixed(2) + "rem",
            bottom: (mounted ? 0.68 - (seat[3] - 1.18) * 0.42 : 0.75).toFixed(2) + "rem"
        }).appendTo(art);
        if (mounted) art.addClass("is-mounted");
        if (mounted && rec.undead) frame.addClass("is-undead");
        if (mounted && rec.undead && snap.resources && snap.resources.IsPaleOrigin) frame.addClass("is-soul");
        function applyMountTransform(el, dropPx) {
            var xf = (dropPx ? ("translate(0, " + (dropPx / 10).toFixed(2) + "rem) ") : "") + "scale(" + mScale.toFixed(4) + ")";
            el.css({
                "-webkit-transform": xf,
                "-webkit-transform-origin": "8.0rem 7.4rem"
            });
            return el;
        }
        function image(path, cls, scaled) {
            if (!path) return;
            var img = $('<img/>').addClass(cls);
            // A portrait is as large as its outermost layer and centred on the figure's origin.
            // 正骑着马的人，头像已经抬到鞍上，先按抬高的量放回来
            if (cls === "fit-rider") img.css("opacity", 0).on("load", function () {
                var w = this.naturalWidth / 10, h = this.naturalHeight / 10;
                $(this).css({
                    width: w + "rem", height: h + "rem", opacity: 1,
                    left: (8.0 + (seat[0] - (lift ? lift[0] : 0)) / 10 - w / 2) + "rem",
                    top: (7.4 - (seat[1] - (lift ? lift[1] : 0)) / 10 - h / 2) + "rem"
                });
            });
            if (scaled) applyMountTransform(img, 0);
            img.on("error", function () {
                $(this).remove();
                if (cls === "fit-rider") fallback.show();
            }).attr("src", path).appendTo(art);
        }
        var varIdx = mounted ? (spirit ? (rec.spectralVariant || 0) : (rec.variant || 0)) : 0;
        function piece(i) {
            var col = 3 * (idx % 3) + i;
            var row = Math.floor(idx / 3);
            var el = $('<div class="fit-piece"/>').css("background-position", (col * 100 / 8) + "% " + (row * 100 / 12) + "%");
            if (varIdx > 0) el.css("background-image", 'url("' + root + 'riding_layers_v' + varIdx + '.png")');
            applyMountTransform(el, 0).appendTo(art);
        }
        function tack(cell, drop) {
            var pct = (cell % 9 * 12.5) + "% " + (Math.floor(cell / 9) * 20) + "%";
            var el = $('<div class="fit-piece fit-tack"/>').css("background-position", pct);
            applyMountTransform(el, drop * mScale - (cell >= 38 ? (seat[4] || 0) : 0)).appendTo(art);
        }
        function barding(side) {
            if (!armor || spirit || !armor.armorID || armor.val <= 0 || !/^[a-z0-9_]+$/.test(armor.armorID)) return;
            var id = armor.armorID;
            if (/beast_armor$/.test(id) && /^(wolf|hyena|hellhound)$/.test(rec.family)) id += "_" + rec.family;
            var broken = armor.maxVal > 0 && armor.val * 2 <= armor.maxVal;
            image(root + id + "_" + side + (broken ? "_damaged" : "") + ".png", "fit-armor", true);
        }
        if (mounted && (rec.mountID === "giant_spider" || rec.mountID === "undead_giant_spider")) {
            var skin = (rec.mountID === "giant_spider" ? 0 : 4) + (+varIdx || 0);
            var shell = armor && armor.armorID === "giant_spider_chitin_armor" && armor.val > 0;
            var wounded = rec.dur * 2 <= rec.durMax;
            var phase = shell ? (wounded ? 4 : (armor.val * 2 <= armor.maxVal ? 2 : 1)) : (wounded ? 3 : 0);
            var spider = root + "fh_sp_" + skin + "_" + phase;
            image(spider + "_back.png", "fit-armor", true);
            if (!shell) barding("back");
            image(portrait, "fit-rider");
            image(spider + "_front.png", "fit-armor", true);
            if (!shell) barding("front");
            if (portrait && !spectral && hand >= 0 && hand < 8) tack(38 + hand, 6);
        } else if (mounted && idx >= 0 && ids.length === 37) {
            piece(0);
            barding("back");
            image(portrait, "fit-rider");
            piece(1);
            barding("front");
            if (!spirit && rec.dur * 2 <= rec.durMax) piece(2);
            tack(idx, 0);
            if (portrait && !spectral && hand >= 0 && hand < 8) {
                var drop = 0;
                $.each(snap.families || [], function (_, fam) {
                    if (fam.id === rec.family) drop = fam.seatDrop || 0;
                });
                tack(38 + hand, drop);
            }
        } else if (mounted) {
            image(paleResolveIconUrl(rec.icon), "fit-icon");
        } else if (portrait) {
            art.addClass("is-foot");
            image(portrait, "fit-rider");
        } else {
            image(rec ? paleResolveIconUrl(rec.icon) : fallback.find("img").attr("src"), "fit-icon");
            if (rec && (rec.wreck || rec.dur <= 0)) image("coui://gfx/ui/items/mounts/pale_mount_wreck_overlay_70x70.png", "fit-icon");
        }
        var vTag = mounted ? (spirit ? (rec.spectralVariantName || "") : (rec.variantName || "")) : "";
        var label = mounted ? ((spirit ? "幽灵战马" : rec.name) + (vTag ? " · " + vTag : "")) : (rec && (rec.wreck || rec.dur <= 0) ? "残骸 · 禁骑" : "步战");
        frame.append($('<div class="fit-label"/>').text(label));
        head.prepend(frame);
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
                var bTitle = _data.skillName || (_data.isSpectralPhase ? "灵体贯阵" : "骑兵冲锋");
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
            var skillTitle = _data.skillName || (_data.isSpectralPhase ? "灵体贯阵" : "骑兵冲锋");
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
                    var pMark = pl.pincerTier === 2 ? " ·180°" : (pl.pincerTier === 1 ? " ·120°" : "");
                    var chip = $('<div class="' + cls + '"/>').text(pl.landingLabel.replace(/侧$/, "") + "·" + pl.distance + "格" + pMark + warnMark);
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
            var ram = act.ram || { total: 0, distance: 0, tier: 0, weight: 0, speed: 0, baseTotal: 0, pincerBonus: 0 };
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
                var spdVal = (typeof ram.speed === "number") ? ram.speed : 0;
                m1Sub = "距" + ram.distance + "+阶" + ram.tier + "+质量" + ram.weight + "+速" + spdVal
                    + (act.pincerRamPct > 0 ? (" ·背冲+" + act.pincerRamPct + "%") : "")
                    + (act.wheelBonus ? " ·回马" : "")
                    + (act.turnDowngrade ? " ·降档" : "");
            }

            var pct = act.massModPct || 0;
            var massTag = pct < 0 && !_data.isSpectralPhase
                ? '<div style="color:#ff9081">冲锋抗性−' + (-pct) + '%</div>' : '';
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
            if (act.pincerTier > 0) {
                var pTagCls = act.pincerTier === 2 ? "pale-charge-tag is-gold" : "pale-charge-tag";
                var pTitle = act.pincerLabel || (act.pincerTier === 2 ? "180° 正背" : "120° 侧背");
                wTags.push('<span class="' + pTagCls + '">' + paleEscapeHtml(pTitle) + ' +' + (act.pincerHitBonus || 0) + '%</span>');
                if (act.pincerShieldBypass > 0) {
                    wTags.push('<span class="' + pTagCls + '">破盾 -' + act.pincerShieldBypass + '防</span>');
                }
            } else if (act.pincer) {
                wTags.push('<span class="pale-charge-tag">120° 侧背 +5%</span>');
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
                        '<div class="pale-charge-ms">' + paleEscapeHtml(m1Sub) + '</div>' + massTag +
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
            if (act.pincerTier > 0) {
                var pLabel = act.pincerLabel || (act.pincerTier === 2 ? "180° 正背" : "120° 侧背");
                var pParts = [];
                if (act.pincerRamPct > 0) pParts.push("冲撞 +" + act.pincerRamPct + "%");
                if (act.pincerHitBonus > 0) pParts.push("命中 +" + act.pincerHitBonus + "%");
                if (act.pincerShieldPct > 0) {
                    pParts.push("无视盾牌近战防御 " + act.pincerShieldPct + "%" + (act.pincerShieldBypass > 0 ? ("（−" + act.pincerShieldBypass + "）") : ""));
                }
                if (act.pincerMorale < 0) pParts.push("士气 " + act.pincerMorale);
                alerts.push('<div class="pale-charge-alert is-pos">✓ ' + paleEscapeHtml(pLabel) + '：' + paleEscapeHtml(pParts.join("，")) + '</div>');
            }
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
                alerts.push('<div class="pale-charge-alert is-danger">⚠ 落点 ' + act.hazard + ' 道矛墙拦截' + (act.ignorePushback ? (act.chargeMode === 'dive' ? '（2.00 倍伤害，不会被逼退）' : '（受伤但不会被逼退）') : '') + paleEscapeHtml(hSrc) + '</div>');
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
