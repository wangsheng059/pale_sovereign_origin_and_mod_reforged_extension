/* 亡者营地新版界面：统一外框与资源条、营地首页、亡灵名册、登记地点、升阶对比。
   数据来自 pale_sovereign/ledger_ui.nut，操作走原事件选项（press）或直接翻页（go）。 */
(function () {
    "use strict";
    if (typeof WorldEventScreen === "undefined") return;
    var P = WorldEventScreen.prototype, VIEWS = {}, W = 126, H = 82.8;

    function esc(s) {
        return String(s === undefined || s === null ? "" : s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
    }
    function pic(path, cls) { return path ? '<img class="' + (cls || "") + '" src="' + Path.GFX + path + '"/>' : ""; }
    function plain(t) { return String(t || "").replace(/\[\[(DESC|ICON|OFF):[\s\S]*$/, "").replace(/\[\/?[^\]]*\]/g, ""); }
    function spaced(s) { s = String(s || ""); return s.length <= 6 ? s.split("").join(" ") : s; }
    function range(r) { return r[0] === r[1] ? String(r[0]) : r[0] + "–" + r[1]; }

    // 在一组条目里只高亮 el。引擎有时不重算换过样式类的元素，旧条目会一直亮着，所以把变动的元素重建一次
    function mark(all, el) {
        var box = el.parent(), top = box.scrollTop(), old = all.filter(".is-on").not(el);
        old.removeClass("is-on");
        old.add(el.addClass("is-on")).each(function () {
            this.style.display = "none";
            this.offsetHeight;
            this.style.display = "";
        });
        if (box.scrollTop() !== top) box.scrollTop(top);
    }

    // ---------------- 外框 ----------------

    P.ensurePaleFrame = function () {
        if (this.mPaleFrame) return this.mPaleFrame;
        var self = this;
        var root = $('<div class="pf-root"><div class="pf-statue is-left"><i></i><i class="is-b"></i></div><div class="pf-statue is-right"><i></i><i class="is-b"></i></div>' +
            '<div class="pf-body"></div><div class="pf-title title-font-very-big"></div><div class="pf-res"></div><div class="pf-close"></div></div>');
        var crest = $('<img class="pf-crest"/>').attr("src", Path.GFX + "ui/banners/banner_90.png");
        root.append(crest);
        this.mDialogContainer.prepend(root);
        var shell = $('<div class="pl-shell"><div class="pl-main"></div><div class="pl-hint"></div><div class="pl-back"></div></div>');
        var tip = $('<div class="pl-tip"></div>');
        this.mDialogContainer.append(shell).append(tip);
        root.find(".pf-close").on("click", function () {
            if (!self.mPaleCampClosing && self.mSQHandle !== null) SQ.call(self.mSQHandle, "onPaleLedgerClose", null);
        });
        this.mDialogContainer.on("mouseenter", "[data-tip]", function () {
            var el = $(this), box = self.mDialogContainer.offset(), at = el.offset(), k = self.mPaleScale || 1;
            if (el.attr("data-rich")) tip.html(el.attr("data-rich")); else tip.text(el.attr("data-tip"));
            tip.toggleClass("is-rich", !!el.attr("data-rich")).addClass("is-on");
            var left = (at.left - box.left) / k + el.outerWidth() / 2 - tip.outerWidth() / 2, top = (at.top - box.top) / k - tip.outerHeight() - 8;
            var max = self.mDialogContainer.width() - tip.outerWidth() - 8;
            tip.css({ left: Math.max(8, Math.min(left, max)) + "px", top: (top < 4 ? (at.top - box.top) / k + el.outerHeight() + 8 : top) + "px" });
        }).on("mouseleave", "[data-tip]", function () { tip.removeClass("is-on"); });
        this.mPaleFrame = { root: root, title: root.find(".pf-title"), res: root.find(".pf-res"), shell: shell, main: shell.find(".pl-main"), hint: shell.find(".pl-hint"), back: shell.find(".pl-back"), tip: tip, seq: 0 };
        return this.mPaleFrame;
    };

    // 小分辨率整体缩小；两侧放不下石像就收起来
    P.fitPaleFrame = function () {
        var rem = parseFloat(window.getComputedStyle(document.documentElement).fontSize) || 10, w = window.innerWidth, h = window.innerHeight;
        var k = Math.min(1, w / ((W + 1) * rem), h / ((H + 1) * rem)), side = (w / k - W * rem) / 2 / rem;
        this.mPaleScale = k;
        this.mContainer.children(".l-dialog-container").css("-webkit-transform", k < 1 ? "scale(" + k + ")" : "");
        this.mPaleFrame.root.toggleClass("is-narrow", side < 15);
    };

    function drawResources(ui, list) {
        var html = "";
        for (var i = 0; i < (list || []).length; ++i) {
            var r = list[i], rows = "";
            for (var k = 0; k < (r.tip || []).length; ++k) rows += "<p><i>" + esc(r.tip[k][0]) + "</i>" + esc(r.tip[k][1]) + "</p>";
            html += '<div class="pf-ri' + (r.low ? " is-low" : "") + '"' + (rows ? ' data-tip="' + esc(r.note) + '" data-rich="' + esc("<b>" + esc(r.note) + "</b>" + rows) + '"' : "") + ">" + pic(r.icon) + "<b>" + esc(r.value) + "<i>" + esc(r.cap) + "</i></b><span>" + esc(r.note) + "</span></div>";
        }
        ui.res.html(html);
    }

    // ---------------- 接入事件界面 ----------------

    var render = P.renderPaleCampEvent;
    P.renderPaleCampEvent = function (_data, _meta) {
        var self = this, ui = this.ensurePaleFrame(), hint = _meta[3] || "", view = VIEWS[hint];
        this.fitPaleFrame();
        ui.tip.removeClass("is-on");
        ui.title.text(spaced(_meta[2] === "总账大厅" ? _meta[1] : hint.indexOf("INSPECT") === 0 ? "冥府总览" : _meta[2]));
        ui.group = _meta[1];
        this.mContainer.toggleClass("pale-ledger-mode", !!view);
        var seq = ++ui.seq;
        if (!view) {
            render.call(this, _data, _meta);
            this.dressPaleCampPage();
        } else {
            this.mContainer.addClass("pale-camp-mode").removeClass("pale-inspect-mode").removeClass("pale-hub-mode").removeClass("pale-mounts-mode");
            this.mButtons = ((_data && _data.buttons) || []).slice(0);
            ui.buttons = this.mButtons;
            ui.text = "";
            var parts = (_data && _data.content) || [];
            ui.art = "";
            for (var i = 0; i < parts.length; ++i) {
                if (!parts[i]) continue;
                if (parts[i].type === "image" && parts[i].image) ui.art = parts[i].image;
                if (typeof parts[i].text === "string") ui.text += parts[i].text.replace(/\[img\]([^\[]*)\[\/img\]/, function (_all, path) { ui.art = path; return ""; });
            }
            this.bindPaleLedgerBack(ui);
            if (ui.view !== hint) ui.main.empty();
            ui.view = hint;
        }
        if (this.mSQHandle === null) return;
        SQ.call(this.mSQHandle, "onPaleLedgerData", null, function (d) {
            if (ui.seq !== seq || !d) return;
            drawResources(ui, d.resources);
            ui.root.toggleClass("is-plain", !!d.banner).find(".pf-crest").attr("src", Path.GFX + (d.banner || "ui/banners/banner_90.png"));
            if (view) view.call(self, ui, d);
        });
    };

    // 花了钱或材料以后只刷新顶上的铁条
    P.refreshPaleResources = function () {
        var ui = this.mPaleFrame;
        if (this.mSQHandle !== null) SQ.call(this.mSQHandle, "onPaleLedgerData", null, function (d) { if (d) drawResources(ui, d.resources); });
    };

    P.bindPaleLedgerBack = function (ui) {
        var self = this, last = ui.buttons[ui.buttons.length - 1];
        ui.back.off("click").text(last ? plain(last.text) : "").on("click", function () { if (last) self.pressPaleLedger(last.id); });
        if (this.mPaleCampEscHandler) window.removeEventListener("keydown", this.mPaleCampEscHandler, false);
        this.mPaleCampEscHandler = function (ev) {
            var code = ev.keyCode || ev.which;
            if (self.mPaleCampClosing || self.mPalePromoState || !self.mIsVisible || !self.mContainer || !self.mContainer.hasClass("pale-ledger-mode")) return;
            if (code === 27 && last) self.pressPaleLedger(last.id);
            else if (code >= 37 && code <= 40 && ui.onArrow) ui.onArrow(code);
            else if (code === 13 && ui.onEnter) ui.onEnter();
            else return;
            ev.preventDefault();
            ev.stopPropagation();
        };
        window.addEventListener("keydown", this.mPaleCampEscHandler, false);
        ui.onArrow = ui.onEnter = null;
    };

    P.pressPaleLedger = function (_id) {
        if (this.mPaleCampClosing) return;
        this.notifyBackendButtonPressed(_id);
    };

    P.goPaleLedger = function (_page, _unit, _arg) {
        if (!this.mPaleCampClosing && this.mSQHandle !== null) SQ.call(this.mSQHandle, "onPaleLedgerGo", [_page, _unit || 0, _arg || ""]);
    };

    function findButton(ui, re) {
        for (var i = 0; i < ui.buttons.length; ++i) if (re.test(plain(ui.buttons[i].text))) return ui.buttons[i];
        return null;
    }

    var destroy = P.destroyDIV;
    P.destroyDIV = function () {
        this.mPaleFrame = null;
        return destroy.apply(this, arguments);
    };
    var exit = P.exitPaleCampMode;
    P.exitPaleCampMode = function () {
        if (this.mContainer) {
            this.mContainer.removeClass("pale-ledger-mode");
            this.mContainer.children(".l-dialog-container").css("-webkit-transform", "");
        }
        if (this.mPaleFrame) {
            ++this.mPaleFrame.seq;
            this.mPaleFrame.tip.removeClass("is-on");
        }
        return exit.apply(this, arguments);
    };

    // ---------------- 普通办理页：给每个选项配图标 ----------------

    var ICONS = [
        [/工具|尸车/, "ui/icons/asset_supplies.png"], [/弹药/, "ui/icons/asset_ammo.png"], [/医药/, "ui/icons/asset_medicine.png"], [/骨髓膏/, "skills/pale_marrow_paste.png"], [/急修|祛伤|修复/, "skills/pale_rot_regen.png"], [/拆解|拆骨/, "skills/pale_bone_break.png"], [/宰杀/, "skills/pale_flesh_frenzy.png"],
        [/鞍甲|马衣|马铠|马甲|兽甲|猪铠|驼铠|鞍衣|重铠|甲壳|翼鞍|飞翼鞍|皮套鞍|翼甲|翼铠|狮鹫铠|龙铠|蝠鞍|轻鳞甲/, "ui/items/mounts/armor/pale_marmor_mail_barding.png"], [/坐骑|战马|驽马|骆驼|战驼|缚骨|造骑|飞马|狮鹫|巨鹰|腐鹫|巨蝠|双足飞龙|飞龙|冥渊骨龙|骨龙|鸦群|渡鸦|石像鬼/, "skills/pale_mounted_status.png"], [/收殓/, "skills/pale_mount_devour.png"],
        [/镣铐/, "skills/pale_shackle.png"], [/锁链|锁魂/, "ui/items/pale/chain_item.png"], [/统领|光环/, "skills/pale_jade_leader_status.png"], [/破限|突破/, "skills/pale_breakthrough_status.png"], [/铭|魂玉/, "ui/items/pale/jade.png"],
        [/锻台|铭文/, "skills/pale_inscription_status.png"], [/兵营|军营/, "skills/pale_sb_eternal_legion.png"], [/校场|操练/, "skills/pale_unyielding.png"], [/淬玉|术法/, "skills/pale_jade_miasma_status.png"], [/宝石/, "skills/pale_mark_soul_elite.png"], [/永久伤/, "skills/pale_living_bond_status.png"],
        [/魂炉|锻|铸/, "skills/pale_soulfire_lock.png"], [/盐/, "skills/pale_rite_fumigate.png"], [/厚骨|拼装/, "skills/pale_rite_armor.png"], [/死气/, "skills/pale_rite_infuse.png"], [/恶臭/, "skills/pale_rite_poison.png"], [/残忆/, "skills/pale_rite_imprint.png"], [/韧筋|替换/, "skills/pale_rite_tendon.png"],
        [/古堡|中庭|军营|巡逻|驻军/, "skills/pale_amb_castle.png"], [/石椁|石棺|棺/, "skills/pale_barrow_dread_status.png"], [/献祭/, "skills/pale_sb_blood_feast.png"], [/弓|弩|箭/, "ui/backgrounds/pale_skeleton_archer.png"], [/幽魂|女妖|幽影|哀灵|幽灵/, "ui/perk_groups/pale_undead_ghost.png"],
        [/骷髅|骨|墓/, "ui/perk_groups/pale_undead_skeleton.png"], [/行尸|尸/, "ui/perk_groups/pale_undead_zombie.png"], [/魂/, "skills/pale_mark_bound.png"]
    ];

    P.dressPaleCampPage = function () {
        var ui = this.mPaleCampUI;
        if (!ui || this.mContainer.hasClass("pale-hub-mode") || this.mContainer.hasClass("pale-mounts-mode")) return;
        var inner = ui.renderPage;
        function dress() {
            var any = false;
            ui.slotsBox.children(".pale-camp-btn").each(function () {
                var el = $(this), label = el.text(), icon = el.attr("data-icon") || "skills/pale_dead_command.png";
                any = true;
                for (var i = el.attr("data-icon") ? ICONS.length : 0; i < ICONS.length; ++i) if (ICONS[i][0].test(label)) { icon = ICONS[i][1]; break; }
                el.html(pic(icon, "pl-bicon") + "<span>" + esc(label) + "</span>");
                var text = el.children("span")[0];
                el.toggleClass("is-long", text.scrollWidth > text.clientWidth + 1);
            });
            ui.shell.toggleClass("is-empty", !any && !ui.backendPaged);
        }
        ui.renderPage = function (i) { inner(i); dress(); };
        dress();
    };

    // ---------------- 营地首页 ----------------

    VIEWS.HOME = function (ui, d) {
        var self = this, home = d.home, i, k, html = "", acts = [], tabs = [];
        if (!home) return;
        function act(x) { acts.push(x); return ' data-act="' + (acts.length - 1) + '"'; }
        var h = home.hero, souls = "";
        for (i = 0; i < Math.min(4, h.souls.length); ++i) souls += '<img src="' + Path.GFX + h.souls[i].icon + '" data-tip="' + esc(h.souls[i].name) + '"/>';
        for (i = 0; i < Math.min(4 - Math.min(4, h.souls.length), h.slots); ++i) souls += '<i data-tip="还能再吞一条魂"></i>';
        html += '<div class="pl-left' + (home.start ? "" : " is-home") + '"><div class="pl-pic">' + pic("ui/events/pale/camp.jpg") + "<p>" + esc(home.story) + "</p></div>" +
            '<div class="pl-box pl-hero"><div class="pl-h">' + esc(h.title) + "<small>" + esc(h.note) + "</small></div>" + pic(h.icon, "pl-face") +
            "<b>" + esc(h.name) + "</b><s>" + esc(h.sub) + '</s><div class="pl-souls">' + souls + '</div><div class="pl-bar"><u style="width:' + h.pct + '%"></u></div></div>' +
            '<div class="pl-box pl-tasks"><div class="pl-h">今夜要务<small>' + (home.todo > 0 ? home.todo + " 件待办" : "没有急事") + '</small></div><div class="pl-scroll">';
        for (i = 0; i < home.tasks.length; ++i) {
            var t = home.tasks[i], can = t.go !== "" || t.opt >= 0;
            html += '<div class="pl-todo' + (t.count ? " is-hot" : "") + '">' + pic(t.icon) + "<b>" + esc(t.title) + "</b><span>" + esc(t.sub) + "</span>" +
                (can ? '<div class="pl-go"' + act(t) + ">" + esc(t.button) + "</div>" : "") + "</div>";
        }
        if (home.tasks.length === 0) html += '<div class="pl-none">营地里一切安静，亡灵们站在各自的位置上。</div>';
        html += '</div></div></div><div class="pl-right">';
        function entry(it) {
            var off = it.off !== "";
            return '<div class="pl-item' + (off ? " is-off" : "") + '"' + act(it) + ">" + pic(it.icon) + "<b>" + esc(it.name) + "</b><span>" + esc(off ? it.off : it.sub) + "</span>" +
                (off ? "" : it.badge > 0 ? '<div class="pl-n">' + it.badge + "</div>" : it.cost ? '<div class="pl-cost' + (it.short ? " is-short" : "") + '">' + esc(it.cost) + pic(it.costIcon) + "</div>" : "") + "</div>";
        }
        var start = home.start, r;
        if (start) {
            html += '<div class="pl-box pl-routes"><div class="pl-h">先选一条路线<small>立誓后不能更改</small></div>';
            for (i = 0; i < start.routes.length; ++i) {
                r = start.routes[i];
                html += '<div class="pl-item pl-card is-' + i + '"' + act(r) + "><i>" + pic(r.art) + "</i><b>" + esc(r.name) + "</b><p>" + esc(r.lines[0]) + "<br/>" + esc(r.lines[1]) + "</p></div>";
            }
            html += '<div class="pl-act is-main"' + act(start.routes[0]) + '>对比两条路线</div></div><div class="pl-box pl-now"><div class="pl-h">现在能办</div><div class="pl-scroll">';
            for (i = 0; i < start.now.length; ++i) html += entry(start.now[i]);
            html += '</div></div><div class="pl-box pl-later"><div class="pl-h">以后开放<small>' + start.locked + " 项</small></div>";
            for (i = 0; i < start.later.length; ++i) html += "<p><i>" + esc(start.later[i].when) + "</i>" + esc(start.later[i].what) + "</p>";
            html += "</div>";
        } else {
            // 立誓后分两页，每页左右各一组；页签上的数字是该页条目角标之和
            var cols = "";
            for (i = 0; i < home.groups.length; i += 2) {
                var count = 0, names = [];
                for (r = i; r < i + 2 && r < home.groups.length; ++r) {
                    var g = home.groups[r];
                    names.push(g.name);
                    cols += '<div class="pl-group is-' + (r - i) + (g.items.length > 7 ? " is-many" : "") + '" data-p="' + i / 2 + '"><div class="pl-h">' + esc(spaced(g.name)) + "<small>" + esc(g.note) + "</small></div>";
                    for (k = 0; k < g.items.length; ++k) {
                        cols += entry(g.items[k]);
                        if (g.items[k].off === "") count += g.items[k].badge;
                    }
                    cols += "</div>";
                }
                tabs.push(esc(names.join("与")) + (count ? "<em>" + count + "</em>" : ""));
            }
            html += '<div class="pl-pages"></div>' + cols;
        }
        ui.main.html(html + "</div>");
        if (d.fhVisible) {
            $('<div class="fh-from-book">战区军情</div>').appendTo(ui.main.find(".pl-pic")).on("click", function () {
                if (!self.mPaleCampClosing && self.mSQHandle !== null) SQ.call(self.mSQHandle, "onFactionFromBook", null);
            });
        }

        function run(a) {
            if (!a || a.off) return;
            if (a.go) self.goPaleLedger(a.go, a.unit, a.arg);
            else if (a.opt >= 0) self.pressPaleLedger(a.opt);
        }
        function say(a) { ui.hint.html("<b>" + esc(a.name) + "</b>" + esc(a.desc) + (a.off ? '<em>现在不能办：' + esc(a.off) + "。</em>" : "")); }
        var all = ui.main.find(".pl-item"), items = all, at = -1;
        function flip(n) {
            // 页签整条重建：只换样式类时，引擎有时不重算样式，会一直亮着旧页签
            var strip = "";
            for (var t = 0; t < tabs.length; ++t) strip += '<div class="pl-page' + (t === n ? " is-on" : "") + '" data-p="' + t + '">' + tabs[t] + "</div>";
            ui.homePage = n;
            ui.main.find(".pl-pages").html(strip);
            ui.main.find(".pl-group[data-p]").each(function () { $(this).toggle(+$(this).attr("data-p") === n); });
            items = ui.main.find('.pl-group[data-p="' + n + '"] .pl-item');
            mark(all, $());
            at = -1;
        }
        function focus(n) {
            at = n;
            mark(items, items.eq(n));
            say(acts[+items.eq(n).attr("data-act")]);
        }
        all.on("mouseenter", function () { if (items.index(this) !== at) focus(items.index(this)); });
        ui.main.find(".pl-pages").on("click", ".pl-page", function () { flip(+$(this).attr("data-p")); });
        if (!start) flip(ui.homePage || 0);
        ui.main.find("[data-act]").on("click", function () { run(acts[+$(this).attr("data-act")]); });
        ui.hint.html("把鼠标移到条目或资源上看说明" + (start ? "" : "，灰色条目会写明原因") + "。<br/>按 B 打开或离开营地，" + (start ? "方向键选择" : "左右方向键翻页，上下选择") + "，回车进入，Esc 离开。");
        ui.onArrow = function (code) {
            if (!start && (code === 37 || code === 39)) return flip(ui.homePage ? 0 : 1);
            if (at < 0) return focus(0);
            // 立誓前是两列：上下跨一行，左右换一格
            if (start) return focus(Math.max(0, Math.min(items.length - 1, at + (code === 38 ? -2 : code === 40 ? 2 : code === 37 ? -1 : 1))));
            focus((at + (code === 40 ? 1 : items.length - 1)) % items.length);
        };
        ui.onEnter = function () { if (at >= 0) run(acts[+items.eq(at).attr("data-act")]); };
    };

    // ---------------- 两条路线 ----------------

    VIEWS.ROUTES = function (ui, d) {
        var list = d.routes || [], html = "", i, k;
        for (i = 0; i < list.length; ++i) {
            html += '<div class="pl-box pl-route is-' + i + '"><div class="pl-pic">' + pic(list[i].art) + "<div><b>" + esc(list[i].name) + "</b>" + esc(list[i].sub) + "</div></div>";
            for (k = 0; k < list[i].rows.length; ++k) html += '<div class="pl-line is-' + (list[i].rows[k][2] || "plain") + '"><i>' + esc(list[i].rows[k][0]) + "</i>" + esc(list[i].rows[k][1]) + "</div>";
            html += "</div>";
        }
        ui.main.html(html);
        ui.hint.html("<b>怎么立誓</b>在人物界面给导师学会任一路线特技，就会立誓，之后不能更改。<br/>「亡灵法术精通」两条路线都能学，学它不会立誓。");
    };

    // ---------------- 亡灵名册 ----------------

    var FAMILY = [["", "全部"], ["ready", "可升阶"], ["skeleton", "骷髅"], ["archer", "弓手"], ["zombie", "行尸"], ["ghost", "幽魂"], ["soulbound", "锁魂者"]];
    var RANK = ["", "初阶", "中阶", "高阶"];

    function face(u, cls) {
        return '<div class="' + cls + '">' + (u.portrait ? '<img src="' + Path.PROCEDURAL + u.portrait + '"/>' : '<img class="is-art" src="' + Path.GFX + u.icon + '"/>') + "</div>";
    }
    function kind(u) { return esc(u.kind) + (u.tier > 0 ? " · " + RANK[u.tier] : ""); }
    function change(now, r) {
        var mid = (r[0] + r[1]) / 2;
        return '<em class="' + (mid > now + 0.5 ? "is-up" : mid < now - 0.5 ? "is-down" : "") + '">→ ' + range(r) + "</em>";
    }

    VIEWS.ROSTER = function (ui, d) {
        var self = this, r = d.roster, filter = ui.rosterFilter || "", shown = [], pick = 0, choice = "", i;
        if (!r) return;
        if (r.view) filter = r.view;
        if (r.view === "ready") ui.rosterPage = "way";
        function match(u, f) { return f === "" || (f === "ready" ? u.status === "ready" || u.status === "short" : u.family === f); }
        function count(f) { var n = 0; for (var k = 0; k < r.units.length; ++k) if (match(r.units[k], f)) ++n; return n; }
        if (!count(filter)) filter = "";
        ui.main.html('<div class="pl-rl"><div class="pl-tabs"></div><div class="pl-scroll pl-units"></div></div><div class="pl-box pl-rd"></div>');
        var tabs = ui.main.find(".pl-tabs"), list = ui.main.find(".pl-units"), card = ui.main.find(".pl-rd");

        function unit() { for (var k = 0; k < r.units.length; ++k) if (r.units[k].id === pick) return r.units[k]; return null; }

        function drawTabs() {
            var html = "", hurt = 0;
            for (i = 0; i < FAMILY.length; ++i) {
                var n = count(FAMILY[i][0]);
                if (n > 0 || i === 0) html += '<div class="pl-tab' + (FAMILY[i][0] === filter ? " is-on" : "") + '" data-f="' + FAMILY[i][0] + '">' + FAMILY[i][1] + " " + n + "</div>";
            }
            for (i = 0; i < r.units.length; ++i) if (r.units[i].hp < r.units[i].hpMax) ++hurt;
            tabs.html(html + (hurt ? "<em>受伤 " + hurt + " 名</em>" : ""));
            tabs.find(".pl-tab").on("click", function () { filter = ui.rosterFilter = $(this).attr("data-f"); drawAll(); });
        }

        function drawList() {
            var html = "";
            shown = [];
            for (i = 0; i < r.units.length; ++i) {
                var u = r.units[i], rites = "", k;
                if (!match(u, filter)) continue;
                shown.push(u);
                for (k = 0; k < u.rites.length; ++k) rites += '<img src="' + Path.GFX + u.rites[k].icon + '" data-tip="' + esc(u.rites[k].name) + " 剩 " + u.rites[k].left + ' 场"/>';
                var goal = u.status === "level", pct = goal ? Math.round(((u.level - 1) + u.xp / 100) / (r.need - 1) * 100) : u.status === "ready" || u.status === "short" ? 100 : u.xp;
                html += '<div class="pl-unit" data-id="' + u.id + '">' + face(u, "pl-uface") + "<b>" + esc(u.name) + (u.fielded ? '<i>出战</i>' : "") + "</b><s>" + kind(u) + "</s>" +
                    '<div class="pl-bar is-xp' + (goal || u.status === "none" || u.status === "max" ? "" : " is-full") + '"><u style="width:' + pct + '%"></u></div><div class="pl-lv">' + u.level + " 级" + (goal ? " → " + r.need + " 级" : "") + "</div>" +
                    '<div class="pl-uhp' + (u.hp < u.hpMax ? " is-hurt" : "") + '">生命值<br/><b>' + u.hp + " / " + u.hpMax + "</b></div>" +
                    '<div class="pl-ur">秘仪<br/>' + (rites || "<b>无</b>") + "</div>" +
                    '<div class="pl-um">坐骑<br/>' + (u.mount ? '<img src="' + Path.GFX + u.mount.icon + '" data-tip="' + esc(u.mount.name) + '"/>' : "<b>步战</b>") + "</div>" +
                    '<div class="pl-st is-' + u.status + '">' + esc(u.note) + "</div></div>";
            }
            list.html(html || '<div class="pl-none">这一类里还没有亡灵。</div>');
            list.find(".pl-unit").on("click", function () { select(+$(this).attr("data-id")); });
        }

        function select(id) {
            pick = id;
            var rows = list.find(".pl-unit");
            mark(rows, rows.filter('[data-id="' + id + '"]'));
            var u = unit();
            choice = u && u.choices.length ? u.choices[0].key : "";
            drawCard();
        }

        // 详情卡分页：每页只放一类内容，要加内容就在这里多推一页
        function pagesOf(u) {
            var out = [{ key: "stats", name: "基础属性", note: "不含装备加成", html: attrHtml }], group = [], room = 0, cut = [], k;
            for (k = 0; k < u.traits.length; ++k) {
                var size = 3.4 + Math.ceil(u.traits[k].desc.length / 24) * 2.2;
                if (group.length && room + size > 34) { cut.push(group); group = []; room = 0; }
                group.push(u.traits[k]);
                room += size;
            }
            if (group.length || !cut.length) cut.push(group);
            for (k = 0; k < cut.length; ++k) out.push(traitPage(cut[k], k));
            if (u.choices.length) out.push({ key: "way", name: RANK[u.tier + 1] + "去向", note: u.status === "ready" ? "材料齐全，选一条路" : u.lacks.length ? "还缺" + u.lacks.join("、") : u.note, html: wayHtml });
            return out;
        }
        function attrHtml(u) {
            for (var k = 0, html = '<div class="pl-attr">'; k < u.stats.length; ++k) html += "<div>" + pic("ui/icons/" + r.icons[k] + ".png") + "<span>" + r.labels[k] + "</span><b>" + u.stats[k] + "</b></div>";
            return html + "</div>";
        }
        function traitPage(list, at) {
            return { key: "trait" + at, name: "特质", note: "", html: function () {
                for (var k = 0, html = ""; k < list.length; ++k) html += '<div class="pl-trait' + (list[k].bad ? " is-bad" : "") + '">' + pic(list[k].icon) + "<b>" + esc(list[k].name) + "</b><p>" + esc(list[k].desc) + "</p></div>";
                return html || '<div class="pl-none">这名亡灵没有特质。</div>';
            } };
        }
        function chosen(u) { for (var k = 0; k < u.choices.length; ++k) if (u.choices[k].key === choice) return u.choices[k]; return u.choices[0]; }
        function compareHtml(u) {
            var to = chosen(u), html = '<div class="pl-stats">', k;
            for (k = 0; k < u.stats.length; ++k) html += "<div>" + r.labels[k] + "<b>" + u.stats[k] + "</b>" + change(u.stats[k], to.stats[k]) + "</div>";
            return html + '</div><div class="pl-gain"><b>' + esc(to.skills.length ? to.skills[0].name : to.name) + "</b><p>" + esc(to.skills.length ? to.skills[0].desc : to.desc) + "</p></div>";
        }
        function wayHtml(u) {
            for (var k = 0, html = '<div class="pl-ways">'; k < u.choices.length; ++k) html += '<div class="pl-way is-' + u.choices.length + (u.choices[k].key === choice ? " is-on" : "") + '" data-c="' + u.choices[k].key + '">' + pic(u.choices[k].icon) + "<b>" + esc(u.choices[k].name) + "</b></div>";
            return html + '</div><div class="pl-compare">' + compareHtml(u) + "</div>";
        }
        // 玩家没翻过页时，能升阶的先看去向，其余先看属性
        function pageAt(u, pages) {
            var want = ui.rosterPage || (u.choices.length && u.status !== "level" ? "way" : "stats"), k;
            for (k = 0; k < pages.length; ++k) if (pages[k].key === want) return k;
            return want.indexOf("trait") === 0 ? 1 : 0;
        }
        function flip(step) {
            var u = unit();
            if (!u) return;
            var pages = pagesOf(u), at = (pageAt(u, pages) + step + pages.length) % pages.length;
            ui.rosterPage = pages[at].key;
            drawCard();
        }

        function drawCard() {
            var u = unit(), html, k;
            if (!u) { card.html('<div class="pl-none">左边选一名亡灵。</div>'); return; }
            var pages = pagesOf(u), at = pageAt(u, pages), page = pages[at];
            html = '<div class="pl-big">' + face(u, "pl-bface") + "<b>" + esc(u.name) + "</b><p>" + kind(u) + "<br/>" + u.level + " 级</p></div>" +
                '<div class="pl-pager"><i class="is-back"></i><b>' + esc(page.name) + "</b><s>" + (at + 1) + " / " + pages.length + "</s><i></i></div>" +
                '<div class="pl-sheet">' + (page.note ? "<small>" + esc(page.note) + "</small>" : "") + page.html(u) + "</div>";
            var acts = [];
            if (u.choices.length) acts.push(["升阶对比", u.status !== "level", "差 " + (r.need - u.level) + " 级", function () { self.goPaleLedger("tier_branch", u.id); }, true]);
            else if (r.refine && u.level >= r.need) acts.push(["炼化换玉", true, "", function () { self.goPaleLedger("refine", u.id); }, true]);
            acts.push(["整备坐骑", true, "", function () { self.goPaleLedger("x_mounts_prep", u.id); }]);
            acts.push(["肢体替换", u.bad.length > 0 && r.reserve >= r.limbCost, u.bad.length ? "防腐尸骸不足 " + r.limbCost + " 点" : "没有负面特质", function () { self.goPaleLedger("limb_pick", u.id); }]);
            acts.push(["优质拼装", u.canGraft && r.reserve >= r.graftCost, u.canGraft ? "防腐尸骸不足 " + r.graftCost + " 点" : "拼装次数已用完", function () { self.goPaleLedger("x_graft", u.id); }]);
            html += '<div class="pl-acts">';
            for (k = 0; k < acts.length; ++k) html += '<div class="pl-act is-' + acts.length + (acts[k][4] ? " is-main" : "") + (acts[k][1] ? "" : " is-off") + '" data-a="' + k + '"' + (acts[k][1] ? "" : ' data-tip="' + esc(acts[k][2]) + '"') + ">" + acts[k][0] + "</div>";
            card.html(html + "</div>");
            card.find(".pl-pager i").on("click", function () { flip($(this).hasClass("is-back") ? -1 : 1); });
            card.find(".pl-way").on("mouseenter", function () {
                var key = $(this).attr("data-c");
                if (key === choice) return;
                choice = key;
                mark(card.find(".pl-way"), $(this));
                card.find(".pl-compare").html(compareHtml(u));
            }).on("click", function () { if (u.status !== "level") self.goPaleLedger("tier_confirm", u.id, $(this).attr("data-c")); });
            card.find(".pl-act").on("click", function () { var a = acts[+$(this).attr("data-a")]; if (a[1]) a[3](); });
        }

        function drawAll() {
            drawTabs();
            drawList();
            var keep = 0;
            for (i = 0; i < shown.length; ++i) if (shown[i].id === (pick || r.pick)) keep = i;
            if (shown.length) select(shown[keep].id); else { pick = 0; drawCard(); }
            var el = list.find(".pl-unit.is-on");
            if (el.length && keep > 4) list.scrollTop(el[0].offsetTop - list.height() / 2);
        }
        ui.rosterFilter = filter;
        drawAll();
        ui.hint.html("<b>亡灵名册</b>左边选亡灵，右边翻页看属性、特质" + (r.champion ? "与升阶去向" : "") + "。<br/>↑ ↓ 换亡灵，← → 翻页，Esc 返回。");
        ui.onArrow = function (code) {
            if (code === 37 || code === 39) { flip(code === 39 ? 1 : -1); return; }
            var n = 0;
            for (var k = 0; k < shown.length; ++k) if (shown[k].id === pick) n = k;
            n = Math.max(0, Math.min(shown.length - 1, n + (code === 40 ? 1 : -1)));
            if (!shown.length) return;
            select(shown[n].id);
            var el = list.find(".pl-unit.is-on")[0], top = el.offsetTop, view = list.scrollTop();
            if (top < view) list.scrollTop(top); else if (top + el.offsetHeight > view + list.height()) list.scrollTop(top + el.offsetHeight - list.height());
        };
    };

    // ---------------- 登记地点 ----------------

    // The server rechecks every selection against the live inventory and available roster space.
    VIEWS.ACQUISITION = function (ui, d) {
        var self = this, board = d.board, key = "human", busy = false, armed = "", message = "", seq = ui.seq;
        var tabs = [["human","俘虏"], ["beast","活兽"], ["bound","亡灵伙伴"], ["saddle","已上鞍"]];
        if (!board) return;
        ui.main.html('<div class="pl-left"><div class="pl-pic">' + pic("ui/events/pale/pale_intake.jpg") +
            '</div><div class="pl-box pl-rule pl-intake-note"></div></div><div class="pl-right"><div class="pl-tabs"></div><div class="pl-scroll pl-sites pl-intake"></div></div>');
        var panel=ui.main.find(".pl-intake-note"), rail=ui.main.find(".pl-tabs"), list=ui.main.find(".pl-intake");
        function count(k) {
            var n = 0;
            for (var i=0; i<board.rows.length; ++i) if (board.rows[i].kind===k) ++n;
            return n;
        }
        function act(row, method, title) {
            var reason=row[method], mark=method+":"+row.id;
            return '<div class="pl-go is-'+method+(reason?' is-off':armed===mark?' is-confirm':'')+'" data-tip="'+esc(reason ||
                (method==="recruit"?"招募为活人，保留原本背景":"转化为常驻行尸") + "，初始 " + (method==="recruit"?row.human:row.undead) + " 级")+
                '" data-method="'+method+'">'+(armed===mark?"确认"+title:title)+'</div>';
        }
        function draw() {
            var r=board.report, html="", i;
            for (i=0;i<tabs.length;++i)
                html+='<div class="pl-tab'+(tabs[i][0]===key?' is-on':'')+'" data-f="'+tabs[i][0]+'">'+tabs[i][1]+" "+count(tabs[i][0])+"</div>";
            rail.html(html).find(".pl-tab").on("click",function(){
                if (busy) return;
                key=$(this).attr("data-f"); armed=""; message=""; list.scrollTop(0); draw();
            });
            var brief = r.Day>0 ? "第 "+r.Day+" 天 · 俘虏入库 "+r.Stored+" 人，直接入队 "+r.Joined+" 人。<br/>驯服 "+r.Tamed+" 只，封棺 "+r.Bound+" 具，交付任务 "+r.Handed+" 只。" : "尚无胜仗记录。";
            if (r.Claimed) brief+="<br/>已使用遗骸 "+r.Claimed+" 具，未重复登记俘虏。";
            if (r.Lost) brief+="<br/>另有 "+r.Lost+" 人未能收容。";
            var rule = key==="human" ? (board.suspended?"已向贵族许诺收手，目前暂停捕俘。":"普通击杀 "+board.regular+"%，网中击杀 "+board.net+"%，每战至多 "+board.max+" 人。")+
                "<br/>使用遗骸后不再获得同一人的俘虏。净世圣廷俘虏不能招募为活人。" :
                "只有活人能驯兽。目标剩四分之一生命值时，导师的成功率为 "+esc(board.chance)+"，定身后为 "+esc(board.rooted)+"。<br/>"+
                (board.grand?"导师已掌握亡灵法术大师，可以使用「驱役亡灵」。":"掌握亡灵法术大师后可用「驱役亡灵」收服敌方亡灵。")+"上鞍的伙伴仍占同类名额。";
            panel.html('<div class="pl-h">上次胜仗<small>仓库余 '+board.slots+' 格</small></div><p>'+brief+'</p><div class="pl-h">'+
                (key==="human"?"俘虏去向":"驯兽与驱役")+'</div><p>'+rule+'</p><div class="pl-go">坐骑整备</div>');
            panel.find(".pl-go").on("click",function(){ if(!busy) self.goPaleLedger("x_mounts_prep"); });
            html="";
            for (i=0;i<board.rows.length;++i) {
                var row=board.rows[i];
                if(row.kind!==key) continue;
                html+='<div class="pl-site" data-i="'+i+'">'+pic(row.icon)+'<b data-tip="'+esc(row.name)+'">'+esc(row.name)+'</b><span>'+esc(row.note)+'</span><i>'+esc(row.info)+'</i>'+
                    (key==="human"? act(row,"recruit","招募")+act(row,"convert","转化") :
                        '<em>同类 '+row.count+" / "+row.cap+'</em><div class="pl-go" data-method="mounts">整备</div>')+'</div>';
            }
            var y=list.scrollTop();
            list.html(html||'<div class="pl-none">这一栏尚未登记任何个体。</div>').scrollTop(y);
            list.find(".pl-go").on("click",function(){
                if (busy || $(this).hasClass("is-off")) return;
                var i=+$(this).parent().attr("data-i"), row=board.rows[i], method=$(this).attr("data-method");
                if (method==="mounts") return self.goPaleLedger("x_mounts_prep");
                if (!row || row.kind!=="human" || row[method]) return;
                var mark=method+":"+row.id;
                if (armed!==mark) {
                    armed=mark;
                    message="将"+row.name+(method==="recruit"?"招募为活人兄弟":"转化为常驻行尸")+"。本次安置不可撤销，再点一次确认。";
                    draw(); return;
                }
                busy=true;
                SQ.call(self.mSQHandle,"onPaleAcquisition",[row.id,method],function(res){
                    if (seq!==ui.seq) return;
                    busy=false; armed="";
                    message=res && res.msg || "未完成，请重新打开名册。";
                    if(res && res.board) board=res.board;
                    if(res && res.resources) drawResources(ui,res.resources);
                    draw();
                });
            });
            ui.hint.text(message || (key==="human"?"仓库右键招募、双击转化，均需确认。":"饰品栏、背包、仓库和已上鞍的伙伴均占名额。"));
        }
        draw();
    };

    VIEWS.SITES = function (ui, d) {
        var self = this, all = d.sites || [], tabs = [["open", "还能征召"], ["wait", "还没清剿"], ["done", "已经征召"], ["", "全部"]], filter = "open";
        function match(s, f) { return f === "" || f === (s.taken ? "done" : s.cleared ? "open" : "wait"); }
        ui.main.html('<div class="pl-left"><div class="pl-pic">' + pic("ui/events/pale/ranger_lead.jpg") + '</div><div class="pl-box pl-rule"><div class="pl-h">怎么用</div><p>' + esc(ui.text) + '</p></div></div><div class="pl-right"><div class="pl-tabs"></div><div class="pl-scroll pl-sites"></div></div>');
        function draw() {
            var html = "", i, n;
            for (i = 0; i < tabs.length; ++i) {
                n = 0;
                for (var k = 0; k < all.length; ++k) if (match(all[k], tabs[i][0])) ++n;
                html += '<div class="pl-tab' + (tabs[i][0] === filter ? " is-on" : "") + '" data-f="' + tabs[i][0] + '">' + tabs[i][1] + " " + n + "</div>";
            }
            ui.main.find(".pl-tabs").html(html).find(".pl-tab").on("click", function () { filter = $(this).attr("data-f"); draw(); });
            html = "";
            for (i = 0; i < all.length; ++i) {
                var s = all[i];
                if (!match(s, filter)) continue;
                html += '<div class="pl-site' + (s.taken ? " is-off" : "") + '">' + pic(s.kind === 1 ? "skills/pale_barrow_dread_status.png" : "skills/pale_grave_pact_status.png") + "<b>" + esc(s.name) + "</b><span>" +
                    (s.kind === 1 ? "古代遗址" : "战场") + "</span><i>" + (s.near ? "就在脚下" : esc(s.dir) + " " + s.dist + " 格") + '</i><em class="' + (s.open ? "is-open" : "") + '">' +
                    (s.taken ? "已征召过" : s.cleared ? (s.near ? "现在就能征召" : "可征召 1 次") : "还没有清剿") + '</em><div class="pl-go" data-i="' + i + '">看地图</div></div>';
            }
            ui.main.find(".pl-sites").html(html || '<div class="pl-none">这里还没有登记过的地点。</div>').scrollTop(0)
                .find(".pl-go").on("click", function () { var s = all[+$(this).attr("data-i")]; self.goPaleLedger("map", s.x, String(s.y)); });
        }
        draw();
        ui.hint.html("<b>登记地点</b>点「看地图」会离开营地，把大地图镜头移到那里，并用魂火圈出位置。<br/>Esc 返回营地。");
    };

    // ---------------- 升阶对比 ----------------

    VIEWS.BRANCH = function (ui, d) {
        var self = this, b = d.branch, i, k, html, ok = false, mixed = false, ways = [];
        if (!b) return;
        var u = b.unit;
        for (i = 0; i < u.choices.length; ++i) if (!b.chosen || u.choices[i].key === b.chosen) ways.push(u.choices[i]);
        function payHtml(list) {
            var h = "";
            for (var p = 0; p < (list || []).length; ++p) {
                var c = list[p], enough = c.have >= c.need;
                h += '<div class="pl-pay' + (enough ? "" : " is-short") + '">' + pic(c.icon) + "<b>" + esc(c.name) + "</b><span>" + c.need + "<i> / 现有 " + c.have + "</i></span></div>";
            }
            return h;
        }
        for (i = 0; i < ways.length; ++i) {
            if (ways[i].affordable !== false) ok = true;
            if (ways[i].costText !== ways[0].costText) mixed = true;
        }
        html = '<div class="pl-box pl-bl"><div class="pl-big">' + face(u, "pl-bface") + "<b>" + esc(u.name) + "</b><p>" + kind(u) + "<br/>" + u.level + ' 级 → <i class="is-good">' + u.newLevel + ' 级</i></p></div><div class="pl-h">消耗<small class="pl-pay-tag">' + (b.chosen && ways.length ? esc(ways[0].name) : mixed ? "悬停分支核对" : "") + '</small></div><div class="pl-pays">' + payHtml(b.cost) + '</div>';
        html += '<div class="pl-h">说明</div><p class="pl-note">重置基础属性与特技，按新等级返还属性点和特技点。<br/><br/>保留：天赋星、特质、已学的常驻亡灵专属特技、装备、中阶专长。<br/><br/>镀金骨甲会清空，升阶后可再次镀金。' +
            (b.ranged ? "<br/><br/>武器不合用时配发新武器与弹药，换下的装备送入仓库。" : "") + '</p></div><div class="pl-br is-' + ways.length + '">';
        for (i = 0; i < ways.length; ++i) {
            var w = ways[i];
            // 骑兵分支的赠礼钉在按钮上方；左边已列出花费，只有各分支花费不同时才在卡上再写
            var gName = w.cavalry && w.giftMount ? " · 赠【" + w.giftMount.name + "】" : "";
            var foot = '<div class="pl-cfoot">' + (w.cavalry ? '<div class="pl-cav-badge">必得骑术' + esc(gName) + "</div>" : "") +
                (mixed && w.costText ? '<div class="pl-bcost' + (w.affordable === false ? " is-short" : "") + '">' + esc(w.costText) + "</div>" : "") + "</div>";
            html += '<div class="pl-box pl-col" data-wi="' + i + '"><div class="pl-chead">' + pic(w.icon) + "<b>" + esc(w.name) + "</b><s>" + RANK[w.tier] + "</s><p>" + esc(w.desc) + '</p></div><div class="pl-cstats">';
            for (k = 0; k < u.stats.length; ++k) html += "<div><span>" + b.labels[k] + "</span><b>" + u.stats[k] + "</b>" + change(u.stats[k], w.stats[k]) + "</div>";
            html += "</div>";
            html += '<div class="pl-skills' + (w.cavalry ? " is-cav" : "") + '">';
            for (k = 0; k < w.skills.length; ++k) html += '<div class="pl-skill"><b>' + esc(w.skills[k].name) + "</b>" + esc(w.skills[k].desc) + "</div>";
            html += "</div>" + foot;
            var button = findButton(ui, b.chosen ? /^确认升阶为/ : new RegExp("^选择" + w.name + "$"));
            var canClick = !!button && (!b.chosen || w.affordable !== false);
            html += '<div class="pl-act is-main' + (canClick ? "" : " is-off") + '" data-b="' + (canClick ? button.id : "") + '">' + (b.chosen ? (canClick ? "确认升阶为" + esc(w.name) : "材料不足") : (button ? (w.affordable === false ? "查看（材料不足）" : "选这条路") : esc(u.note || "现在不能升阶"))) + "</div></div>";
        }
        ui.main.html(html + "</div>");
        if (!b.chosen) {
            ui.main.find(".pl-col").on("mouseenter", function () {
                var w = ways[+$(this).attr("data-wi")];
                if (w && w.cost) {
                    ui.main.find(".pl-pays").html(payHtml(w.cost));
                    ui.main.find(".pl-pay-tag").text(w.name);
                }
            });
        }
        ui.main.find(".pl-col .pl-act").on("click", function () { var id = $(this).attr("data-b"); if (id !== "") self.pressPaleLedger(+id); });
        ui.hint.html(b.chosen ? "<b>确认升阶</b>点下确认就开始仪式，消耗左边的材料，不能反悔。<br/>Esc 回到分支选择。" : "<b>升阶对比</b>白字是现在的基础属性，箭头后是升阶后的区间：绿色变高，红色变低。" + (ok ? "" : "材料还不够，可以先看看。") + "<br/>Esc 返回。");
    };

    // 其他文件里的视图（pale_craft.js）登记到同一张表
    P.paleViews = VIEWS;
    P.paleTools = { esc: esc, pic: pic, plain: plain, mark: mark };

    // 镜头移到登记地点后，在屏幕中央圈出那一格
    P.markPaleSite = function (name) {
        $(".pf-mark").remove();
        var mark = $('<div class="pf-mark"><i></i><i></i><b>' + esc(name) + "</b></div>").appendTo(this.mContainer.parent());
        setTimeout(function () { mark.remove(); }, 5000);
    };

    // ---------------- 顶栏待办数字 ----------------

    var assets = WorldScreenTopbarOptionsModule.prototype.onAssetsInformation;
    WorldScreenTopbarOptionsModule.prototype.onAssetsInformation = function (source, data) {
        assets.call(this, source, data);
        if (!this.mPaleCampButton || !data || !data.current) return;
        var n = data.current.PaleCampTodo || 0, dot = this.mPaleCampButton.children(".pale-camp-todo");
        if (!dot.length) dot = $('<div class="pale-camp-todo"/>').appendTo(this.mPaleCampButton);
        dot.text(n).toggleClass("display-none", n <= 0);
    };
}());
