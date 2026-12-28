// filme.js — video de fundo que toca tambem no iPhone. Peca da skill site-premio (28/12/2026).
// 1) O Safari pede o video aos bocados (Range) e os enderecos .pages.dev respondem 200 em vez de 206: descarrega-se
//    inteiro e entrega-se como blob. 2) "Reduzir movimento" nao para o filme: ha botao para parar.
// 3) Poupanca de energia recusa o play(): mostra-se o WebP animado e tenta-se outra vez no primeiro toque.
function filme(v,b,plano){
  const nome=innerWidth<=innerHeight?v.dataset.v:v.dataset.h;let quer=true,ok=false;
  v.muted=v.defaultMuted=true;v.playsInline=true;v.loop=true;v.setAttribute('muted','');v.setAttribute('playsinline','');
  const pinta=()=>{const a=ok&&!v.paused||plano.classList.contains('on');b.textContent=a?'❚❚':'▶'};
  v.onplaying=()=>{ok=true;v.classList.add('on');plano.classList.remove('on');window.__FILME__='video';pinta()};v.onpause=pinta;
  const reserva=()=>{if(!quer||ok)return;if(!plano.src)plano.src=plano.dataset.src;plano.classList.add('on');window.__FILME__='webp';pinta()};
  const toca=()=>{const p=v.play();if(p)p.catch(reserva)};
  fetch(nome).then(r=>{if(!r.ok)throw 0;return r.blob()}).then(x=>{v.src=URL.createObjectURL(new Blob([x],{type:'video/mp4'}));if(quer)toca()}).catch(()=>{v.src=nome;toca()});
  setTimeout(()=>{if(!ok)reserva()},2500);
  ['touchend','click','keydown'].forEach(e=>addEventListener(e,()=>{if(quer&&!ok&&v.src)toca()},{passive:true}));
  b.onclick=e=>{e.stopPropagation();const a=ok&&!v.paused||plano.classList.contains('on');if(a){quer=false;v.pause();plano.classList.remove('on')}else{quer=true;toca()}pinta()};
  new IntersectionObserver(r=>{if(!ok)return;r[0].isIntersecting?quer&&toca():v.pause()}).observe(v);
}
