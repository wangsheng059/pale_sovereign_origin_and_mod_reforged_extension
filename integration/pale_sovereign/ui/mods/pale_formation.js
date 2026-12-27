// One screen-owned draft. All choices are validated in Squirrel.
(function () {
    "use strict";
    if (typeof TacticalScreen === "undefined") return;
    var proto = TacticalScreen.prototype;
    var oldHide = proto.hide, oldDestroy = proto.destroyDIV, oldPreview = proto.paleChargePreview;
    proto.paleChargePreview = function (data) {
        if (this.pf && this.pf.phase !== "single") return;
        oldPreview.call(this, data);
        if (this.pf && this.mPaleChargeHud) this.mPaleChargeHud.addClass("pf-offset");
    };
    function send(self, cmd, value, rev) {
        if (self.mSQHandle && self.pf) SQ.call(self.mSQHandle, "onPaleFormation", {cmd:cmd, value:value || 0, rev:rev});
    }
    function group(parent, style, text) {
        var e = $("<div>").addClass(style).appendTo(parent);
        if (text) e.text(text);
        return e;
    }
    function map(self, cam) {
        var d = self.pf;
        if (!d || !self.pfMap || !cam) return;
        var w = window.innerWidth, h = window.innerHeight, sx = w / (cam.right - cam.x), sy = h / (cam.bottom - cam.y);
        var root = self.pfMap.empty(), pins = [];
        function x(p) { return (p.x - cam.x) * sx; }
        function y(p) { return (p.y - cam.y) * sy; }
        function pin(p, lift, label, style, cmd, id) {
            var px = x(p), py = y(p) - lift * Math.abs(sy);
            for (var j = 0; j < pins.length; ++j) {
                if (Math.abs(pins[j].x - px) < 38 && Math.abs(pins[j].y - py) < 28) px += 39;
            }
            pins.push({x:px,y:py});
            group(root, "pf-pin " + style, label).css({left:px,top:py}).on("click",function () { send(self,cmd,id,d.rev); });
        }
        function draw(points, style) {
            for (var j = 1; j < points.length; ++j) {
                var a = points[j-1], b = points[j], dx = x(b)-x(a), dy = y(b)-y(a);
                group(root,"pf-line " + style).css({left:x(a),top:y(a),width:Math.sqrt(dx*dx+dy*dy),transform:"rotate("+Math.atan2(dy,dx)+"rad)"});
            }
        }
        $.each(d.rows, function (i,r) {
            if (!r.pos || r.skip) return;
            var bad = r.reason && (r.target || r.old.length || d.phase === "pause" || r.reason.indexOf("选择") < 0);
            var style = bad ? "pf-bad" : (r.id === d.focus ? "pf-current" : "");
            draw(r.old,"pf-old");
            draw(r.path,style);
            if (r.path.length) pin(r.path[r.path.length-1],0,""+r.number,"pf-land "+style,"focus",r.id);
            var badge = r.id === d.lead ? "首" : (bad ? "！" : (r.active ? String(r.number) : "＋"));
            pin(r.pos,d.mode === "ground" ? 178 : 200,"»"+badge+"«",style + (r.active ? "" : " pf-glow"),
                d.phase === "pause" || r.id === d.lead ? "focus" : "toggle",r.id);
        });
    }
    proto.paleFormationCamera = function (cam) { map(this,cam); };
    proto.paleFormation = function (d) {
        var self = this, scroll = self.pfBox ? self.pfBox.find(".pf-list").scrollTop() : 0;
        self.pf = d;
        if (self.pfBox) self.pfBox.remove();
        if (self.pfMap) self.pfMap.remove();
        if (self.pfKey) window.removeEventListener("keydown",self.pfKey,true);
        if (self.mPaleChargeHud) self.mPaleChargeHud.removeClass("pf-offset");
        if (!d) return;
        var draft = d.phase === "draft", pause = d.phase === "pause", single = d.phase === "single";
        var name = d.mode === "air" ? "空中截击" : (d.mode === "dive" ? "对地俯冲" : "地骑冲锋");
        var box = self.pfBox = group($("body"),"pf-box"+(single ? " pf-single" : ""));
        function button(parent, text, cmd, value, style, disabled) {
            var btn = $("<span>").addClass("pf-btn "+(style || "")).text(text).appendTo(parent);
            if (disabled) btn.addClass("pf-disabled");
            else btn.on("click",function (ev) { ev.stopPropagation(); send(self,cmd,value,d.rev); });
            return btn;
        }
        var top = group(box,"pf-top");
        if (single || draft) {
            button(top,"单骑","single",0,single ? "pf-on" : "");
            button(top,"编队 · "+d.ready+" 骑就绪","draft",0,draft ? "pf-on" : "");
            if (single) {
                if (d.ready < 3) {
                    var reasons = [];
                    $.each(d.rows,function(i,r) {
                        if (!r.allowed && r.reason && reasons.indexOf(r.reason) < 0) reasons.push(r.reason);
                    });
                    var hint = reasons.length ? "  " + reasons[0] : "  需 3 骑相连";
                    top.append($("<span>").text(hint).attr("title",reasons.join("、")));
                }
                return;
            }
        }
        if (!single) self.paleChargePreviewHide();
        if (!draft && !pause) {
            group(top,"pf-title",name+"  ·  已出发 "+d.done+" 骑    "+(d.rows.length ? " 下一骑  "+d.rows[0].name : "  收队"));
            return;
        }
        self.pfMap = group($("body"),"pf-map");
        self.pfKey = function (ev) {
            var k = ev.which || ev.keyCode;
            if (k !== 9 && k !== 219 && k !== 221) return;
            ev.preventDefault(); ev.stopImmediatePropagation();
            send(self,"cycle",k===219 || (k===9 && ev.shiftKey) ? -1 : 1,d.rev);
        };
        window.addEventListener("keydown",self.pfKey,true);
        if (pause) group(top,"pf-title","改派未出发骑手  ·  "+name);
        else if (d.mode !== "ground") button(top,name+" ⇄","mode",0,"pf-on");
        else top.append($("<span>").text("  "+name));
        var order = [], focus, blocked = [];
        var list = group(box,"pf-list");
        $.each(d.rows,function(i,r) {
            if (!r.allowed && !r.active) { blocked.push(r.name+" · "+r.reason); return; }
            if (r.active && !r.skip) order.push(r.number+" ("+r.init+")");
            var row = group(list,"pf-row"+(r.id === d.focus ? " pf-selected" : "")+(r.skip ? " pf-muted" : ""));
            if (r.id === d.focus) focus = r;
            if (draft) button(row,r.id === d.lead ? "首" : (r.active ? "✓" : "＋"),r.id===d.lead ? "focus" : "toggle",r.id);
            else button(row,r.skip ? "恢复" : "回原位","skip",r.id);
            var txt = group(row,"pf-text",(r.number ? r.number+"  " : "")+r.name+"  ·  "+r.init+
                (r.skip ? "   保留行动位" : (r.target ? "   →  "+r.target : "")));
            if (r.reason && !r.skip) group(txt,"pf-error",r.reason);
            if (r.backup) group(txt,"pf-gold","备选  "+r.backup);
            txt.on("click",function () { send(self,r.active ? "focus" : "toggle",r.id,d.rev); });
        });
        list.scrollTop(scroll || 0);
        group(box,"pf-order","出击顺序    "+order.join("  →  ")).insertBefore(list);
        if (blocked.length) group(box,"pf-blocked",blocked.join("　"));
        if (focus) {
            var tools = group(box,"pf-tools",d.backup ? "备选目标  " : "目标  ");
            $.each(d.targets,function(i,t) { button(tools,t.name,"target",t.id,t.current ? "pf-on" : ""); });
            if (d.lands.length) {
                var land = group(box,"pf-tools","落点  ");
                $.each(d.lands,function(i,t) { button(land,t.name,"land",t.id,t.current ? "pf-on" : ""); });
            }
            if (d.detail) {
                var detail = group(box,"pf-detail",d.detail);
                if (d.massLabel) group(detail,d.massModPct > 0 ? "pf-positive" : "pf-error",d.massLabel);
            }
            if (draft && focus.id !== d.lead) {
                button(box,d.backup ? "返回首选" : "指定备选","backup",0,d.backup ? "pf-on" : "");
                if (focus.backup) button(box,"清除备选","erase");
            }
        }
        if (d.warnings.length) group(box,"pf-gold","未击退按图出击。"+d.warnings.join("　"));
        group(box,"pf-help",d.note || (draft ? "勾选相连骑手，点敌人分配路线。选行可改目标，Tab 切换落点。" : "灰线为原计划。改派仅对本次有效。"));
        var footer = group(box,"pf-footer");
        if (draft) button(footer,"重新分配","recommend");
        else button(footer,"未选者回原位，其余继续","rest");
        button(footer,draft ? "发动编队冲锋（"+d.count+" 骑）" : "继续冲锋","go",0,"pf-go",!d.valid);
    };
    proto.hide = function () { this.paleFormation(null); return oldHide.apply(this,arguments); };
    proto.destroyDIV = function () { this.paleFormation(null); return oldDestroy.apply(this,arguments); };
}());
