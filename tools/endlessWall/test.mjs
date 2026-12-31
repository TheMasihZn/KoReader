import {lens,wall,view,near,tabulate,wrap} from './cylinder.js'; import {soft} from './soft.js'
let bad=0; const ok=(c,m)=>{console.log(c?'ok ':'BAD',m); if(!c)bad++}
for (const [W,H] of [[412,680],[360,560],[900,800]]) {
  const q=W/Math.round(W/40), wl=wall(73,2*q,3*q,Math.round(.7*W/q)*q,Math.round(.72*H/q)*q,W,H,[{id:'a',i:3},{id:'b',i:7},{id:'c',i:30}])
  const sh=[{cx:.2*W,cy:.5*H,r:26},{x:.6*W,y:.2*H,w:.25*W,h:.2*H}], b=soft(sh,W,H,80,1e-11), tb=tabulate(b,6); console.log(W,'cols',wl.cols,'rows',wl.rows,'wall',wl.S|0,wl.T|0)
  let seen=0; for(let i=0;i<73;i++){const c=wl.place(i); if(wl.at(c.s,c.t).i===i)seen++} ok(seen===73,'every program has a free place of its own')
  const P=wl.pages[0]
  for (const [s0,t0] of [[0,0],[P.s,P.t],[P.s-P.w/2,P.t+P.h/2],[wl.S/2,wl.T/2]]) {
    const v=view(wl,s0,t0,W,H,null,null); let e=0,j=0
    for(let i=0;i<4000;i++){const x=.01+Math.random()*(W-.02),y=.01+Math.random()*(H-.02),p=v.to(...v.from(x,y));e=Math.max(e,Math.hypot(p[0]-x,p[1]-y))}
    for(const L of [v.X,v.Y])for(let s=-L.S;s<L.S;s+=.5)j=Math.max(j,Math.abs(L.slope(s+.5)-L.slope(s)))
    const A=v.from(1e-7,1e-7),B=v.from(W-1e-7,H-1e-7),id=(p)=>{const o=wl.at(p[0]+s0+1e-3,p[1]+t0+1e-3);return o.page?o.page.id:o.i},same=id(A)===id(B)
    ok(e<1e-6&&j<.03&&Math.abs(B[0]-A[0]-wl.S)<1e-4&&Math.abs(B[1]-A[1]-wl.T)<1e-4&&same&&Math.abs(v.X.slope(0)-1)<1e-12,`back ${e.toExponential(1)}, step of slope ${j.toFixed(3)}, whole round seen, edges meet; near ${v.f.toFixed(2)}, least ${v.X.m.toFixed(3)} ${v.Y.m.toFixed(3)}`)
    let mx=0,sm=0;for(const L of [v.X,v.Y]){for(let s=0;s<L.S;s+=.5)mx=Math.max(mx,L.slope(s));const h=L.S/200,g=k=>L.slope(L.S+k*h),d2=(g(2)-2*g(1)+g(0))-(g(0)-2*g(-1)+g(-2));sm=Math.max(sm,Math.abs(d2),Math.abs(L.slope(L.S-h)-L.m),Math.abs(L.x(L.S*1.01)-L.x(L.S*.99)-2*L.m*L.S*.01)/L.S)}
    ok(sm<1e-4&&mx<1.15,`the ends join smoothly ${sm.toExponential(1)}, greatest stretch ${mx.toFixed(3)}`)
    const w=view(wl,s0,t0,W,H,b,tb);let m=0
    for(let i=0;i<3000;i++){const x=Math.random()*W,y=Math.random()*H;if(Math.hypot(x-.2*W,y-.5*H)<30||(x>.6*W-6&&x<.85*W+6&&y>.2*H-6&&y<.4*H+6))continue;const p=w.to(...w.from(x,y));m=Math.max(m,Math.hypot(p[0]-x,p[1]-y))}
    ok(m<1,`with pins: worst ${m.toFixed(2)}px`)
  }
}
process.exit(bad)
