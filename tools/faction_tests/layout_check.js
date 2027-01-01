// Isolated-client inspection only. Read the real DOM after icons and fonts have settled.
(function () {
    function attach() {
        WorldEventScreen.prototype.fhCheckLayout = function (page) {
            var screen = this;
            var synchronous = typeof window.cavFrameUrl === "string", started = Date.now();
            var prev = "", streak = 0, readyError = "";
            function rendered(fn) {
                if (window.requestAnimationFrame) window.requestAnimationFrame(fn);
                else setTimeout(fn, 32);
            }
            function settled() {
                var root = $(".fh-world-mode").last(), el = root[0], ready = !!(el && el.offsetWidth && el.offsetHeight);
                if (document.fonts && document.fonts.status === "loading") ready = false;
                root.find("img").each(function () {
                    if (!this.complete) ready = false;
                });
                var signature = ready ? [el.offsetWidth, el.offsetHeight, el.scrollHeight, root.text().length,
                    root.find(".fh-details").text(), root.find(".fh-command").length].join("|") : "";
                if (ready && signature === prev) ++streak;
                else streak = 0;
                prev = signature;
                if (streak >= 2 && Date.now() - started >= 85) return inspectPage();
                if (Date.now() - started >= 4500) {
                    readyError = "Page layout or resources did not settle";
                    return inspectPage();
                }
                setTimeout(settled, 30);
            }
            function report(result) { SQ.call(screen.mSQHandle,"fhLayoutReport",result); }
            function capture(result) {
                var completed = false, req = new XMLHttpRequest();
                function finish(ok) {
                    if (completed) return;
                    completed = true;
                    result.captured = ok;
                    if (!ok && !result.error) result.error = "Frame capture failed: " + page;
                    report(result);
                }
                try {
                    req.open("GET", window.cavFrameUrl + encodeURIComponent(page), true);
                    req.timeout = 8000;
                    req.onload = function () { finish(req.status === 200 && req.responseText === page); };
                    req.ontimeout = req.onabort = req.onerror = function () { finish(false); };
                    req.send();
                } catch (e) { finish(false); }
            }
            function inspectPage() {
                var result = {page:page, error:"", clip:0, short:0, missing:0, nodes:0, rows:0, types:"", sample:""};
                try {
                    var root = $(".fh-world-mode").last(), classes = root.attr("class"), types = {};
                    result.rows = root.find(".fh-row").length;
                    var actions = {northCamp:"交还俘虏",northCaptives:"交还",scoutGuide:"委托王庭",
                        remoteGuide:"改道",purgeOrder:"截击焚巢队",signetTarget:"依约截击",audience:"请求觐见"};
                    if (Object.prototype.hasOwnProperty.call(actions,page)) {
                        var action = actions[page];
                        var found = root.find(".fh-command").filter(function () {
                            return this.offsetWidth && this.offsetHeight && this.textContent.trim() === action;
                        });
                        if (!found.length) result.error = "Missing visible action " + action;
                        if (page === "scoutGuide" && root.text().replace(/[\s\u200b-\u200d\ufeff]/g, "").indexOf("成功后可解锁兽人《驱虎吞狼》") < 0)
                            result.error = "Missing guide hint";
                    }
                    if (page === "northReturnPrompt" && root.find(".fh-dialog").text().indexOf("寒岭鹰骑手") < 0)
                        result.error = "Missing captive confirmation";
                    function flag(node, kind, mode) {
                        var name = (node.className || node.parentNode.className || "unknown").split(" ")[0];
                        var key = mode + "_" + name + "_" + kind;
                        types[key] = (types[key] || 0) + 1;
                        if (result.sample.length < 460)
                            result.sample += " " + key + "=" + (node.textContent || "").trim().slice(0, 36).replace(/\s+/g,"_");
                    }
                    function inspect(mode) {
                        root.find(".fh-tab span,.fh-key,.fh-command,.fh-summary b,.fh-summary span,.fh-line,.fh-copy,.fh-subject,.fh-caption,.fh-day,.fh-total,.fh-title,.fh-helper,.fh-filter > *,.fh-dialog > *,.fh-board,.fh-nav,.fh-details,.fh-controls,.fh-empty > b,.fh-empty > span,.fh-step,.fh-go,.fh-pair,.fh-why,.fh-sheet,.fh-todo,.fh-rel").each(function () {
                            var el = this;
                            if (!el.offsetWidth || !el.offsetHeight || !el.textContent.trim()) return;
                            var style = getComputedStyle(el);
                            var width = el.clientWidth, height = el.clientHeight;
                            var clipped = el.scrollWidth > width+2 ||
                                el.scrollHeight > height+2 && !/auto|scroll/.test(style.overflowY);
                            var ellipsis = style.textOverflow === "ellipsis";
                            var btn = $(el).hasClass("fh-command");
                            var px = parseFloat(style.fontSize) || 16;
                            var text = el.textContent.trim(), n = text.replace(/[^\u3000-\u9fff\uFF01-\uFF60]/g,"").length;
                            var cjk = n*px + (text.length-n)*px*.48;
                            var short = style.whiteSpace === "nowrap" && cjk > width+2 || btn && cjk > width-12;
                            ++result.nodes;
                            if ((clipped || short) && ellipsis) {
                                flag(el,"summary",mode);
                                ++result.short;
                            } else if (clipped || short) {
                                flag(el,clipped?"overflow":"glyph",mode);
                                ++result.clip;
                            }
                        });
                    }
                    root.find("img").each(function () {
                        if (this.complete && !this.naturalWidth) ++result.missing;
                    });
                    root.removeClass("fh-narrow fh-single");
                    inspect("wide");
                    root.addClass("fh-narrow");
                    inspect("compact");
                    root.addClass("fh-single");
                    inspect("focus");
                    root.attr("class",classes);
                    result.types = Object.keys(types).map(function (k) {return k+"-"+types[k];}).join(",") || "clean";
                } catch (e) { result.error=String(e); }
                if (!synchronous) return report(result);
                if (readyError) result.error = readyError;
                result.stableMs = Date.now() - started;
                // Let the original layout paint after the three viewport checks.
                rendered(function () { rendered(function () { capture(result); }); });
            }
            if (synchronous) settled();
            else setTimeout(inspectPage, 650);
        };
    }
    if (window.WorldEventScreen) attach();
    else $(attach);
}());
