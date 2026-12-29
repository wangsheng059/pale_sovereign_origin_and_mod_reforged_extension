// Field transfer on export, never on the archived masters, UI, captures or installed ground brushes.
// Factor the linear RGB triplet by one shared gain. The continuous shoulder reaches 1.0 at luma 144.
const assert=require("node:assert/strict");
const stats={};
function applyShade(image,label) {
  const data=image.data;
  const row=stats[label]??={samples:0,shadowPixels:0,shadowIn:0,shadowOut:0,litPixels:0,litDiffMax:0};
  for(let p=0;p<data.length;p+=4){
    const alpha=data[p+3];if(!alpha)continue;
    const y=.2126*data[p]+.7152*data[p+1]+.0722*data[p+2];
    const t=Math.max(0,Math.min(1,(y-14)/130));
    const gain=0.745+0.255*t*t*(3-2*t);
    if(y<144)for(let c=p;c<p+3;c++)data[c]=Math.round(data[c]*gain);
    if(alpha<220)continue;
    const after=.2126*data[p]+.7152*data[p+1]+.0722*data[p+2];
    ++row.samples;
    if(y>=16&&y<=70){row.shadowPixels++;row.shadowIn+=y;row.shadowOut+=after}
    if(y>=144){++row.litPixels;row.litDiffMax=Math.max(row.litDiffMax,Math.abs(after-y))}
    assert.equal(data[p+3],alpha);
  }
  return image;
}
module.exports={applyShade,stats};