# -*- coding: utf-8 -*-
"""Remendo da extensão Vigia WhatsApp Bora (v11a, 17/12/2026, missão equipa-reforco bloco 4).
Pasta viva: C:\\BoraLocal\\Desktop-PC-antigo\\ferramentas\\whatsapp-loja\\vigia-whatsapp-bora (com .bak-20261217).
  a) OUVIR: diagnóstico da captura (ganchos vivos? que caminho o WhatsApp usou?), último blob de áudio guardado na
     página como rede de segurança, comando testar_audio (capta sem mandar ao cérebro).
  b) FALAR: item de fila tipo "audio" -> enviarAudio (ficheiro OGG largado na conversa, pré-visualização, Enviar,
     confirmação da bolha nova). 1 tentativa; se falhar o servidor manda o texto 30 s depois.
  c) ENVIOS: grupo aberto fecha-se antes de abrir a conversa certa; grupos nunca recebem nada (já era assim).
A extensão recarrega sozinha quando a versão do disco muda (verificarVersao).
"""
import io, os, shutil, sys

BASE = sys.argv[1] if len(sys.argv) > 1 else r"C:\BoraLocal\Desktop-PC-antigo\ferramentas\whatsapp-loja\vigia-whatsapp-bora"
HOJE = "20261217"
VERSAO_NOVA = "v11a-2026-12-17-voz"


def ler(p):
    return io.open(p, encoding="utf-8").read()


def gravar(p, s):
    bak = p + ".bak-" + HOJE
    if not os.path.exists(bak):
        shutil.copy2(p, bak)
    io.open(p, "w", encoding="utf-8", newline="\n").write(s)


def trocar(s, antigo, novo, nome):
    if novo in s:
        print("  ja feito:", nome)
        return s
    assert s.count(antigo) == 1, "ancora nao encontrada ou repetida: %s" % nome
    print("  aplicado:", nome)
    return s.replace(antigo, novo, 1)


# ───────────── content.js ─────────────
p = os.path.join(BASE, "content.js")
s = ler(p)
print(p)
s = trocar(s, "  const VERSION = 'v10c-2026-12-15-caixa';", "  const VERSION = '%s';" % VERSAO_NOVA, "VERSION")

# a) diagnostico + rede de seguranca na captura
s = trocar(s, '''  async function apanharAudio(el) {
    const botao = el.querySelector("[aria-label='Reproduzir mensagem de voz'], [aria-label='Play voice message']")?.closest('button,[role="button"]')''',
'''  // v11a (17/12/2026): os ganchos do mundo da pagina estao vivos, e que caminho o WhatsApp usou nas ultimas notas?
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
  async function apanharAudio(el) {
    const diag = await pingAudioPagina();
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
    const botao = el.querySelector("[aria-label='Reproduzir mensagem de voz'], [aria-label='Play voice message']")?.closest('button,[role="button"]')''', "apanharAudio: diagnostico e rede de seguranca")

# b) enviar nota de voz
s = trocar(s, '''  // --- tranca unica ----------------------------------------------------------''',
'''  // v11a (17/12/2026, equipa-reforco 4b): NOTA DE VOZ DE RESPOSTA. O ficheiro OGG/Opus entra pela porta do
  // arrastar-e-largar do WhatsApp Web (DataTransfer com o File), aparece a pre-visualizacao, clica-se Enviar e
  // confirma-se a bolha nova NESTA conversa. Uma tentativa so: se falhar, o servidor manda o texto 30 s depois.
  function ficheiroDeB64(b64, mime, nome) { return new File([deB64(b64)], nome, { type: mime || 'audio/ogg' }); }
  function botaoEnviarMedia() {
    const raizes = [...document.querySelectorAll('[role="dialog"], [data-animate-modal-body], [data-animate-modal-popup]')];
    for (const r of raizes.length ? raizes : [document]) {
      const b = r.querySelector('[aria-label="Enviar"], [aria-label="Send"], [data-icon="send"], [data-icon="wds-ic-send-filled"]');
      if (b && !b.closest('footer')) return b.closest('button,[role="button"]') || b;
    }
    return null;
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
    const dt = new DataTransfer(); dt.items.add(f);
    for (const tipo of ['dragenter', 'dragover', 'drop']) alvo.dispatchEvent(new DragEvent(tipo, { bubbles: true, cancelable: true, dataTransfer: dt }));
    let btn = null; const t0 = Date.now();
    while (Date.now() - t0 < 8000 && !(btn = botaoEnviarMedia())) await espera(300);
    if (!btn) { document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); return { ok: false, erro: 'audio: sem pre-visualizacao do ficheiro em 8 s' }; }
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

  // --- tranca unica ----------------------------------------------------------''', "enviarAudio + fecharGrupoSeAberto")

s = trocar(s, '''        for (tent = res.ok ? 2 : 1; tent <= 3 && !res.ok; tent++) {
          const aberto = await abrirPorNumero(numero);''', '''        const ehAudio = item.tipo === 'audio' && !!item.audio_b64;
        await fecharGrupoSeAberto();
        for (tent = res.ok ? 2 : 1; tent <= (ehAudio ? 1 : 3) && !res.ok; tent++) {
          const aberto = await abrirPorNumero(numero);''', "despachar: fechar grupo, 1 tentativa para audio")

s = trocar(s, '''          res = await enviar(item.texto, numero, tent > 1 ? antesOriginal : null, tituloAberto());
          if (!res.ok) { log('sem bolha, tentativa', tent, JSON.stringify(res)); await espera(1500); }''',
'''          res = ehAudio ? await enviarAudio(item, numero, tituloAberto()) : await enviar(item.texto, numero, tent > 1 ? antesOriginal : null, tituloAberto());
          if (!res.ok) { log('sem bolha, tentativa', tent, JSON.stringify(res)); await espera(1500); }''', "despachar: enviarAudio")

s = trocar(s, '''        const dados = { id: item.id, numero, texto: item.texto, ok: !!res.ok, msg_id: res.msg_id || null, estado: res.estado || null, tentativas: Math.min(tent - 1, 3), erro: res.ok ? null : (res.erro || 'sem bolha') };
        try { await bg({ tipo: 'enviado', dados }); } catch {}
        localStorage.removeItem(LS_EM_ENVIO); itemAtual = null;''',
'''        const dados = { id: item.id, numero, texto: item.texto, tipo: item.tipo || 'texto', ok: !!res.ok, msg_id: res.msg_id || null, estado: res.estado || null, tentativas: Math.min(tent - 1, 3), erro: res.ok ? null : (res.erro || 'sem bolha') };
        try { await bg({ tipo: 'enviado', dados }); } catch {}
        localStorage.removeItem(LS_EM_ENVIO); itemAtual = null;''', "despachar: tipo no relato")

s = trocar(s, '''          res = ja ? { ok: true, msg_id: ja.id, estado: ja.estado || 'visto', ja_estava: true } : await enviar(item.texto, numero, null, ctx.titulo);''',
'''          res = ja ? { ok: true, msg_id: ja.id, estado: ja.estado || 'visto', ja_estava: true }
              : (item.tipo === 'audio' && item.audio_b64) ? await enviarAudio(item, numero, ctx.titulo) : await enviar(item.texto, numero, null, ctx.titulo);''', "retomarPendente: enviarAudio")

# a) comando testar_audio (capta sem mandar ao cerebro)
s = trocar(s, '''          } else if (cmd.tipo === 'reprocessar_audios') {''', '''          } else if (cmd.tipo === 'testar_audio') {
            // v11a (17/12): capta as ultimas N notas de voz recebidas deste numero e devolve os bytes AQUI (nada vai ao
            // cerebro, ninguem recebe resposta). Prova da captura e transcricao das notas que ficaram por ouvir.
            const numero = soDigitos(cmd.numero || '');
            const ctx = numero && (await abrirPorNumero(numero)) ? contextoAberto() : null;
            if (!ctx) resultado.erro = 'nao abriu';
            else {
              await espera(2000);
              const audios = mensagensAbertas(ctx).filter(m => m.dir === 'entrada' && (m.tipo === 'audio' || (m.tipo === 'desconhecido' && botaoTocar(m.el)))).slice(-(cmd.n || 1));
              const notas = [];
              for (const m of audios) { const a = await apanharAudio(m.el); notas.push({ id: m.id, ts: m.ts, tipo: m.tipo, bytes: a ? a.bytes : 0, mime: a ? a.mime : null, audio_b64: a ? a.b64 : null }); }
              resultado = { id: cmd.id, ok: notas.some(n => n.bytes > 0), versao: VERSION, total: audios.length, notas, ganchos: await pingAudioPagina() };
            }
          } else if (cmd.tipo === 'reprocessar_audios') {''', "comando testar_audio")
gravar(p, s)

# ───────────── audio_pagina.js ─────────────
p = os.path.join(BASE, "audio_pagina.js")
s = ler(p)
print(p)
s = trocar(s, '''  let armadoAte = 0;      // captura armada ate esta hora''', '''  // v11a (17/12/2026): contadores e o ultimo blob de audio (rede de seguranca + diagnostico pela extensao)
  const conta = { plays: 0, playsBlob: 0, urlsAudio: 0, decodes: 0, entregas: 0 };
  let ultimoAudio = null;   // { mime, bytes, quando }
  const guardarUltimo = (mime, buf) => { try { ultimoAudio = { mime: mime || 'audio/ogg', bytes: buf, quando: Date.now() }; } catch (_) {} };
  let armadoAte = 0;      // captura armada ate esta hora''', "contadores")

s = trocar(s, '''  window.addEventListener('message', (e) => {
    if (e.source !== window || !e.data || e.data.__vigia !== 'armar-audio') return;
    armadoAte = calarAte = Date.now() + (e.data.ms || 15000);
    entregue = false;
  });''', '''  window.addEventListener('message', (e) => {
    if (e.source !== window || !e.data) return;
    if (e.data.__vigia === 'ping-audio') {
      try { window.postMessage({ __vigia: 'pong-audio', ...conta, ultimo_ha_ms: ultimoAudio ? Date.now() - ultimoAudio.quando : null, armado: Date.now() < armadoAte }, '*'); } catch (_) {}
      return;
    }
    if (e.data.__vigia === 'pedir-ultimo-audio') {
      const u = ultimoAudio && (Date.now() - ultimoAudio.quando) <= (e.data.ms || 20000) ? ultimoAudio : null;
      try { window.postMessage({ __vigia: 'ultimo-audio', mime: u ? u.mime : null, bytes: u ? u.bytes.slice(0) : null, idade_ms: u ? Date.now() - u.quando : null }, '*'); } catch (_) {}
      return;
    }
    if (e.data.__vigia !== 'armar-audio') return;
    armadoAte = calarAte = Date.now() + (e.data.ms || 15000);
    entregue = false;
  });''', "ping/ultimo-audio")

s = trocar(s, '''  function entregar(mime, buf) {
    if (entregue) return;
    entregue = true;''', '''  function entregar(mime, buf) {
    guardarUltimo(mime, buf);
    if (entregue) return;
    conta.entregas++;
    entregue = true;''', "entregar: guardar ultimo")

s = trocar(s, '''  URL.createObjectURL = function (obj) {
    try {
      if (armado() && obj && typeof obj.type === 'string' && /^audio\\//i.test(obj.type) && obj.size > 500) {
        const tipo = obj.type;
        obj.arrayBuffer().then((buf) => entregar(tipo, buf)).catch(() => {});
      }
    } catch (_) {}
    return criarUrl.apply(this, arguments);
  };''', '''  URL.createObjectURL = function (obj) {
    try {
      if (obj && typeof obj.type === 'string' && /^audio\\//i.test(obj.type) && obj.size > 500) {
        conta.urlsAudio++;
        const tipo = obj.type;
        // v11a: guarda-se SEMPRE o ultimo blob de audio (rede de seguranca); entrega so com a captura armada
        obj.arrayBuffer().then((buf) => { if (armado()) entregar(tipo, buf); else guardarUltimo(tipo, buf); }).catch(() => {});
      }
    } catch (_) {}
    return criarUrl.apply(this, arguments);
  };''', "createObjectURL: ultimo sempre")

s = trocar(s, '''    AC.prototype.decodeAudioData = function (buf) {
      try { if (armado() && buf && buf.byteLength > 500) entregar('audio/ogg', buf.slice(0)); } catch (_) {}''',
'''    AC.prototype.decodeAudioData = function (buf) {
      try { if (buf && buf.byteLength > 500) { conta.decodes++; if (armado()) entregar('audio/ogg', buf.slice(0)); else guardarUltimo('audio/ogg', buf.slice(0)); } } catch (_) {}''', "decodeAudioData: contador")

s = trocar(s, '''  HTMLMediaElement.prototype.play = function () {
    const src = this.currentSrc || this.src || '';
    if (Date.now() < calarAte && /^blob:/.test(src)) {''', '''  HTMLMediaElement.prototype.play = function () {
    const src = this.currentSrc || this.src || '';
    conta.plays++; if (/^blob:/.test(src)) conta.playsBlob++;
    if (Date.now() < calarAte && /^blob:/.test(src)) {''', "play: contador")
gravar(p, s)

# ───────────── manifest.json ─────────────
p = os.path.join(BASE, "manifest.json")
s = ler(p)
print(p)
s = trocar(s, '"version": "2.9",', '"version": "3.0",', "manifest version")
s = trocar(s, '"description": "Atendimento do Bora no WhatsApp Web (v10c, 15/12/2026):',
           '"description": "Atendimento do Bora no WhatsApp Web (v11a, 17/12/2026: nota de voz de resposta, captura de audio com diagnostico, grupos fechados antes de enviar; v10c:', "manifest description")
gravar(p, s)
print("OK")
