// Condense the final camp tooltip after all scouting providers have contributed.
// Read only visible rows. Never query or reveal a hidden roster or loot list.
(function () {
    if (typeof TooltipModule === "undefined" || !TooltipModule.prototype) return;
    var proto = TooltipModule.prototype, build = proto.buildFromData;
    if (typeof build !== "function" || proto._localCampSummary) return;

    function plain(row) {
        return row && typeof row.text === "string" ?
            row.text.replace(/\[\/?color(?:=[^\]]*)?\]/gi, "").replace(/^\s+|\s+$/g, "") : "";
    }

    function compact(rows) {
        var i, r, text, m, visible = false, names = [], loot = [], drop = [];
        var faction = "", power = "", champions = "", cavalry = "", air = "", tactic = "";
        var side = -1, budget = -1, guard = -1, champs = -1, riders = -1, flyers = -1, theme = -1;

        for (i = 0; i < rows.length; ++i) {
            r = rows[i];
            text = plain(r);
            if (!text) continue;
            if (r.type === "title" && r.icon) loot.push(text);
            if (r.id === 20 && r.type === "text" && text.indexOf("未知") === -1) {
                visible = true;
                names.push(text);
            }
            if ((m = /^阵营[：:]\s*(.+)$/.exec(text))) {
                side = i;
                faction = m[1] === "哥布林" ? "地精" : m[1];
            } else if (/^规模[：:].*守军编队/.test(text)) {
                budget = i;
            } else if ((m = /^守军[（(]实时[）)][：:]\s*([\d,]+)\s*人[，,]\s*战力\s*([\d,]+)$/.exec(text))) {
                guard = i;
                power = m[1] + " 人 · 战力 " + m[2];
            } else if ((m = /^冠军[：:]\s*(\d+)(?:\s*[（(](.+)[）)])?$/.exec(text))) {
                champs = i;
                champions = m[1];
            } else if (r.id === 25 && (m = /^骑兵情报[：:]\s*(?:单骑|[^\d]*?(\d+(?:\s*[-–]\s*\d+)?)\s*骑(以上)?)/.exec(text))) {
                riders = i;
                cavalry = "骑兵 " + (m[1] || "1") + (m[2] || "");
            } else if (r.id === 27 && /^有飞行骑兵|^有飞兽/.test(text)) {
                flyers = i;
                air = text.replace("有飞行骑兵 ", "飞行骑兵 ").replace("有飞兽 ", "飞兽 ").replace(/ [名头]/g, "").replace("、", " · ");
            } else if (r.id === 26 && /^编队倾向[：:]/.test(text)) {
                theme = i;
                tactic = text.slice(5).replace(" — ", " · ");
            }
        }
        if (!visible) return rows;

        var output = rows.slice();
        function replace(index, label) {
            var copy = {}, old = rows[index];
            for (var key in old) if (Object.prototype.hasOwnProperty.call(old, key)) copy[key] = old[key];
            copy.text = label;
            output[index] = copy;
        }
        if (guard >= 0) {
            if (side >= 0 && faction.length <= 5) drop[side] = true;
            if (budget >= 0) drop[budget] = true;
            var summary = (drop[side] ? faction : "守军") + " " + power;
            if (champs >= 0) {
                var list = plain(rows[champs]).match(/[（(](.+)[）)]$/);
                // Keep any champion identity that is absent from the upper roster.
                if (!list || list[1].split(/[、,，]/).every(function (s) { return names.indexOf(s.trim()) >= 0; })) {
                    if (champions !== "0") summary += " · 冠军 " + champions;
                    drop[champs] = true;
                }
            }
            replace(guard, summary);
        }
        for (i = 0; i < rows.length; ++i) {
            text = plain(rows[i]);
            if (guard >= 0 && /^构成[：:]/.test(text)) drop[i] = true;
            if ((m = /^红装[·・].*?[：:]\s*(.+)$/.exec(text)) && m[1].split(/[、,，]/).every(function (s) { return loot.indexOf(s.trim()) >= 0; })) drop[i] = true;
        }
        if (riders >= 0 && flyers >= 0 && (cavalry + air).length <= 18) {
            cavalry += " · " + air;
            drop[flyers] = true;
        }
        if (riders >= 0) replace(riders, cavalry);
        if (flyers >= 0 && !drop[flyers]) replace(flyers, air);
        if (theme >= 0) replace(theme, tactic);
        return output.filter(function (_, index) { return !drop[index]; });
    }

    proto.buildFromData = function (data) {
        // Tile queries may prepend their content-type descriptor to the title.
        if (data && data.length && data[0] && (data[0].localLair ||
            (data[0].contentType && data[1] && data[1].localLair))) arguments[0] = compact(data);
        return build.apply(this, arguments);
    };
    proto._localCampSummary = true;
}());
