/* Vigia Facebook Bora — content script da caixa de entrada do Business Suite (missão robo-facebook-2026-12-14).
 *
 * Corre só em https://business.facebook.com/latest/inbox/* (o separador fixo que o background abre). Em cada ronda
 * (de 2 em 2 min, pedida pelo background):
 *   1. lê a lista de conversas (Messenger, comentários do Facebook e dos grupos, Instagram);
 *   2. abre as que têm mensagem nova da pessoa (por ler, ou a última não é da página);
 *   3. lê a conversa (quem escreveu, as últimas mensagens dos dois lados, a publicação e o grupo nos comentários);
 *   4. manda ao servidor local (/evento), que regista e pergunta ao cérebro; se vier resposta, escreve-a com ritmo
 *      humano, envia, e SÓ marca enviada depois de a VER na conversa (visto=true);
 *   5. no fim, envia as respostas que o Danilo escreveu no painel para esta porta (/pendentes).
 * Portões (na dúvida não responde, regista e manda um retrato do ecrã para afinar): canal, autor e texto da pessoa
 * têm de ser claros, a última mensagem tem de ser da pessoa e a caixa de escrever tem de estar na conversa aberta.
 * Primeira ronda: o que já está no ecrã fica como 'base' (nunca se responde a histórico).
 * Nunca abre nem mexe no WhatsApp Web. */
(function () {
  'use strict';
  const VERSAO = 'vfb1-2026-12-14';
  const NOME_PAGINA = /^(bora app guarda|bora app|bora)$/i;
  const DE_PAGINA_PREVIA = /^(você|voce|tu|you|bora app guarda)\s*:/i;
  const BOTAO_ENVIAR = /^(enviar|send|responder|reply|publicar|post|comentar|comment)$/i;
  const CAIXA_ESCREVER = /(responder|reply|escrever|escreve|write|mensagem|message|coment|comment|aa)/i;

  // ------------------------------------------------------------------ funções puras (testadas em node)
  function canalPeloUrl(url, pistas) {
    const u = String(url || '');
    const p = String(pistas || '').toLowerCase();
    const tipo = (u.match(/[?&]thread_type=([A-Z_]+)/) || [])[1] || '';
    if (/IG_?(MESSAGE|DIRECT)/.test(tipo) || /\/inbox\/instagram_direct/.test(u)) return 'instagram_dm';
    if (/IG_?COMMENT/.test(tipo) || /\/inbox\/instagram(\b|[/?])/.test(u)) return 'instagram_comentario';
    if (/FB_?(MESSAGE|MESSENGER)/.test(tipo) || /\/inbox\/messenger/.test(u)) return 'facebook_messenger';
    if (/FB_?COMMENT/.test(tipo) || /\/inbox\/facebook(\b|[/?])/.test(u) || /\/inbox\/comments/.test(u)) {
      return /grupo|group|\/groups\//.test(p) ? 'facebook_comentario_grupo' : 'facebook_comentario';
    }
    // Caixa "todas": pelas pistas do ecrã (ícone/legenda da conversa aberta).
    if (/instagram/.test(p)) return /coment|comment/.test(p) ? 'instagram_comentario' : 'instagram_dm';
    if (/coment|comment/.test(p)) return /grupo|group|\/groups\//.test(p) ? 'facebook_comentario_grupo' : 'facebook_comentario';
    if (/messenger/.test(p)) return 'facebook_messenger';
    return null;
  }

  // "agora", "1 min", "5m", "2 h", "13:33" (hoje) -> minutos desde; null = mais antigo ou desconhecido.
  function minutosDesde(texto, agora) {
    const t = String(texto || '').trim().toLowerCase();
    if (!t) return null;
    if (/^(agora|now|just now|há pouco)/.test(t)) return 0;
    let m = t.match(/^(\d+)\s*(min|m)\b/);
    if (m) return +m[1];
    m = t.match(/^(\d+)\s*(h|hr|hora|horas)\b/);
    if (m) return +m[1] * 60;
    m = t.match(/^(\d{1,2}):(\d{2})$/);
    if (m) {
      const a = agora || new Date();
      const d = new Date(a.getFullYear(), a.getMonth(), a.getDate(), +m[1], +m[2]);
      const dif = Math.round((a - d) / 60000);
      return dif >= 0 ? dif : null;
    }
    return null;
  }

  function idDaConversa(url) {
    const u = String(url || '');
    const m = u.match(/[?&](selected_item_id|thread_id|conversation_id)=([^&#]+)/);
    return m ? decodeURIComponent(m[2]) : null;
  }

  // Mensagens seguidas da pessoa no fim da conversa (desde a última da página). [] se a última é da página.
  function ultimasDaPessoa(mensagens) {
    const out = [];
    for (let i = mensagens.length - 1; i >= 0; i--) {
      if (mensagens[i].dePagina) break;
      out.unshift(mensagens[i].texto);
    }
    return out.filter((t) => t && t.trim());
  }

  function contextoPapeis(mensagens, maximo) {
    return mensagens.slice(-(maximo || 12)).map((m) => [m.dePagina ? 'assistant' : 'user', m.texto]);
  }

  if (typeof module !== 'undefined' && module.exports) {
    module.exports = { canalPeloUrl, minutosDesde, idDaConversa, ultimasDaPessoa, contextoPapeis };
    return;
  }

  // ------------------------------------------------------------------ ligação ao background
  const pedir = (msg) => new Promise((ok) => {
    try { chrome.runtime.sendMessage(msg, (r) => { void chrome.runtime.lastError; ok(r || null); }); } catch (_) { ok(null); }
  });
  const log = (linha) => { try { console.log('[VigiaFacebookBora]', linha); } catch (_) {} pedir({ tipo: 'log', linha: VERSAO + ' ' + linha }); };
  const dorme = (ms) => new Promise((r) => setTimeout(r, ms));
  const humano = (a, b) => dorme(a + Math.random() * (b - a));
  const visivel = (el) => { if (!el) return false; const r = el.getBoundingClientRect(); return r.width > 0 && r.height > 0; };
  const textoDe = (el) => (el && (el.innerText || el.textContent) || '').replace(/\s+\n/g, '\n').trim();

  // ------------------------------------------------------------------ ler o ecrã
  function painelLista() {
    // A lista de conversas fica à esquerda: o maior contentor com várias linhas clicáveis no terço esquerdo.
    const cands = Array.from(document.querySelectorAll('[role="grid"], [role="list"], [role="listbox"], [role="table"]'))
      .filter(visivel).filter((el) => el.getBoundingClientRect().left < window.innerWidth * 0.45);
    cands.sort((a, b) => b.querySelectorAll('[role="row"],[role="listitem"],[role="option"]').length - a.querySelectorAll('[role="row"],[role="listitem"],[role="option"]').length);
    return cands[0] || null;
  }

  function itensDaLista() {
    const lista = painelLista();
    if (!lista) return [];
    const linhas = Array.from(lista.querySelectorAll('[role="row"],[role="listitem"],[role="option"]')).filter(visivel);
    return linhas.slice(0, 15).map((el) => {
      const partes = textoDe(el).split('\n').map((s) => s.trim()).filter(Boolean);
      const negrito = Array.from(el.querySelectorAll('span,div')).some((s) => {
        const t = (s.textContent || '').trim();
        return t && t.length < 200 && parseInt(getComputedStyle(s).fontWeight, 10) >= 600 && s.children.length === 0;
      });
      const naoLida = negrito || /não lida|nao lida|unread/i.test(el.getAttribute('aria-label') || '') ||
        !!el.querySelector('[aria-label*="não lida" i],[aria-label*="unread" i]');
      const quando = partes.find((p) => minutosDesde(p) !== null) || partes.find((p) => /^\d{1,2}:\d{2}$|\b(min|h)\b/.test(p)) || '';
      const previa = partes.find((p, i) => i > 0 && p !== quando) || '';
      return { el, nome: partes[0] || '', previa, quando, naoLida, daPagina: DE_PAGINA_PREVIA.test(previa) };
    });
  }

  function painelConversa() {
    // A conversa aberta: o maior bloco à direita da lista com uma caixa de escrever (à direita da lista, quando se
    // vê a lista; senão, fora do terço esquerdo do ecrã).
    const lista = painelLista();
    const limite = lista ? lista.getBoundingClientRect().right - 2 : window.innerWidth * 0.3;
    const caixas = Array.from(document.querySelectorAll('[contenteditable="true"],textarea')).filter(visivel)
      .filter((el) => el.getBoundingClientRect().left >= limite);
    if (!caixas.length) return { painel: null, caixa: null };
    const caixa = caixas.find((el) => CAIXA_ESCREVER.test((el.getAttribute('aria-label') || '') + ' ' + (el.getAttribute('placeholder') || '') + ' ' + (el.getAttribute('aria-placeholder') || ''))) || caixas[caixas.length - 1];
    let painel = caixa;
    for (let i = 0; i < 12 && painel.parentElement; i++) {
      painel = painel.parentElement;
      const r = painel.getBoundingClientRect();
      if (r.height > window.innerHeight * 0.6 && r.width > 300) break;
    }
    return { painel, caixa };
  }

  function lerConversa(painel, caixa) {
    const pr = painel.getBoundingClientRect();
    const meio = pr.left + pr.width / 2;
    const caixaTop = caixa.getBoundingClientRect().top;
    // Blocos de texto das mensagens: folhas com dir="auto" (Messenger e comentários usam-no), acima da caixa.
    const folhas = Array.from(painel.querySelectorAll('[dir="auto"]')).filter(visivel)
      .filter((el) => !el.querySelector('[dir="auto"]') && !caixa.contains(el) && el.getBoundingClientRect().bottom <= caixaTop + 2);
    const msgs = [];
    let autorAtual = null;
    for (const el of folhas) {
      const t = textoDe(el);
      if (!t || t.length > 4000) continue;
      const r = el.getBoundingClientRect();
      if (NOME_PAGINA.test(t)) { autorAtual = 'pagina'; continue; }
      const curto = t.length <= 40 && !/[.!?]/.test(t) && /^[A-ZÀ-Ý][\wÀ-ÿ'’.-]+(\s[A-ZÀ-Ý][\wÀ-ÿ'’.-]+){0,3}$/.test(t);
      if (curto && r.width < pr.width * 0.5) { autorAtual = t; continue; }   // nome de quem comenta
      const aDireita = r.left > meio && r.right > pr.right - pr.width * 0.15;
      const dePagina = aDireita || autorAtual === 'pagina';
      msgs.push({ texto: t, dePagina, autor: dePagina ? 'pagina' : autorAtual, y: r.top });
      if (autorAtual === 'pagina') autorAtual = null;
    }
    msgs.sort((a, b) => a.y - b.y);
    const cabecalho = textoDe(painel.querySelector('h1,h2,h3,[role="heading"]')) || '';
    const ligacaoGrupo = painel.querySelector('a[href*="/groups/"]');
    return {
      msgs, cabecalho, grupo: ligacaoGrupo ? textoDe(ligacaoGrupo) : null,
      pistas: [cabecalho, textoDe(painel).slice(0, 400), ligacaoGrupo ? '/groups/' : ''].join(' '),
    };
  }

  function retrato() {
    // Para afinar os seletores no PC (fica num ficheiro local, não vai para a base).
    const alvo = Array.from(document.querySelectorAll('[role],[aria-label],[contenteditable="true"],[dir="auto"],a[href*="/groups/"]'))
      .filter(visivel).slice(0, 400);
    return {
      versao: VERSAO, url: location.href, janela: [window.innerWidth, window.innerHeight],
      nos: alvo.map((el) => {
        const r = el.getBoundingClientRect();
        return { tag: el.tagName, role: el.getAttribute('role'), aria: (el.getAttribute('aria-label') || '').slice(0, 60),
                 ce: el.getAttribute('contenteditable'), x: Math.round(r.left), y: Math.round(r.top), w: Math.round(r.width),
                 txt: (el.children.length ? '' : (el.textContent || '').trim().slice(0, 40)) };
      }),
    };
  }

  // ------------------------------------------------------------------ escrever e confirmar
  function botaoEnviar(caixa) {
    let zona = caixa;
    for (let i = 0; i < 6 && zona.parentElement; i++) zona = zona.parentElement;
    const bts = Array.from(zona.querySelectorAll('[role="button"],button')).filter(visivel);
    return bts.find((b) => BOTAO_ENVIAR.test((b.getAttribute('aria-label') || textoDe(b)).trim())) || null;
  }

  async function escreverEEnviar(caixa, texto) {
    caixa.focus();
    await humano(400, 900);
    document.execCommand('selectAll', false, null);
    document.execCommand('delete', false, null);
    const linhas = texto.split('\n');
    for (let i = 0; i < linhas.length; i++) {
      document.execCommand('insertText', false, linhas[i]);
      if (i < linhas.length - 1) {
        caixa.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', code: 'Enter', shiftKey: true, bubbles: true }));
        document.execCommand('insertLineBreak', false, null);
      }
      await humano(150, 400);
    }
    await dorme(Math.min(6000, 600 + texto.length * 35));   // ritmo humano: ~ o tempo de escrever
    const escrito = textoDe(caixa).replace(/\s+/g, ' ');
    if (!escrito || escrito.slice(0, 30) !== texto.replace(/\s+/g, ' ').slice(0, 30)) return { ok: false, erro: 'o texto não ficou na caixa de escrever' };
    const b = botaoEnviar(caixa);
    if (b) b.click();
    else {
      for (const tipo of ['keydown', 'keypress', 'keyup']) {
        caixa.dispatchEvent(new KeyboardEvent(tipo, { key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true }));
      }
    }
    return { ok: true };
  }

  async function confirmarVisto(painel, texto) {
    const alvo = texto.replace(/\s+/g, ' ').trim().slice(0, 60);
    for (let i = 0; i < 10; i++) {
      await dorme(1500);
      const t = textoDe(painel).replace(/\s+/g, ' ');
      const caixaVazia = !textoDe(painelConversa().caixa || document.body).includes(alvo.slice(0, 20));
      if (t.includes(alvo) && caixaVazia) return true;
    }
    return false;
  }

  // ------------------------------------------------------------------ ronda
  let aCorrer = false;
  let primeiraRonda = true;

  async function tratarAberta(item, base) {
    const { painel, caixa } = painelConversa();
    if (!painel || !caixa) { log('sem caixa de escrever na conversa de ' + item.nome); return 'sem-caixa'; }
    const c = lerConversa(painel, caixa);
    const canal = canalPeloUrl(location.href, c.pistas);
    const daPessoa = ultimasDaPessoa(c.msgs);
    if (!canal) { log('canal por perceber em ' + location.href); return 'sem-canal'; }
    if (!daPessoa.length) return 'ja-respondido';
    const evento = {
      canal, chave: idDaConversa(location.href) || item.nome, autor: item.nome || c.cabecalho, texto: daPessoa.join('\n'),
      link: location.href, grupo: c.grupo, publicacao: null, quando: item.quando,
      contexto: contextoPapeis(c.msgs), antigo: base,
    };
    if (!evento.autor || NOME_PAGINA.test(evento.autor)) { log('autor por perceber'); return 'sem-autor'; }
    const r = await pedir({ tipo: 'evento', evento });
    if (!r || r.erro) { log('servidor: ' + ((r && r.erro) || 'sem resposta')); return 'erro'; }
    if (r.acao !== 'responder' || !r.saida) return r.estado || 'nada';
    await humano(2500, 6000);
    const env = await escreverEEnviar(caixa, r.saida.texto);
    if (!env.ok) { await pedir({ tipo: 'enviado', dados: { id: r.saida.id, ok: false, erro: env.erro } }); return 'erro-envio'; }
    const visto = await confirmarVisto(painel, r.saida.texto);
    await pedir({ tipo: 'enviado', dados: { id: r.saida.id, ok: true, visto } });
    log('respondido ' + canal + ' ' + evento.autor + (visto ? ' (visto)' : ' (por confirmar)'));
    return visto ? 'respondido' : 'enviado-por-confirmar';
  }

  async function pendentesDoPainel() {
    const lista = await pedir({ tipo: 'pendentes' });
    if (!Array.isArray(lista)) return;
    for (const s of lista.slice(0, 3)) {
      if (!s.link || !/^https:\/\/business\.facebook\.com\//.test(s.link)) {
        await pedir({ tipo: 'enviado', dados: { id: s.id, ok: false, erro: 'sem link da conversa no Business Suite' } });
        continue;
      }
      if (location.href !== s.link) { location.assign(s.link); return; }   // a próxima ronda continua já na conversa
      await humano(3000, 5000);
      const { painel, caixa } = painelConversa();
      if (!painel || !caixa) { await pedir({ tipo: 'enviado', dados: { id: s.id, ok: false, erro: 'conversa sem caixa de escrever' } }); continue; }
      const env = await escreverEEnviar(caixa, s.texto);
      const visto = env.ok && await confirmarVisto(painel, s.texto);
      await pedir({ tipo: 'enviado', dados: { id: s.id, ok: env.ok, visto, erro: env.erro } });
    }
  }

  async function ronda() {
    if (aCorrer) return;
    aCorrer = true;
    try {
      const saude = await pedir({ tipo: 'saude' });
      if (!saude || !saude.ok) { log('servidor 8793 sem resposta'); return; }
      const base = primeiraRonda && !saude.base_feita;
      const itens = itensDaLista();
      if (!itens.length) {
        log('lista de conversas não encontrada: mando retrato do ecrã');
        await pedir({ tipo: 'diagnostico', ecra: retrato() });
        return;
      }
      if (primeiraRonda) await pedir({ tipo: 'diagnostico', ecra: retrato() });
      let tratados = 0;
      for (const it of itens) {
        if (tratados >= 5) break;
        if (it.daPagina && !it.naoLida) continue;
        if (!it.naoLida && !base) continue;
        const antigo = base && (minutosDesde(it.quando) === null || minutosDesde(it.quando) > 120);
        it.el.click();
        await humano(2500, 4500);
        const r = await tratarAberta(it, base ? antigo : false);
        tratados++;
        if (r === 'sem-caixa' || r === 'sem-canal' || r === 'sem-autor') {
          // A conversa ficou lida no Business Suite sem resposta: fica no e2e_log para alguém ver e afinar.
          await pedir({ tipo: 'diagnostico', ecra: retrato() });
          await pedir({ tipo: 'e2e', dados: { passo: 'pc-leitura-falhou', estado: 'erro', detalhe: r + ' na conversa de ' + (it.nome || '?') + ' (' + location.href + ')' } });
        }
        await humano(1500, 3500);
      }
      if (base) { await pedir({ tipo: 'base' }); log('primeira ronda feita: o histórico ficou como base'); }
      await pendentesDoPainel();
    } catch (e) {
      log('erro na ronda: ' + ((e && e.message) || e));
    } finally {
      primeiraRonda = false;
      aCorrer = false;
    }
  }

  chrome.runtime.onMessage.addListener((m) => { if (m && m.tipo === 'ronda') ronda(); });
  window.__vigiaFacebookBora = { ronda, retrato, itensDaLista, painelConversa, lerConversa, VERSAO };
  log('vigia ativa em ' + location.pathname);
  setTimeout(ronda, 8000);
})();
