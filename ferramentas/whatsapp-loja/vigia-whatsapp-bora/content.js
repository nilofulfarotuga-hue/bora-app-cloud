/* Vigia do WhatsApp da loja (Bora) v9 — a PORTA do PC. Corre dentro da sessao associada do
 * web.whatsapp.com. Le cada mensagem nova das conversas INDIVIDUAIS (grupos: nunca), inclui contactos
 * GUARDADOS COM NOME (numero lido no painel de info, uma vez, e guardado), apanha AUDIOS e IMAGENS
 * (blob -> base64), entrega tudo ao cerebro (127.0.0.1:8790) como eventos com o id do WhatsApp, e vem
 * buscar as respostas a fila de saida, enviando com "a escrever..." e uma espera proporcional.
 * v9  2026-09-02 (noite) — FALHA F: a varredura e o despacho corriam ao mesmo tempo; a varredura abriu
 *     outra conversa no segundo em que o despacho escrevia, e "enviado" era so "o composer ficou vazio".
 *     Agora: UMA tranca para varrer/despachar/comandos; "enviado" so com a BOLHA visivel nesta conversa
 *     (texto igual, visto), reenvio ate 3 vezes sem duplicar, e comandos remotos do cerebro (ler uma
 *     conversa) para auditar sem abrir uma segunda sessao do WhatsApp Web.
 * v10a 2026-12-14 (whatsapp-sempre-ligado): "Usar aqui" quando nenhum outro separador da vigia bate ha 2 min;
 *     pesquisa da lista presa ha mais de 2 min sem ninguem a escrever -> limpa-se; envio SEMPRE com a conversa
 *     confirmada pelo numero (cabecalho/composer, ou aberta pelo link send?phone=), com a tranca do abrir ao Enter;
 *     o nome guardado so vai ao cerebro se o titulo da linha for o da conversa aberta e nao for grupo nem '~nome';
 *     cada evento leva as ultimas 20 mensagens visiveis (as duas direcoes); notas de voz, videos e documentos
 *     reconhecidos por mais sinais.
 * v10b 2026-12-15: a dica "clique aqui para ver os detalhes do contacto/grupo" que o WhatsApp passou a pôr no cabecalho
 *     (desde 12/12) era lida como se fosse o nome da conversa: "conversa mudou antes de enviar". Nunca mais conta como
 *     titulo, e sai do mapa titulo->numero. Responde ao ping do service worker (separador aberto mas morto).
 * v10c 2026-12-15: um envio abortado deixava o texto como rascunho e o envio seguinte mandava o rascunho antigo em vez do
 *     texto novo (prova das 11:50). A caixa limpa-se antes, e so se carrega em Enviar se la estiver exatamente o texto.
 */
(function () {
  if (window.__vigiaBora) { console.log('[VigiaBora] ja ativa'); return; }
  window.__vigiaBora = true;

  const VERSION = 'v12c-2026-12-20-linhas-certas';
  const ARRANQUE = Date.now();          // so e "nova" a mensagem que o WhatsApp diz que esta por ler, ou que chegou depois do arranque
  const marca = (k, v) => { try { document.documentElement.setAttribute('data-vigia-' + k, String(v)); } catch {} };
  marca('bora', VERSION);
  const ENVIO_DESLIGADO = false;        // 2a tranca; a 1a e o cerebro (ENVIO_DESLIGADO + whatsapp_settings)
  const OWN = '351937501673';
  const VARRER_MS = 3000;
  const PENDENTES_MS = 2000;
  const COMANDOS_MS = 5000;
  const LS_PENDENTE = 'bora_vigia_pendente_link_v9g';   // envio a meio, quando a conversa se abriu pelo link
  const LS_RECARGA = 'bora_vigia_ultima_recarga_v9g';
  // v9u (08/12/2026 17:2x): envio em curso, para sobreviver a uma recarga da pagina a meio (incidente das 16:56) e
  // gancho de prova que recarrega a pagina logo depois do clique (so em mensagens de prova).
  const LS_EM_ENVIO = 'bora_vigia_em_envio_v9u';
  const LS_RECARGA_TESTE = 'bora_vigia_recarga_teste_v9u';
  let itemAtual = null;
  const KEY_HANDLED = 'bora_vigia_handled_v7';
  const KEY_ENVIADAS = 'bora_vigia_enviadas_v7';
  const KEY_GRUPOS = 'bora_vigia_grupos_v12b';   // titulos que o CABECALHO confirmou serem grupos
  const KEY_CENSO = 'bora_vigia_censo_v7e';
  const KEY_NUMEROS = 'bora_vigia_numeros_v9b';  // titulo guardado -> numero (lido no painel de info; v9b: nunca de um grupo)
  const logRemoto = (linha) => { try { chrome.runtime.sendMessage({ tipo: 'log', linha: String(linha).slice(0, 300), versao: VERSION }, () => { void chrome.runtime.lastError; }); } catch {} };
  const log = (...a) => { console.log('[VigiaBora]', ...a); logRemoto(a.map(x => (typeof x === 'string' ? x : JSON.stringify(x))).join(' ')); };
  window.addEventListener('error', (e) => logRemoto('ERRO JS: ' + (e.message || e)));
  window.addEventListener('unhandledrejection', (e) => logRemoto('PROMESSA REJEITADA: ' + (e.reason && e.reason.message || e.reason)));
  // v9o (08/12/2026 15:50): num separador escondido o Chrome abranda os temporizadores da pagina para 1 vez por minuto
  // (a chamada de teste das 15:44 tocou 35 s e o vigia nem a viu). As esperas resolvem-se tambem no compasso que vem
  // do service worker (porta 'relogio', 4 por segundo), que nao e abrandado.
  const _esperas = [];
  function soltarEsperas() {
    const agora = Date.now();
    for (let i = _esperas.length - 1; i >= 0; i--) if (_esperas[i][0] <= agora) { const ok = _esperas[i][1]; _esperas.splice(i, 1); ok(); }
  }
  const espera = ms => new Promise(r => { _esperas.push([Date.now() + ms, r]); setTimeout(soltarEsperas, ms); });
  const soDigitos = s => ((s || '').match(/\d/g) || []).join('');
  const ehNumero = t => /^\+?\d[\d\s]{6,}$/.test((t || '').trim());
  const norm = t => (t || '').replace(/\s+/g, ' ').trim().toLowerCase();

  function setDe(key) { try { return new Set(JSON.parse(localStorage.getItem(key) || '[]')); } catch { return new Set(); } }
  function guardaSet(key, s, cap) { try { localStorage.setItem(key, JSON.stringify([...s].slice(-(cap || 1500)))); } catch {} }
  function mapaDe(key) { try { return new Map(Object.entries(JSON.parse(localStorage.getItem(key) || '{}'))); } catch { return new Map(); } }
  function guardaMapa(key, m) { try { localStorage.setItem(key, JSON.stringify(Object.fromEntries(m))); } catch {} }
  const handled = setDe(KEY_HANDLED);
  const enviadas = setDe(KEY_ENVIADAS);
  const numerosGuardados = mapaDe(KEY_NUMEROS);
  // v10b (15/12): a dica do cabecalho nao e um nome. A 14/12 ficou guardada no mapa titulo->numero: qualquer conversa que
  // mostrasse a dica podia passar por esse numero. Limpa-se no arranque.
  const RE_DICA = /^(clique|clica|carregue|carrega|toque|toca|selecione|seleciona|prima|click|tap|select)\b.*\b(aqui|here)\b.*\b(detalhes|dados|info|informa[çc][õo]es|details)\b/i;
  const ehDica = t => RE_DICA.test((t || '').trim());

  {
    let sujos = 0;
    for (const k of [...numerosGuardados.keys()]) if (ehDica(k)) { numerosGuardados.delete(k); sujos++; }
    if (sujos) { guardaMapa(KEY_NUMEROS, numerosGuardados); log('mapa titulo->numero: tirada a dica do cabecalho que estava guardada como nome'); }
  }
  // v10b: o service worker pergunta de minuto a minuto se ha alguem vivo neste separador
  try { chrome.runtime.onMessage.addListener((m, _s, responder) => { if (m && m.tipo === 'ping') responder({ ok: true, versao: VERSION }); }); } catch (_) {}

  // --- cerebro (pelo service worker: sem CSP/CORS da pagina) --------------
  function bg(msg) {
    return new Promise((resolve, reject) => {
      try {
        chrome.runtime.sendMessage(msg, (resp) => {
          const err = chrome.runtime.lastError;
          if (err) return reject(new Error(err.message));
          if (resp && resp.erro) return reject(new Error(resp.erro));
          resolve(resp);
        });
      } catch (e) { reject(e); }
    });
  }

  // --- DOM ----------------------------------------------------------------
  function linhas() {
    const pane = document.querySelector('#pane-side');
    if (!pane) return [];
    let rows = [...pane.querySelectorAll('[role="row"]')];
    if (!rows.length) { const g = pane.querySelector('[role="grid"]'); if (g) rows = [...g.children]; }
    return rows;
  }
  const tituloDaLinha = row => { const s = row.querySelector('span[title]'); return s ? (s.getAttribute('title') || s.textContent || '').trim() : ''; };
  const temNaoLida = row => [...row.querySelectorAll('span[aria-label]')].some(s => /não lida|nao lida|unread/i.test(s.getAttribute('aria-label') || ''));
  const nNaoLidas = row => {
    for (const s of row.querySelectorAll('span[aria-label]')) {
      const a = s.getAttribute('aria-label') || '';
      if (/não lida|nao lida|unread/i.test(a)) { const m = a.match(/(\d+)/); return m ? parseInt(m[1], 10) : 1; }
    }
    return 0;
  };
  // numa linha de GRUPO a pre-visualizacao vem "Nome: texto" (quem falou); num contacto individual nao
  const linhaPareceGrupo = row => {
    const t = (row.innerText || '').split('\n').map(s => s.trim()).filter(Boolean);
    return t.slice(1).some(l => /^[^:\n]{2,40}:\s\S/.test(l) && !/^\d{1,2}:\d{2}/.test(l));
  };
  const tsMs = ts => { if (!ts) return null; const d = new Date(ts); return isNaN(d.getTime()) ? null : d.getTime(); };
  function alvoDoComposer() {
    const c = document.querySelector('footer div[contenteditable="true"]');
    if (!c) return null;
    const m = (c.getAttribute('aria-label') || '').match(/para\s+(.*)$/i);
    return m ? m[1].trim() : null;
  }
  const RE_SELO = /^(conta comercial|conta empresarial|business account|official business account|conta oficial)/i;
  const textoDoSpan = x => (x.getAttribute('title') || x.textContent || '').trim();
  // v10b: o NOME e o primeiro texto do cabecalho que nao seja o selo nem a dica. Num grupo o nome nao traz title e o
  // primeiro span[title] era a lista de participantes ou a dica.
  function elementoTitulo(h) {
    return [...h.querySelectorAll('span[title], span[dir="auto"]')].find(x => { const t = textoDoSpan(x); return t && !RE_SELO.test(t) && !ehDica(t); }) || null;
  }
  function tituloAberto() {
    const h = document.querySelector('#main header');
    if (!h) return '';
    // v9h (08/12): contas WhatsApp Business tem no cabecalho um selo "Conta comercial" (span[title]) antes do
    // nome; esse selo nao e o titulo (e clicar nele nao abre o painel de info).
    const s = elementoTitulo(h);
    return s ? textoDoSpan(s) : '';
  }
  // NESTE BUILD (02/09/2026) o data-id e so um hexadecimal sem JID e as classes sao ofuscadas. O que e
  // fiavel: o carimbo [hora, data] REMETENTE: das mensagens, o icone de visto nas saidas, o destinatario
  // do composer para o NUMERO, e o cabecalho (subtitulo "info do grupo" / lista de participantes) para GRUPO.
  function contextoAberto() {
    const h = document.querySelector('#main header');
    if (!h) return null;
    const titulo = tituloAberto();
    const ls = (h.innerText || '').split('\n').map(s => s.trim()).filter(Boolean);
    const sub = ls.slice(1).join(' | ');
    const grupo = !!h.querySelector('[data-icon*="group"], [data-icon*="community"]')
      || /info do grupo|dados do grupo|detalhes do grupo|group info|participantes|participants|membros|members|comunidade|community/i.test(sub)
      || ls.slice(1).some(l => /(^|, )(você|you)(,|$)/i.test(l) || (l.split(',').length >= 3 && !/\d{3}\s?\d{3}\s?\d{3}/.test(l)));
    const alvo = alvoDoComposer();
    let numero = (alvo && ehNumero(alvo)) ? soDigitos(alvo) : (ehNumero(titulo) ? soDigitos(titulo) : '');
    if (!numero && !grupo && titulo && numerosGuardados.has(titulo)) numero = numerosGuardados.get(titulo);
    return { titulo, grupo, numero, chave: numero || (titulo ? 'nome:' + titulo : '') };
  }
  async function esperarContexto(ms) {
    const fim = Date.now() + (ms || 6000);
    let c = null;
    while (Date.now() < fim) {
      c = contextoAberto();
      if (c && (c.numero || c.titulo) && document.querySelector('#main div[data-id], #main [data-pre-plain-text]')) return c;
      await espera(250);
    }
    return c;
  }
  const ehGrupo = c => !!(c && c.grupo);

  // Contacto GUARDADO com nome: o composer nao diz o numero. Abre-se o painel de info (clique no cabecalho),
  // le-se o "+351 ..." e fecha-se com Escape. Uma vez por titulo; fica guardado.
  async function numeroPeloPainel(titulo) {
    if (!titulo || numerosGuardados.has(titulo)) return numerosGuardados.get(titulo) || '';
    const h = document.querySelector('#main header');
    if (!h) return '';
    const antes = (document.body.innerText || '');
    // v9h: clicar no NOME (nao no selo "Conta comercial", que so mostra uma dica)
    ([...h.querySelectorAll('span[title]')].find(x => (x.getAttribute('title') || '').trim() === titulo)
      || elementoTitulo(h)
      || h).click();
    await espera(900);
    let numero = ''; let ehGrupoPainel = false;
    // v9d (08/12/2026): so conta o texto que APARECEU com o painel. O body inteiro tem a lista de conversas, com
    // os numeros de outros contactos: dava "mais de um numero = grupo" para TODOS os contactos guardados com nome
    // (o robo nunca lhes conseguia responder; 08/12 o 351931992662 guardado como "Danilo").
    // Um numero conta se aparece MAIS vezes depois de abrir o painel do que antes (o proprio numero pode ja estar
    // escrito na conversa; os da lista de conversas nao mudam).
    const RE_NUM = /\+\s?\d{2,3}[\s\d]{8,14}/g;
    const contar = t => { const m = new Map(); for (const x of (t.match(RE_NUM) || []).map(soDigitos)) m.set(x, (m.get(x) || 0) + 1); return m; };
    const numAntes = contar(antes);
    const linhasAntes = new Set(antes.split('\n').map(s => s.trim()).filter(Boolean));
    for (let i = 0; i < 6 && !numero && !ehGrupoPainel; i++) {
      const tudo = (document.body.innerText || '');
      const novosNums = [...contar(tudo).entries()].filter(([n, k]) => k > (numAntes.get(n) || 0)).map(([n]) => '+' + n);
      const txt = tudo.split('\n').map(s => s.trim()).filter(s => s && !linhasAntes.has(s)).join('\n') + '\n' + novosNums.join('\n');
      // v9b: o painel de um GRUPO tambem tem numeros (os participantes) -- a 23:16 apanhou o numero de um
      // participante de "Brasileiros na Guarda". Se o painel fala de participantes/membros/sair do grupo, e grupo: zero numeros.
      if (/\d+\s+(participantes|members|membros)|sair do grupo|exit group|leave group|info do grupo|group info|descri[çc][ãa]o do grupo|criado por|created by/i.test(txt)) { ehGrupoPainel = true; break; }
      const m = txt.match(/\+\s?\d{2,3}[\s\d]{8,14}/g) || [];
      const cands = [...new Set(m.map(soDigitos))].filter(d => d.length >= 11 && d !== OWN);
      if (cands.length === 1) numero = cands[0];          // mais do que um numero no painel = nao e um contacto
      else if (cands.length > 1) { ehGrupoPainel = true; break; }
      if (!numero) await espera(400);
    }
    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
    const btnFechar = document.querySelector('[data-icon="x"], [aria-label="Fechar"], [aria-label="Close"]');
    if (btnFechar) { try { btnFechar.closest('button,[role="button"]')?.click(); } catch {} }
    await espera(500);
    if (ehGrupoPainel) { marcarGrupo(titulo); log('painel diz GRUPO, nunca:', titulo); return ''; }
    if (numero) { numerosGuardados.set(titulo, numero); guardaMapa(KEY_NUMEROS, numerosGuardados); log('numero lido no painel para', titulo, '->', numero.slice(0, 5) + '***' + numero.slice(-3)); }
    else log('painel de info sem numero para', titulo);
    return numero;
  }

  function mensagensAbertas(ctx) {
    const out = [];
    for (const m of document.querySelectorAll('#main div[data-id]')) {
      const id = m.getAttribute('data-id') || '';
      const pre = m.querySelector('[data-pre-plain-text]');
      const meta = pre ? (pre.getAttribute('data-pre-plain-text') || '') : '';
      const rem = (meta.match(/\]\s*(.*?):\s*$/) || [])[1] || '';
      const icone = m.querySelector('[data-icon="msg-check"],[data-icon="msg-dblcheck"],[data-icon="msg-time"]');
      const visto = !!icone || !!m.querySelector('[aria-label*="Enviada"],[aria-label*="Entregue"],[aria-label*="Lida"],[aria-label*="Sent"],[aria-label*="Delivered"],[aria-label*="Read"]');
      const estado = icone ? ({ 'msg-time': 'relogio', 'msg-check': 'visto', 'msg-dblcheck': 'entregue' }[icone.getAttribute('data-icon')] || 'visto') : (visto ? 'visto' : null);
      const remD = soDigitos(rem);
      const proprio = visto || (!!meta && (remD === OWN || rem === ',' || rem === ''));
      const doContacto = !!(meta && ctx && ((ctx.numero && remD === ctx.numero) || (ctx.titulo && rem === ctx.titulo)));
      const incerta = !proprio && !!meta && !!ctx && !doContacto;
      const dir = (proprio || incerta) ? 'saida' : 'entrada';
      const texto = (m.querySelector('.copyable-text span.selectable-text, .selectable-text')?.innerText || pre?.innerText || '').trim();
      const audio = pareceAudio(m);
      const video = !audio && pareceVideo(m);
      const img = !!m.querySelector('img[src^="blob:"]') && !audio && !video;
      // v9j (adendo 2, 08/12): mensagem sem texto que nao se reconhece NUNCA e saltada em silencio (as notas de voz
      // eram: 0 audios da porta do PC em 30 dias). Vai como 'desconhecido' e fica no log.
      let tipo = audio ? 'audio' : (video ? 'video' : (img ? 'imagem' : (texto ? 'texto' : 'desconhecido')));
      if (tipo === 'desconhecido' && pareceDocumento(m)) tipo = 'documento';
      // v9y (08/12, chamada-4): o aviso de chamada perdida/nao atendida chega como bolha sem .selectable-text
      // (icones=tail-in) e ia como 'desconhecido' -> o robo respondia "Nao consegui abrir essa mensagem".
      if (tipo === 'desconhecido' && pareceChamadaPerdida(m)) tipo = 'chamada_perdida';
      const th = meta.match(/^\[(\d{1,2}:\d{2}),\s*(\d{2})\/(\d{2})\/(\d{4})\]/);
      const ts = th ? `${th[4]}-${th[3]}-${th[2]}T${th[1].padStart(5, '0')}:00` : null;
      if (tipo === 'desconhecido') {
        const icones = [...m.querySelectorAll('[data-icon]')].map(x => x.getAttribute('data-icon')).slice(0, 8).join(',');
        log('mensagem sem texto nao reconhecida (vai como desconhecido)', id, 'icones=' + icones,
          'txt=' + (m.innerText || '').replace(/\s+/g, ' ').slice(0, 60));
      }
      if (tipo === 'chamada_perdida') {
        log('aviso de chamada perdida', id, 'txt=' + (m.innerText || '').replace(/\s+/g, ' ').slice(0, 60));
      }
      out.push({ id, dir, incerta, rem, texto, tipo, ts, estado, el: m });
    }
    return out;
  }

  async function blobParaBase64(url) {
    const r = await fetch(url);
    const b = await r.blob();
    const b64 = await new Promise((res, rej) => { const fr = new FileReader(); fr.onload = () => res(fr.result.split(',')[1]); fr.onerror = rej; fr.readAsDataURL(b); });
    return { b64, mime: b.type || 'application/octet-stream', bytes: b.size };
  }
  // v9j: nota de voz / audio reconhecido por varios sinais (o WhatsApp Web muda os nomes dos icones).
  // v10a (14/12): as notas de voz de 13/12 (whatsapp_messages 2296, 2303-2305) chegaram como 'desconhecido'. Mais
  // sinais: data-testid, botao de tocar/velocidade (1x/1,5x/2x), forma de onda (canvas/svg com muitas barras).
  const RE_ROTULO_AUDIO = /(mensagem de voz|nota de voz|[áa]udio de voz|voice (message|note)|reproduzir|play (audio|voice|message)|[áa]udio|ptt)/i;
  function pareceAudio(m) {
    if (m.querySelector('audio, [data-icon*="audio"], [data-icon*="ptt"], [data-icon*="voice"], [data-icon*="mic"], [data-testid*="audio"], [data-testid*="ptt"], [data-testid*="voice"]')) return true;
    if ([...m.querySelectorAll('[aria-label], [title]')].some(x => RE_ROTULO_AUDIO.test(x.getAttribute('aria-label') || x.getAttribute('title') || ''))) return true;
    const duracao = /(^|[^\d:])\d{1,2}:\d{2}(?![\d:])/.test(m.innerText || '');
    if (m.querySelector('[role="slider"]') && duracao) return true;
    const velocidade = [...m.querySelectorAll('button, [role="button"]')].some(b => /^\s*(1|1[.,]5|2)\s?[x×]\s*$/.test(b.innerText || ''));
    const onda = !!m.querySelector('canvas') || [...m.querySelectorAll('svg')].some(v => v.querySelectorAll('rect, path').length >= 20);
    return duracao && (velocidade || onda) && !!botaoTocar(m);
  }
  const RE_ROTULO_VIDEO = /(v[íi]deo|video)/i;
  function pareceVideo(m) {
    if (m.querySelector('video, [data-icon*="video"], [data-icon*="media-play"], [data-testid*="video"]')) return true;
    return [...m.querySelectorAll('[aria-label], [title]')].some(x => RE_ROTULO_VIDEO.test(x.getAttribute('aria-label') || x.getAttribute('title') || ''));
  }
  function pareceDocumento(m) {
    if (m.querySelector('[data-icon*="document"], [data-icon*="doc-"], [data-icon*="pdf"], [data-testid*="document"]')) return true;
    return /\.(pdf|docx?|xlsx?|pptx?|zip|txt|csv)\b/i.test(m.innerText || '');
  }
  // v10a (F): as ultimas mensagens visiveis, sem os elementos, para o cerebro ler a conversa como o Danilo a ve
  function contextoVisivel(msgs) {
    return (msgs || []).slice(-20).map(m => ({ id: m.id, dir: m.dir, tipo: m.tipo, texto: (m.texto || '').slice(0, 600), ts: m.ts }));
  }
  // v9y: bolha de chamada perdida / nao atendida (PT-BR "Ligação de voz perdida", PT-PT "Chamada de voz perdida", EN "Missed voice call")
  const RE_CHAMADA_PERDIDA = /((liga[çc][ãa]o|chamada) (de )?(voz|v[íi]deo)( perdida| n[ãa]o atendida)?|(liga[çc][ãa]o|chamada) perdida|n[ãa]o atendida|missed (voice |video )?call|ligar de volta|call back)/i;
  function pareceChamadaPerdida(m) {
    if (m.querySelector('[data-icon*="miss"], [data-icon*="call"], [data-icon*="voice-call"], [data-icon*="video-call"]')) return true;
    const rot = [...m.querySelectorAll('[aria-label], [title]')].map(x => x.getAttribute('aria-label') || x.getAttribute('title') || '').join(' ');
    return RE_CHAMADA_PERDIDA.test((m.innerText || '') + ' ' + rot);
  }
  function botaoTocar(el) {
    const cands = [...el.querySelectorAll('button, [role="button"]')];
    return cands.find(b => b.querySelector('[data-icon*="play"], [data-icon*="audio-download"], [data-icon*="download"]'))
      || cands.find(b => /(reproduzir|play|descarregar|download|transferir)/i.test(b.getAttribute('aria-label') || ''))
      || null;
  }
  // v9k: os bytes da nota de voz vem do audio_pagina.js (mundo da pagina), que apanha o <audio> fora do DOM.
  function bytesParaBase64(buf) {
    const u = new Uint8Array(buf); let s = '';
    for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000));
    return btoa(s);
  }
  // v11a (17/12/2026): os ganchos do mundo da pagina estao vivos, e que caminho o WhatsApp usou nas ultimas notas?
  function pingAudioPagina() {
    return new Promise((resolve) => {
      const fim = setTimeout(() => { window.removeEventListener('message', ouvir); resolve(null); }, 800);
      function ouvir(e) { if (e.source !== window || !e.data || e.data.__vigia !== 'pong-audio') return; clearTimeout(fim); window.removeEventListener('message', ouvir); resolve(e.data); }
      window.addEventListener('message', ouvir);
      window.postMessage({ __vigia: 'ping-audio' }, '*');
    });
  }
  // v11a: o ultimo blob de audio que a pagina criou nos ultimos N segundos (rede de seguranca quando a nota ja tinha
  // sido descarregada/tocada antes de a captura ser armada)
  function ultimoAudioPagina(ms) {
    return new Promise((resolve) => {
      const fim = setTimeout(() => { window.removeEventListener('message', ouvir); resolve(null); }, 1500);
      function ouvir(e) { if (e.source !== window || !e.data || e.data.__vigia !== 'ultimo-audio') return; clearTimeout(fim); window.removeEventListener('message', ouvir); resolve(e.data.bytes ? e.data : null); }
      window.addEventListener('message', ouvir);
      window.postMessage({ __vigia: 'pedir-ultimo-audio', ms: ms || 20000 }, '*');
    });
  }
  // v11b: blobs de audio criados pela pagina nos ultimos minutos (a nota de voz e decifrada ao desenhar a bolha).
  function audiosRecentesPagina(ms) {
    return new Promise((resolve) => {
      const fim = setTimeout(() => { window.removeEventListener('message', ouvir); resolve([]); }, 2500);
      function ouvir(e) { if (e.source !== window || !e.data || e.data.__vigia !== 'audios-recentes') return; clearTimeout(fim); window.removeEventListener('message', ouvir); resolve(e.data.lista || []); }
      window.addEventListener('message', ouvir);
      window.postMessage({ __vigia: 'pedir-audios-recentes', ms: ms || 900000 }, '*');
    });
  }
  const LS_AUDIOS_USADOS = 'vigia_audios_usados';
  const chaveAudio = (b) => { const u = new Uint8Array(b.bytes, 0, Math.min(256, b.bytes.byteLength)); let h = 0; for (const x of u) h = (h * 31 + x) >>> 0; return b.size + ':' + h; };
  async function duracaoDoAudio(buf) {
    try {
      const AC = window.OfflineAudioContext || window.webkitOfflineAudioContext;
      const ctx = AC ? new AC(1, 48000, 48000) : new (window.AudioContext || window.webkitAudioContext)();
      const ab = await ctx.decodeAudioData(buf.slice(0));
      try { if (ctx.close) ctx.close(); } catch {}
      return ab.duration;
    } catch (e) { return null; }
  }
  function duracaoDaBolha(el) {
    const m = (el.innerText || '').match(/(?:^|\s)(\d{1,2}):(\d{2})(?:\s|$)/);
    return m ? parseInt(m[1], 10) * 60 + parseInt(m[2], 10) : null;
  }
  // Escolhe, entre os blobs recentes ainda nao usados, o que tem a duracao da bolha (tolerancia 1,5 s). Se a bolha nao
  // disser a duracao e houver um so candidato, e esse. Marca-se como usado para a bolha seguinte nao o repetir.
  async function apanharPorRecentes(el, forcar) {
    const lista = await audiosRecentesPagina(900000);
    if (!lista.length) { log('recentes: a pagina nao tem blobs de audio recentes'); return null; }
    const usados = setDe(LS_AUDIOS_USADOS);
    const cands = lista.filter(b => b.bytes && b.bytes.byteLength > 500 && (forcar || !usados.has(chaveAudio(b))));
    const dBolha = duracaoDaBolha(el);
    const medidos = [];
    for (const b of cands) medidos.push({ b, dur: await duracaoDoAudio(b.bytes) });
    log('recentes:', lista.length, 'blobs, candidatos', cands.length, 'bolha', dBolha, 's, duracoes', JSON.stringify(medidos.map(m => m.dur === null ? null : Math.round(m.dur * 10) / 10)));
    let escolha = null;
    if (dBolha !== null) {
      const perto = medidos.filter(m => m.dur !== null && Math.abs(m.dur - dBolha) <= 1.5).sort((x, y) => Math.abs(x.dur - dBolha) - Math.abs(y.dur - dBolha) || y.b.quando - x.b.quando);
      escolha = perto[0] || null;
    }
    if (!escolha && medidos.length === 1) escolha = medidos[0];
    if (!escolha) return null;
    usados.add(chaveAudio(escolha.b)); guardaSet(LS_AUDIOS_USADOS, usados, 200);
    return { b64: bytesParaBase64(escolha.b.bytes), mime: escolha.b.mime || 'audio/ogg', bytes: escolha.b.bytes.byteLength, via: 'recentes', dur: escolha.dur };
  }
  async function apanharAudio(el, forcar) {
    const diag = await pingAudioPagina();
    const r = await apanharPorRecentes(el, forcar);
    if (r) { log('nota de voz apanhada pelos blobs recentes', r.bytes, 'bytes', r.dur !== null ? Math.round(r.dur) + ' s' : ''); return r; }
    const a = await apanharAudio1(el);
    if (a) return a;
    const u = await ultimoAudioPagina(25000);
    if (u && u.bytes && u.bytes.byteLength > 500) {
      log('nota de voz: apanhada pelo ultimo blob da pagina', u.bytes.byteLength, 'bytes', u.mime || '', 'ha', u.idade_ms, 'ms');
      return { b64: bytesParaBase64(u.bytes), mime: u.mime || 'audio/ogg', bytes: u.bytes.byteLength };
    }
    log('nota de voz SEM som: ganchos=' + JSON.stringify(diag) + ' botao=' + !!(el.querySelector("[aria-label='Reproduzir mensagem de voz'], [aria-label='Play voice message']") || botaoTocar(el))
        + ' audios no DOM=' + document.querySelectorAll('audio').length + ' icones=' + [...el.querySelectorAll('[data-icon]')].map(x => x.getAttribute('data-icon')).join(',').slice(0, 120));
    return null;
  }
  async function apanharAudio1(el) {
    const botao = el.querySelector("[aria-label='Reproduzir mensagem de voz'], [aria-label='Play voice message']")?.closest('button,[role="button"]')
      || el.querySelector("[aria-label='Reproduzir mensagem de voz'], [aria-label='Play voice message']") || botaoTocar(el);
    if (botao) {
      const dados = await new Promise((resolve) => {
        const fim = setTimeout(() => { window.removeEventListener('message', ouvir); resolve(null); }, 15000);
        function ouvir(e) {
          if (e.source !== window || !e.data || (e.data.__vigia !== 'audio-dados' && e.data.__vigia !== 'audio-erro')) return;
          clearTimeout(fim); window.removeEventListener('message', ouvir);
          if (e.data.__vigia === 'audio-erro') { log('audio: erro na pagina', e.data.erro); resolve(null); } else resolve(e.data);
        }
        window.addEventListener('message', ouvir);
        window.postMessage({ __vigia: 'armar-audio', ms: 15000 }, '*');
        botao.click();
        setTimeout(() => { if (!el.querySelector("[aria-label='Pausar mensagem de voz'], [aria-label='Pause voice message']")) botao.click(); }, 4000);
      });
      const pausa = el.querySelector("[aria-label='Pausar mensagem de voz'], [aria-label='Pause voice message']");
      if (pausa) (pausa.closest('button,[role="button"]') || pausa).click();
      if (dados && dados.bytes && dados.bytes.byteLength > 500) {
        return { b64: bytesParaBase64(dados.bytes), mime: dados.mime || 'audio/ogg', bytes: dados.bytes.byteLength };
      }
    }
    let a = el.querySelector('audio[src^="blob:"]');
    if (!a) {
      // tocar SEM SOM ate haver blob, e repor
      const antes = new Set([...document.querySelectorAll('audio')]);
      const mudo = () => document.querySelectorAll('audio').forEach(x => { try { x.muted = true; x.volume = 0; } catch {} });
      const vigia = setInterval(mudo, 50);
      const btn = botaoTocar(el);
      if (btn) { mudo(); btn.click(); }
      for (let i = 0; i < 24 && !a; i++) {
        await espera(500);
        a = el.querySelector('audio[src^="blob:"]') || [...document.querySelectorAll('audio[src^="blob:"]')].find(x => !antes.has(x)) || document.querySelector('audio[src^="blob:"]');
        if (!a && i === 8) { const b2 = botaoTocar(el); if (b2) b2.click(); }   // 1.o clique pode so ter descarregado
      }
      if (a) { try { a.pause(); a.currentTime = 0; } catch {} }
      const pausa = [...el.querySelectorAll('button, [role="button"]')].find(b => b.querySelector('[data-icon*="pause"]') || /(pausa|pause)/i.test(b.getAttribute('aria-label') || ''));
      if (pausa) pausa.click();
      setTimeout(() => { clearInterval(vigia); document.querySelectorAll('audio').forEach(x => { try { x.muted = false; x.volume = 1; } catch {} }); }, 1500);
    }
    if (!a) return null;
    try { return await blobParaBase64(a.src); } catch (e) { log('audio blob falhou', e.message); return null; }
  }
  async function apanharImagem(el) {
    const img = el.querySelector('img[src^="blob:"]');
    if (!img) return null;
    try { return await blobParaBase64(img.src); } catch (e) { log('imagem blob falhou', e.message); return null; }
  }

  async function abrir(row) {
    const alvoEl = row.querySelector('span[title]') || row;
    alvoEl.dispatchEvent(new MouseEvent('mousedown', { bubbles: true }));
    alvoEl.click();
    await espera(1300);
  }
  async function abrirPorTitulo(titulo) {
    const row = linhas().find(r => tituloDaLinha(r) === titulo);
    if (row) { await abrir(row); return await esperarContexto(4000); }
    const busca = document.querySelector('#side div[contenteditable="true"]');
    if (!busca) return null;
    busca.focus();
    document.execCommand('selectAll', false, null);
    document.execCommand('insertText', false, titulo);
    await espera(1500);
    const cand = linhas().find(r => tituloDaLinha(r) === titulo) || linhas()[0];
    if (cand) { await abrir(cand); }
    busca.focus(); document.execCommand('selectAll', false, null); document.execCommand('delete', false, null);
    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
    await espera(400);
    return await esperarContexto(4000);
  }
  // v10a (14/12): o NUMERO que se le no ecra da conversa aberta (composer "para +351 ..." ou cabecalho com o numero).
  // Nada do mapa titulo->numero: isto e o que confirma o numero antes do Enter.
  function numeroDoEcra(c) {
    c = c || contextoAberto();
    if (!c || c.grupo) return '';
    const alvo = alvoDoComposer();
    if (alvo && ehNumero(alvo)) return soDigitos(alvo);
    return ehNumero(c.titulo) ? soDigitos(c.titulo) : '';
  }
  // v10a (14/12): ja nao escreve na pesquisa da lista (uma pesquisa deixada escrita esvaziava a lista e a vigia deixava
  // de ver conversas novas). So abre a linha cujo titulo E o numero, e so devolve true com o numero confirmado no
  // ecra. Contactos guardados com nome abrem-se pelo link send?phone= (despachar).
  async function abrirPorNumero(numero) {
    if (numeroDoEcra() === numero) return true;
    const row = linhas().find(r => soDigitos(tituloDaLinha(r)) === numero);
    if (!row) return false;
    await abrir(row);
    const c = await esperarContexto(4000);
    return !!(c && numeroDoEcra(c) === numero);
  }

  // --- enviar (so o que vem da fila do cerebro) -----------------------------
  function botaoEnviar() {
    return document.querySelector('footer button[aria-label="Enviar"]')
        || document.querySelector('footer [data-icon="wds-ic-send-filled"]')?.closest('button')
        || document.querySelector('footer [data-icon="send"]')?.closest('button') || null;
  }
  // v9s (08/12/2026 16:57): textos com mudancas de linha ("app:\n\n• Parceiros") leem-se na bolha sem espaco
  // ("app:• Parceiros"); a comparacao falhava, a entrega dava "sem bolha" e o texto saia 3 vezes. Compara-se sem
  // espaco nenhum.
  const semEspacos = t => norm(t).replace(/\s+/g, '');
  // v11k (20/12/2026): na bolha os emojis sao imagens e o texto lido vem sem eles ("Olá Teste!  O que precisas"): todas as
  // mensagens com emoji davam "sem bolha em 5 s" e saiam duas vezes. Compara-se tambem so por letras e algarismos.
  const mesmoInicio = (a, b) => !!b && (a === b || (b.length > 50 && a.startsWith(b.slice(0, 50))));
  const mesmoTexto = (bolha, texto) => mesmoInicio(semEspacos(bolha), semEspacos(texto)) || mesmoInicio(soLetras(bolha), soLetras(texto));
  function bolhaDoTexto(ctx, texto, antes) {
    return mensagensAbertas(ctx).filter(m => m.dir === 'saida' && !antes.has(m.id) && mesmoTexto(m.texto, texto)).slice(-1)[0] || null;
  }
  // v10c: so letras e algarismos (os emojis sao imagens na caixa e os espacos mudam com as linhas)
  const soLetras = t => (t || '').normalize('NFC').toLowerCase().replace(/[^\p{L}\p{N}]+/gu, '');
  const caixaTem = (c, texto) => soLetras(c.innerText) === soLetras(texto) && (!!soLetras(texto) || !!(c.innerText || '').trim() || !!c.querySelector('img'));
  // v12c (20/12/2026): o insertText com o texto inteiro perdia as mudancas de linha e o link de pagamento saiu colado a
  // palavra seguinte ("...2f46Assim"): no iPhone do Danilo abriu "Este link nao e valido". Escreve-se linha a linha e
  // confere-se que as linhas la estao; se nao, cola-se; em ultimo caso vai tudo numa linha, mas com espaco pelo meio.
  const linhasComTexto = t => (t || '').split(/\r?\n/).map(soLetras).filter(Boolean);
  const temLinhas = (lido, texto) => { const l = linhasComTexto(lido), e = linhasComTexto(texto); return l.length === e.length && l.every((x, i) => x === e[i]); };
  async function escreverNaCaixa(c, texto) {
    const certo = () => caixaTem(c, texto) && temLinhas(c.innerText, texto);
    c.focus();
    const ls = texto.split(/\r?\n/);
    for (let i = 0; i < ls.length; i++) {
      if (i) { document.execCommand('insertLineBreak', false, null); await espera(60); }
      if (ls[i]) { document.execCommand('insertText', false, ls[i]); await espera(60); }
    }
    await espera(300);
    if (certo()) return 'linhas';
    await limparCaixa(c); c.focus();
    const dt = new DataTransfer(); dt.setData('text/plain', texto);
    c.dispatchEvent(new ClipboardEvent('paste', { clipboardData: dt, bubbles: true, cancelable: true }));
    await espera(300);
    if (certo()) { log('escrito por colagem (linha a linha nao ficou)'); return 'colado'; }
    await limparCaixa(c); c.focus();
    document.execCommand('insertText', false, texto.replace(/\s*\r?\n\s*/g, '  '));
    await espera(300);
    log('as mudancas de linha nao entraram: vai numa linha so, com espacos');
    return 'uma-linha';
  }
  // o editor do WhatsApp so da pela selecao um instante depois: selecionar e apagar de seguida nao apagava nada
  async function limparCaixa(c) {
    for (let i = 0; i < 4; i++) {
      if (!(c.innerText || '').trim() && !c.querySelector('img')) return true;
      c.focus(); document.execCommand('selectAll', false, null); await espera(150);
      document.execCommand('delete', false, null); await espera(200);
    }
    return !(c.innerText || '').trim() && !c.querySelector('img');
  }
  // v12a (20/12/2026, ordem da Claude.ai: nunca a mesma frase duas vezes seguidas ao mesmo numero). Antes de QUALQUER
  // envio le-se a conversa: se a ultima bolha e nossa e ja diz isto, nao se envia. Num reenvio basta estar nas ultimas 6.
  function jaNaConversa(mensagens, texto, reenvio) {
    const ultima = mensagens[mensagens.length - 1];
    if (ultima && ultima.dir === 'saida' && mesmoTexto(ultima.texto, texto)) return ultima;
    return reenvio ? mensagens.filter(m => m.dir === 'saida').slice(-6).reverse().find(m => mesmoTexto(m.texto, texto)) || null : null;
  }
  // Devolve {ok, msg_id, estado, erro}. ok SO quando a bolha com este texto apareceu NESTA conversa.
  async function enviar(texto, numeroEsperado, antesOriginal, tituloConfiado) {
    if (ENVIO_DESLIGADO) { log('ENVIO DESLIGADO: NAO envio para', numeroEsperado); return { ok: false, erro: 'envio desligado' }; }
    // v9i: conversa aberta pelo link /send?phone= -> o link ja garante o numero; aqui confirma-se que continua a
    // ser a MESMA conversa (titulo igual) do principio ao fim do envio.
    // v10a (14/12): a conversa certa = o titulo confirmado na abertura (link ou numero no ecra) E, se o ecra mostrar um
    // numero, esse numero. Um cabecalho que se esta a redesenhar (titulo vazio por um instante) nao e "a conversa mudou":
    // espera-se ate 2 s (de 09 a 13/12 houve 6 falhas 'conversa mudou antes de enviar' com a conversa certa aberta).
    const tituloAlvo = tituloConfiado || (numeroDoEcra() === numeroEsperado ? tituloAberto() : '');
    const certa = c => !!c && !c.grupo && !!tituloAlvo && c.titulo === tituloAlvo && (!numeroDoEcra(c) || numeroDoEcra(c) === numeroEsperado);
    const aindaCerta = async () => {
      for (let i = 0; i < 8; i++) { const c = contextoAberto(); if (c && c.titulo) return certa(c) ? c : null; await espera(250); }
      return null;
    };
    const cAberta = await aindaCerta();
    if (!cAberta) { log('ABORTAR: conversa aberta nao e', numeroEsperado); return { ok: false, erro: 'conversa aberta nao e a certa' }; }
    // a bolha de uma tentativa anterior apareceu tarde? entao ja esta enviada -- nunca duplicar
    const tardia = antesOriginal ? bolhaDoTexto(cAberta, texto, antesOriginal) : null;
    if (tardia) { enviadas.add(tardia.id); guardaSet(KEY_ENVIADAS, enviadas); return { ok: true, msg_id: tardia.id, estado: tardia.estado || 'visto', tardia: true }; }
    const antes = new Set(mensagensAbertas(cAberta).filter(m => m.dir === 'saida').map(m => m.id));
    const c = document.querySelector('footer div[contenteditable="true"]');
    if (!c) return { ok: false, erro: 'sem composer' };
    if ((c.innerText || '').trim()) log('havia um rascunho na caixa de escrever: limpo antes de escrever');
    if (!(await limparCaixa(c))) { log('ABORTAR: a caixa de escrever nao ficou limpa'); return { ok: false, erro: 'rascunho antigo na caixa' }; }
    await escreverNaCaixa(c, texto);
    await espera(Math.min(2500, 600 + texto.length * 15));
    // a conversa ainda e a certa? (a varredura ja nao corre ao mesmo tempo, mas o WhatsApp pode mudar sozinho)
    const cAntesDeEnviar = await aindaCerta();
    if (!cAntesDeEnviar) {
      try { if (c.isConnected) await limparCaixa(c); } catch {}
      log('ABORTAR antes do clique: a conversa mudou para', tituloAberto());
      return { ok: false, erro: 'conversa mudou antes de enviar' };
    }
    if (!c.isConnected || !caixaTem(c, texto)) {
      try { if (c.isConnected) await limparCaixa(c); } catch {}
      log('ABORTAR antes do clique: a caixa nao tem exatamente o texto a enviar');
      return { ok: false, erro: 'a caixa nao tem o texto certo' };
    }
    const btn = botaoEnviar();
    if (btn) btn.click();
    else c.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true }));
    if (localStorage.getItem(LS_RECARGA_TESTE) && itemAtual && /prova/.test(itemAtual.motivo || '')) {
      localStorage.removeItem(LS_RECARGA_TESTE);
      // 2,5 s depois do clique: a mensagem ja saiu (o caso do incidente das 16:56), a pagina recarrega antes da confirmacao
      await espera(2500);
      log('PROVA: recarrego a pagina 2,5 s depois do clique de enviar');
      location.reload();
      await espera(30000);                                   // a pagina morre aqui
    }
    // CONFIRMACAO: a bolha com este texto tem de aparecer nesta conversa (ate 5 s); se ficar de relogio
    // (sem rede), espera-se mais 15 s pelo visto.
    let bolha = null; const t0 = Date.now();
    while (Date.now() - t0 < 5000 && !bolha) {
      await espera(400);
      const agora = await aindaCerta();
      if (!agora) return { ok: false, erro: 'conversa mudou depois do clique' };
      bolha = bolhaDoTexto(agora, texto, antes);
    }
    // v12a: a caixa tinha exatamente este texto, clicou-se Enviar e ela ficou vazia: se nasceu uma bolha nossa nesta
    // conversa, e esta, mesmo que o texto se leia de outra maneira. Espera-se por ela ate 12 s antes de dizer que falhou.
    while (!bolha && !(c.innerText || '').trim() && Date.now() - t0 < 12000) {
      const agora = await aindaCerta();
      if (!agora) return { ok: false, erro: 'conversa mudou depois do clique' };
      bolha = bolhaDoTexto(agora, texto, antes) || mensagensAbertas(agora).filter(m => m.dir === 'saida' && !antes.has(m.id)).slice(-1)[0] || null;
      if (bolha && !mesmoTexto(bolha.texto, texto)) log('bolha nova com o texto lido de outra maneira: dou por enviada', JSON.stringify((bolha.texto || '').slice(0, 80)));
      if (!bolha) await espera(600);
    }
    if (!bolha) return { ok: false, erro: 'sem bolha em 12 s', composer_vazio: !(c.innerText || '').trim() };
    while (bolha.estado === 'relogio' && Date.now() - t0 < 20000) {
      await espera(1000);
      const agora = contextoAberto(); if (!certa(agora)) break;
      bolha = bolhaDoTexto(agora, texto, antes) || bolha;
    }
    enviadas.add(bolha.id); guardaSet(KEY_ENVIADAS, enviadas);
    return { ok: bolha.estado !== 'relogio', msg_id: bolha.id, estado: bolha.estado || 'visto', erro: bolha.estado === 'relogio' ? 'ficou de relogio 20 s' : null };
  }

  // v11a (17/12/2026, equipa-reforco 4b): NOTA DE VOZ DE RESPOSTA. O ficheiro OGG/Opus entra pela porta do
  // arrastar-e-largar do WhatsApp Web (DataTransfer com o File), aparece a pre-visualizacao, clica-se Enviar e
  // confirma-se a bolha nova NESTA conversa. Uma tentativa so: se falhar, o servidor manda o texto 30 s depois.
  function ficheiroDeB64(b64, mime, nome) { return new File([deB64(b64)], nome, { type: mime || 'audio/ogg' }); }
  // v11e: o botao de enviar da pre-visualizacao (fora do rodape da conversa), onde quer que o WhatsApp o desenhe
  function botaoEnviarMedia() {
    const cands = [...document.querySelectorAll('[aria-label="Enviar"], [aria-label="Send"], [data-icon="send"], [data-icon="wds-ic-send-filled"], [data-icon="send-light"], [aria-label*="Enviar"]')]
      .filter(b => !b.closest('#main footer') && visivel(b.closest('button,[role="button"]') || b));
    const b = cands[0];
    return b ? (b.closest('button,[role="button"]') || b) : null;
  }
  function sinaisPreview(nomeFicheiro) {
    const txt = document.body.innerText || '';
    return {
      ficheiro: txt.includes(nomeFicheiro),
      dialogos: document.querySelectorAll('[role="dialog"], [data-animate-modal-body], [data-animate-modal-popup]').length,
      enviar: [...document.querySelectorAll('[aria-label]')].map(rotuloDe).filter(t => /enviar|send/i.test(t)).slice(0, 6),
      icones: [...document.querySelectorAll('[data-icon*="send"]')].map(x => x.getAttribute('data-icon')).slice(0, 6),
    };
  }
  async function enviarAudio(item, numeroEsperado, tituloConfiado) {
    if (ENVIO_DESLIGADO) return { ok: false, erro: 'envio desligado' };
    const tituloAlvo = tituloConfiado || (numeroDoEcra() === numeroEsperado ? tituloAberto() : '');
    const certa = c => !!c && !c.grupo && !!tituloAlvo && c.titulo === tituloAlvo && (!numeroDoEcra(c) || numeroDoEcra(c) === numeroEsperado);
    const c0 = contextoAberto();
    if (!certa(c0)) return { ok: false, erro: 'audio: conversa aberta nao e a certa' };
    const antes = new Set(mensagensAbertas(c0).map(m => m.id));
    const alvo = document.querySelector('#main');
    if (!alvo) return { ok: false, erro: 'audio: sem painel da conversa' };
    let f;
    try { f = ficheiroDeB64(item.audio_b64, item.mime || 'audio/ogg', 'nota-de-voz.ogg'); } catch (e) { return { ok: false, erro: 'audio: ficheiro invalido ' + e.message }; }
    // v11f: o ficheiro e largado pelo MUNDO DA PAGINA (audio_pagina.js), por ordem drop -> paste -> input; aqui so se
    // espera a pre-visualizacao (ate 7 s cada) e se clica Enviar. Nunca se clica em "Documento" (janela do Windows).
    const diag = [];
    const fechar = () => document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
    const esperarPreview = async (ms) => {
      let b = null; const t = Date.now();
      while (Date.now() - t < ms && !(b = botaoEnviarMedia())) await espera(300);
      if (!b) diag.push('sinais=' + JSON.stringify(sinaisPreview('nota-de-voz.ogg')));
      return b;
    };
    const largarNaPagina = (via) => new Promise((resolve) => {
      const fim = setTimeout(() => { window.removeEventListener('message', ouvir); resolve(['sem resposta da pagina']); }, 3000);
      function ouvir(e) { if (e.source !== window || !e.data || e.data.__vigia !== 'ficheiro-largado') return; clearTimeout(fim); window.removeEventListener('message', ouvir); resolve(e.data.feito || []); }
      window.addEventListener('message', ouvir);
      window.postMessage({ __vigia: 'largar-ficheiro', via, bytes: deB64(item.audio_b64).buffer, mime: item.mime || 'audio/ogg', nome: 'nota-de-voz.ogg' }, '*');
    });
    let btn = null, via = '';
    // v11g: primeiro o arrasto VERDADEIRO pelo depurador (service worker), com o .ogg que o servidor gravou no disco
    if (item.audio_path) {
      const r = alvo.getBoundingClientRect();
      const resp = await new Promise((ok) => {
        try {
          chrome.runtime.sendMessage({ tipo: 'largar_cdp', caminho: item.audio_path, x: r.left + r.width / 2, y: r.top + r.height / 2 },
            (x) => { void chrome.runtime.lastError; ok(x || { ok: false, erro: 'sem resposta do worker' }); });
        } catch (e) { ok({ ok: false, erro: e.message }); }
      });
      diag.push('cdp=' + JSON.stringify(resp).slice(0, 160));
      btn = await esperarPreview(9000);
      if (btn) via = 'cdp';
      if (!btn) {
        // v11h: o arrasto nao pegou (separador escondido) -> menu Anexar + ficheiro no input pelo depurador
        const btnAnexar = [...document.querySelectorAll('footer button, footer [role="button"], #main button, #main [role="button"]')]
          .find(b => /^(anexar|attach|adicionar|\+)$/i.test(rotuloDe(b).trim()) || b.querySelector('[data-icon="plus-rounded"], [data-icon="clip"], [data-icon="attach-menu-plus"], [data-icon="plus"]'));
        if (btnAnexar) {
          // v11j: clique VERDADEIRO pelo depurador (os eventos sinteticos nao abriam o menu)
          const r0 = btnAnexar.getBoundingClientRect();
          const rc = await new Promise((ok) => { try { chrome.runtime.sendMessage({ tipo: 'clicar_cdp', x: r0.left + r0.width / 2, y: r0.top + r0.height / 2 }, (x) => { void chrome.runtime.lastError; ok(x || { ok: false }); }); } catch (e) { ok({ ok: false, erro: e.message }); } });
          diag.push('clique=' + JSON.stringify(rc).slice(0, 80));
          await espera(1200);
          diag.push('menu=' + [...document.querySelectorAll('[role="application"] li, [role="menu"] li, ul li [role="button"], [data-animate-dropdown-item]')].map(x => (x.innerText || '').trim()).filter(Boolean).slice(0, 8).join('/'));
        }
        const resp2 = await new Promise((ok) => {
          try {
            chrome.runtime.sendMessage({ tipo: 'input_cdp', caminho: item.audio_path },
              (x) => { void chrome.runtime.lastError; ok(x || { ok: false, erro: 'sem resposta do worker' }); });
          } catch (e) { ok({ ok: false, erro: e.message }); }
        });
        diag.push('anexar=' + !!btnAnexar + ' input_cdp=' + JSON.stringify(resp2).slice(0, 220));
        btn = await esperarPreview(10000);
        if (btn) via = 'input_cdp';
      }
      if (!btn) { log('audio v11h: sem pre-visualizacao;', diag.join(' ')); return { ok: false, erro: ('audio: sem pre-visualizacao (' + diag.join(' ') + ')').slice(0, 190) }; }
    }
    if (!btn) for (via of ['drop', 'paste', 'input']) {
      if (via === 'input') {
        // abre o menu Anexar para o input accept="*" existir
        const btnAnexar = [...document.querySelectorAll('footer button, footer [role="button"], #main button, #main [role="button"]')]
          .find(b => /^(anexar|attach|adicionar|\+)$/i.test(rotuloDe(b).trim()) || b.querySelector('[data-icon="plus-rounded"], [data-icon="clip"], [data-icon="attach-menu-plus"], [data-icon="plus"]'));
        if (btnAnexar) { btnAnexar.click(); await espera(800); }
      }
      const feito = await largarNaPagina(via);
      diag.push(via + '=' + JSON.stringify(feito));
      btn = await esperarPreview(7000);
      if (btn) break;
      fechar(); await espera(300);
    }
    if (!btn) { fechar(); log('audio: sem pre-visualizacao; diagnostico:', diag.join(' ')); return { ok: false, erro: ('audio: sem pre-visualizacao do ficheiro (' + diag.join(' ') + ')').slice(0, 190) }; }
    log('audio: pre-visualizacao aberta via', via, diag.join(' '));
    if (!certa(contextoAberto())) { document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); return { ok: false, erro: 'audio: conversa mudou antes de enviar' }; }
    btn.click();
    let bolha = null; const t1 = Date.now();
    while (Date.now() - t1 < 12000 && !bolha) {
      await espera(500);
      const c = contextoAberto(); if (!certa(c)) return { ok: false, erro: 'audio: conversa mudou depois do clique' };
      bolha = mensagensAbertas(c).filter(m => m.dir === 'saida' && !antes.has(m.id)).slice(-1)[0] || null;
    }
    if (!bolha) return { ok: false, erro: 'audio: sem bolha em 12 s' };
    enviadas.add(bolha.id); guardaSet(KEY_ENVIADAS, enviadas);
    log('nota de voz enviada', numeroEsperado.slice(-3), 'bolha', bolha.id, bolha.tipo, bolha.estado || '');
    return { ok: true, msg_id: bolha.id, estado: bolha.estado || 'visto', tipo: bolha.tipo };
  }
  // v11a (4c): um grupo aberto fecha-se antes de se ir a conversa certa (Escape fecha a conversa no WhatsApp Web)
  async function fecharGrupoSeAberto() {
    const c = contextoAberto();
    if (!c || !c.grupo) return false;
    log('grupo aberto (' + (c.titulo || '?') + '): fecho antes de enviar');
    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
    await espera(700);
    return true;
  }

  // --- tranca unica ----------------------------------------------------------
  // v9: varredura, despacho e comandos partilham UMA tranca. A 02/09 21:08 a varredura abriu um grupo no
  // segundo em que o despacho escrevia a resposta -- a resposta perdeu-se e o cerebro achou que saiu.
  let ocupada = false;
  const saltadas = new Map();   // titulo -> ate quando (ms) a linha nao se reabre
  const saltar = (titulo, min) => saltadas.set(titulo, Date.now() + min * 60 * 1000);
  // v12b (20/12): so o cabecalho decide o que e grupo. Antes a linha "Nome: texto" bastava, e "Morada: Rua X" (ou a nossa
  // "O teu pedido (Ovos Fulfaro): 1x...") calava a pessoa 30 min: perdeu-se a Mara a 19/12 e o teste do 931 a 20/12.
  const grupos = new Set(); try { for (const t of JSON.parse(localStorage.getItem(KEY_GRUPOS) || '[]')) grupos.add(t); } catch {}
  function marcarGrupo(titulo) { if (!titulo) return; grupos.add(titulo); guardaSet(KEY_GRUPOS, grupos, 300); }

  // --- varredura: mensagens novas -> eventos ---------------------------------
  async function varrer() {
    if (ocupada) return; ocupada = true;
    try {
      const rows = linhas();
      const candidatas = rows.filter(r => temNaoLida(r) && !/^(WhatsApp|Meta AI)$/i.test(tituloDaLinha(r)));
      for (const row of candidatas) {
        const titulo = tituloDaLinha(row);
        if (grupos.has(titulo) || (saltadas.get(titulo) || 0) > Date.now()) continue;
        const naoLidas = nNaoLidas(row);
        await abrir(row);
        let ctx = await esperarContexto(6000);
        if (!ctx) { log('sem contexto, salto 2 min', titulo); saltar(titulo, 2); continue; }
        if (ehGrupo(ctx)) { log('GRUPO, nunca:', titulo); if (ctx.titulo === titulo) marcarGrupo(titulo); else saltar(titulo, 2); continue; }
        // v10a (D): a conversa aberta tem de ser a da linha clicada. A 13/12 o 351933232885 ficou com o nome do grupo
        // "Brasileiros na Guarda", que era o que estava aberto. Se o cabecalho nao bate com a linha, tenta-se de novo
        // no proximo ciclo (sem marcar nada como visto).
        if (ctx.titulo && titulo && ctx.titulo !== titulo) { log('abriu outra conversa (linha', titulo, 'cabecalho', ctx.titulo + ') -> salto este ciclo'); continue; }
        if (!ctx.numero) {
          const n = await numeroPeloPainel(titulo);
          ctx = contextoAberto() || ctx;
          if (!n) { log('sem numero (grupo ou contacto sem numero legivel), salto 10 min', titulo); saltar(titulo, 10); continue; }
          if (!ctx.numero) ctx = { ...ctx, numero: n };   // v9l: numero conhecido (mapa ou painel) mesmo quando o cabecalho de uma conta comercial nao o mostra
        }
        const numero = ctx.numero;
        if (numero === OWN) continue;
        // v10a (D): so um nome de CONTACTO: titulo da linha = cabecalho, nao e numero, nao e '~nome' de perfil, nao e grupo
        const nomeConfirmado = !!(titulo && ctx.titulo === titulo && !ehNumero(titulo) && !/^~/.test(titulo) && !ctx.grupo);
        const nomeGuardado = nomeConfirmado ? titulo : null;
        const msgs = mensagensAbertas(ctx);
        const porVer = msgs.filter(m => !handled.has(m.id));
        const limite = ARRANQUE - 15 * 60 * 1000;
        const recente = m => { const t = tsMs(m.ts); return t === null || t >= limite; };
        let entradas = porVer.filter(m => m.dir === 'entrada');
        entradas = (naoLidas > 0 ? entradas.slice(-naoLidas) : entradas.filter(recente)).slice(-3);
        const saidasDanilo = porVer.filter(m => m.dir === 'saida' && !m.incerta && !enviadas.has(m.id) && m.texto && recente(m)).slice(-3);
        const historico = porVer.length - entradas.length - saidasDanilo.length;
        if (historico > 0) log('baseline:', historico, 'mensagens por ver ficam como historico (badge=' + naoLidas + ')', titulo);
        for (const m of porVer.slice(-6)) log('msg', m.dir + (m.incerta ? '?' : ''), 'rem=' + JSON.stringify(m.rem), m.ts, m.estado || '', JSON.stringify((m.texto || '').slice(0, 40)));
        for (const m of msgs) handled.add(m.id);
        guardaSet(KEY_HANDLED, handled, 3000);
        for (const m of saidasDanilo) {
          try { await bg({ tipo: 'evento', evento: { numero, msg_id: m.id, dir: 'saida-danilo', tipo: 'texto', texto: m.texto, ts: m.ts } }); } catch {}
        }
        const contexto = contextoVisivel(msgs);
        for (const m of entradas) {
          const ev = { numero, msg_id: m.id, dir: 'entrada', tipo: m.tipo, texto: m.texto, ts: m.ts, nome_guardado: nomeGuardado,
                       nome_confirmado: nomeConfirmado, grupo: false, contexto };
          // v10a (E): bolha sem texto mas com botao de tocar -> tenta-se apanhar como nota de voz antes de desistir
          if (m.tipo === 'desconhecido' && botaoTocar(m.el)) { const a = await apanharAudio(m.el); if (a) { m.tipo = ev.tipo = 'audio'; ev.audio_b64 = a.b64; ev.mime = a.mime; log('desconhecido era nota de voz', m.id, a.bytes + ' bytes'); } }
          if (m.tipo === 'audio' && !ev.audio_b64) { const a = await apanharAudio(m.el); if (a) { ev.audio_b64 = a.b64; ev.mime = a.mime; log('nota de voz apanhada', m.id, a.bytes + ' bytes', a.mime); } else log('nota de voz SEM som apanhado (vai com marca)', m.id); }
          if (m.tipo === 'imagem') { const im = await apanharImagem(m.el); if (im) { ev.imagem_b64 = im.b64; ev.mime = im.mime; } }
          try { const r = await bg({ tipo: 'evento', evento: ev }); log('evento', numero, m.tipo, '->', r && r.acao); }
          catch (e) { log('cerebro offline?', e.message); handled.delete(m.id); }
        }
        await espera(500);
      }
    } catch (e) { log('erro na varredura', e); marca('erro', (e && e.message) || e); }
    finally { ocupada = false; marca('varrida', new Date().toISOString()); }
  }

  // --- fila de saida ---------------------------------------------------------
  async function despachar() {
    if (ocupada || ENVIO_DESLIGADO) return; ocupada = true;
    try {
      const r = await bg({ tipo: 'pendentes' });
      for (const item of (r && r.mensagens) || []) {
        const numero = soDigitos(item.numero);
        let res = { ok: false, erro: 'nao tentado' }; let antesOriginal = null; let tent = 0;
        itemAtual = item;
        localStorage.setItem(LS_EM_ENVIO, JSON.stringify({ item, numero, t: Date.now() }));
        // v9u: num REENVIO, se o texto ja esta nas ultimas bolhas enviadas desta conversa, a 1.a vez ja tinha saido
        // (16:57: a pagina recarregou depois do clique e o reenvio mandou outra vez) -> da-se por entregue, sem enviar.
        if (/reenvio/.test(item.motivo || '') && (await abrirPorNumero(numero))) {
          const ja = mensagensAbertas(contextoAberto()).filter(m => m.dir === 'saida').slice(-6).reverse().find(m => mesmoTexto(m.texto, item.texto));
          if (ja) { res = { ok: true, msg_id: ja.id, estado: ja.estado || 'visto', ja_estava: true }; tent = 1; log('reenvio: o texto ja estava na conversa, nao envio outra vez'); }
        }
        const ehAudio = item.tipo === 'audio' && !!item.audio_b64;
        await fecharGrupoSeAberto();
        for (tent = res.ok ? 2 : 1; tent <= (ehAudio ? 1 : 3) && !res.ok; tent++) {
          const aberto = await abrirPorNumero(numero);
          if (!aberto) {
            // v9g (ordem do Danilo 08/12 13:00): a pesquisa nao abriu a conversa certa (contacto guardado com nome,
            // ou numero que nunca escreveu) -> abre-se pelo link oficial no MESMO separador. O envio fica guardado
            // no localStorage para sobreviver ao recarregar da pagina; o arranque retoma-o (retomarPendente).
            localStorage.setItem(LS_PENDENTE, JSON.stringify({ item, numero, criado: Date.now() }));
            localStorage.removeItem(LS_EM_ENVIO);                 // o envio pelo link e retomado por retomarPendente
            log('a abrir pelo link', numero.slice(0, 5) + '***' + numero.slice(-3), item.motivo);
            location.href = 'https://web.whatsapp.com/send?phone=' + numero;
            return;
          }
          const ja = jaNaConversa(mensagensAbertas(contextoAberto()), item.texto, tent > 1 || /reenvio/.test(item.motivo || ''));
          if (ja) { res = { ok: true, msg_id: ja.id, estado: ja.estado || 'visto', ja_estava: true }; log('o texto ja esta na conversa, nao envio outra vez'); continue; }
          if (!antesOriginal) antesOriginal = new Set(mensagensAbertas(contextoAberto()).filter(m => m.dir === 'saida').map(m => m.id));
          res = ehAudio ? await enviarAudio(item, numero, tituloAberto()) : await enviar(item.texto, numero, tent > 1 ? antesOriginal : null, tituloAberto());
          if (!res.ok) { log('sem bolha, tentativa', tent, JSON.stringify(res)); await espera(1500); }
        }
        const dados = { id: item.id, numero, texto: item.texto, tipo: item.tipo || 'texto', ok: !!res.ok, msg_id: res.msg_id || null, estado: res.estado || null, tentativas: Math.min(tent - 1, 3), ja_estava: !!res.ja_estava, erro: res.ok ? null : (res.erro || 'sem bolha') };
        try { await bg({ tipo: 'enviado', dados }); } catch {}
        localStorage.removeItem(LS_EM_ENVIO); itemAtual = null;
        log('enviado', numero, res.ok, res.estado || res.erro, 'tent=' + dados.tentativas, item.motivo, res.ja_estava ? '(ja estava)' : '');
        await espera(1500);
      }
    } catch (e) { log('despachar falhou', e.message); }
    finally { ocupada = false; }
  }

  // v9g: o envio que saiu pelo link. A pagina recarregou e abriu a conversa; confirma-se que e o numero certo
  // (pelo composer, pelo titulo ou pelo painel de info) e envia-se. Nunca se envia para outra conversa.
  // v9u: a pagina recarregou a meio de um envio. Abre a conversa e ve se a bolha ja la esta: sim -> entregue (nunca se
  // envia outra vez); nao -> falhou (o servidor volta a pôr na fila 30 s depois, e o reenvio ve outra vez as bolhas).
  async function retomarEmEnvio() {
    let p = null;
    try { p = JSON.parse(localStorage.getItem(LS_EM_ENVIO) || 'null'); } catch { p = null; }
    localStorage.removeItem(LS_EM_ENVIO);
    if (!p || !p.item || Date.now() - (p.t || 0) > 10 * 60 * 1000) return;
    ocupada = true;
    try {
      let res = { ok: false, erro: 'recarregou a meio do envio' };
      if (await abrirPorNumero(p.numero)) {
        await espera(1500);
        const ja = mensagensAbertas(contextoAberto()).filter(m => m.dir === 'saida').slice(-6).reverse().find(m => mesmoTexto(m.texto, p.item.texto));
        if (ja) res = { ok: true, msg_id: ja.id, estado: ja.estado || 'visto' };
      }
      const dados = { id: p.item.id, numero: p.numero, texto: p.item.texto, ok: !!res.ok, msg_id: res.msg_id || null, estado: res.estado || null, tentativas: 1, erro: res.ok ? null : res.erro };
      try { await bg({ tipo: 'enviado', dados }); } catch {}
      log('depois de recarregar: envio a meio', p.numero.slice(-3), res.ok ? 'a bolha ja estava -> entregue' : res.erro);
    } finally { ocupada = false; }
  }

  async function retomarPendente() {
    let p = null;
    try { p = JSON.parse(localStorage.getItem(LS_PENDENTE) || 'null'); } catch { p = null; }
    if (!p || !p.item) return;
    localStorage.removeItem(LS_PENDENTE);
    const item = p.item, numero = p.numero;
    let res = { ok: false, erro: 'link: nao tentado' };
    if (Date.now() - (p.criado || 0) > 5 * 60 * 1000) res = { ok: false, erro: 'link: pendente com mais de 5 min' };
    else {
      ocupada = true;
      try {
        let ctx = null;
        for (let i = 0; i < 60 && !ctx; i++) {        // ate 30 s para a conversa do link aparecer
          const c = contextoAberto();
          if (c && (c.numero || c.titulo) && document.querySelector('footer div[contenteditable="true"]')) ctx = c;
          else await espera(500);
        }
        if (ctx && !ctx.numero && !ctx.grupo && ctx.titulo) {
          const n = await numeroPeloPainel(ctx.titulo);
          ctx = contextoAberto() || ctx;
          if (n && !ctx.numero) ctx = { ...ctx, numero: n };
        }
        // O link /send?phone=N so abre a conversa de N (ou mostra "numero invalido"). Se o numero nao se le no
        // ecra (contacto guardado, conta comercial), confia-se no link e liga-se o nome a N para o envio confirmar.
        const invalido = /(n[uú]mero de telefone partilhado atrav[eé]s de url [eé] inv[aá]lido|phone number shared via url is invalid)/i.test(document.body.innerText || '');
        if (ctx && !ctx.numero && !ctx.grupo && ctx.titulo && !invalido) {
          numerosGuardados.set(ctx.titulo, numero); guardaMapa(KEY_NUMEROS, numerosGuardados);
          ctx = { ...ctx, numero };
          log('link: numero confirmado pelo proprio link para', ctx.titulo);
        }
        if (!ctx) res = { ok: false, erro: 'link: a conversa nao abriu (numero sem WhatsApp?)' };
        else if (invalido) res = { ok: false, erro: 'link: numero sem WhatsApp' };
        else if (ctx.grupo || ctx.numero !== numero || (numeroDoEcra(ctx) && numeroDoEcra(ctx) !== numero)) res = { ok: false, erro: 'link: abriu outra conversa' };
        else {
          await espera(1500);
          // v10a: um reenvio cujo texto ja esta nas ultimas bolhas enviadas desta conversa ja tinha saido -> nao duplica
          const ja = jaNaConversa(mensagensAbertas(contextoAberto()), item.texto, /reenvio/.test(item.motivo || ''));
          res = ja ? { ok: true, msg_id: ja.id, estado: ja.estado || 'visto', ja_estava: true }
              : (item.tipo === 'audio' && item.audio_b64) ? await enviarAudio(item, numero, ctx.titulo) : await enviar(item.texto, numero, null, ctx.titulo);
        }
      } catch (e) { res = { ok: false, erro: 'link: ' + (e && e.message) }; }
      finally { ocupada = false; }
    }
    const dados = { id: item.id, numero, texto: item.texto, ok: !!res.ok, msg_id: res.msg_id || null, estado: res.estado || null, tentativas: 1, ja_estava: !!res.ja_estava, erro: res.ok ? null : (res.erro || 'sem bolha') };
    try { await bg({ tipo: 'enviado', dados }); } catch {}
    log('enviado pelo link', numero.slice(0, 5) + '***' + numero.slice(-3), res.ok, res.estado || res.erro, item.motivo);
  }

  // v9g: versao nova no disco -> o background recarrega a extensao e esta pagina recarrega (sem reiniciar o
  // Chrome). No maximo uma tentativa a cada 10 min, para nunca entrar em ciclo.
  async function verificarVersao() {
    try {
      const s = await bg({ tipo: 'saude' });
      const nova = s && s.extensao_versao;
      if (!nova || nova === VERSION) return;
      const ultima = Number(localStorage.getItem(LS_RECARGA) || 0);
      if (Date.now() - ultima < 10 * 60 * 1000) return;
      if (ocupada || localStorage.getItem(LS_PENDENTE)) return;
      localStorage.setItem(LS_RECARGA, String(Date.now()));
      log('versao nova no disco:', nova, '(esta:', VERSION + ') -> recarregar a extensao');
      try { await bg({ tipo: 'recarregar' }); } catch {}
      setTimeout(() => location.reload(), 4000);
    } catch { /* cerebro em baixo: tenta-se no proximo ciclo */ }
  }

  // --- comandos remotos do cerebro (auditoria sem 2a sessao do WhatsApp Web) ---
  async function comandos() {
    if (ocupada || !document.querySelector('#pane-side')) return;   // so com a lista carregada (a 23:19 pediu-os 7 s apos o arranque e "nao abriu")
    ocupada = true;
    try {
      const r = await bg({ tipo: 'comandos' });
      for (const cmd of (r && r.comandos) || []) {
        let resultado = { id: cmd.id, ok: false };
        try {
          if (cmd.tipo === 'ler_conversa') {
            const ctx = cmd.numero ? ((await abrirPorNumero(soDigitos(cmd.numero))) ? contextoAberto() : null) : await abrirPorTitulo(cmd.titulo);
            if (!ctx) resultado.erro = 'nao abriu';
            else {
              await espera(2000);                        // as bolhas entram uns segundos depois do cabecalho
              const msgs = mensagensAbertas(ctx).slice(-(cmd.n || 8)).map(m => ({ id: m.id, dir: m.dir, incerta: m.incerta, rem: m.rem, texto: (m.texto || '').slice(0, 300), tipo: m.tipo, ts: m.ts, estado: m.estado }));
              resultado = { id: cmd.id, ok: true, contexto: { titulo: ctx.titulo, grupo: ctx.grupo, numero: ctx.numero }, mensagens: msgs };
            }
          } else if (cmd.tipo === 'testar_audio') {
            // v11a (17/12): capta as ultimas N notas de voz recebidas deste numero e devolve os bytes AQUI (nada vai ao
            // cerebro, ninguem recebe resposta). Prova da captura e transcricao das notas que ficaram por ouvir.
            const numero = soDigitos(cmd.numero || '');
            const ctx = numero && (await abrirPorNumero(numero)) ? contextoAberto() : null;
            if (!ctx) resultado.erro = 'nao abriu';
            else {
              await espera(2000);
              const audios = mensagensAbertas(ctx).filter(m => m.dir === 'entrada' && (m.tipo === 'audio' || (m.tipo === 'desconhecido' && botaoTocar(m.el)))).slice(-(cmd.n || 1));
              const notas = [];
              for (const m of audios) { const a = await apanharAudio(m.el, true); notas.push({ id: m.id, ts: m.ts, tipo: m.tipo, dur_bolha: duracaoDaBolha(m.el), bytes: a ? a.bytes : 0, mime: a ? a.mime : null, via: a ? a.via : null, audio_b64: a ? a.b64 : null }); }
              resultado = { id: cmd.id, ok: notas.some(n => n.bytes > 0), versao: VERSION, total: audios.length, notas, ganchos: await pingAudioPagina() };
            }
          } else if (cmd.tipo === 'reprocessar_audios') {
            // v9k: volta a ler as ultimas N notas de voz recebidas deste numero (que antes chegaram sem som) e entrega-as
            // ao cerebro seguidas, com msg_id novo, para uma resposta so.
            const numero = soDigitos(cmd.numero || '');
            const ctx = numero && (await abrirPorNumero(numero)) ? contextoAberto() : null;
            if (!ctx) resultado.erro = 'nao abriu';
            else {
              await espera(2000);
              const audios = mensagensAbertas(ctx).filter(m => m.dir === 'entrada' && m.tipo === 'audio').slice(-(cmd.n || 2));
              const evs = [];
              for (const m of audios) {
                const a = await apanharAudio(m.el);
                evs.push({ numero, msg_id: m.id + '-reproc-v9k', dir: 'entrada', tipo: 'audio', texto: '', ts: m.ts, nome_guardado: ehNumero(ctx.titulo) ? null : ctx.titulo, grupo: false, ...(a ? { audio_b64: a.b64, mime: a.mime } : {}) });
                log('reprocessar: nota de voz', m.id, a ? (a.bytes + ' bytes') : 'SEM som');
              }
              for (const ev of evs) { try { await bg({ tipo: 'evento', evento: ev }); } catch (e) { log('reprocessar: evento falhou', e.message); } }
              resultado = { id: cmd.id, ok: evs.length > 0, notas: evs.length, com_som: evs.filter(e => e.audio_b64).length };
            }
          } else if (cmd.tipo === 'diagnostico_chamadas') {
            // v9p (08/12/2026 16:25): as chamadas de teste ficam em "A ligar..." e nunca chegam a este separador. O que
            // e que este WhatsApp Web mostra sobre chamadas? (barra da esquerda, avisos, microfone, permissao)
            const rotulos = [...document.querySelectorAll('header button,header [role="button"],nav button,nav [role="button"],[data-navbar-item] button,[role="navigation"] [role="button"]')]
              .map(rotuloDe).filter(Boolean);
            const todos = botoes().map(rotuloDe).filter(Boolean);
            const texto = document.body.innerText || '';
            const avisos = [];
            const re = /[^\n]*(chamada|liga[çc][ãa]o|liga[çc][õo]es|calls?\b|ligar|videochamada|microfone)[^\n]*/gi;
            let m; while ((m = re.exec(texto)) && avisos.length < 15) avisos.push(m[0].trim().slice(0, 160));
            let dispositivos = null, permissao = null;
            try { dispositivos = (await navigator.mediaDevices.enumerateDevices()).map(d => d.kind + (d.label ? ':' + d.label.slice(0, 30) : '')); } catch (e) { dispositivos = 'erro ' + e.message; }
            try { permissao = (await navigator.permissions.query({ name: 'microphone' })).state; } catch (e) { permissao = 'erro ' + e.message; }
            resultado = { id: cmd.id, ok: true, versao: VERSION, barra: rotulos.slice(0, 40), botoes_visiveis: todos.slice(0, 60), avisos,
                          microfone_permissao: permissao, dispositivos, titulo: document.title, url: location.pathname,
                          visivel: document.visibilityState };
          } else if (cmd.tipo === 'ler_recentes_e_privacidade') {
            // v9w (Claude.ai 18:11): SO LER. Ligações > Recentes; depois Configurações > Privacidade > Ligações (o estado do
            // "Silenciar desconhecidos"). Carrega so em itens de navegacao, nunca em interruptores. Volta as Conversas.
            const itens = () => [...document.querySelectorAll('button,[role="button"],[role="listitem"],[role="row"],div[tabindex]')].filter(visivel);
            const primeiraLinha = (e) => ((e.innerText || '').trim().split('\n')[0] || '').trim();
            const achar = (re) => itens().filter((e) => re.test(primeiraLinha(e)) || re.test(rotuloDe(e))).pop();
            const linhasCom = (re) => (document.body.innerText || '').split('\n').map((l) => l.trim()).filter((l) => l && re.test(l)).slice(0, 25);
            const passos = [];
            const nav = (re) => botoes().find((b) => re.test(rotuloDe(b)));
            const aba = nav(/^(liga[çc][õo]es|chamadas|calls)(\s|$)/i);
            if (aba) { aba.click(); await espera(3000); }
            const recentes = [...document.querySelectorAll('[role="listitem"],[role="row"]')].filter(visivel)
              .map((e) => (rotuloDe(e) || (e.innerText || '')).replace(/\s+/g, ' ').trim().slice(0, 140)).filter(Boolean).slice(0, 25);
            passos.push('ligacoes:' + !!aba);
            // neste WhatsApp Web nao ha botao "Configurações" na barra: as definicoes estao em "Você"
            const cfg = nav(/^(configura[çc][õo]es|defini[çc][õo]es|settings)(\s|$)/i) || nav(/^(voc[êe]|you)$/i);
            let privacidade = null, ligacoes = null, interruptores = [], textos = [];
            if (cfg) {
              cfg.click(); await espera(2500); passos.push('configuracoes');
              privacidade = achar(/^privacidade$|^privacy$/i);
              if (privacidade) {
                privacidade.click(); await espera(2500); passos.push('privacidade');
                ligacoes = achar(/^liga[çc][õo]es$|^chamadas$|^calls$/i);
                if (ligacoes) { ligacoes.click(); await espera(2500); passos.push('ligacoes-privacidade'); }
              }
              interruptores = [...document.querySelectorAll('[role="switch"],[role="checkbox"],input[type="checkbox"]')].filter(visivel)
                .map((el) => ({ rotulo: ((el.closest('[role="button"],label,div[tabindex]') || el.parentElement || el).innerText || rotuloDe(el) || '').replace(/\s+/g, ' ').trim().slice(0, 160),
                                ligado: el.getAttribute('aria-checked') ?? String(!!el.checked) }));
              textos = linhasCom(/silenci|desconhecid|unknown|liga[çc]/i);
            }
            const volta = nav(/^(conversas|chats)(\s|$)/i);
            if (volta) volta.click();
            await espera(1500);
            resultado = { id: cmd.id, ok: true, versao: VERSION, passos, recentes, interruptores, textos,
                          sem_botao_configuracoes: !cfg, voltou_as_conversas: !!document.querySelector('#pane-side') };
          } else if (cmd.tipo === 'notificacoes_ligacoes') {
            // v9y (chamada-4, ordem da Claude.ai 08/12): Configurações > Notificações do PROPRIO WhatsApp Web: se o
            // interruptor dos avisos de ligações/chamadas estiver desligado, liga-o (so esse). Depois Privacidade >
            // Ligações SO LER ("Silenciar ligações de desconhecidos"). Nunca mexe em permissoes do Chrome.
            const itens = () => [...document.querySelectorAll('button,[role="button"],[role="listitem"],[role="row"],div[tabindex]')].filter(visivel);
            const primeiraLinha = (e) => ((e.innerText || '').trim().split('\n')[0] || '').trim();
            const achar = (re) => itens().filter((e) => re.test(primeiraLinha(e)) || re.test(rotuloDe(e))).pop();
            const nav = (re) => botoes().find((b) => re.test(rotuloDe(b)));
            const lerInterruptores = () => [...document.querySelectorAll('[role="switch"],[role="checkbox"],input[type="checkbox"]')].filter(visivel)
              .map((el) => ({ el, rotulo: ((el.closest('[role="button"],label,div[tabindex]') || el.parentElement || el).innerText || rotuloDe(el) || '').replace(/\s+/g, ' ').trim().slice(0, 160),
                              ligado: String(el.getAttribute('aria-checked') ?? !!el.checked) }));
            // so o texto do painel das definicoes (sobe a partir do 1.o interruptor; nunca a conversa aberta)
            const painelTexto = () => { let e = document.querySelector('[role="switch"],[role="checkbox"],input[type="checkbox"]'); if (!e) return '';
              while (e.parentElement && (e.parentElement.innerText || '').length < 2500 && !e.parentElement.querySelector('#main')) e = e.parentElement; return e.innerText || ''; };
            let notifTextos = [];
            const passos = []; let notifAntes = [], notifDepois = [], ligadoAgora = null, privInterruptores = [], privTextos = [];
            const abrirCfg = async () => { const c = nav(/^(configura[çc][õo]es|defini[çc][õo]es|settings)(\s|$)/i) || nav(/^(voc[êe]|you)$/i); if (c) { c.click(); await espera(2500); } return !!c; };
            if (await abrirCfg()) {
              passos.push('configuracoes');
              const notif = achar(/^notifica[çc][õo]es$|^notifications$/i);
              if (notif) {
                notif.click(); await espera(2500); passos.push('notificacoes');
                // v9z: a pagina pode ter uma sub-pagina "Ligações"/"Chamadas" (sem interruptor a vista na 1.a pagina)
                notifTextos = painelTexto().split('\n').map((l) => l.trim()).filter(Boolean)
                  .filter((l) => !/^\d{1,2}:\d{2}$/.test(l)).slice(0, 60);
                let lista = lerInterruptores();
                if (!lista.some((x) => /(liga[çc][õo]es|chamadas|calls)/i.test(x.rotulo))) {
                  const sub = achar(/^(liga[çc][õo]es|chamadas|calls)$/i);
                  if (sub) { sub.click(); await espera(2500); passos.push('sub-ligacoes'); lista = lerInterruptores();
                    notifTextos = notifTextos.concat(['--- sub ---'], painelTexto().split('\n').map((l) => l.trim()).filter(Boolean).slice(0, 40)); }
                }
                notifAntes = lista.map(({ rotulo, ligado }) => ({ rotulo, ligado }));
                const alvo = lista.find((x) => /(liga[çc][õo]es|chamadas|calls)/i.test(x.rotulo));
                if (alvo && alvo.ligado === 'false') {
                  alvo.el.click(); await espera(1500); ligadoAgora = alvo.rotulo; passos.push('ligou:' + alvo.rotulo.slice(0, 60));
                } else passos.push(alvo ? 'ja-ligado' : 'sem-interruptor-de-ligacoes');
                notifDepois = lerInterruptores().map(({ rotulo, ligado }) => ({ rotulo, ligado }));
              }
              const volta1 = nav(/^(conversas|chats)(\s|$)/i); if (volta1) { volta1.click(); await espera(1500); }
              if (await abrirCfg()) {
                const priv = achar(/^privacidade$|^privacy$/i);
                if (priv) {
                  priv.click(); await espera(2500); passos.push('privacidade');
                  const lig = achar(/^liga[çc][õo]es$|^chamadas$|^calls$/i);
                  if (lig) { lig.click(); await espera(2500); passos.push('ligacoes-privacidade'); }
                  privInterruptores = lerInterruptores().map(({ rotulo, ligado }) => ({ rotulo, ligado }));
                  privTextos = (document.body.innerText || '').split('\n').map((l) => l.trim()).filter((l) => l && /silenci|desconhecid|unknown/i.test(l)).slice(0, 10);
                }
              }
            }
            const volta = nav(/^(conversas|chats)(\s|$)/i);
            if (volta) volta.click();
            await espera(1500);
            resultado = { id: cmd.id, ok: true, versao: VERSION, passos, notificacoes_antes: notifAntes, notificacoes_depois: notifDepois,
                          ligou: ligadoAgora, notificacoes_textos: notifTextos, privacidade_ligacoes: privInterruptores, privacidade_textos: privTextos,
                          voltou_as_conversas: !!document.querySelector('#pane-side') };
          } else if (cmd.tipo === 'armar_recarga') {
            // v9u: so para provas -- a proxima mensagem de PROVA recarrega a pagina logo depois do clique de enviar
            localStorage.setItem(LS_RECARGA_TESTE, String(Date.now()));
            resultado = { id: cmd.id, ok: true, armado: true };
          } else if (cmd.tipo === 'ler_ligacoes') {
            // v9r: abre a aba "Ligações" SO PARA LER (avisos, botoes, interruptores) e volta as Conversas. Nao carrega
            // em nada dentro da aba.
            const nav = (re) => botoes().find((b) => re.test(rotuloDe(b)));
            // o rotulo pode trazer o numero de chamadas perdidas ("Ligações\n2"): basta comecar pela palavra
            const aba = nav(/^(liga[çc][õo]es|chamadas|calls)(\s|$)/i);
            if (!aba) resultado.erro = 'sem botao Ligações na barra';
            else {
              const antes = new Set((document.body.innerText || '').split('\n').map((l) => l.trim()).filter(Boolean));
              aba.click();
              await espera(3000);
              const linhasNovas = (document.body.innerText || '').split('\n').map((l) => l.trim()).filter((l) => l && !antes.has(l)).slice(0, 60);
              const interruptores = [...document.querySelectorAll('[role="switch"],[role="checkbox"],input[type="checkbox"]')].filter(visivel)
                .map((el) => ({ rotulo: (rotuloDe(el) || (el.closest('label, [role="button"], div') || el).innerText || '').trim().slice(0, 100),
                                ligado: el.getAttribute('aria-checked') ?? String(!!el.checked) }));
              resultado = { id: cmd.id, ok: true, versao: VERSION, texto_da_aba: linhasNovas, botoes: botoes().map(rotuloDe).filter(Boolean).slice(0, 60), interruptores };
              const volta = nav(/^(conversas|chats)(\s|$)/i);
              if (volta) volta.click();
              await espera(1500);
              resultado.voltou_as_conversas = !!document.querySelector('#pane-side');
            }
          } else if (cmd.tipo === 'cabecalho') {
            // v10b: SO LER a forma do cabecalho da conversa aberta (o WhatsApp muda-o sem avisar). Nao le mensagens.
            const h = document.querySelector('#main header');
            resultado = { id: cmd.id, ok: !!h, versao: VERSION, aberta: contextoAberto(),
                          spans: h ? [...h.querySelectorAll('span[title], span[dir="auto"]')].slice(0, 12).map(x => ({ title: (x.getAttribute('title') || '').slice(0, 60), dir: x.getAttribute('dir'), texto: (x.textContent || '').slice(0, 60) })) : [] };
          } else if (cmd.tipo === 'estado') {
            const rows = linhas();
            resultado = { id: cmd.id, ok: true, versao: VERSION, linhas: rows.length, nao_lidas: rows.filter(temNaoLida).map(tituloDaLinha), aberta: contextoAberto(), saltadas: [...saltadas.keys()] };
          } else resultado.erro = 'comando desconhecido: ' + cmd.tipo;
        } catch (e) { resultado.erro = e.message; }
        try { await bg({ tipo: 'comando_resultado', dados: resultado }); } catch {}
        log('comando', cmd.tipo, cmd.titulo || cmd.numero || '', '->', resultado.ok ? 'ok' : resultado.erro);
      }
    } catch (e) { log('comandos falharam', e.message); }
    finally { ocupada = false; }
  }

  // --- censo: fichas a partir do historico, sem responder --------------------
  async function censo() {
    if (localStorage.getItem(KEY_CENSO)) return;
    log('CENSO: a percorrer todas as conversas individuais (sem responder)');
    let pane = null;
    for (let i = 0; i < 90 && !pane; i++) { pane = document.querySelector('#pane-side'); if (!pane) await espera(1000); }
    if (!pane) { log('censo: lista nao apareceu em 90 s; tento no proximo arranque'); return; }
    const feitos = new Set();
    let n = 0;
    pane.scrollTop = 0;
    for (let passo = 0; passo < 80; passo++) {
      const rows = linhas().filter(r => { const t = tituloDaLinha(r); return t && !feitos.has(t) && !/^(WhatsApp|Meta AI)$/i.test(t); });
      for (const row of rows) {
        const t = tituloDaLinha(row); feitos.add(t);
        try {
          if (linhaPareceGrupo(row)) { log('censo: grupo (pela linha), salto', t); continue; }
          await abrir(row);
          const ctx = await esperarContexto(6000); if (!ctx || ehGrupo(ctx)) { log('censo: grupo/sem contexto, salto', t); continue; }
          const numero = ctx.numero; if (!numero) { log('censo: sem numero, salto', t); continue; }
          if (numero === OWN) continue;
          const scroller = document.querySelector('#main [data-testid="conversation-panel-messages"]') || document.querySelector('#main .copyable-area') || document.querySelector('#main');
          for (let i = 0; i < 4; i++) { if (scroller) scroller.scrollTop = 0; await espera(500); }
          const msgs = mensagensAbertas(ctx).map(m => ({ id: m.id, dir: m.dir, texto: m.texto, tipo: m.tipo, ts: m.ts }));
          for (const m of msgs) handled.add(m.id);
          const r = await bg({ tipo: 'censo', dados: { numero, nome_guardado: ehNumero(t) ? null : t, grupo: false, mensagens: msgs } });
          n++; log('censo', numero, msgs.length, r && r.papel, 'entradas=' + msgs.filter(m => m.dir === 'entrada').length, 'saidas=' + msgs.filter(m => m.dir === 'saida').length);
        } catch (e) { log('censo falhou', t, e && e.message); }
        await espera(400);
      }
      const fim = pane.scrollTop + pane.clientHeight >= pane.scrollHeight - 2;
      pane.scrollTop += pane.clientHeight * 0.7; await espera(500);
      if (fim && !rows.length) break;
    }
    guardaSet(KEY_HANDLED, handled, 3000);
    if (n > 0) localStorage.setItem(KEY_CENSO, new Date().toISOString());
    log('CENSO terminado:', n, 'conversas', n > 0 ? '' : '(nenhuma entregue -- volta a tentar no proximo arranque)');
  }

  // --- chamadas de voz do WhatsApp (adendo 2, 08/12/2026) ---------------------------------------------------------
  // O robo atende chamadas de VOZ com o interruptor do painel (wa_chamadas_atender) ligado, ou sempre para os numeros
  // de teste. A pagina (chamadas_pagina.js) da o microfone falso e apanha o som; aqui atende-se, liga-se a ponte do PC
  // (pelo service worker, porta 'chamada') e desliga-se. Chamada de video: recusa e mensagem escrita (o servidor).
  // A janela que serve o microfone falso e a que liga a ponte (o WhatsApp pode abrir a chamada noutra janela); a
  // informacao da chamada passa entre janelas pelo localStorage (mesma origem).
  const LS_CHAMADA = 'bora_vigia_chamada_v9n';
  const LS_DESLIGAR = 'bora_vigia_desligar_v9n';
  const RE_ACEITAR = /^(aceitar|atender|accept|answer)\b/i;
  const RE_RECUSAR = /^(recusar|rejeitar|decline|ignorar|ignore)\b/i;
  const RE_DESLIGAR = /^(terminar|encerrar|desligar|end call|end|hang up|sair da (chamada|liga[çc][ãa]o)|leave)\b/i;
  // v9p: o WhatsApp Web da Bora esta em portugues do Brasil ("Ligações", "Nova ligação"): ligacao conta como chamada
  const RE_CHAMADA = /chamada|liga[çc][ãa]o|call|a ligar|ligando|calling|est[aá] a ligar/i;
  let cfgChamadas = { atender: false, apos_s: 1, numeros_teste: [] };
  let chamadaPorta = null, tocouEm = 0, diagEm = 0;

  const rotuloDe = (el) => (el.getAttribute('aria-label') || el.getAttribute('title') || el.innerText || '').trim();
  const visivel = (el) => !!(el && (el.offsetParent || el.getClientRects().length));
  const botoes = (raiz) => [...(raiz || document).querySelectorAll('button,[role="button"]')].filter(visivel);
  const lerJson = (k) => { try { return JSON.parse(localStorage.getItem(k) || 'null'); } catch { return null; } };

  function b64(buf) { let s = ''; const u = new Uint8Array(buf); for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000)); return btoa(s); }
  function deB64(t) { const s = atob(t); const u = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) u[i] = s.charCodeAt(i); return u.buffer; }

  function acharChamadaRecebida() {
    const aceitar = botoes().find((b) => RE_ACEITAR.test(rotuloDe(b)));
    if (!aceitar) return null;
    let c = aceitar;
    for (let i = 0; i < 10 && c.parentElement; i++) {
      c = c.parentElement;
      if (botoes(c).some((b) => RE_RECUSAR.test(rotuloDe(b)))) break;
    }
    const texto = (c.innerText || '').trim();
    if (!RE_CHAMADA.test(texto + ' ' + rotuloDe(aceitar))) return null;     // "Aceitar" de outra coisa (convite, etc.)
    const recusar = botoes(c).find((b) => RE_RECUSAR.test(rotuloDe(b)));
    const video = /v[ií]deo/i.test(texto + ' ' + rotuloDe(aceitar));
    const linhas = texto.split('\n').map((l) => l.trim()).filter((l) => l && !/chamada|liga[çc][ãa]o|ligando|call|aceitar|atender|recusar|accept|decline|whatsapp|a ligar|calling/i.test(l));
    const nome = linhas[0] || '';
    const digitos = nome.replace(/\D/g, '');
    const numero = digitos.length >= 9 ? (digitos.length === 9 ? '351' + digitos : digitos) : (numerosGuardados.get(nome) || '');
    return { aceitar, recusar, video, nome, numero, texto: texto.slice(0, 200) };
  }

  function clicarDesligar() {
    const b = botoes().find((x) => RE_DESLIGAR.test(rotuloDe(x)));
    if (b) { b.click(); return true; }
    return false;
  }

  function pararChamada(motivo, desligarAqui) {
    if (chamadaPorta) { try { chamadaPorta.postMessage({ fim: true }); chamadaPorta.disconnect(); } catch (_) {} chamadaPorta = null; }
    window.postMessage({ __vigia: 'chamada-parar', motivo }, '*');
    localStorage.removeItem(LS_CHAMADA);
    if (desligarAqui && !clicarDesligar()) localStorage.setItem(LS_DESLIGAR, String(Date.now()));   // outra janela desliga
    log('chamada: fim', motivo);
  }

  function ligarPonte() {
    const info = lerJson(LS_CHAMADA);
    if (chamadaPorta || !info || Date.now() - info.t > 120000) return;
    info.ponte = true; localStorage.setItem(LS_CHAMADA, JSON.stringify(info));
    chamadaPorta = chrome.runtime.connect({ name: 'chamada' });
    chamadaPorta.onMessage.addListener((m) => {
      if (m.som) { const buf = deB64(m.som); window.postMessage({ __vigia: 'chamada-som', bytes: buf }, '*', [buf]); }
      else if (m.fim) {
        const p = chamadaPorta; chamadaPorta = null;
        try { p.disconnect(); } catch (_) {}
        if (m.erro) bg({ tipo: 'chamada_evento', dados: { tipo: 'central-em-baixo', numero: info.numero, erro: m.erro } }).catch(() => {});
        pararChamada('a central acabou' + (m.erro ? ' (' + m.erro + ')' : ''), true);
      }
    });
    chamadaPorta.onDisconnect.addListener(() => { if (chamadaPorta) pararChamada('ponte caiu', true); });
    chamadaPorta.postMessage({ abrir: true, numero: info.numero, teste: !!info.teste });
    window.postMessage({ __vigia: 'chamada-iniciar' }, '*');
    log('chamada: ponte ligada', (info.numero || '').slice(-3), info.teste ? 'teste' : 'real');
  }

  window.addEventListener('message', (e) => {
    if (e.source !== window || !e.data) return;
    const d = e.data;
    if (d.__vigia === 'chamada-capturado') { if (chamadaPorta) chamadaPorta.postMessage({ audio: b64(d.bytes) }); }
    else if (d.__vigia === 'chamada-estado') {
      log('chamada (pagina):', d.estado, d.detalhe);
      if (d.estado === 'microfone-falso') ligarPonte();
      if (d.estado === 'ligacao-acabou' && chamadaPorta) pararChamada('ligacao ' + d.detalhe, false);
    }
  });

  async function configChamadas() {
    try { cfgChamadas = Object.assign(cfgChamadas, await bg({ tipo: 'chamadas_config' })); } catch (_) {}
    const info = lerJson(LS_CHAMADA);
    window.postMessage({ __vigia: 'chamada-config', atender: !!cfgChamadas.atender || !!(info && Date.now() - info.t < 120000) }, '*');
  }

  let vigiando = false;
  async function vigiarChamadas() {
    if (vigiando) return;
    vigiando = true;
    try { await vigiarChamadas1(); } finally { vigiando = false; }
  }
  async function vigiarChamadas1() {
    // pedido de desligar de outra janela
    const des = Number(localStorage.getItem(LS_DESLIGAR) || 0);
    if (des && Date.now() - des < 8000 && clicarDesligar()) { localStorage.removeItem(LS_DESLIGAR); log('chamada: desliguei a pedido da outra janela'); }
    const c = acharChamadaRecebida();
    if (!c) {
      tocouEm = 0;
      if (Date.now() - diagEm > 30000 && /(chamada|liga[çc][ãa]o) de (voz|v[ií]deo)|voice call|video call|est[aá] (a ligar|ligando)|a ligar|ligando/i.test((document.body.innerText || '').slice(0, 20000))) {
        diagEm = Date.now();
        log('chamada? (diagnostico) botoes visiveis:', botoes().slice(0, 25).map(rotuloDe).filter(Boolean).join(' | ').slice(0, 600));
      }
      return;
    }
    if (!tocouEm) { tocouEm = Date.now(); log('chamada a tocar:', c.video ? 'video' : 'voz', (c.numero || '').slice(-3) || '(sem numero)', c.nome ? 'nome lido' : 'sem nome', '|', c.texto.replace(/\s+/g, ' ')); }
    const teste = (cfgChamadas.numeros_teste || []).includes(c.numero);
    if (!cfgChamadas.atender && !teste) return;                       // desligado: deixa tocar (atende-se no telemovel)
    if (Date.now() - tocouEm < (Number(cfgChamadas.apos_s) || 1) * 1000) return;
    if (c.video) {
      if (c.recusar) c.recusar.click();
      tocouEm = 0;
      bg({ tipo: 'chamada_evento', dados: { tipo: 'video', numero: c.numero, nome: c.nome } }).catch(() => {});
      log('chamada de video recusada; mensagem escrita pedida ao servidor');
      return;
    }
    const ativa = lerJson(LS_CHAMADA);
    if (chamadaPorta || (ativa && Date.now() - ativa.t < 120000)) {
      if (c.recusar) c.recusar.click();
      tocouEm = 0;
      bg({ tipo: 'chamada_evento', dados: { tipo: 'ocupado', numero: c.numero, nome: c.nome } }).catch(() => {});
      log('chamada recusada: o robo ja esta noutra chamada');
      return;
    }
    localStorage.setItem(LS_CHAMADA, JSON.stringify({ numero: c.numero, nome: c.nome, teste, t: Date.now() }));
    window.postMessage({ __vigia: 'chamada-config', atender: true }, '*');
    await espera(150);
    c.aceitar.click();
    tocouEm = 0;
    log('chamada atendida pelo robo', (c.numero || '').slice(-3), teste ? 'teste' : 'real');
    // se nenhuma janela pedir o microfone em 5 s, liga-se a ponte daqui (ouve-se quem liga; a voz pode nao chegar)
    setTimeout(() => {
      const i = lerJson(LS_CHAMADA);
      if (!i || i.ponte || chamadaPorta) return;
      if (Date.now() - Number(localStorage.getItem('bora_vigia_mic_global') || 0) < 10000) return;   // outra janela tem a chamada
      log('chamada: sem pedido de microfone em 5 s; ligo a ponte daqui'); ligarPonte();
    }, 5000);
  }

  // --- sempre ligado (v10a, 14/12/2026) ---------------------------------------------------------------------------
  // 1) BATIDA: o separador que serve o robo (lista de conversas carregada) escreve de 10 em 10 s no localStorage (que e
  //    partilhado pelos separadores de web.whatsapp.com).
  // 2) "USAR AQUI": se esta pagina mostra "O WhatsApp esta aberto noutra janela" e nenhum OUTRO separador da vigia bateu
  //    nos ultimos 2 min, a outra janela morreu ou adormeceu: carrega-se em "Usar aqui".
  // 3) PESQUISA PRESA: texto na pesquisa da lista ha mais de 2 min, sem ninguem a escrever -> limpa-se (a 14/12 uma
  //    pesquisa esquecida esvaziou a lista e a vigia deixou de ver as conversas novas).
  const LS_BATIDA = 'bora_vigia_batida_v10';
  const INSTANCIA = Math.random().toString(36).slice(2, 10);
  const BATIDA_MORTA_MS = 2 * 60 * 1000;
  const PESQUISA_PRESA_MS = 2 * 60 * 1000;
  const RE_OUTRA_JANELA = /(o whatsapp est[aá] aberto (noutra|em outra|numa outra) janela|whatsapp is open in another window)/i;
  const RE_USAR_AQUI = /^(usar aqui|use here)$/i;
  let ultimaTecla = 0, pesquisaDesde = 0;
  document.addEventListener('keydown', (e) => { if (e.isTrusted) ultimaTecla = Date.now(); }, true);
  document.addEventListener('input', (e) => { if (e.isTrusted) ultimaTecla = Date.now(); }, true);

  function bater() {
    if (!document.querySelector('#pane-side')) return false;
    try { localStorage.setItem(LS_BATIDA, JSON.stringify({ id: INSTANCIA, t: Date.now(), v: VERSION })); } catch {}
    return true;
  }
  function outroSeparadorVivo(agora) {
    const b = lerJson(LS_BATIDA);
    return !!(b && b.id !== INSTANCIA && (agora || Date.now()) - Number(b.t || 0) < BATIDA_MORTA_MS);
  }
  function usarAqui() {
    if (document.querySelector('#pane-side')) return false;
    if (!RE_OUTRA_JANELA.test((document.body && document.body.innerText) || '')) return false;
    if (outroSeparadorVivo()) return false;
    const b = [...document.querySelectorAll('button, [role="button"]')].find((x) => RE_USAR_AQUI.test(((x.innerText || x.getAttribute('aria-label') || '') + '').trim()));
    if (!b) return false;
    log('"O WhatsApp esta aberto noutra janela" e nenhum outro separador bate ha 2 min -> Usar aqui');
    b.click();
    return true;
  }
  function caixaPesquisa() {
    return document.querySelector('#side div[contenteditable="true"], #side input[type="text"], #side input[role="textbox"]');
  }
  function textoPesquisa(c) { return c ? ((c.value !== undefined && c.tagName === 'INPUT') ? c.value : (c.innerText || '')).trim() : ''; }
  function limparPesquisa(agora) {
    agora = agora || Date.now();
    const c = caixaPesquisa();
    const t = textoPesquisa(c);
    if (!t) { pesquisaDesde = 0; return false; }
    if (!pesquisaDesde) pesquisaDesde = agora;
    if (agora - pesquisaDesde < PESQUISA_PRESA_MS || agora - ultimaTecla < PESQUISA_PRESA_MS || ocupada) return false;
    if (c.tagName === 'INPUT') { c.value = ''; c.dispatchEvent(new Event('input', { bubbles: true })); }
    else { try { c.focus(); document.execCommand('selectAll', false, null); document.execCommand('delete', false, null); } catch {} }
    const x = document.querySelector('#side [aria-label="Cancelar pesquisa"], #side [aria-label="Limpar pesquisa"], #side [aria-label="Cancel search"], #side [data-icon="x-alt"], #side [data-icon="search-cancel"]');
    if (x) { try { (x.closest('button,[role="button"]') || x).click(); } catch {} }
    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
    pesquisaDesde = 0;
    log('pesquisa da lista presa ha mais de 2 min ("' + t.slice(0, 20) + '") -> limpa');
    return true;
  }
  function sempreLigado() { bater(); usarAqui(); limparPesquisa(); }

  // --- compasso do service worker (v9o) ----------------------------------------------------------------------------
  const _ultimo = {};
  function talvez(nome, ms, fn) { const a = Date.now(); if (a - (_ultimo[nome] || 0) >= ms) { _ultimo[nome] = a; try { fn(); } catch (_) {} } }
  let relogioLigadoEm = 0;
  function ligarRelogio() {
    let p;
    try { p = chrome.runtime.connect({ name: 'relogio' }); } catch (_) { return; }   // extensao recarregada: este script morreu
    relogioLigadoEm = Date.now();
    p.onMessage.addListener(() => {
      soltarEsperas();
      talvez('chamadas', 700, vigiarChamadas);
      talvez('despachar', PENDENTES_MS, despachar);
      talvez('varrer', VARRER_MS, varrer);
      talvez('comandos', COMANDOS_MS, comandos);
      talvez('cfgch', 15000, configChamadas);
      talvez('versao', 60000, verificarVersao);
      talvez('sempre', 10000, sempreLigado);
      try { p.postMessage({ ok: 1 }); } catch (_) {}           // a resposta mantem o service worker acordado
    });
    p.onDisconnect.addListener(() => {
      // o service worker foi reiniciado: volta-se a ligar logo (sem setTimeout, que esta abrandado)
      if (Date.now() - relogioLigadoEm > 2000) ligarRelogio(); else setTimeout(ligarRelogio, 2000);
    });
  }

  // --- arranque -------------------------------------------------------------
  setTimeout(() => { try { sempreLigado(); } catch (_) {} }, 5000);
  (async () => {
    let s = null;
    try { s = await bg({ tipo: 'saude' }); log('cerebro:', JSON.stringify(s)); }
    catch (e) { log('AVISO: cerebro local nao respondeu (', e.message, ')'); }
    log('VERSAO ' + VERSION, ENVIO_DESLIGADO ? '(ENVIO DESLIGADO)' : '');
    if (!localStorage.getItem(KEY_HANDLED)) { log('1a vez: baseline, nao respondo ao historico'); }
    if (localStorage.getItem(LS_PENDENTE)) {
      for (let i = 0; i < 60 && !document.querySelector('#pane-side'); i++) await espera(1000);
      await retomarPendente();
    }
    if (localStorage.getItem(LS_EM_ENVIO)) {
      for (let i = 0; i < 60 && !document.querySelector('#pane-side'); i++) await espera(1000);
      await retomarEmEnvio();
    }
    setInterval(verificarVersao, 60 * 1000);
    setInterval(varrer, VARRER_MS);
    setInterval(despachar, PENDENTES_MS);
    setInterval(comandos, COMANDOS_MS);
    configChamadas();
    setInterval(configChamadas, 15000);
    ligarRelogio();
    setInterval(vigiarChamadas, 700);
    setInterval(sempreLigado, 10000);
    // janela da chamada aberta pelo WhatsApp: a pagina ja serviu o microfone falso antes de este script chegar
    if (Date.now() - Number(sessionStorage.getItem('bora_vigia_mic') || 0) < 120000) ligarPonte();
    if (s && s.pedir_censo) { setTimeout(censo, 8000); }
    const alvo = document.querySelector('#pane-side');
    if (alvo) new MutationObserver(() => { clearTimeout(window.__vigiaObs); window.__vigiaObs = setTimeout(varrer, 1200); }).observe(alvo, { childList: true, subtree: true, characterData: true });
  })();
  window.__vigiaBoraVarrer = varrer;
  window.__vigiaBoraTeste = { usarAqui, limparPesquisa, bater, outroSeparadorVivo, contextoAberto, numeroDoEcra, mensagensAbertas,
                              contextoVisivel, pareceAudio, enviar, despachar, varrer, retomarPendente,
                              _set: (k, v) => { if (k === 'ultimaTecla') ultimaTecla = v; if (k === 'pesquisaDesde') pesquisaDesde = v; if (k === 'ocupada') ocupada = v; } };
  window.__vigiaBoraCenso = censo;
})();
