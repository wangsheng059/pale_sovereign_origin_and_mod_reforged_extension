const path = require("path"),
  fs = require("fs"),
  { createCanvas, loadImage } = require("@napi-rs/canvas"),
  sharp = require("sharp");
const { review } = require("./proof.cjs");
const s = review + "第四轮";
async function compareBuilds(data) {
  const c = createCanvas(1224, 884),
    g = c.getContext("2d");
  g.fillStyle = "#17201c";
  g.fillRect(0, 0, c.width, c.height);
  const label = (str, x, y, size, color = "#ead4a3") => {
    g.fillStyle = color;
    g.font = "bold " + size + 'px "Microsoft YaHei"';
    g.fillText(str, x, y);
  };
  label("肩腰与脸部角度    /    两倍细节", 18, 35, 23);
  label("94%   ·   同一底座    /    静态样稿", 898, 33, 16, "#adc3b5");
  for (let [idx, j] of [8, 9, 2].entries()) {
    let x = 16 + idx * 400;
    label(
      ["初稿    /    肩腰偏宽", "中间稿    /    躯干偏瘦", "修订稿    /    肩腰与视线"][idx],
      x + 55,
      78,
      18,
      idx == 2 ? "#facd78" : "#c0c8ba",
    );
    for (let [m, i] of [7, 1].entries()) {
      let spr = await loadImage(Buffer.from(data[i][1][j].split(",")[1], "base64")),
        grass = await loadImage(
          await sharp(path.join(path.dirname(s), "骑兵与飞行美术/g166_friend.jpg"))
            .extract({ left: 18, top: 481, width: 304, height: 202 })
            .png()
            .toBuffer(),
        );
      let y = m ? 421 : 96;
      g.drawImage(grass, 56, m ? 0 : 47, 196, m ? 202 : 155, x, y, 392, m ? 404 : 310);
      g.drawImage(spr, 112, m ? 0 : 94, 392, m ? 404 : 310, x, y, 392, m ? 404 : 310);
    }
  }
  label("检查远眼、胸口和腰带的相对位置。右栏是本轮建议。", 19, 860, 16, "#becfbe");
  fs.writeFileSync(path.join(s, "03-proportions.png"), c.toBuffer("image/png"));
}
module.exports = compareBuilds;
