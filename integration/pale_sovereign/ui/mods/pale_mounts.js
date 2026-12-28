/* 坐骑整备。左边是名单，右边是选中的骑手、坐骑或鞍甲，底栏写明这次要改什么。
   改动先记在草稿里，点「确定」才交给 pale_sovereign/mounts_ui.nut 一次生效。 */
(function () {
    "use strict";
    if (typeof WorldEventScreen === "undefined") return;
    var P = WorldEventScreen.prototype, PER = 6, RANK = ["", "Ⅰ", "Ⅱ", "Ⅲ", "Ⅳ", "Ⅴ"], NONE = { bros: {}, coffins: {}, stash: {} };

    function esc(s) {
        return String(s === undefined || s === null ? "" : s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
    }
    function pic(path, cls) { return path ? '<img class="' + (cls || "") + '" src="' + Path.GFX + path + '"/>' : ""; }
    function face(w, cls) { return w.portrait ? '<img class="' + (cls || "") + '" src="' + Path.PROCEDURAL + w.portrait + '"/>' : pic(w.icon, cls); }
    function signed(v) { return v > 0 ? "+" + v : String(v); }
    function empty(o) { for (var k in o) if (o.hasOwnProperty(k)) return false; return true; }
    function bar(value, max, armor) {
        var part = max > 0 ? Math.max(0, Math.min(1, value / max)) : 0;
        return '<div class="pm-bar' + (part <= 0.25 ? " is-bad" : part <= 0.5 ? " is-mid" : "") + (armor ? " is-armor" : "") + '"><u style="width:' + part * 100 + '%"></u></div>';
    }

    // ---------------- 谁骑什么、披什么 ----------------

    function origin(r) {
        var rec = r.who.boundMount;
        return { uid: rec ? rec.uid : "", armor: rec ? rec.armorUID || "" : "", rides: rec ? !!r.who.rides : true };
    }

    // 草稿下的整套安排；_draft 传 NONE 就是现在的样子
    function model(ui, draft) {
        var s = ui.snapshot, m = { riders: [], byKey: {}, coffinOf: {}, mounts: {}, armors: {}, fit: {}, riderOf: {}, armorOf: {}, hostOf: {} }, i, k, r;
        function addMount(rec, loc) {
            if (!rec || !rec.uid || m.mounts[rec.uid]) return;
            m.mounts[rec.uid] = { rec: rec, loc: loc };
            if (rec.armorID) m.armors[rec.armorUID] = { uid: rec.armorUID, armorID: rec.armorID, variant: rec.armorVariant || 0, name: rec.armorName, className: rec.armorClassName,
                description: rec.armorDescription || (s.armorCatalog && s.armorCatalog[rec.armorID] ? s.armorCatalog[rec.armorID].description : "") || "",
                val: rec.armorVal, maxVal: rec.armorMax, icon: rec.armorIcon, locked: !!rec.armorLocked };
        }
        function addRider(key, who, bro) {
            var x = { key: key, who: who, bro: bro };
            m.riders.push(x);
            m.byKey[key] = x;
            addMount(who.boundMount, bro ? "bro" : "cof");
            if (!bro && who.boundMount) m.coffinOf[who.boundMount.uid] = key;
            if (!bro && who.parkedMount) {
                addMount(who.parkedMount, "cof");
                m.coffinOf[who.parkedMount.uid] = key;
            }
        }
        function claim(uid, armor) {
            if (!uid) return;
            m.armorOf[uid] = armor;
            if (armor) m.hostOf[armor] = uid;
        }
        for (i = 0; i < s.brothers.length; ++i) addRider("bro:" + s.brothers[i].id, s.brothers[i], true);
        for (i = 0; i < s.coffins.length; ++i) if (!s.coffins[i].saddleTargetName || s.coffins[i].canRide || s.coffins[i].boundMount) addRider("cof:" + s.coffins[i].coffinKey, s.coffins[i], false);
        for (i = 0; i < s.stashMounts.length; ++i) addMount(s.stashMounts[i], "stash");
        for (i = 0; i < s.stashArmors.length; ++i) m.armors[s.stashArmors[i].uid] = s.stashArmors[i];

        function live(uid) {
            if (draft.gear && draft.gear[uid] !== undefined) return draft.gear[uid];
            return m.mounts[uid] ? m.mounts[uid].rec.armorUID || "" : "";
        }
        if (draft.gear) for (k in draft.gear) claim(k, draft.gear[k]);
        // 先放有安排的，没动过的再认领剩下的鞍甲
        for (i = 0; i < m.riders.length; ++i) {
            r = m.riders[i];
            var o = origin(r), ed = r.bro ? draft.bros[r.who.id] : draft.coffins[r.who.coffinKey];
            if (!ed) continue;
            if (r.bro) m.fit[r.key] = { uid: ed.uid, armor: ed.armor, rides: ed.rides };
            else if (ed.Action === "activate_lich") m.fit[r.key] = { uid: r.who.parkedMount.uid, armor: live(r.who.parkedMount.uid), rides: ed.Rides !== false };
            else if (ed.Action) m.fit[r.key] = { uid: "", armor: "", rides: true };
            else {
                k = ed.MountUID || o.uid;
                m.fit[r.key] = { uid: k, armor: ed.ArmorUID || live(k), rides: ed.Rides === undefined ? o.rides : ed.Rides };
            }
            claim(m.fit[r.key].uid, m.fit[r.key].armor);
        }
        for (k in draft.stash) claim(k, draft.stash[k]);
        for (i = 0; i < m.riders.length; ++i) {
            r = m.riders[i];
            if (m.fit[r.key]) continue;
            m.fit[r.key] = origin(r);
            if (m.coffinOf[m.fit[r.key].uid]) m.fit[r.key].armor = live(m.fit[r.key].uid);
            var held = m.hostOf[m.fit[r.key].armor];
            if (held && held !== m.fit[r.key].uid) m.fit[r.key].armor = "";
            claim(m.fit[r.key].uid, m.fit[r.key].armor);
        }
        for (k in m.mounts) if (m.armorOf[k] === undefined) claim(k, m.hostOf[live(k)] ? "" : live(k));
        for (i = 0; i < m.riders.length; ++i) if (m.fit[m.riders[i].key].uid) m.riderOf[m.fit[m.riders[i].key].uid] = m.riders[i].key;
        return m;
    }

    function seat(ui, m, r, uid, armor, rides) {
        var o = origin(r), d = ui.draft, k = r.who.coffinKey, e = {};
        if (r.bro) {
            if (uid === o.uid && (!uid || rides === o.rides && armor === o.armor)) delete d.bros[r.who.id];
            else d.bros[r.who.id] = { uid: uid, armor: uid ? armor : "", rides: uid ? rides : true };
            return;
        }
        if (!uid) {
            if (o.uid) d.coffins[k] = { Action: r.who.originalMountLocked ? "park" : "unequip" };
            else delete d.coffins[k];
            return;
        }
        if (uid === o.uid) {
            if (rides !== o.rides) e.Rides = rides;
        } else if (r.who.parkedMount && uid === r.who.parkedMount.uid) {
            e.Action = "activate_lich";
            if (!rides) e.Rides = false;
        } else {
            e = { MountUID: uid, Rides: rides };
            if (armor && armor !== m.mounts[uid].rec.armorUID) e.ArmorUID = armor;
        }
        if (empty(e)) delete d.coffins[k];
        else d.coffins[k] = e;
    }

    // 放开一匹坐骑：它本来的骑手若是刚被抢走坐骑的，还给他
    function release(ui, m, uid) {
        for (var id in ui.draft.bros) if (ui.draft.bros[id].lost === uid) { delete ui.draft.bros[id]; return; }
    }

    function giveMount(ui, key, uid) {
        var m = model(ui, ui.draft), r = m.byKey[key], old = m.fit[key].uid, holder = m.riderOf[uid], armor = m.armorOf[uid] || "";
        if (holder === key) return;
        if (holder) {
            seat(ui, m, m.byKey[holder], "", "", true);
            if (m.byKey[holder].bro && ui.draft.bros[m.byKey[holder].who.id]) ui.draft.bros[m.byKey[holder].who.id].lost = uid;
        }
        delete ui.draft.stash[uid];
        seat(ui, m, r, uid, armor, true);
        if (old) release(ui, m, old);
    }

    function takeOff(ui, key) {
        var m = model(ui, ui.draft), old = m.fit[key].uid;
        seat(ui, m, m.byKey[key], "", "", true);
        release(ui, m, old);
    }

    function giveArmor(ui, uid, armor) {
        var m = model(ui, ui.draft), host = armor ? m.hostOf[armor] : "", d = ui.draft;
        if (!d.gear) d.gear = {};
        function put(id, value) {
            var r = m.riderOf[id], entry = m.mounts[id], original = entry.rec.armorUID || "";
            if (m.coffinOf[id]) {
                if (value === original) delete d.gear[id];
                else d.gear[id] = value;
            } else if (r) seat(ui, m, m.byKey[r], id, value, m.fit[r].rides);
            else if (entry.loc === "stash") {
                if (value === original) delete d.stash[id];
                else d.stash[id] = value;
            }
        }
        if (host && host !== uid) put(host, "");
        put(uid, armor);
    }

    function dirty(ui) { return !empty(ui.draft.bros) || !empty(ui.draft.coffins) || !empty(ui.draft.stash) || !empty(ui.draft.gear || {}); }

    // 底栏的一句话清单；bad 是别人会受影响的
    function changes(ui) {
        var a = model(ui, NONE), b = model(ui, ui.draft), out = [], i, k;
        function mount(uid) { return b.mounts[uid].rec.name; }
        for (i = 0; i < b.riders.length; ++i) {
            var r = b.riders[i], x = a.fit[r.key], y = b.fit[r.key], n = r.who.name;
            if (x.uid !== y.uid) {
                if (!y.uid) out.push(b.riderOf[x.uid] ? { bad: true, text: n + "失去" + mount(x.uid) + "，改为步战" } : { text: n + "卸下" + mount(x.uid) + "，改为步战" });
                else out.push({ text: n + (x.uid ? (mount(x.uid) === mount(y.uid) ? "换骑另一匹" + mount(y.uid) : "：" + mount(x.uid) + " → " + mount(y.uid)) + (b.riderOf[x.uid] ? "" : "，原来的退回仓库") : "骑上" + mount(y.uid)) });
            } else if (x.uid && x.rides !== y.rides) out.push({ text: n + (y.rides ? "骑上" + mount(y.uid) : "改为步战，" + mount(y.uid) + "留营") });
        }
        for (k in b.mounts) {
            var p = a.armorOf[k] || "", q = b.armorOf[k] || "";
            if (p === q) continue;
            if (q) out.push({ text: mount(k) + "披上" + b.armors[q].name });
            else out.push(b.hostOf[p] ? { bad: true, text: mount(k) + "的" + b.armors[p].name + "被换走" } : { text: mount(k) + "卸下" + b.armors[p].name });
        }
        return out;
    }

    function payload(ui) {
        var d = ui.draft, m = model(ui, d), out = { Epoch: ui.snapshot.epoch, Bros: [], StashMounts: [], Coffins: [] }, k;
        for (k in d.bros) out.Bros.push({ BroID: +k, MountUID: d.bros[k].uid, Rides: d.bros[k].rides, ArmorUID: d.bros[k].armor,
            KeepOldArmorOnOldMount: d.bros[k].armor !== origin(m.byKey["bro:" + k]).armor });
        for (k in d.stash) out.StashMounts.push({ MountUID: k, ArmorUID: d.stash[k] });
        for (k in d.coffins) out.Coffins.push($.extend({ CoffinKey: k }, d.coffins[k]));
        if (d.gear) for (k in d.gear) {
            var w = m.byKey[m.coffinOf[k]].who;
            out.Coffins.push({ Action: "armor", CoffinKey: w.coffinKey, TargetUID: k, ArmorUID: d.gear[k],
                Slot: w.parkedMount && w.parkedMount.uid === k ? "lich" : "active" });
        }
        return out;
    }

    // ---------------- 能不能骑、能不能披 ----------------

    function rideBlock(r, rec) {
        if (rec.wreck || rec.dur <= 0) return "倒下了，先修好";
        var c = r.bro ? r.who.rideChecks[rec.mountID] : (r.who.rideChecks || {})[rec.uid];
        return c ? (c.ok ? "" : c.reason) : r.who.rideBlockReason || "骑不了";
    }

    function armorBlock(ui, rec, a) {
        var m = ui.snapshot.mountCatalog[rec.mountID], d = ui.snapshot.armorCatalog[a.armorID];
        if (rec.armorLocked) return "它的鞍甲卸不下来";
        if (d.families.indexOf(m.family) < 0) return m.familyName + "披不上";
        if (m.tier < d.minTier) return "要 " + RANK[d.minTier] + " 阶以上";
        if (d.undeadOnly && !m.undead) return "只给亡灵坐骑";
        return d.consecrated && m.undead ? "亡灵坐骑碰不得" : "";
    }

    function hurt(rec) { return rec.wreck || rec.dur * 2 <= rec.durMax; }
    function state(rec, mode) { return rec.wreck || rec.dur <= 0 ? "倒下了" : rec.dur * 4 <= rec.durMax ? "快倒了" : mode; }

    // ---------------- 外壳 ----------------

    P.ensurePaleMountsUI = function () {
        if (this.mPaleMountsUI) return this.mPaleMountsUI;
        var self = this, shell = $('<div class="pm-shell"><div class="pm-tabs"></div><div class="pl-box pm-names"><div class="pl-scroll pm-list"></div></div><div class="pl-box pm-card"></div>' +
            '<div class="pm-say"></div><div class="pm-btns"><div class="pl-act" data-do="undo">撤销</div><div class="pl-act is-main" data-do="apply">确定</div><div class="pl-act" data-do="back">返回</div></div></div>');
        this.mDialogContainer.append(shell);
        var ui = { shell: shell, tabs: shell.find(".pm-tabs"), list: shell.find(".pm-list"), card: shell.find(".pm-card"), say: shell.find(".pm-say"), btns: shell.find(".pm-btns .pl-act"),
            snapshot: null, draft: null, applying: false, backActionId: null };
        ui.btns.on("click", function () {
            var what = $(this).attr("data-do");
            if (ui.applying || $(this).hasClass("is-off")) return;
            if (what === "undo") { self.resetPaleMounts(ui); self.drawPaleMounts(ui); }
            else if (what === "apply") self.applyPaleMounts(ui);
            else self.leavePaleMounts(ui);
        });
        ui.card.on("wheel mousewheel", function (ev) {
            var e = ev.originalEvent || ev, down = (e.deltaY !== undefined ? e.deltaY : -(e.wheelDelta || 0)) > 0;
            if (ui.turnPage) ui.turnPage(down ? 1 : -1);
        });
        this.mPaleMountsUI = ui;
        return ui;
    };

    P.resetPaleMounts = function (ui) {
        ui.draft = { bros: {}, coffins: {}, stash: {}, gear: {} };
        ui.cache = {};
        ui.check = null;
        ui.say1 = "";
        ui.armed = "";
        ui.leaving = false;
    };

    P.leavePaleMounts = function (ui) {
        if (dirty(ui) && !ui.leaving) {
            ui.leaving = true;
            this.sayPaleMounts(ui, "还没点「确定」，再按一次返回就放弃这些改动。", true);
            return;
        }
        if (ui.backActionId !== null) this.notifyBackendButtonPressed(ui.backActionId);
    };

    P.renderPaleMountsPanel = function (_data, _meta) {
        var self = this, ui = this.ensurePaleMountsUI(), buttons = (_data && _data.buttons) || [];
        this.mContainer.addClass("pale-camp-mode").addClass("pale-mounts-mode").removeClass("pale-inspect-mode").removeClass("pale-hub-mode");
        this.mButtons = buttons.slice(0);
        ui.backActionId = buttons.length ? buttons[buttons.length - 1].id : null;
        this.resetPaleMounts(ui);
        ui.snapshot = null;
        ui.tab = "rider";
        ui.filter = "";
        ui.sel = {};
        ui.strip = { rider: "mount", mount: "rider", armor: "mount" };
        ui.blocked = false;
        ui.page = -1;
        ui.applying = false;
        ui.list.empty();
        ui.card.empty();
        if (this.mPaleCampEscHandler) window.removeEventListener("keydown", this.mPaleCampEscHandler, false);
        this.mPaleCampEscHandler = function (ev) {
            var code = ev.keyCode || ev.which;
            if (!self.mIsVisible || !self.mContainer || !self.mContainer.hasClass("pale-mounts-mode") || ui.applying || !ui.snapshot) return;
            if (code === 27) self.leavePaleMounts(ui);
            else if (code === 38 || code === 40) self.stepPaleMounts(ui, code === 40 ? 1 : -1);
            else if ((code === 37 || code === 39) && ui.turnPage) ui.turnPage(code === 39 ? 1 : -1);
            else return;
            ev.preventDefault();
            ev.stopPropagation();
        };
        window.addEventListener("keydown", this.mPaleCampEscHandler, false);
        SQ.call(this.mSQHandle, "onPaleMountsGetState", null, function (snap) {
            if (!self.mContainer || !self.mContainer.hasClass("pale-mounts-mode")) return;
            ui.snapshot = snap;
            // 从亡灵名册点进来时直接选中那一名
            var focus = "bro:" + String(_meta[3] || "").split(":")[3];
            if (model(ui, NONE).byKey[focus]) ui.sel.rider = focus;
            self.drawPaleMounts(ui, true);
        });
    };

    P.sayPaleMounts = function (ui, text, bad) {
        ui.say1 = text;
        ui.sayBad = !!bad;
        this.drawPaleMountsFoot(ui);
    };

    P.applyPaleMounts = function (ui) {
        var self = this;
        if (!dirty(ui)) return;
        ui.applying = true;
        SQ.call(this.mSQHandle, "onPaleMountsApply", payload(ui), function (r) { self.donePaleMounts(ui, r); });
    };

    // 立刻生效的事：领取、收殓、上鞍、解鞍、召回旧骑
    P.runPaleMounts = function (ui, call, arg) {
        var self = this;
        if (ui.applying) return;
        ui.armed = "";
        ui.leaving = false;
        if (dirty(ui)) { this.sayPaleMounts(ui, "先点「确定」或「撤销」，再办这件事。", true); return; }
        ui.applying = true;
        SQ.call(this.mSQHandle, call, arg, function (r) { self.donePaleMounts(ui, r); });
    };

    P.donePaleMounts = function (ui, r) {
        ui.applying = false;
        if (!r || !this.mContainer || !this.mContainer.hasClass("pale-mounts-mode")) return;
        if (r.snapshot) {
            ui.snapshot = r.snapshot;
            this.resetPaleMounts(ui);
        }
        ui.say1 = r.ok ? r.message : r.error || r.message;
        ui.sayBad = !r.ok;
        this.drawPaleMounts(ui);
        this.refreshPaleResources();
    };

    // 要付出代价的按钮点两次才生效
    P.armPaleMounts = function (ui, key, text, go) {
        if (ui.applying) return;
        if (ui.armed === key) { ui.armed = ""; go(); return; }
        ui.armed = key;
        this.sayPaleMounts(ui, text, true);
    };

    // ---------------- 画面 ----------------

    P.drawPaleMounts = function (ui, first) {
        var self = this, m = ui.m = model(ui, ui.draft), s = ui.snapshot, k, i;
        ui.now = model(ui, NONE);
        ui.rows = rows(ui, m);
        var keys = [];
        for (i = 0; i < ui.rows.length; ++i) if (ui.rows[i].key) keys.push(ui.rows[i].key);
        if (keys.indexOf(ui.sel[ui.tab]) < 0) { ui.sel[ui.tab] = keys[0] || ""; ui.page = -1; }

        var count = { rider: m.riders.length, mount: 0, armor: 0 };
        for (k in m.mounts) ++count.mount;
        for (k in m.armors) ++count.armor;
        var urgent = s.pending.length + s.carrion.length;
        var html = tab("rider", "骑手 " + count.rider) + tab("mount", "坐骑 " + count.mount + (urgent ? "<i>" + urgent + "</i>" : "")) + tab("armor", "鞍甲 " + count.armor) + "<em>";
        for (i = 0; i < FILTERS[ui.tab].length; ++i) {
            if (FILTERS[ui.tab][i][2] && !FILTERS[ui.tab][i][2](s, m)) continue;
            html += '<div class="pm-chip' + (ui.filter === FILTERS[ui.tab][i][0] ? " is-on" : "") + '" data-f="' + FILTERS[ui.tab][i][0] + '">' + FILTERS[ui.tab][i][1] + "</div>";
        }
        function tab(key, text) { return '<div class="pl-tab' + (ui.tab === key ? " is-on" : "") + '" data-t="' + key + '">' + text + "</div>"; }
        ui.tabs.html(html + "</em>");
        ui.tabs.find(".pl-tab").on("click", function () { ui.tab = $(this).attr("data-t"); ui.filter = ""; ui.page = -1; ui.blocked = false; ui.armed = ""; ui.say1 = ""; ui.leaving = false; self.drawPaleMounts(ui, true); });
        ui.tabs.find(".pm-chip").on("click", function () { var f = $(this).attr("data-f"); ui.filter = ui.filter === f ? "" : f; ui.armed = ""; ui.say1 = ""; ui.leaving = false; self.drawPaleMounts(ui, true); });

        var top = first ? 0 : ui.list.scrollTop();
        html = "";
        for (i = 0; i < ui.rows.length; ++i) html += ui.rows[i].html.replace("pm-row", "pm-row" + (ui.rows[i].key && ui.rows[i].key === ui.sel[ui.tab] ? " is-on" : "")).replace("<div", '<div data-i="' + i + '"');
        ui.list.html(html || '<div class="pl-none">' + (ui.filter ? "没有符合的。" : ui.tab === "mount" ? "还没有坐骑。" : ui.tab === "armor" ? "还没有鞍甲。" : "名册是空的。") + "</div>").scrollTop(top);
        ui.list.children(".pm-row").on("click", function () {
            var row = ui.rows[+$(this).attr("data-i")];
            if (row.key && row.key !== ui.sel[ui.tab]) self.pickPaleMounts(ui, row.key);
        });
        ui.list.find(".pl-go").on("click", function (ev) {
            ev.stopPropagation();
            if (ui.applying) return;
            ui.leaving = false;
            ui.rows[+$(this).closest(".pm-row").attr("data-i")].act[+$(this).attr("data-a")](self);
        });
        if (first && ui.sel[ui.tab]) this.showPaleMountsRow(ui);
        this.drawPaleMountsCard(ui);
        this.checkPaleMounts(ui);
        this.drawPaleMountsFoot(ui);
    };

    P.pickPaleMounts = function (ui, key) {
        ui.sel[ui.tab] = key;
        ui.page = -1;
        ui.armed = "";
        ui.say1 = "";
        ui.leaving = false;
        this.drawPaleMounts(ui);
    };

    P.stepPaleMounts = function (ui, step) {
        var keys = [], i;
        for (i = 0; i < ui.rows.length; ++i) if (ui.rows[i].key) keys.push(ui.rows[i].key);
        i = keys.indexOf(ui.sel[ui.tab]) + step;
        if (i < 0 || i >= keys.length) return;
        this.pickPaleMounts(ui, keys[i]);
        this.showPaleMountsRow(ui);
    };

    P.showPaleMountsRow = function (ui) {
        var el = ui.list.children(".is-on")[0];
        if (!el) return;
        var top = el.offsetTop, view = ui.list.scrollTop();
        if (top < view) ui.list.scrollTop(top);
        else if (top + el.offsetHeight > view + ui.list.height()) ui.list.scrollTop(top + el.offsetHeight - ui.list.height());
    };

    var FILTERS = {
        rider: [["riding", "骑马的"], ["todo", "要处理"]],
        mount: [["free", "没人骑"], ["todo", "要处理"]],
        armor: [["free", "没人披"]]
    };

    function customFilterFn(tab, filterKey) {
        var list = FILTERS[tab] || [];
        for (var i = 0; i < list.length; ++i) if (list[i][0] === filterKey && typeof list[i][3] === "function") return list[i][3];
        return null;
    }

    // 窄格子里只写名字，称号留给悬停提示
    function short(name) { return String(name || "").split(" ")[0]; }

    function rows(ui, m) {
        var out = [], s = ui.snapshot, extFilter = ui.filter ? customFilterFn(ui.tab, ui.filter) : null, i, k;
        function go(n, text) { return '<div class="pl-go" data-a="' + n + '">' + text + "</div>"; }
        function owner(uid) { var r = m.riderOf[uid]; return r ? short(m.byKey[r].who.name) : m.coffinOf[uid] ? "棺椁留营" : "仓库"; }
        if (ui.tab === "rider") for (i = 0; i < m.riders.length; ++i) {
            var r = m.riders[i], w = r.who, f = m.fit[r.key], rec = f.uid ? m.mounts[f.uid].rec : null, p = changedFit(ui, r.key) ? ui.cache[rideKey(r.key, f)] : w.preview;
            var mode = !rec ? (r.bro || w.canRide ? "步战" : "不能骑") : state(rec, p ? p.mode : f.rides ? "骑乘" : "步战");
            if (ui.filter === "riding" && !rec || ui.filter === "todo" && !(rec && (hurt(rec) || f.rides && p && !p.riding)) || extFilter && !extFilter(r, rec, s, m)) continue;
            out.push({ key: r.key, html: '<div class="pm-row' + (changedFit(ui, r.key) ? " is-new" : "") + '"><div class="pm-face">' + face(w) + "</div><b>" + esc(w.name) + "</b><s>" + esc(r.bro ? w.bgName : w.speciesName) + " · " + w.level + "级</s>" +
                (rec ? pic(rec.icon, "pm-mount" + (rec.wreck ? " is-dead" : "")) + bar(rec.dur, rec.durMax) : '<div class="pm-none">＋</div>') + '<em class="' + (rec && (hurt(rec) || f.rides && p && !p.riding) ? "is-bad" : "") + '">' + mode + "</em></div>" });
        }
        if (ui.tab === "mount") {
            if (s.pending.length && !extFilter) out.push({ html: '<div class="pm-row is-todo"><div class="pm-face">' + pic("ui/icons/bag.png") + "</div><b>仓库满，有 " + s.pending.length + " 件没放下</b><s>" + esc(s.pending.map(function (x) { return x.name; }).join("、")) + "</s>" + go(0, "领出来") + "</div>",
                act: [function (self) { self.runPaleMounts(ui, "onPaleMountsClaimPending", null); }] });
            if (!extFilter) for (i = 0; i < s.carrion.length; ++i) out.push(carrion(s.carrion[i]));
            for (i = 0; i < s.coffins.length; ++i) if (s.coffins[i].saddleTargetName && !s.coffins[i].boundMount && (!extFilter || extFilter(s.coffins[i], s, m))) out.push(pet(s.coffins[i]));
            for (k in m.mounts) {
                var x = m.mounts[k].rec, a = m.armors[m.armorOf[k]];
                if (ui.filter === "free" && m.riderOf[k] || ui.filter === "todo" && !hurt(x) || extFilter && !extFilter(x, s, m)) continue;
                out.push({ key: k, html: '<div class="pm-row' + (ui.now.riderOf[k] !== m.riderOf[k] || ui.now.armorOf[k] !== m.armorOf[k] ? " is-new" : "") + '"><div class="pm-face">' + pic(x.icon, x.wreck ? "is-dead" : "") + "</div><b>" + esc(x.givenName ? (x.isChamp ? "★ " : "") + x.givenName : x.name) + "</b><s>" + (x.givenName ? esc(x.baseName) + (x.wreck ? "残骸" : "") : (x.undead ? "亡灵" : "活物")) + " · " + esc(x.familyName) + " " + RANK[x.tier] +
                    (x.sizeLabel ? " · " + esc(x.sizeLabel) : "") + (x.variantName ? " · " + esc(x.variantName) : "") + " · " + (a ? esc(a.name) : "没披甲") + "</s>" + bar(x.dur, x.durMax) + '<em class="' + (hurt(x) ? "is-bad" : "") + '">' + esc(state(x, owner(k))) + "</em></div>", rec: x, free: !m.riderOf[k] });
            }
            out.sort(function (p, q) { return !p.rec ? (q.rec ? -1 : 0) : !q.rec ? 1 : p.rec.familyName === q.rec.familyName ? q.rec.tier - p.rec.tier || (p.rec.uid < q.rec.uid ? -1 : 1) : p.rec.familyName < q.rec.familyName ? -1 : 1; });
        }
        if (ui.tab === "armor") for (k in m.armors) {
            var y = m.armors[k], host = m.hostOf[k];
            if (ui.filter === "free" && host || extFilter && !extFilter(y, s, m)) continue;
            out.push({ key: k, html: '<div class="pm-row' + (ui.now.hostOf[k] !== host ? " is-new" : "") + '"><div class="pm-face">' + pic(y.icon) + "</div><b>" + esc(y.name) + "</b><s>" + esc(y.className) + "甲 · 给" + s.armorCatalog[y.armorID].families.map(function (f) { return family(ui, f).name; }).join("、") + "</s>" +
                bar(y.val, y.maxVal, true) + "<em>" + esc(host ? m.mounts[host].rec.name : "仓库") + "</em></div>" });
        }
        function carrion(c) {
            return { html: '<div class="pm-row is-todo"><div class="pm-face">' + pic(c.icon, "is-dead") + "</div><b>" + esc(c.name) + "的遗骸</b><s>还能放 " + c.daysLeft + " 天</s>" + go(0, "收殓") + go(1, "放弃") + "</div>", act: [
                function (self) { self.armPaleMounts(ui, "bury" + c.uid, "收殓" + c.name + "要 " + c.cost + "，得到" + c.becomes + "的残骸。再点一次就办。", function () { self.runPaleMounts(ui, "onPaleMountsCarrionResolve", { uid: c.uid, choice: "bury" }); }); },
                function (self) { self.armPaleMounts(ui, "drop" + c.uid, "放弃后" + c.name + "就没了，换回 " + c.remains + " 点防腐尸骸。再点一次就办。", function () { self.runPaleMounts(ui, "onPaleMountsCarrionResolve", { uid: c.uid, choice: "abandon" }); }); }
            ] };
        }
        function pet(c) {
            return { html: '<div class="pm-row' + (c.canSaddleAsMount ? " is-todo" : "") + '"><div class="pm-face">' + pic(c.icon) + "</div><b>" + esc(c.name) + "</b><s>" + (c.canSaddleAsMount ? "能上鞍，变成" + esc(c.saddleTargetName) : esc(c.saddleBlockReason || "现在不能上鞍")) + "</s>" + (c.canSaddleAsMount ? go(0, "上鞍") : "") + "</div>", act: [
                function (self) { self.armPaleMounts(ui, "saddle" + c.coffinKey, "给" + c.name + "上鞍要 " + c.saddleCostText + "，之后当坐骑用，可以再解鞍变回来。再点一次就办。", function () { self.runPaleMounts(ui, "onPaleMountsSaddlePet", { coffinKey: c.coffinKey, broId: c.holderBroID || null }); }); }
            ] };
        }
        return out;
    }

    function family(ui, id) { var f = ui.snapshot.families; for (var i = 0; i < f.length; ++i) if (f[i].id === id) return f[i]; return { name: id }; }
    function changedFit(ui, key) { var x = ui.now.fit[key], y = ui.m.fit[key]; return x.uid !== y.uid || x.rides !== y.rides || x.armor !== y.armor; }
    function rideKey(who, f) { return who + "|" + f.uid + "|" + f.armor + "|" + (f.rides ? 1 : 0); }

    // 换了安排以后的数值，向后台要一次就记住
    P.previewPaleRide = function (ui, who, f) {
        var self = this, key = rideKey(who, f), cache = ui.cache;
        if (cache[key] === undefined) {
            cache[key] = null;
            SQ.call(this.mSQHandle, "onPaleMountsRidePreview", [who, f.uid, f.armor, f.rides], function (p) {
                if (!p || ui.cache !== cache) return;
                cache[key] = p;
                self.drawPaleMounts(ui);
            });
        }
        return cache[key];
    };

    P.checkPaleMounts = function (ui) {
        var self = this, seq = ui.seq = (ui.seq || 0) + 1;
        ui.check = null;
        if (dirty(ui)) SQ.call(this.mSQHandle, "onPaleMountsPreview", payload(ui), function (r) {
            if (ui.seq !== seq) return;
            ui.check = r;
            self.drawPaleMountsFoot(ui);
        });
    };

    P.drawPaleMountsFoot = function (ui) {
        if (!ui.snapshot) return;
        var c = ui.check, res = ui.snapshot.resources, any = dirty(ui), bad = c && !c.ok, list = any ? changes(ui) : [], html = "", tip = [], i;
        for (i = 0; i < list.length; ++i) { html += (i ? "；" : "") + (list[i].bad ? '<i class="is-bad">' + esc(list[i].text) + "</i>" : esc(list[i].text)); tip.push(list[i].text); }
        html = any ? '<p data-tip="' + esc(tip.join("；")) + '"><b>要改动</b>' + html + "</p>" : "<p><b>坐骑整备</b>选人后试配坐骑或鞍甲，点「确定」生效。</p>";
        var cost = [];
        if (c && c.cost.chains) cost.push(c.cost.chains + " 根缚魂锁链");
        if (c && c.cost.jade) cost.push(c.cost.jade + " 枚古代魂玉");
        if (c && c.cost.money) cost.push(c.cost.money + " 克朗");
        html += "<p>" + (ui.say1 ? '<i class="' + (ui.sayBad ? "is-bad" : "is-good") + '">' + esc(ui.say1) + "</i>" : bad ? '<i class="is-bad">' + esc(c.errors[0]) + "</i>" :
            "仓库空位 " + res.EmptySlots + (c && c.netStashDelta ? " → " + c.emptySlotsAfter : "") + (cost.length ? "　花费 " + cost.join("、") : "")) + "</p>";
        ui.say.html(html);
        ui.btns.filter("[data-do=undo]").toggleClass("is-off", !any);
        ui.btns.filter("[data-do=apply]").toggleClass("is-off", !any || !c || bad);
    };

    // ---------------- 右边 ----------------

    var ROWS = [
        ["坐骑耐久", function (p) { return p.hasMount ? p.dur : null; }, 1, function (v, p) { return v + "/" + p.durMax; }],
        ["鞍甲甲值", function (p) { return p.hasMount ? p.armor : null; }, 1, function (v, p) { return p.armorMax ? v + "/" + p.armorMax : "没披"; }],
        ["替骑手挡伤", function (p) { return p.riding ? p.share : null; }, 1, function (v) { return v + "%"; }],
        ["冲锋最远", function (p) { return p.chargeRange || null; }, 1, function (v) { return v + " 格"; }],
        ["最远冲撞伤害", function (p) { return p.ramMax || null; }, 1, String],
        ["坐骑冲锋疲劳", function (p) { return p.chargeFatigue || null; }, -1, String],
        ["主动值", function (p) { return p.initDelta; }, 1, signed],
        ["坐骑疲劳值上限", function (p) { return p.riding ? p.mountFatMax : null; }, 1, String],
        ["触及距离", function (p) { return p.reachBonus; }, 1, signed]
    ];

    function compare(now, next) {
        var rowsHtml = "", shown = 0;
        for (var i = 0; i < ROWS.length; ++i) {
            var r = ROWS[i];
            if (r[4] && !r[4](now, next)) continue;
            ++shown;
            var a = r[1](now), b = next ? r[1](next) : null, d = (next && typeof a === "number" && typeof b === "number" && r[2] !== 0) ? b - a : null;
            rowsHtml += "<div><span>" + r[0] + "</span><b>" + (a === null ? "—" : r[3](a, now)) + "</b>" + (next ? "<u>" + (b === null ? "—" : r[3](b, next)) + '</u><i class="' + (d !== null && d * r[2] > 0 ? "is-good" : d !== null && d * r[2] < 0 ? "is-bad" : "") + '">' + (d === null ? "" : d === 0 ? "不变" : signed(d)) + "</i>" : "") + "</div>";
        }
        return '<div class="pm-cmp' + (next ? " is-two" : "") + (shown > 10 ? " is-flight-cmp" : (shown > 9 ? " is-size-cmp" : "")) + '">' + rowsHtml + "<p>" + (next ? "左边是现在，右边是换后" : "") + "</p></div>";
    }

    function individualInfo(rec) {
        if (!rec || !rec.individualTraits) return "";
        var out = '<div class="pm-story"><div class="pm-history"><b>个体特性</b>　' + esc(rec.history) + '</div>';
        if (rec.career) {
            out += '<div class="pm-career-button"><img src="' + Path.GFX + 'ui/fh/career.png"/><b>履历与命名</b></div>' +
                   '<div class="pm-career" style="display:none">';
            out += '<div class="pm-naming"><input type="text" maxlength="10" /><span>保存名字</span><div>最多 10 个字，留空恢复原名</div></div>';
            for (var j = 0; j < rec.career.length; ++j) out += '<div class="pm-fact">' + esc(rec.career[j]) + '</div>';
            out += '</div>';
        }
        if (!rec.individualTraits.length) out += '<div class="pm-character">尚无个体特性</div>';
        for (var i = 0; i < rec.individualTraits.length; ++i) {
            var d = rec.individualTraits[i], label = d.train === 2 ? "魂炉重塑" : "调训";
            out += '<div class="pm-character">';
            if (d.train && !rec.wreck) out += '<div class="pm-train" data-train="' + esc(d.key) + '" data-tip="' +
                esc(label + "祛除「" + d.name + "」，花费 " + rec.trainingCost + "。每匹限一次，祛除后不补抽。") + '">' + label + '</div>';
            out += '<b style="color:' + (["#95e8a6", "#e7bb67", "#ff9180"][d.polarity] || "#ead7a9") + '">【' + esc(d.name) + '】</b>' + esc(d.text) + '</div>';
        }
        return out + "</div>";
    }
    function mountDescOf(ui, rec) {
        return !rec ? "" : (rec.description || (ui.snapshot && ui.snapshot.mountCatalog && ui.snapshot.mountCatalog[rec.mountID] ? ui.snapshot.mountCatalog[rec.mountID].description : "") || "");
    }

    function armorDescOf(ui, a) {
        return !a ? "" : (a.description || (ui.snapshot && ui.snapshot.armorCatalog && ui.snapshot.armorCatalog[a.armorID] ? ui.snapshot.armorCatalog[a.armorID].description : "") || "");
    }

    function slot(key, on, icon, name, sub, off, tip) {
        return '<div class="pm-slot' + (on ? " is-on" : "") + (off ? " is-off" : "") + '" data-s="' + key + '"' + (tip ? ' data-tip="' + esc(tip) + '"' : "") + ">" + (icon || '<div class="pm-none">＋</div>') + "<b>" + esc(name) + "</b><s>" + esc(sub) + "</s></div>";
    }

    // 图标按个数排成一列或两列，剩下的宽度都给说明；说明先写概况，再写好处，最后写代价
    function about(p, perks, lore) {
        var n = p.skills.length, html = '<div class="pl-h">' + (p.riding ? "骑上去之后" : "出战方式") + (perks && perks.length ? "<small>骑术：" + perks.join("、") + "</small>" : "") + '</div><div class="pm-skills' + (n > 3 ? " is-two" : "") + '">', i, k;
        for (i = 0; i < p.skills.length; ++i) html += '<div class="' + (p.skills[i].on ? "" : "is-off") + '" data-tip="' + esc((p.skills[i].on ? "能用「" : "不能用「") + p.skills[i].name + "」：" + p.skills[i].tip) + '">' + pic(p.skills[i].icon) + "</div>";
        html += '</div><div class="pl-scroll pm-notes' + (!n ? " is-wide" : n > 3 ? " is-far" : "") + '">' + (lore ? '<div class="pm-lore">' + esc(lore).replace(/\n/g, "<br/>") + "</div>" : "") + '<div class="' + (p.notes.length > 7 ? "pm-cols" : "") + '">';
        for (k = 0; k < 3; ++k) for (i = 0; i < p.notes.length; ++i) if ((p.notes[i].kind === "good" ? 1 : p.notes[i].kind === "bad" ? 2 : 0) === k)
            html += '<p class="' + (p.notes[i].kind ? "is-" + p.notes[i].kind : "") + '">' + esc(p.notes[i].text) + "</p>";
        return html + "</div></div>";
    }

    P.drawPaleMountsCard = function (ui) {
        var key = ui.sel[ui.tab];
        ui.turnPage = null;
        ui.card.empty();
        if (!key) return;
        if (ui.tab === "rider") this.drawPaleRider(ui, ui.m.byKey[key]);
        else if (ui.tab === "mount") this.drawPaleMount(ui, key);
        else this.drawPaleArmor(ui, key);
    };

    P.fillPaleMountsCard = function (ui, d) {
        var self = this, html = '<div class="pm-show"><div class="pale-m-card"><div class="pale-m-head"><div class="pale-m-portrait">' + d.face + '</div></div></div></div><div class="pm-who"><b>' + esc(d.name) + "</b><s>" + d.sub + "</s>" + (d.slots || "") + "</div>" + d.table + '<div class="pm-about">' + d.about + '</div><div class="pm-pickbar"></div><div class="pm-picks"></div><div class="pm-acts"></div>';
        ui.card.html(html);
        if (d.rec) {
            if (d.name && d.name.length > 9) ui.card.find(".pm-who > b").addClass("pm-long-name");
            var holder = ui.card.find(".pm-notes");
            holder.prepend(individualInfo(d.rec));
            holder.find(".pm-career-button").on("click", function () {
                var box = holder.find(".pm-career");
                box.toggle();
                $(this).find("b").text(box.is(":visible") ? "收起履历" : "履历与命名");
            });
            var input = holder.find(".pm-naming input").val(d.rec.givenName || "");
            input.on("keypress keydown keyup", function (e) { e.stopPropagation(); });
            holder.find(".pm-naming span").on("click", function () {
                if (ui.applying) return;
                self.runPaleMounts(ui, "onPaleMountsRename", {uid:d.rec.uid, name:input.val(), epoch:ui.snapshot.epoch});
            });
            holder.find(".pm-train").on("click", function () {
                var key = $(this).attr("data-train"), rec = d.rec, opt;
                for (var j = 0; j < rec.individualTraits.length; ++j)
                    if (rec.individualTraits[j].key === key) opt = rec.individualTraits[j];
                if (!opt || !opt.train || ui.applying) return;
                if (dirty(ui)) { self.sayPaleMounts(ui, "请先确定或撤销整备改动。", true); return; }
                self.armPaleMounts(ui, "train|" + rec.uid + "|" + key, "花费 " + rec.trainingCost +
                    " 祛除「" + opt.name + "」，每匹限一次。再点一次确认。", function () {
                        self.runPaleMounts(ui, "onPaleMountsTrain", { uid: rec.uid, key: key, epoch: ui.snapshot.epoch });
                    });
            });
        }
        if (d.rec || d.portrait) this.mpShowcase(ui.card.find(".pale-m-card"), ui.snapshot, d.rec, d.armor, d.rides, d.portrait, !!d.spectral, d.hand, d.lift, d.pose, ui);
        ui.card.find(".pm-slot").on("click", function () {
            if ($(this).hasClass("is-off")) return;
            ui.strip[ui.tab] = $(this).attr("data-s");
            ui.page = -1;
            ui.blocked = false;
            ui.armed = "";
            ui.say1 = "";
            ui.leaving = false;
            self.drawPaleMounts(ui);
        });
        var acts = ui.card.find(".pm-acts");
        for (var i = 0; i < d.acts.length; ++i) if (d.acts[i]) $('<div class="pl-act"/>').text(d.acts[i][0]).toggleClass("is-right", !!d.acts[i][2]).on("click", d.acts[i][1]).appendTo(acts);
    };

    // 能点的在前，点不了的收起来，要看再展开
    P.drawPalePicks = function (ui, title, list, none) {
        var self = this, box = ui.card.find(".pm-picks"), barEl = ui.card.find(".pm-pickbar"), off = 0, i;
        for (i = 0; i < list.length; ++i) if (list[i].block) ++off;
        if (!ui.blocked) list = list.filter(function (x) { return !x.block; });
        list.sort(function (a, b) { return !!a.block - !!b.block || b.rank - a.rank || (a.id < b.id ? -1 : 1); });
        var pages = Math.max(1, Math.ceil(list.length / PER));
        if (ui.page < 0) for (i = ui.page = 0; i < list.length; ++i) if (list[i].on) ui.page = Math.floor(i / PER);
        ui.page = Math.min(ui.page, pages - 1);
        barEl.html("<b>" + title + "</b>" + (off ? '<div class="pm-chip' + (ui.blocked ? " is-on" : "") + '">' + (ui.blocked ? "收起不能用的" : "显示不能用的 " + off) + "</div>" : "") +
            (pages > 1 ? '<em><i class="pm-turn is-back"></i>' + (ui.page + 1) + " / " + pages + '<i class="pm-turn"></i></em>' : ""));
        ui.turnPage = function (n) { var to = Math.max(0, Math.min(pages - 1, ui.page + n)); if (to !== ui.page) { ui.page = to; ui.armed = ""; ui.say1 = ""; ui.leaving = false; self.drawPaleMountsCard(ui); self.drawPaleMountsFoot(ui); } };
        barEl.find(".pm-chip").on("click", function () { ui.blocked = !ui.blocked; ui.page = 0; ui.armed = ""; ui.say1 = ""; ui.leaving = false; self.drawPaleMountsCard(ui); self.drawPaleMountsFoot(ui); });
        barEl.find(".pm-turn").on("click", function () { ui.turnPage($(this).hasClass("is-back") ? -1 : 1); });
        var html = "";
        for (i = ui.page * PER; i < Math.min(list.length, (ui.page + 1) * PER); ++i) {
            var x = list[i], tipText = x.block && x.tip ? x.block + "\n" + x.tip : (x.block || x.tip || "");
            html += '<div class="pm-pick' + (x.on ? " is-on" : "") + (x.block ? " is-off" : "") + '" data-i="' + i + '"' + (tipText ? ' data-tip="' + esc(tipText) + '"' : "") + ">" + x.icon + "<b>" + esc(x.name) + "</b><s>" + esc(x.sub) + "</s><i" + (x.taken ? ' class="is-taken"' : "") + ">" + esc(x.block || x.foot) + "</i></div>";
        }
        box.html(html || '<div class="pl-none">' + none + "</div>").children(".pm-pick").on("click", function () {
            var x = list[+$(this).attr("data-i")];
            if (ui.applying || x.block || x.on) return;
            if (x.immediate) {
                ui.leaving = false;
                x.go();
                return;
            }
            ui.say1 = "";
            ui.armed = "";
            ui.leaving = false;
            x.go();
            self.drawPaleMounts(ui);
        });
    };

    function edit(self, ui, go) { return function () { ui.say1 = ""; ui.armed = ""; ui.leaving = false; go(); self.drawPaleMounts(ui); }; }

    function mountPicks(ui, r) {
        var m = ui.m, out = [], fit = m.fit[r.key];
        function add(uid) {
            var rec = m.mounts[uid].rec, holder = m.riderOf[uid], mDesc = (rec.traitTags ? rec.traitTags + "\n" : "") + mountDescOf(ui, rec), hTip = holder && uid !== fit.uid ? m.byKey[holder].who.name + "骑着，换过来以后对方改为步战" : "";
            out.push({ id: uid, icon: pic(rec.icon, rec.wreck ? "is-dead" : ""), name: rec.name, sub: (rec.variantName ? rec.variantName + " · " : "") + RANK[rec.tier] + " · " + rec.dur + "/" + rec.durMax, rank: rec.tier * 1000 + rec.durMax, on: uid === fit.uid,
                foot: uid === fit.uid ? (uid === ui.now.fit[r.key].uid ? "现在骑着" : "换成它") : holder ? short(m.byKey[holder].who.name) + "骑着" : "仓库", tip: hTip && mDesc ? hTip + "\n" + mDesc : (hTip || mDesc), taken: holder && uid !== fit.uid,
                block: uid === fit.uid ? "" : rideBlock(r, rec), go: function () { giveMount(ui, r.key, uid); } });
        }
        for (var k in m.mounts) if (m.mounts[k].loc !== "cof" || k === fit.uid || r.who.parkedMount && k === r.who.parkedMount.uid) add(k);
        return out;
    }

    function armorPicks(ui, uid) {
        var m = ui.m, rec = m.mounts[uid].rec, out = [];
        function add(k) {
            var a = m.armors[k], host = m.hostOf[k];
            out.push({ id: k, icon: pic(a.icon), name: a.name, sub: a.className + "甲 · " + a.val + "/" + a.maxVal, rank: a.maxVal, on: host === uid, foot: host === uid ? "披着" : host ? m.mounts[host].rec.name + "披着" : "仓库",
                tip: armorDescOf(ui, a), taken: host && host !== uid, block: host === uid ? "" : armorBlock(ui, rec, a), go: function () { giveArmor(ui, uid, k); } });
        }
        for (var k in m.armors) if (!m.armors[k].locked || m.hostOf[k] === uid) add(k);
        return out;
    }

    P.drawPaleRider = function (ui, r) {
        var self = this, m = ui.m, w = r.who, f = m.fit[r.key], o = ui.now.fit[r.key], rec = f.uid ? m.mounts[f.uid].rec : null, a = f.armor ? m.armors[f.armor] : null;
        var now = w.preview, next = changedFit(ui, r.key) ? this.previewPaleRide(ui, r.key, f) : null, p = next || now, perks = [];
        if (w.hasCombat) perks.push("骑战");
        if (w.hasArchery) perks.push("骑射");
        if (w.hasTrample) perks.push("践踏");
        if (w.hasWheel) perks.push("回马");
        if (w.hasHooves) perks.push("铁蹄");
        var can = r.bro || w.canRide, strip = f.uid || ui.strip.rider !== "armor" ? ui.strip.rider : "mount";
        var mine = o.uid ? m.mounts[o.uid].rec : null, oldArmor = o.armor && mine && !mine.armorLocked ? m.armors[o.armor] : null;
        var move = oldArmor && f.uid && f.uid !== o.uid && f.armor !== o.armor && !armorBlock(ui, rec, oldArmor);
        var limNames = [], fi;
        for (fi = 0; fi < (ui.snapshot.families || []).length; ++fi) if (ui.snapshot.families[fi].limitWeight) limNames.push(ui.snapshot.families[fi].name);
        var limTip = limNames.length ? limNames.join("、") : "狼、鬣狗、蛛魔、地狱犬";
        this.fillPaleMountsCard(ui, {
            face: face(w), portrait: w.figure ? Path.PROCEDURAL + w.figure : "", pose: w.pose, rec: rec, armor: a, rides: f.rides && p.riding, spectral: w.isSpectral || w.isGhost, hand: w.reinHand, lift: [w.liftX || 0, w.liftY || 0],
            name: w.name, sub: esc(r.bro ? w.bgName : w.speciesName + " · " + w.role) + " · " + w.level + "级<br/>甲重 " + w.weight + (w.weight > 30 ? '<i class="is-bad" data-tip="甲重超过 30：骑不了' + esc(limTip) + '，骑马也算重骑">（偏重）</i>' : "") + (w.loadWeight != null && w.loadWeight !== w.weight ? ' · <span data-tip="全身装备与背包总负重（含饰品栏的宠物），用于坐骑疲劳值上限与铁蹄冲撞">负重 ' + w.loadWeight + "</span>" : ""),
            slots: slot("mount", strip === "mount", rec && pic(rec.icon), rec ? rec.name : "没有坐骑", rec ? (rec.variantName ? rec.variantName + " · " : "") + RANK[rec.tier] + "阶" + (rec.sizeLabel ? " · 体型 " + rec.sizeLabel : "") + " · 耐久 " + p.dur + "/" + p.durMax : can ? "点下面挑一匹" : w.rideBlockReason || "骑不了马", false, rec ? rec.name + "\n" + mountDescOf(ui, rec) : "") +
                slot("armor", strip === "armor", a && pic(a.icon), a ? a.name : "没披鞍甲", a ? a.className + "甲 " + a.val + "/" + a.maxVal : rec ? "点这里挑一件" : "先要有坐骑", !rec, a ? a.name + "\n" + armorDescOf(ui, a) : ""),
            table: compare(now, next), about: about(p, perks, strip === "armor" && a ? armorDescOf(ui, a) : mountDescOf(ui, rec)),
            acts: [
                rec && [f.rides ? "改为步战" : "骑上去", edit(self, ui, function () { seat(ui, m, r, f.uid, f.armor, !f.rides); })],
                a && !a.locked && !(rec && rec.armorLocked) && [ "卸下鞍甲", edit(self, ui, function () { giveArmor(ui, f.uid, ""); })],
                rec && [w.originalMountLocked && f.uid === o.uid ? "原骑留营" : "卸下坐骑", edit(self, ui, function () { takeOff(ui, r.key); })],
                move && ["换上旧鞍甲", edit(self, ui, function () { giveArmor(ui, f.uid, o.armor); })],
                rec && rec.isPetOrigin && f.uid === o.uid && r.bro && ["解鞍变回宠物", function () { self.runPaleMounts(ui, "onPaleMountsUnsaddlePet", { mountUid: rec.uid, broId: w.id }); }]
            ]
        });
        if (!can) return;
        if (strip === "armor") this.drawPalePicks(ui, "可以换的鞍甲", armorPicks(ui, f.uid), "没有它能披的鞍甲。");
        else if (w.isLich && !w.hasLichSteed && w.lichRecallAvailable) this.drawPalePicks(ui, "可以换的坐骑", mountPicks(ui, r).concat(lichPicks(self, ui, w)), "没有能骑的坐骑。");
        else this.drawPalePicks(ui, "可以换的坐骑", mountPicks(ui, r), "没有能骑的坐骑。");
    };

    // 尸妖王可以拿随葬品召回生前的战马
    function lichPicks(self, ui, w) {
        return w.lichRecallOptions.map(function (o) {
            var favWarn = o.needsFavConfirm ? "（含已收藏物品，召回将一并消耗）" : "";
            return { id: o.key, immediate: true, icon: pic("skills/pale_mounted_status.png"), name: "召回旧骑", sub: o.name.replace(/（.*$/, "") + " ×" + o.need, rank: 0, foot: "现有 " + o.held + (o.needsFavConfirm ? "，含收藏" : ""), block: o.canPay ? "" : "随葬品不够：" + o.name + " ×" + o.need + "，现有 " + o.held,
                go: function () {
                    self.armPaleMounts(ui, "lich" + o.key, "献上 " + o.need + " 件" + o.name + favWarn + "，召回" + w.name + "生前的战马并配发重骑士枪（原单手武器留于背包备用）。再点一次就办。", function () {
                        self.runPaleMounts(ui, "onPaleMountsLichRecall", { coffinKey: w.coffinKey, groupKey: o.key, includeFavorites: !!o.needsFavConfirm });
                    });
                } };
        });
    }

    P.drawPaleMount = function (ui, uid) {
        var self = this, m = ui.m, x = m.mounts[uid], rec = x.rec, owner = m.riderOf[uid] ? m.byKey[m.riderOf[uid]] : null, a = m.armorOf[uid] ? m.armors[m.armorOf[uid]] : null;
        var who = owner ? owner.key : (m.coffinOf[uid] || ""), f = owner ? m.fit[who] : { uid: uid, armor: m.armorOf[uid] || "", rides: true };
        var same = ui.now.riderOf[uid] === m.riderOf[uid] && (ui.now.armorOf[uid] || "") === f.armor, base = owner ? owner.who.preview : rec.preview;
        var next = same && base ? null : this.previewPaleRide(ui, who, f), now = same && base ? base : next;
        var strip = ui.strip.mount, loose = x.loc !== "bro" || owner;
        this.fillPaleMountsCard(ui, {
            face: pic(rec.icon), rec: rec, armor: a, rides: true, portrait: "", name: rec.givenName ? (rec.isChamp ? "★ " : "") + rec.givenName : rec.name,
            sub: (rec.givenName ? esc(rec.baseName) + (rec.wreck ? "残骸" : "") + " · " : "") + (rec.undead ? "亡灵" : "活物") + " · " + esc(rec.familyName) + " · " + RANK[rec.tier] + "阶" + (rec.sizeLabel ? " · 体型 " + esc(rec.sizeLabel) : "") + (rec.variantName ? " · 外观：" + esc(rec.variantName) : "") + "<br/>价值 " + rec.value + " 克朗" + (rec.isPetOrigin ? " · 宠物上鞍而来" : ""),
            slots: slot("rider", strip === "rider", owner && face(owner.who), owner ? owner.who.name : m.coffinOf[uid] ? "棺椁留营" : "没人骑", owner ? (f.rides ? "骑着它" : "步战，留营") : rec.wreck ? "先修好才能骑" : m.coffinOf[uid] ? "到骑手页启用" : "点下面挑一个人") +
                slot("armor", strip === "armor", a && pic(a.icon), a ? a.name : "没披鞍甲", a ? a.className + "甲 " + a.val + "/" + a.maxVal : "点这里挑一件", !loose, a ? a.name + "\n" + armorDescOf(ui, a) : ""),
            table: now ? compare(now, null) : "", about: now ? about(now, null, strip === "armor" && a ? armorDescOf(ui, a) : mountDescOf(ui, rec)) : (mountDescOf(ui, rec) ? '<div class="pl-h">出战方式</div><div class="pl-scroll pm-notes is-wide"><div class="pm-lore">' + esc(mountDescOf(ui, rec)).replace(/\n/g, "<br/>") + "</div></div>" : ""),
            acts: [
                a && loose && !a.locked && !rec.armorLocked && ["卸下鞍甲", edit(self, ui, function () { giveArmor(ui, uid, ""); })],
                owner && x.loc !== "cof" && ["卸下坐骑", edit(self, ui, function () { takeOff(ui, who); })],
                rec.canUnsaddle && !owner && ["解鞍变回宠物", function () { self.runPaleMounts(ui, "onPaleMountsUnsaddlePet", { mountUid: uid, broId: null }); }],
                rec.wreck && rec.undead && ui.snapshot.resources.IsPaleOrigin && ["去工坊修", function () { if (dirty(ui)) self.sayPaleMounts(ui, "先点「确定」或「撤销」，再去工坊。", true); else self.goPaleLedger("x_mount_repair", 0, ""); }, true]
            ]
        });
        if (strip === "armor") this.drawPalePicks(ui, "可以披的鞍甲", armorPicks(ui, uid), "没有它能披的鞍甲。");
        else if (x.loc === "cof") this.drawPalePicks(ui, "棺椁坐骑", [], "请在骑手页安排出战或留营。");
        else this.drawPalePicks(ui, "能骑它的人", m.riders.map(function (r, i) {
            var g = m.fit[r.key], mine = g.uid ? m.mounts[g.uid].rec.name : "";
            return { id: r.key, icon: face(r.who), name: short(r.who.name), tip: r.who.name, sub: (r.bro ? r.who.bgName : r.who.speciesName) + " " + r.who.level + "级", rank: -i, on: g.uid === uid, foot: g.uid === uid ? "骑着它" : mine ? "现骑" + mine : "步战",
                block: g.uid === uid ? "" : rideBlock(r, rec), go: function () { giveMount(ui, r.key, uid); } };
        }), "没有人骑得了它。");
    };

    P.drawPaleArmor = function (ui, uid) {
        var self = this, m = ui.m, a = m.armors[uid], d = ui.snapshot.armorCatalog[a.armorID], host = m.hostOf[uid], notes = "", list = [], i, k;
        var facts = [["甲值", a.val + "/" + a.maxVal], ["坐骑疲劳值上限", d.fatiguePenalty ? "−" + d.fatiguePenalty : "不变"], ["坐骑冲锋疲劳", d.chargeFatigue ? signed(d.chargeFatigue) : "不变"], ["冲锋距离", d.chargeRange ? signed(d.chargeRange) + " 格" : "不变"], ["主动值", d.initiative ? signed(d.initiative) : "不变"], ["坐骑阶位", RANK[d.minTier] + " 阶起"], ["价值", d.value + " 克朗"]];
        for (i = 0; i < d.traits.length; ++i) notes += '<p class="is-good">' + esc(d.traits[i]) + "</p>";
        var table = '<div class="pm-cmp">';
        for (i = 0; i < facts.length; ++i) table += "<div><span>" + facts[i][0] + "</span><b>" + facts[i][1] + "</b></div>";
        for (k in m.mounts) if (m.coffinOf[k] || m.riderOf[k] || m.mounts[k].loc === "stash") (function (k) {
            var rec = m.mounts[k].rec, on = m.armors[m.armorOf[k]];
            list.push({ id: k, icon: pic(rec.icon, rec.wreck ? "is-dead" : ""), name: rec.name, sub: m.riderOf[k] ? short(m.byKey[m.riderOf[k]].who.name) : m.coffinOf[k] ? "棺椁留营" : "仓库", rank: rec.tier * 1000 + rec.durMax, on: host === k, foot: host === k ? "披着" : on ? "现披" + on.name : "没披甲",
                block: host === k ? "" : armorBlock(ui, rec, a), go: function () { giveArmor(ui, k, uid); } });
        }(k));
        var armorLore = armorDescOf(ui, a);
        this.fillPaleMountsCard(ui, {
            face: pic(a.icon), name: a.name, sub: a.className + "甲 · 给" + d.families.map(function (f) { return family(ui, f).name; }).join("、") + "<br/>" + (host ? esc(m.mounts[host].rec.name) + "披着" : "在仓库"),
            table: table + "</div>", about: '<div class="pl-h">披上之后</div><div class="pl-scroll pm-notes is-wide">' + (armorLore ? '<div class="pm-lore">' + esc(armorLore).replace(/\n/g, "<br/>") + "</div>" : "") + (notes || "<p>没有特别的本事。</p>") + "</div>",
            acts: [host && !a.locked && (m.coffinOf[host] || m.riderOf[host] || m.mounts[host].loc === "stash") && ["卸下来", edit(self, ui, function () { giveArmor(ui, host, ""); })]]
        });
        if (!a.locked) this.drawPalePicks(ui, "能披它的坐骑", list, "没有坐骑能披它。");
    };

    P.PaleMountsExt = { ROWS: ROWS, FILTERS: FILTERS };
}());

/* Sync currently selected CharacterScreen brother for Stash mount ride-eligibility tooltip warnings. */
(function () {
    "use strict";

    function selectedBroId(ds) {
        if (!ds || typeof ds.getSelectedBrother !== "function") return null;
        var bro = ds.getSelectedBrother();
        if (!bro || typeof bro !== "object") return null;
        var idKey = (typeof CharacterScreenIdentifier !== "undefined" && CharacterScreenIdentifier.Entity && CharacterScreenIdentifier.Entity.Id)
            ? CharacterScreenIdentifier.Entity.Id : "id";
        return (idKey in bro) ? bro[idKey] : null;
    }

    function notifySelectedBro(ds) {
        if (!ds || !ds.mSQHandle) return;
        SQ.call(ds.mSQHandle, "onPaleSelectedBrotherChanged", selectedBroId(ds));
    }

    if (typeof CharacterScreenDatasource !== "undefined") {
        var origLoadBros = CharacterScreenDatasource.prototype.loadBrothersList;
        CharacterScreenDatasource.prototype.loadBrothersList = function (_data, _withoutNotify) {
            var res = origLoadBros.call(this, _data, _withoutNotify);
            if (!this.mIsTacticalMode) notifySelectedBro(this);
            return res;
        };

        var origSetSelIdx = CharacterScreenDatasource.prototype.setSelectedBrotherIndex;
        CharacterScreenDatasource.prototype.setSelectedBrotherIndex = function (_rosterPosition, _withoutNotify) {
            origSetSelIdx.call(this, _rosterPosition, _withoutNotify);
            if (!this.mIsTacticalMode) notifySelectedBro(this);
        };
    }

    if (typeof TooltipModule !== "undefined" && TooltipModule.prototype && typeof TooltipModule.prototype.notifyBackendQueryTooltipData === "function") {
        var origQueryTooltip = TooltipModule.prototype.notifyBackendQueryTooltipData;
        TooltipModule.prototype.notifyBackendQueryTooltipData = function (_data, _callback) {
            if (_data && _data.contentType === "ui-item" && _data.itemOwner === "character-screen-inventory-list-module.stash"
                && (_data.entityId === undefined || _data.entityId === null)
                && typeof Screens !== "undefined" && Screens.WorldCharacterScreen && Screens.WorldCharacterScreen.mDataSource) {
                var broId = selectedBroId(Screens.WorldCharacterScreen.mDataSource);
                if (broId !== null) {
                    return origQueryTooltip.call(this, {
                        contentType: _data.contentType,
                        itemId: _data.itemId,
                        itemOwner: _data.itemOwner,
                        entityId: broId
                    }, _callback);
                }
            }
            return origQueryTooltip.call(this, _data, _callback);
        };
    }
}());
