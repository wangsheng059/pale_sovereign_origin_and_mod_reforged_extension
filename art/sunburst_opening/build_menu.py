"""Build an independent menu-only overlay, leaving the game archives intact."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
from io import BytesIO
from PIL import Image, JpegImagePlugin

root = Path(__file__).resolve().parent
out = root.parents[1] / "dist" / "mod_sunburst_pass.zip"
out.parent.mkdir(exist_ok=True)
buf = BytesIO()
with Image.open(root / "masters/Pass.png") as im:
    assert im.size == (2560, 1440)
    im.convert("RGB").save(buf, "JPEG", quality=92, subsampling=0, progressive=True)
asset = "gfx/ui/screens/sunburst_pass.jpg"
with ZipFile(out, "w", ZIP_DEFLATED) as z:
    z.writestr(asset, buf.getvalue())
    z.write(root / "sunburst_pass.js", "ui/mods/sunburst_pass.js")
    z.write(root / "mod_sunburst_pass.nut", "scripts/!mods_preload/mod_sunburst_pass.nut")
with ZipFile(out) as z:
    assert z.testzip() is None
    with Image.open(BytesIO(z.read(asset))) as im:
        im.load()
        assert im.size == (2560, 1440) and im.mode == "RGB"
        assert im.info.get("progressive") and JpegImagePlugin.get_sampling(im) == 0
print(out, out.stat().st_size)
