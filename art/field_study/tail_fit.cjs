// Local tail registration on the current, uncut 2x master. No pixels from other poses or brushes.
// J client frames 003/007/020/022/035: the near terrain begins covering the sprite when
// |world X from tile centre| + downward world Y reaches 76-79. Leave a small sampling margin.
// The actor origin is about 32.7 world units above tile centre. Positive X here is tailward.
'use strict';
const assert=require('node:assert/strict');
const tileLimit=72, originHeight=32.7, scale=0.94;
const clamp=x=>Math.max(0,Math.min(1,x));
const two=n=>Math.round(100*n)/100;

// Select only the terminal section beyond the attachment, under the wing.
// Each set is in brush coordinates. The saddle-only wing has a slightly different lower edge.
function profile(id){
  // The rider-free tuft has already been widened by its separate left-margin registration.
  if(id.startsWith('j7_04_'))return {x:56,y:39,slope:.85,end:77,thickness:.92,ease:id.endsWith('_seat')?-.52:.55};
  if(id.startsWith('j7_05_'))return {x:50,y:id.endsWith('_seat')?52:55,slope:.85,end:65,thickness:.86,ease:.38,front:true};
  if(id.endsWith('_gryphon'))return {x:49,y:38,slope:0,end:69,thickness:.92,ease:.32};
  if(/wyvern|dragon/.test(id))return {x:42,y:36,slope:0,end:69,thickness:.86,ease:.32};
}

function fitTail(image,id,left,top,dx=0,dy=0){
  const shape=profile(id);
  if(!shape)return;
  const {width:w,height:h,data}=image;
  const {x:root,y:bridge,slope,thickness,ease,front}=shape;
  const isTail=(x,y)=>x>=root-Math.max(0,y-bridge)*slope && y>=bridge-Math.max(0,x-root)*.34;
  const X=i=>-left-(i+.5)/2, Y=j=>(j+.5)/2-top;
  const limit=(tileLimit+originHeight+dx+dy)/scale;
  function measure(){
    let max=-Infinity,tip=0;
    for(let j=0;j<h;j++)for(let i=0;i<w;i++){
      if(data[4*(j*w+i)+3]<70)continue;
      const x=X(i),y=Y(j);
      max=Math.max(max,x+y);
      if(y>25)tip=Math.max(tip,x);
    }
    return {tip,edge:two(max*scale-originHeight-dx-dy)};
  }
  const before=measure();
  if(before.edge<=tileLimit||before.tip<=root)return {before,after:before};
  const src=Buffer.from(data);
  // Preserve the relative width of the tuft or terminal spike. The underside of the orc
  // wyvern has scales in front of the wing, so its short inner transition stays in front.
  const start=front?36:root, end=Math.min(shape.end,before.tip);
  const range=before.tip-root, span=end-start;
  assert(span>1,id+' tail span changed');
  function forward(x){
    const t=(x-root)/range;
    return start+span*t*(1+ease*(t-1));
  }
  function inverse(x){
    const delta=(1-ease)**2+4*ease*(x-start)/span;
    return root+range*(Math.sqrt(Math.max(0,delta))-1+ease)/(2*ease);
  }
  const weight=slope?()=>1:x=>clamp(1.75*(x-root)/(span-.5));
  const bend=front?x=>17*clamp((58-x)/22)**1.6:()=>0;
  const depth=x=>1-weight(x)*(1-thickness);

  // Derive the minimum translation from opaque texels instead of the transparent image bounds.
  let lift=-Infinity;
  for(let j=0;j<h;j++)for(let i=0;i<w;i++){
    const a=X(i),b=Y(j),k=4*(j*w+i);
    if(!isTail(a,b))continue;
    const x=forward(a),f=weight(x);
    if(src[k+3]>=70&&f>0)lift=Math.max(lift,(x+b*depth(x)+bend(x)-limit)/f);
    data.fill(0,k,k+4);
  }
  assert(Number.isFinite(lift),id+' missing visible tail');
  // Resolve this layer in the original registration before masks are generated.
  // Interpolate in premultiplied colour so antialiased edges do not pick up dark fringes.
  for(let j=0;j<h;j++)for(let i=0;i<w;i++){
    const x=X(i),y=Y(j),p=4*(j*w+i);
    const cover=front?clamp((x-start)/10):0;
    if(x<start-1||y<10||(!cover&&data[p+3]===255))continue;
    const u=2*(-left-inverse(x))-.5,v=2*(top+(y+lift*weight(x)-bend(x))/depth(x))-.5;
    const i0=Math.floor(u),j0=Math.floor(v),a=u-i0,b=v-j0;
    let alpha=0;
    const rgb=[0,0,0];
    for(let di=0;di<=1;di++)for(let dj=0;dj<=1;dj++){
      const si=i0+di,sj=j0+dj;
      if(si<0||sj<0||si>=w||sj>=h||!isTail(X(si),Y(sj)))continue;
      const k=4*(sj*w+si),part=src[k+3]*(di?a:1-a)*(dj?b:1-b);
      alpha+=part;
      for(let c=0;c<3;c++)rgb[c]+=part*src[k+c];
    }
    if(alpha<=0)continue;
    const keep=data[p+3]*(1-alpha/255*cover),amount=1-data[p+3]/255*(1-cover);
    const out=keep+alpha*amount;
    for(let c=0;c<3;c++)data[p+c]=Math.round((data[p+c]*keep+rgb[c]*amount)/out);
    data[p+3]=Math.round(out);
  }
  const after=measure();
  assert(after.edge<75,id+' projects beyond near tile edge '+JSON.stringify(after));
  return {before,after,tipExtent:end,translation:two(lift)};
}
module.exports={fitTail};
