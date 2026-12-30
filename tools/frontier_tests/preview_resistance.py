"""Render and exercise the actual client tooltip code offline with a disposable browser profile."""
from __future__ import annotations

import argparse
import base64
import json
import os
import re
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
UI = ROOT / "interface/maxi_tooltips"
FRONT = UI / "ui/mods/mod_maxi_tooltips"
ELEMENTS = ROOT / "integration/pale_sovereign/pale_sovereign/elemental"
PRELOAD = ELEMENTS.parents[1] / "scripts/!mods_preload/mod_elemental_reforged.nut"
DEST = ROOT / "dist/frontier_checks"


def field(name):
    source = PRELOAD.read_text("utf-8")
    return json.loads(re.search(rf"{name}\s*=\s*(\[[^\n]+?\])", source).group(1))


def example():
    identity = "orc_ironscar_ravager"
    source = (ELEMENTS / "resistance_data.nut").read_text("utf-8")
    row = next(s for s in source.splitlines() if identity in s and "E.Innate[id]" in s)
    values = json.loads(row.split("<-")[1].split(";")[0])
    assert values == [25, 5, -15, 0, 0, 0, 0, -15]
    cells = []
    for name, key, number in zip(field("Names"), field("Keys"), values, strict=True):
        sign = "−" if number < 0 else "+" if number else ""
        value = sign + str(abs(number)) + "%"
        cells.append(dict(key=key.lower(), label=name + "抗性",
                          value=value, negative=number < 0, positive=number > 0, selected=key == "Fire"))
    return cells


def page(jquery):
    script = (FRONT / "js/zz_resistance.js").read_text("utf-8")
    css = (FRONT / "css/zz_resistance.css").read_text("utf-8")
    cells = example()
    sources = {}
    for item in cells:
        key = item["key"]
        image = (UI / "gfx/ui/fh/resist" / (key + ".png")).read_bytes()
        sources["coui://gfx/ui/fh/resist/" + key + ".png"] = "data:image/png;base64," + base64.b64encode(image).decode()
    head = """<!doctype html><html lang="en"><meta charset="utf-8"><title>Resistance layout checks</title>
<style>
html{background:#241f18}body{font-family:'Microsoft YaHei',sans-serif;margin:20px;color:#402812}
section {background:#eed6ab;margin-bottom:12px;padding:12px 15px 8px;border:1px solid #ae8752;
border-radius:4px;box-shadow:0 2px 5px #0e0c09;font-size:12px}strong{font-size:13px}
""" + css + """</style><body>
<section style="width:432px"><strong>铁疤狂暴巨兵</strong><div id="wide"></div></section>
<section style="width:273px"><strong>铁疤狂暴巨兵</strong><div id="narrow"></div></section>
<script>""" + jquery.read_text("utf-8") + """</script><script>
var art=""" + json.dumps(sources) + """;
var set=$.fn.attr;
$.fn.attr=function(k,v) {
    if (k==='src' && art[v]) return set.call(this,k,art[v]);
    return set.apply(this,arguments);
};
var TooltipModule=function(){};
TooltipModule.prototype.addContentTextDiv=function(){return 'legacy';};
""" + script + "\nvar cells=" + json.dumps(cells, ensure_ascii=False) + ";\n"
    return head + r"""
function check(ok,name) { if(!ok) throw new Error(name); }
function validate() {
    var module=new TooltipModule();
    check(module.addContentTextDiv(null,{text:"unmodified"})==="legacy","unrelated tooltip");
    ["wide","narrow"].forEach(function(which) {
        var parent=$("#"+which), detail={fhResist:cells};
        module.addContentTextDiv(parent,detail);
        module.addContentTextDiv(parent,detail);
        var boxes=parent.find(".fh-res-box"), nodes=boxes.find(".fh-res-cell");
        check(boxes.length===1 && nodes.length===8,"duplicate invocation");
        check(nodes.filter(".focused").length===1 && nodes.eq(2).hasClass("focused"),"highlight");
        check(boxes.hasClass("compact")===(which==="narrow"),"width");
        var top=nodes[0].getBoundingClientRect().top, left=parent[0].getBoundingClientRect().left;
        check(Math.abs(nodes[0].getBoundingClientRect().left-left)<1,"left edge");
        if (which==="narrow") check(Math.abs(nodes[4].getBoundingClientRect().left-left)<1,"second left edge");
        nodes.each(function(i) {
            var image=$(this).find("img")[0], label=$(this).find(".fh-res-value")[0],
                im=image.getBoundingClientRect(), num=label.getBoundingClientRect();
            check(im.width===11 && im.height===11 && image.alt===cells[i].label,"header "+i);
            check(num.top>=im.bottom && Math.abs(num.left+num.width/2-im.left-im.width/2)<1,"alignment "+i);
            check((im.top-top>20)===(which==="narrow" && i>=4),"line break "+i);
            check(label.scrollWidth<=label.clientWidth && label.innerText===cells[i].value,"value "+i);
            check($(this).hasClass(cells[i].negative?"weak":cells[i].positive?"strong":"neutral"),"sign");
            $(this).trigger("mouseenter");
            check(!boxes.find(".fh-res-hint,.fh-res-summary,.fh-status-strip").length,"percentages only");
        });
        parent.empty().width(240);
        module.addContentTextDiv(parent,{fhResist:cells.slice(0,6)});
        nodes=parent.find(".fh-res-cell");
        check(nodes.length===6 && nodes[5].getBoundingClientRect().top===nodes[0].getBoundingClientRect().top,
              "six cells fit a normal tooltip");
        parent.empty().width(which==="wide"?432:273);
        module.addContentTextDiv(parent,detail);
    });
    document.body.setAttribute("data-probe","passed");
}
try { validate(); } catch (e) { document.body.setAttribute("data-error",e.message); }
</script></body></html>"""


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--edge", type=Path, default=Path(os.getenv("PROGRAMFILES(X86)", "C:/Program Files (x86)"))
                        / "Microsoft/Edge/Application/msedge.exe")
    parser.add_argument("--jquery", type=Path)
    args = parser.parse_args()
    if not args.jquery:
        import astropy
        args.jquery = next((Path(astropy.__file__).parent / "extern/jquery/data/js").glob("jquery-*.min.js"))
    DEST.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(prefix="frontier-ui-") as td:
        temp = Path(td)
        html = temp / "sample.html"
        html.write_text(page(args.jquery), encoding="utf-8")
        cmd = [str(args.edge), "--headless", "--no-first-run", "--no-default-browser-check",
               "--disable-background-networking", "--disable-sync", "--disable-extensions", "--disable-gpu",
               "--user-data-dir=" + str(temp / "profile"), "--window-size=550,402", "--hide-scrollbars",
               "--virtual-time-budget=1400"]
        def render(option):
            return subprocess.run([*cmd, option, html.as_uri()], check=True, timeout=40,
                                  capture_output=True, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0)).stdout
        doc = render("--dump-dom")
        if b'data-probe="passed"' not in doc:
            raise RuntimeError(re.findall(rb'<body[^>]*>', doc)[:1] or doc[:200])
        render("--screenshot=" + str(DEST / "resistance.png"))
        print("Wide 8, compact 4 + 4 and sparse 6 rendered, rows left-aligned, values centered, no body text, highlighting and duplicate checks passed.")


if __name__ == "__main__":
    main()
