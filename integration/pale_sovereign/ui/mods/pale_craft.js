/* 清单与详情页：左边清单、右边详情卡。魂炉、坐骑工坊、骑术传授等页面共用。
   数据由 pale_sovereign/ledger_ui.nut 的 S.craftPage / S.craftRow 登记，点下按钮走原来的事件选项。 */
(function () {
    "use strict";
    if (typeof WorldEventScreen === "undefined" || !WorldEventScreen.prototype.paleViews) return;
    var P = WorldEventScreen.prototype, esc = P.paleTools.esc, pic = P.paleTools.pic;
    var TABS = [["", "全部"], ["ready", "现在能做"], ["slot", "炉中"], ["job", "配方"], ["ground", "地面坐骑"], ["fly", "飞行坐骑"], ["gear", "鞍甲武器"]];
    var memory = {};    // 每一页记住筛选、选中的条目和滚动位置，办完一件回来还在原处

    function fits(row, key) { return key === "" || (key === "ready" ? !row.off : row.group === key); }
    function gfx(path) { return path.indexOf("coui://") === 0 ? path : path.indexOf("gfx/") === 0 ? "coui://" + path : Path.GFX + path; }

    function rowHtml(row, i) {
        return '<div class="pc-row' + (row.off ? " is-off" : row.lack ? " is-lack" : "") + '" data-i="' + i + '">' + pic(row.icon) + "<b>" + esc(row.name) + "</b><span>" + esc(row.sub) + "</span><i>" + esc(row.state) + "</i></div>";
    }

    function cardHtml(row, art) {
        var html = '<div class="pc-head"' + (art ? ' style="background-image:-webkit-linear-gradient(left, rgba(17,12,9,0.96) 30%, rgba(17,12,9,0.42) 78%, rgba(17,12,9,0.62) 100%), url(' + gfx(art) + ')"' : "") + '><div class="pc-icon">' + pic(row.icon) + "</div><b>" + esc(row.name) + "</b><s>" + esc(row.kind) + "</s><p>" + esc(row.lore) + "</p></div>", i;
        if (row.stats.length) {
            html += '<div class="pc-stats">';
            for (i = 0; i < row.stats.length; ++i) html += "<div>" + pic(row.stats[i].icon) + "<span>" + esc(row.stats[i].name) + "</span><b>" + esc(row.stats[i].value) + "</b></div>";
            html += "</div>";
        }
        // 没有属性、说明也短的条目，下面用整幅场景图补满。大面积背景图会被引擎上下翻转，所以用图片元素
        var words = 0, bare;
        for (i = 0; i < row.traits.length; ++i) words += row.traits[i].desc.length;
        bare = !row.stats.length && row.traits.length < 3 && words < 130;
        if (row.stats.length || row.traits.length) html += '<div class="pl-scroll pc-traits' + (bare ? " is-short" : "") + '">';
        for (i = 0; i < row.traits.length; ++i) html += '<p class="' + (row.traits[i].bad ? "is-weak" : "") + '">' + (row.traits[i].name ? "<b>" + esc(row.traits[i].name) + "</b>" : "") + esc(row.traits[i].desc) + "</p>";
        if (row.stats.length || row.traits.length) html += "</div>";
        if (bare) html += '<div class="pc-art">' + (art ? '<img src="' + gfx(art) + '"/>' : "") + "</div>";
        html += '<div class="pc-foot">';
        if (row.cost.length) {
            html += '<div class="pc-cost">';
            for (i = 0; i < row.cost.length; ++i) {
                var c = row.cost[i];
                html += '<div class="pc-pay' + (c.have < c.need ? " is-short" : "") + '"' + (c.tip ? ' data-tip="' + esc(c.tip) + '"' : "") + ">" + pic(c.icon) + "<b>" + c.need + "</b><i> / " + c.have + "</i><span>" + esc(c.name) + "</span></div>";
            }
            html += "</div>";
        }
        html += '<div class="pc-do"><div class="pc-needs">';
        for (i = 0; i < row.need.length; ++i) html += '<i class="' + (row.need[i].ok ? "is-ok" : "is-no") + '">' + esc(row.need[i].text) + "</i>";
        if (row.time) html += '<i class="is-time">' + esc(row.time) + "</i>";
        return html + (row.warn ? "<p>" + esc(row.warn) + "</p>" : "") + '</div><div class="pl-act is-main' + (row.off ? " is-off" : "") + '">' + esc(row.verb) + "</div></div></div>";
    }

    // 场景图铺满画框，多出的部分居中裁掉
    function fitArt(box) {
        var img = box.children("img");
        function fit() {
            var w = box.width(), h = box.height(), nw = img[0].naturalWidth, nh = img[0].naturalHeight, k;
            if (!nw || !nh || !w || !h) return;
            k = Math.max(w / nw, h / nh);
            img.css({ width: Math.ceil(nw * k) + "px", height: Math.ceil(nh * k) + "px", left: Math.round((w - nw * k) / 2) + "px", top: Math.round((h - nh * k) / 2) + "px" });
        }
        if (!img.length) return;
        if (img[0].complete) fit();
        img.on("load", fit);
    }

    P.paleViews.CRAFT = function (ui, d) {
        var self = this, page = d.craft;
        if (!page) return;
        var rows = page.rows.slice(0), used = {}, key = ui.group + "|" + ui.title.text(), mem = memory[key] || (memory[key] = { filter: "", pick: "", top: 0 }), shown = [], at = -1, i, k, n;
        ui.hint.text(page.note);
        // 没做成条目的普通选项（“放走这些残魂”之类）接在清单末尾；最后一个是返回按钮
        for (i = 0; i < rows.length; ++i) used[rows[i].opt] = true;
        for (i = 0; i < ui.buttons.length - 1; ++i) if (!used[ui.buttons[i].id]) rows.push({ opt: ui.buttons[i].id, name: P.paleTools.plain(ui.buttons[i].text), sub: "", icon: "ui/icons/special.png", group: "", verb: "办理", state: "", off: "", kind: "", lore: "", stats: [], traits: [], cost: [], need: [], time: "", warn: "" });
        if (!rows.length) {
            ui.main.html('<div class="pc-empty">' + (ui.art ? '<img src="' + gfx(ui.art) + '"/>' : "") + "<p>" + esc(page.empty || page.note) + "</p></div>");
            return;
        }

        var tabs = [], groups = 0;
        for (i = 0; i < TABS.length; ++i) {
            for (k = 0, n = 0; k < rows.length; ++k) if (fits(rows[k], TABS[i][0])) ++n;
            if (i > 1 && n) ++groups;
            if (n || i < 2) tabs.push([TABS[i][0], TABS[i][1], n]);
        }
        var useTabs = groups > 1 && rows.length > 6;
        if (!useTabs) mem.filter = "";
        ui.main.html('<div class="pc-list' + (useTabs ? " has-tabs" : "") + (page.news ? " has-news" : "") + '">' + (page.news ? '<div class="pc-news pl-scroll">' + esc(page.news).replace(/\n/g, "<br/>") + "</div>" : "") +
            '<div class="pl-tabs"></div><div class="pl-scroll pc-rows"></div></div><div class="pl-box pc-card"></div>');
        var list = ui.main.find(".pc-rows"), rail = ui.main.find(".pl-tabs"), card = ui.main.find(".pc-card");

        function name(row) { return row.verb + row.name + row.sub; }
        function press() {
            var row = rows[shown[at]];
            if (row && !row.off) self.pressPaleLedger(row.opt);
        }
        function pick(n, keep) {
            at = n;
            var row = rows[shown[n]], el = list.children().eq(n);
            P.paleTools.mark(list.children(), el);
            if (!row) { card.empty(); return; }
            mem.pick = name(row);
            card.html(cardHtml(row, ui.art)).find(".pl-act").on("click", press);
            fitArt(card.children(".pc-art"));
            if (keep || !el.length) return;
            var top = el.position().top;
            if (top < 0) list.scrollTop(list.scrollTop() + top);
            else if (top + el.outerHeight() > list.height()) list.scrollTop(list.scrollTop() + top + el.outerHeight() - list.height());
        }
        function draw(top) {
            var html = "", start = 0;
            if (useTabs) {
                for (i = 0; i < tabs.length; ++i) html += '<div class="pl-tab' + (tabs[i][0] === mem.filter ? " is-on" : "") + '" data-f="' + tabs[i][0] + '">' + tabs[i][1] + " " + tabs[i][2] + "</div>";
                rail.html(html).find(".pl-tab").on("click", function () { mem.filter = $(this).attr("data-f"); draw(0); });
            }
            for (i = 0, html = "", shown = []; i < rows.length; ++i) if (fits(rows[i], mem.filter)) {
                if (name(rows[i]) === mem.pick) start = shown.length;
                html += rowHtml(rows[i], shown.length);
                shown.push(i);
            }
            list.html(html || '<div class="pl-none">这一栏现在没有能做的。</div>').scrollTop(top);
            list.find(".pc-row").on("click", function () { pick(+$(this).attr("data-i"), true); }).on("dblclick", press);
            pick(start, false);
        }
        list.on("scroll", function () { mem.top = list.scrollTop(); });
        draw(mem.top);
        ui.onArrow = function (code) { if (code === 38 || code === 40) pick(Math.max(0, Math.min(shown.length - 1, at + (code === 40 ? 1 : -1))), false); };
        ui.onEnter = press;
    };
}());
