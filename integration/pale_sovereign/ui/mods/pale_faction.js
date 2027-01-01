// Coherent UI uses Chromium 45. All prices, permissions and destinations come from Squirrel.
(function () {
    "use strict";
    var P = WorldEventScreen.prototype, T = WorldScreenTopbarOptionsModule.prototype;
    var ORDERS = ["默认顺序", "距离最近", "即将到期"];
    // First-open tour: each step lights one column and explains it.
    var GUIDE = [
        { panel: ".fh-nav", title: "左边选类别", body: "谁要打过来，看「当前威胁」。<br/>想找目标，看「据点与设施」。<br/>走到附近能做什么，看「附近行动」。" },
        { panel: ".fh-mid", title: "中间选一条", body: "<em>橙色标题</em>是急事，先看它。<br/>点过「追踪目标」的条目标着 ◆，<br/>总是排在本页最上面。" },
        { panel: ".fh-right", title: "右边办理", body: "「地图定位」只移动镜头，不会行军。<br/>灰色按钮还缺条件，多半是离得太远，<br/>原因就写在按钮上面。" }
    ];
    var active = null, timer = 0, options = T.createDIV, assets = T.onAssetsInformation, destroy = T.destroyDIV;
    function text(v) {
        return $("<span/>").text(v === null || typeof v === "undefined" ? "" : String(v)).html().replace(/"/g, "&quot;").replace(/'/g, "&#39;");
    }
    // Coherent measures CJK fallback glyphs more narrowly than it paints them.
    // Keep number groups intact and never insert a break inside escaped HTML.
    function wrapLines(value, limit) {
        var lines = String(value || "").split("\n"), out = [];
        for (var i = 0; i < lines.length; ++i) {
            var units = lines[i].match(/[0-9]+(?:[.\/–-][0-9]+)*%?|[\uD800-\uDBFF][\uDC00-\uDFFF]|./g) || [];
            var line = "", width = 0;
            for (var j = 0; j < units.length; ++j) {
                var token = units[j], cost = token.charCodeAt(0) > 255 ? 1 : token.length * 0.62;
                if (width + cost > limit && line && !/^[，。！？、）】」]/.test(token)) {
                    out.push({ line: line, width: width });
                    line = ""; width = 0;
                    if (token === " ") continue;
                }
                line += token;
                width += cost;
            }
            out.push({ line: line, width: width });
        }
        return out;
    }
    function paragraph(value, limit) {
        return text(wrapLines(value, limit || 18).map(function (r) { return r.line; }).join("\n"));
    }
    // The old overlay sized itself to CJK fallback metrics. Allow room for the
    // actual glyphs, two wood rails and the icon, including on scaled displays.
    function toastLayout(message) {
        var rem = parseFloat($("html").css("font-size")) || 10;
        var cap = Math.min(96, Math.max(16, $(window).width() / rem - 5));
        var limit = Math.max(2, Math.floor((cap - 11) / 1.9) - 1);
        var lines = wrapLines(message, limit);
        if (lines.length > 1 && message.indexOf("，目标为") >= 0)
            lines = wrapLines(message.replace("，目标为", "，\n目标为"), limit);
        var longest = 0;
        var copy = lines.map(function (r) {
            longest = Math.max(longest, r.width);
            return r.line;
        });
        return { width: Math.min(cap, Math.max(18, 11 + longest * 1.9)), copy: copy.join("\n") };
    }
    function src(p) { return text(Path.GFX + p); }
    function icon(p) {
        return '<img class="fh-icon" src="' + src(p.indexOf("/") >= 0 ? p : "ui/fh/" + p + ".png") + '"/>';
    }
    function fieldOpen() {
        var e = document.activeElement;
        return !!(e && (/^(INPUT|TEXTAREA|SELECT)$/.test(e.tagName) || e.isContentEditable));
    }
    function fixImages(ui) {
        ui.find("img").off("error.fh").on("error.fh", function () {
            $(this).off("error.fh").attr("src", Path.GFX + "ui/fh/unknown.png");
        });
    }
    function patchRetinue() {
        if (typeof StrongholdScreenMiscModule === "undefined") return;
        var module = StrongholdScreenMiscModule.prototype;
        if (module.paleRetinueInstalled) return;
        var load = module.loadHireMercenariesData;
        module.paleRetinueInstalled = true;
        module.loadHireMercenariesData = function () {
            load.apply(this, arguments);
            var d = this.mModuleData.HireMercenaries;
            if (!d || !d.PaleHireText) return;
            this.addRequirementRow(this.mHireMercenariesRequirementsTable, d.PaleHireText, !d.PaleHireBlocked);
            if (d.PaleHireBlocked) this.mHireMercenariesConfirmButton.attr("disabled", true);
            if (d.PaleReplace && !d.PaleHireBlocked) {
                this.mHireMercenariesDescriptionText.append("<br/>签约成功后，原付费队自动归建。");
            }
        };
    }
    T.createDIV = function (parent) {
        patchRetinue();
        options.call(this, parent);
        var bar = this;
        this.mFHButton = this.mContainer.createTextButton("战区军情", function () {
            if (!active && !fieldOpen() && bar.mSQHandle !== null) SQ.call(bar.mSQHandle, "onFactionMapButton", null);
        }, "fh-toggle display-none", 1);
    };
    T.onAssetsInformation = function (source, d) {
        assets.apply(this, arguments);
        if (this.mFHButton && d && d.current) {
            this.mFHButton.toggleClass("display-none", !d.current.FHVisible);
            var todo = d.current.FHTodo || 0, dot = this.mFHButton.children(".fh-badge");
            if (!dot.length) dot = $('<div class="fh-badge"/>').appendTo(this.mFHButton);
            dot.text(todo).toggleClass("display-none", todo <= 0);
            this.mFHButton.toggleClass("fh-alone", !d.current.PaleMountsVisible && !d.current.PaleCampVisible);
            var room = window.innerWidth / (parseFloat($("html").css("zoom")) || 1);
            this.mContainer.toggleClass("pale-slim-bar", room < 1680).toggleClass("pale-tight-bar", room < 1560);
        }
    };
    T.destroyDIV = function () {
        this.mFHButton = null;
        return destroy.apply(this, arguments);
    };
    P.factionCheckFocus = function (data) {
        if (!fieldOpen() && !active && this.mSQHandle !== null) SQ.call(this.mSQHandle, "onFactionMapKey", data);
    };
    P.factionToast = function (message) {
        $(".fh-toast").remove();
        if (active) return;
        var layout = toastLayout(String(message || ""));
        var tip = $('<div class="fh-toast"/>').append(icon("intel")).append($("<span/>").text(layout.copy));
        tip.css("width", layout.width + "rem").appendTo(this.mContainer.parent());
        setTimeout(function () { tip.remove(); }, 3900);
    };
    function make(screen, data) {
        var root = $('<div class="fh-world-mode"><div class="fh-frame">' +
            '<div class="fh-head"><span class="fh-day"></span><span class="fh-title"></span><span class="fh-total"></span>' +
            '<div data-do="help" class="fh-helper">？ 操作帮助</div><div data-do="close" class="fh-close"></div></div>' +
            '<div class="fh-area"><div class="fh-nav"></div><div class="fh-mid"><div class="fh-filter"></div><div class="fh-list fh-scroll"></div></div>' +
            '<div class="fh-right"><div class="fh-details fh-scroll"></div><div class="fh-controls fh-scroll"></div></div></div>' +
            '<div class="fh-foot"><div data-do="back" class="fh-back"></div><div class="fh-line"></div>' +
            '<div data-do="refresh" class="fh-refresh">刷新</div></div></div><div class="fh-prompt"></div></div>');
        var u = { root: root, screen: screen, token: data.token, model: null, seq: 0, busy: false,
            history: {}, view: "", selected: null, list: [], narrow: false, detail: false, closeKey: false, guide: -1 };
        $(".fh-toast,.fh-world-mode").remove();
        root.appendTo(screen.mContainer.parent());
        root.on("click", "[data-do]", function (ev) {
            ev.preventDefault();
            ev.stopPropagation();
            if (u !== active || u.busy || !u.model) return;
            var el = $(this), key = el.attr("data-do"), param = el.attr("data-arg") || "";
            if (key === "guide") { setGuide(u, +param); return; }
            if (u.model.ask && key !== "yes" && key !== "cancel") return;
            if (key === "menu") { openMenu(u, param); return; }
            closeMenu(u);
            if (el.hasClass("fh-disabled")) { status(u, el.attr("data-why")); return; }
            if (key === "pick") choose(u, +param);
            else if (key === "sheet") {
                u.history[u.view].sheet = +param;
                u.history[u.view].scrollText = 0;
                drawDetails(u);
            }
            else if (key === "act") {
                var cmd = u.selected.cmds[+param];
                call(u, "act", cmd.id, [u.selected.id, cmd.epoch, cmd.rate]);
            } else if (key === "yes") {
                var a = u.model.ask;
                call(u, "yes", a.id, [a.row, a.epoch, a.rate]);
            } else if (key === "back") goBack(u);
            else if (key === "sort" || key === "group") {
                var s = u.history[u.view];
                if (key === "sort") s.order = +param;
                else s.group = +param;
                s.scroll = 0;
                s.id = "";
                s.scrollText = 0;
                renderList(u);
            } else if (key === "tab" && param === u.model.page && !u.model.level) {
                u.detail = false;
                resize(u);
            } else if (key === "help" && u.model.page === "help") goBack(u);
            else call(u, key, param);
        }).on("click", function (ev) {
            if (!$(ev.target).closest(".fh-menu").length) closeMenu(u);
        }).on("mouseenter", ".fh-disabled", function () {
            status(u, $(this).attr("data-why"));
        }).on("mouseleave", ".fh-disabled", function () {
            status(u);
        });
        return u;
    }
    function setGuide(u, n) {
        u.guide = GUIDE[n] ? n : -1;
        u.detail = u.guide === 2;
        resize(u);
    }
    // Small screens show one column at a time, so the note moves inside the lit column.
    function drawGuide(u) {
        var frame = u.root.find(".fh-frame"), step = GUIDE[u.guide];
        frame.find(".fh-guide").remove();
        if (!step) return;
        var rem = parseFloat(window.getComputedStyle(document.documentElement).fontSize) || 10;
        var area = frame.find(".fh-area")[0], el = frame.find(step.panel)[0], W = frame[0].clientWidth, H = frame[0].clientHeight;
        var x = area.offsetLeft + el.offsetLeft, y = area.offsetTop + el.offsetTop, w = el.offsetWidth, h = el.offsetHeight;
        var gap = 1.8 * rem, right = W - x - w - 2 * gap, left = x - 2 * gap, wide = 46 * rem, at, top = y + 14.6 * rem;
        if (Math.max(left, right) < 38 * rem) { at = x + (w - wide) / 2; top = y + h - 26 * rem; }
        else if (right >= left) { wide = Math.min(wide, right); at = x + w + gap; }
        else { wide = Math.min(wide, left); at = x - gap - wide; }
        function box(cls, l, t, bw, bh) { return '<div class="' + cls + '" style="left:' + l + "px;top:" + t + "px;width:" + bw + "px;height:" + bh + 'px"></div>'; }
        frame.append('<div class="fh-guide">' + box("fh-shade", 0, 0, W, y) + box("fh-shade", 0, y + h, W, H - y - h) + box("fh-shade", 0, y, x, h) +
            box("fh-shade", x + w, y, W - x - w, h) + box("fh-ring", x, y, w, h) + '<div class="fh-note" style="left:' + at + "px;top:" + top + "px;width:" + wide + 'px"><b>' + step.title +
            "</b><small>" + (u.guide + 1) + " / " + GUIDE.length + "</small><p>" + step.body + '</p><div data-do="guide" data-arg="-1" class="fh-skip">跳过</div><div data-do="guide" data-arg="' +
            (u.guide + 1) + '" class="fh-next">' + (GUIDE[u.guide + 1] ? "下一步" : "开始使用") + "</div></div></div>");
    }
    function closeMenu(u) {
        var menu = u.root.find(".fh-menu");
        u.root.find(".fh-pick").removeClass("fh-open");
        menu.remove();
        return menu.length > 0;
    }
    function openMenu(u, kind) {
        var s = u.history[u.view], el = u.root.find('.fh-pick[data-arg="' + kind + '"]'), was = el.hasClass("fh-open");
        var names = kind === "group" ? [allOf(u)].concat(s.groups) : ORDERS, at = kind === "group" ? s.group : s.order, html = "";
        closeMenu(u);
        if (was || !el.length) return;
        for (var i = 0; i < names.length; ++i) {
            if (kind === "sort" && !s.orders[i]) continue;
            html += '<div data-do="' + kind + '" data-arg="' + i + '" class="fh-option' + (i === at ? " fh-on" : "") + '">' + text(names[i]) + "</div>";
        }
        el.addClass("fh-open");
        $('<div class="fh-menu fh-scroll"/>').html(html).css({ left: el[0].offsetLeft + "px", top: el[0].offsetTop + el[0].offsetHeight + "px" })
            .appendTo(u.root.find(".fh-mid"));
    }
    function allOf(u) { return u.model.all || "全部类别"; }
    // Reserve the painted glyph width, otherwise the arrow lands on the last character.
    function picker(kind, label) {
        return '<div data-do="menu" data-arg="' + kind + '" class="fh-pick" style="width:' + Math.min(27, wrapLines(label, 99)[0].width * 1.8 + 4.6) + 'rem">' +
            text(label) + "<i></i></div>";
    }
    function status(u, custom) {
        var row = u.selected, m = u.model;
        var msg = custom || m.status || (row && row.note) || m.hint || "";
        u.root.find(".fh-line").text(msg).toggleClass("fh-alert", !!custom);
    }
    function save(u) {
        if (!u.view || !u.history[u.view]) return;
        var s = u.history[u.view];
        s.scroll = u.root.find(".fh-list").scrollTop();
        s.scrollText = u.root.find(".fh-details").scrollTop();
        s.scrollCmd = u.root.find(".fh-controls").scrollTop();
        s.detail = u.detail;
    }
    function call(u, key, val, params) {
        if (u !== active || u.busy || u.screen.mSQHandle === null) return;
        save(u);
        var data = [u.token, u.model.version, key, val || ""].concat(params || []), seq = ++u.seq;
        u.busy = true;
        u.root.addClass("fh-waiting");
        SQ.call(u.screen.mSQHandle, "onFactionMapInput", data, function (m) {
            if (u !== active || seq !== u.seq) return;
            u.busy = false;
            u.root.removeClass("fh-waiting");
            if (m && m.token === u.token && m.version >= u.model.version) render(u, m);
        });
    }
    function goBack(u) {
        if (u.model.ask) call(u, "cancel");
        else if (u.narrow && u.detail) { save(u); u.detail = false; resize(u); }
        else call(u, "back");
    }
    function keydown(ev) {
        var u = active, code = ev.keyCode || ev.which;
        if (!u || !u.model || fieldOpen()) return;
        ev.stopImmediatePropagation();
        if (code !== 27 && code !== 13) return;
        ev.preventDefault();
        if (u.busy || ev.repeat || u.closeKey) return;
        u.closeKey = true;
        if (GUIDE[u.guide]) setGuide(u, code === 27 ? -1 : u.guide + 1);
        else if (code === 27) { if (!closeMenu(u)) goBack(u); }
        else if (u.model.ask) call(u, "cancel");
    }
    function keyup() { if (active) active.closeKey = false; }
    function resize(u) {
        if (!u) return;
        closeMenu(u);
        var rem = parseFloat(window.getComputedStyle(document.documentElement).fontSize) || 10;
        var width = window.innerWidth, height = window.innerHeight, small = width < 1420 || height < 780;
        var scale = Math.min(1, (width - 32) / ((small ? 110 : 126) * rem), (height - 24) / (82.8 * rem));
        u.narrow = small;
        u.root.toggleClass("fh-narrow", small).toggleClass("fh-single", small && u.detail);
        u.root.find(".fh-frame").css({ transform: "translate(-50%, -50%) scale(" + scale + ")" });
        u.root.find(".fh-dialog").css({ transform: "translate(-50%, -50%) scale(" + scale + ")" });
        u.root.find(".fh-back").text(small && u.detail || u.model.level ? "返回" : u.model.source === "book" ? "返回营地" : "关闭");
        fitControls(u);
        drawGuide(u);
    }
    function middle(value) {
        return wrapLines(value, 24).map(function (r) { return '<u style="width:' + r.width.toFixed(2) + 'em">' + text(r.line) + "</u>"; }).join("");
    }
    function blankPage(b) {
        var html = '<div class="fh-empty"><b>' + middle(b.title) + "</b><span>" + middle(b.note) + "</span>", i;
        for (i = 0; i < b.steps.length; ++i) html += '<div class="fh-step' + (b.numbered ? " fh-numbered" : "") + '">' + (b.numbered ? "<i>" + (i + 1) + "</i>" : "") + paragraph(b.steps[i], 19) + "</div>";
        return html + '<div data-do="tab" data-arg="' + text(b.page) + '" class="fh-go">' + text(b.button) + "</div>" +
            (b.head ? '<div class="fh-more"><div class="fh-subject">' + text(b.head) + '</div><div class="fh-copy">' + paragraph(b.body, 30) + "</div></div>" : "") + "</div>";
    }
    // The facts column is 9.4rem narrower than a plain paragraph.
    function pairs(list) {
        for (var i = 0, html = ""; i < list.length; ++i) html += '<div class="fh-pair"><i>' + text(list[i][0]) + "</i>" + paragraph(list[i][1], 14) +
            (list[i][2] ? "<small>" + paragraph(list[i][2], 16) + "</small>" : "") + "</div>";
        return html;
    }
    // Usable buttons first. The others follow under the one thing they still need.
    function controls(cmds) {
        var html = "", why = [], i, k, b;
        function button(n) {
            b = cmds[n];
            return '<div data-do="act" data-arg="' + n + '" data-why="' + text(b.disabled) + '" class="fh-command' + (wrapLines(b.label, 8).length > 1 ? " fh-command-full" : "") +
                (b.disabled ? " fh-disabled" : b.ask ? " fh-asks" : "") + '">' + text(b.label) + "</div>";
        }
        for (i = 0; i < cmds.length; ++i) {
            if (!cmds[i].disabled) html += button(i);
            else if (why.indexOf(cmds[i].disabled) < 0) why.push(cmds[i].disabled);
        }
        for (k = 0; k < why.length; ++k) {
            html += '<div class="fh-why">' + paragraph(why[k].replace(/。$/, "") + "：", 21) + "</div>";
            for (i = 0; i < cmds.length; ++i) if (cmds[i].disabled === why[k]) html += button(i);
        }
        return html;
    }
    function choose(u, n) {
        if (!u.list[n]) return;
        var item = u.list[n], state = u.history[u.view];
        state.id = item.id;
        state.scrollCmd = state.scrollText = 0;
        u.detail = true;
        u.selected = item;
        u.root.find(".fh-row").removeClass("fh-on").eq(n).addClass("fh-on");
        drawDetails(u);
        resize(u);
        if (u.screen.mSQHandle !== null) SQ.call(u.screen.mSQHandle, "onFactionMapInput",
            [u.token, u.model.version, "focus", item.id]);
    }
    function drawDetails(u) {
        var row = u.selected, html = "", i, b, buttons = "", s = u.history[u.view], facts, body, art, room;
        if (row) {
            var banner = row.art || u.model.banner;
            if (banner) html = '<div class="fh-art"><img src="' + src(banner) + '"/></div>';
            html += '<div class="fh-subject">' + (row.face ? icon(row.face) : "") + text(row.label) + '</div>';
            if (row.market) {
                html += '<div class="fh-board fh-merchant">' + icon("merchant_rack") + '<b>行商到访</b><div>' + text(row.market) + '</div></div>';
            }
            if (row.clocks && row.clocks.length) {
                html += '<div class="fh-board fh-clock">' + icon("tribute_clock");
                for (i = 0; i < row.clocks.length; ++i)
                    html += '<div><b>' + text(row.clocks[i][0]) + '</b>　' + text(row.clocks[i][1]) + '</div>';
                html += '</div>';
            }
            for (i = 0; i < row.bars.length; ++i) {
                b = row.bars[i];
                html += '<div class="fh-caption">' + text(b[0]) + '</div><div class="fh-meter">' +
                    '<div class="' + (b[2] ? "fh-red" : "") + '" style="width:' + b[1] + '%"></div></div>';
            }
            facts = row.facts || [];
            if (row.sheets) {
                i = row.sheets[s.sheet] ? s.sheet : 0;
                facts = row.sheets[i][1];
                html += '<div class="fh-seg">';
                for (b = 0; b < row.sheets.length; ++b)
                    html += '<div data-do="sheet" data-arg="' + b + '" class="fh-sheet' + (b === i ? " fh-on" : "") + '">' + text(row.sheets[b][0]) + "</div>";
                html += "</div>";
            }
            html += pairs(facts);
            body = (row.body || (facts.length ? "" : row.sub)).trim();
            if (body) html += '<div class="fh-copy' + (facts.length ? " fh-after" : "") + '">' + paragraph(body) + "</div>";
            if (row.commanders) {
                html += '<div class="fh-board fh-chronicle">' + icon("commander") + '<b>首领战绩</b></div>' +
                    '<div class="fh-copy">' + paragraph(row.commanders.trim()) + '</div>';
            }
            buttons = controls(row.cmds);
        } else if (u.model.blank && u.model.blank.head) {
            b = u.model.blank;
            html = '<div class="fh-art"><img src="' + src(b.art) + '"/></div><div class="fh-subject">' + text(b.head) + '</div><div class="fh-copy">' + paragraph(b.body) + "</div>";
        }
        u.root.find(".fh-details").html(html).scrollTop(s.scrollText || 0);
        u.root.find(".fh-controls").html(buttons).scrollTop(s.scrollCmd || 0);
        u.root.find(".fh-right").toggleClass("fh-no-buttons", buttons === "");
        fitControls(u);
        fixImages(u.root.find(".fh-right"));
        status(u);
    }
    // The button block takes what it needs, up to about half of the column.
    function fitControls(u) {
        var box = u.root.find(".fh-controls")[0];
        if (!box || !box.offsetHeight) return;
        u.root.find(".fh-details").css("bottom", box.parentNode.clientHeight - box.offsetTop + 6 + "px");
    }
    function renderList(u) {
        var m = u.model, s = u.history[u.view], i, r, groups = [], html = "", index = -1, kept = [], near = false, soon = false, mixed = false, sub;
        for (i = 0; i < m.rows.length; ++i) {
            r = m.rows[i];
            if (r.group && groups.indexOf(r.group) === -1) groups.push(r.group);
            if (r.away < 9999) near = true;
            if (r.due < 99999) soon = true;
            r.pos = i;
        }
        // Offer only the filters that can change this list.
        for (i = 0; i < m.rows.length; ++i) if (m.rows[i].group !== groups[0]) mixed = true;
        if (!mixed) groups = [];
        if (m.filter) {
            s.group = groups.indexOf(m.filter) + 1;
            s.order = s.group ? m.order : 0;
            s.id = "";
            s.scroll = s.scrollText = 0;
            m.filter = "";
        }
        s.groups = groups;
        s.orders = [true, near, soon];
        if (!groups[s.group - 1]) s.group = 0;
        if (!s.orders[s.order]) s.order = 0;
        var sorts = m.rows.length > 1 && (near || soon);
        for (i = 0; i < m.rows.length; ++i) {
            r = m.rows[i];
            if (s.group ? r.group === groups[s.group - 1] : !groups.length || !m.later || r.group !== m.later) kept.push(r);
        }
        kept.sort(function (a, b) {
            if (a.tagged !== b.tagged) return a.tagged ? -1 : 1;
            if (s.order === 1 && a.away !== b.away) return a.away - b.away;
            if (s.order === 2 && a.due !== b.due) return a.due - b.due;
            return a.pos - b.pos;
        });
        u.list = kept;
        u.root.find(".fh-filter").html((groups.length ? picker("group", s.group ? groups[s.group - 1] : allOf(u)) : "") +
            (sorts ? picker("sort", ORDERS[s.order]) : "") + "<span>" + kept.length + " 项</span>");
        u.root.find(".fh-mid").toggleClass("fh-plain", !groups.length && !sorts);
        for (i = 0; i < kept.length; ++i) if (kept[i].id === s.id) index = i;
        if (index < 0 && kept.length) index = 0;
        u.selected = index < 0 ? null : kept[index];
        if (!u.selected) u.detail = false;
        for (i = 0; i < kept.length; ++i) {
            r = kept[i];
            sub = (r.rel ? '<em class="fh-rel fh-' + r.rel[0] + '" style="width:' + (wrapLines(r.rel[1], 99)[0].width + 0.9) + 'em">' + text(r.rel[1]) + "</em>" : "") + paragraph(r.sub, r.rel ? 99 : 22) + (r.flag ? '<em class="fh-flag">' + text(r.flag) + "</em>" : "");
            html += '<div data-do="pick" data-arg="' + i + '" class="fh-row' + (i === index ? " fh-on" : "") +
                (r.highlight ? " fh-hot" : "") + '">' + icon(r.icon) + '<div class="fh-summary"><b>' + (r.tagged ? "◆ " : "") +
                paragraph(r.label, r.tagged ? 17 : 19) + "</b><span>" + sub + "</span></div></div>";
        }
        u.root.find(".fh-list").html(html || (m.blank ? blankPage(m.blank) : '<div class="fh-blank">' + text(m.empty) + "</div>")).scrollTop(s.scroll || 0);
        drawDetails(u);
        resize(u);
    }
    function prompt(u) {
        var a = u.model.ask, p = u.root.find(".fh-prompt").empty().toggle(!!a);
        if (!a) return;
        p.html('<div class="fh-dialog"><div class="fh-subject">' + text(a.action) + '</div><div class="fh-caption">' +
            text(a.name) + '</div><div class="fh-copy fh-scroll">' + text(a.text) + '</div>' +
            '<div data-do="cancel" class="fh-cancel" tabindex="0">取消</div><div data-do="yes" class="fh-accept">确定</div></div>');
        p.find(".fh-cancel").focus();
    }
    function render(u, m) {
        var prev = u.model, old = u.view, i, tab, menu = "";
        u.model = m;
        if (prev && prev.version === m.version && (m.ask || prev.ask)) { prompt(u); resize(u); return; }
        u.view = m.page + "/" + m.level + "/" + (m.context || "");
        if (!u.history[u.view]) u.history[u.view] = { id: m.focus, order: 0, group: 0, groups: [], sheet: 0, detail: false };
        if (old !== u.view) u.detail = u.history[u.view].detail;
        if (m.focus) u.history[u.view].id = m.focus;
        u.root.find(".fh-day").text("第 " + m.day + " 天");
        u.root.find(".fh-title").text(m.title ? "战区军情　／　" + m.title : "战区军情");
        u.root.find(".fh-total").html((m.todo ? '<div data-do="todo" class="fh-todo"><b>待办</b><i>' + m.todo + "</i></div>" : "待办 0　　") + text(m.cash) + " 克朗");
        for (i = 0; i < m.tabs.length; ++i) {
            tab = m.tabs[i];
            menu += '<div data-do="tab" data-arg="' + text(tab[0]) + '" class="fh-tab' + (tab[0] === m.tab ? " fh-on" : "") +
                '">' + icon(tab[2]) + "<span>" + text(tab[1]) + "</span></div>";
        }
        u.root.find(".fh-nav").html(menu + '<div class="fh-key">' + text(m.keyHelp) + "</div>");
        u.guide = -1;
        renderList(u);
        prompt(u);
        if (m.guide) setGuide(u, 0); else resize(u);
        fixImages(u.root);
    }
    P.openFactionMap = function (m) {
        if (!m || this.mSQHandle === null || active && active.token > m.token) return;
        if (active) active.screen.closeFactionMap(active.token);
        active = make(this, m);
        render(active, m);
        window.addEventListener("keydown", keydown, true);
        window.addEventListener("keyup", keyup, true);
        $(window).off(".fhmap").on("blur.fhmap", keyup).on("resize.fhmap", function () {
            clearTimeout(timer);
            timer = setTimeout(function () { resize(active); }, 40);
        });
    };
    P.closeFactionMap = function (id) {
        if (!active || active.screen !== this || active.token !== id) return;
        ++active.seq;
        active.root.remove();
        active = null;
        $(window).off(".fhmap");
        window.removeEventListener("keydown", keydown, true);
        window.removeEventListener("keyup", keyup, true);
        clearTimeout(timer);
    };
    var release = P.destroyDIV;
    P.destroyDIV = function () {
        if (active && active.screen === this) this.closeFactionMap(active.token);
        $(".fh-toast").remove();
        return release.apply(this, arguments);
    };
}());
