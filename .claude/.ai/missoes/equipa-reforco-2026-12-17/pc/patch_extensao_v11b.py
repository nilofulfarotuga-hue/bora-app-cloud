# -*- coding: utf-8 -*-
"""v11b (17/12/2026, equipa-reforco 4a): captura da nota de voz pelos BLOBS RECENTES da página.
Diagnóstico da v11a (08:00): ao clicar em "tocar", o WhatsApp Web não chama HTMLMediaElement.play (playsBlob=0),
não usa decodeAudioData (decodes=0) e não há <audio> no DOM — mas cria URL.createObjectURL de blobs audio/ogg quando
a conversa é desenhada (urlsAudio=7). Logo: guardam-se os últimos blobs de áudio (com hora e tamanho) e, para cada
bolha de nota de voz nova, escolhe-se o blob recente cuja duração (decodificada) bate com a duração escrita na bolha.
"""
import io, os, shutil, sys

BASE = sys.argv[1] if len(sys.argv) > 1 else r"C:\BoraLocal\Desktop-PC-antigo\ferramentas\whatsapp-loja\vigia-whatsapp-bora"
HOJE = "20261217b"
VERSAO_NOVA = "v11b-2026-12-17-voz2"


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


# ───────────── audio_pagina.js ─────────────
p = os.path.join(BASE, "audio_pagina.js")
s = ler(p)
print(p)
s = trocar(s, '''  let ultimoAudio = null;   // { mime, bytes, quando }
  const guardarUltimo = (mime, buf) => { try { ultimoAudio = { mime: mime || 'audio/ogg', bytes: buf, quando: Date.now() }; } catch (_) {} };''',
'''  let ultimoAudio = null;   // { mime, bytes, quando }
  const recentes = [];      // v11b: os ultimos 12 blobs de audio que a pagina criou (a nota de voz e decifrada ao desenhar a bolha)
  const guardarUltimo = (mime, buf) => {
    try {
      ultimoAudio = { mime: mime || 'audio/ogg', bytes: buf, quando: Date.now() };
      recentes.push({ mime: mime || 'audio/ogg', bytes: buf, quando: Date.now(), size: buf.byteLength });
      while (recentes.length > 12) recentes.shift();
    } catch (_) {}
  };''', "recentes")
s = trocar(s, '''    if (e.data.__vigia === 'pedir-ultimo-audio') {''', '''    if (e.data.__vigia === 'pedir-audios-recentes') {
      const lim = Date.now() - (e.data.ms || 900000);
      const lista = recentes.filter(r => r.quando >= lim).map(r => ({ mime: r.mime, size: r.size, quando: r.quando, bytes: r.bytes.slice(0) }));
      try { window.postMessage({ __vigia: 'audios-recentes', lista }, '*'); } catch (_) { try { window.postMessage({ __vigia: 'audios-recentes', lista: [] }, '*'); } catch (__) {} }
      return;
    }
    if (e.data.__vigia === 'pedir-ultimo-audio') {''', "pedir-audios-recentes")
gravar(p, s)

# ───────────── content.js ─────────────
p = os.path.join(BASE, "content.js")
s = ler(p)
print(p)
s = trocar(s, "  const VERSION = 'v11a-2026-12-17-voz';", "  const VERSION = '%s';" % VERSAO_NOVA, "VERSION")

s = trocar(s, '''  async function apanharAudio(el) {
    const diag = await pingAudioPagina();
    const a = await apanharAudio1(el);
    if (a) return a;
    const u = await ultimoAudioPagina(25000);''', '''  // v11b: blobs de audio criados pela pagina nos ultimos minutos (a nota de voz e decifrada ao desenhar a bolha).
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
    const m = (el.innerText || '').match(/(?:^|\\s)(\\d{1,2}):(\\d{2})(?:\\s|$)/);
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
    const u = await ultimoAudioPagina(25000);''', "apanharAudio: blobs recentes primeiro")

s = trocar(s, '''              for (const m of audios) { const a = await apanharAudio(m.el); notas.push({ id: m.id, ts: m.ts, tipo: m.tipo, bytes: a ? a.bytes : 0, mime: a ? a.mime : null, audio_b64: a ? a.b64 : null }); }''',
'''              for (const m of audios) { const a = await apanharAudio(m.el, true); notas.push({ id: m.id, ts: m.ts, tipo: m.tipo, dur_bolha: duracaoDaBolha(m.el), bytes: a ? a.bytes : 0, mime: a ? a.mime : null, via: a ? a.via : null, audio_b64: a ? a.b64 : null }); }''', "testar_audio: forcar + duracao")
gravar(p, s)

# ───────────── manifest.json ─────────────
p = os.path.join(BASE, "manifest.json")
s = ler(p)
print(p)
s = trocar(s, '"version": "3.0",', '"version": "3.1",', "manifest version")
gravar(p, s)
print("OK")
