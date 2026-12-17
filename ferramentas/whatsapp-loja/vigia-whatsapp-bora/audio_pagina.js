/* Vigia Bora v9k (08/12/2026) — corre no MUNDO DA PAGINA (manifest world MAIN, document_start).
 * Provado pela Claude.ai (e2e 26126): o WhatsApp Web toca a nota de voz num <audio> FORA do DOM (isConnected=false)
 * com src blob:https://web.whatsapp.com/...; o content script nao o ve. Aqui embrulha-se HTMLMediaElement.play:
 * quando a extensao "arma" a captura, o som sai calado, le-se o blob (ogg/opus) e os bytes vao para o content script
 * por window.postMessage. Fora da captura armada, nada muda (o play segue normal e com som).
 * v10a (14/12/2026): as notas de voz de 13/12 nao foram apanhadas. Mais duas portas, so com a captura armada:
 *   - URL.createObjectURL(blob de audio): o WhatsApp decifra a nota para um Blob antes de a tocar -> bytes daqui;
 *   - AudioContext.decodeAudioData(buffer): se tocar pela Web Audio (sem <audio>), os bytes ja vem decifrados.
 * A primeira porta que apanhar entrega; as outras ja nao mandam (uma nota = um envio). O play que vem a seguir a
 * captura continua calado (nunca toca alto no PC).
 */
(function () {
  if (window.__vigiaAudioPagina) return;
  window.__vigiaAudioPagina = true;
  // v11a (17/12/2026): contadores e o ultimo blob de audio (rede de seguranca + diagnostico pela extensao)
  const conta = { plays: 0, playsBlob: 0, urlsAudio: 0, decodes: 0, entregas: 0 };
  let ultimoAudio = null;   // { mime, bytes, quando }
  const recentes = [];      // v11b: os ultimos 12 blobs de audio que a pagina criou (a nota de voz e decifrada ao desenhar a bolha)
  const guardarUltimo = (mime, buf) => {
    try {
      ultimoAudio = { mime: mime || 'audio/ogg', bytes: buf, quando: Date.now() };
      recentes.push({ mime: mime || 'audio/ogg', bytes: buf, quando: Date.now(), size: buf.byteLength });
      while (recentes.length > 12) recentes.shift();
    } catch (_) {}
  };
  let armadoAte = 0;      // captura armada ate esta hora
  let calarAte = 0;       // o play desta janela sai calado (armado ou acabado de apanhar)
  let entregue = false;   // ja se mandaram bytes desta captura
  const playOriginal = HTMLMediaElement.prototype.play;
  window.addEventListener('message', (e) => {
    if (e.source !== window || !e.data) return;
    if (e.data.__vigia === 'ping-audio') {
      try { window.postMessage({ __vigia: 'pong-audio', ...conta, ultimo_ha_ms: ultimoAudio ? Date.now() - ultimoAudio.quando : null, armado: Date.now() < armadoAte }, '*'); } catch (_) {}
      return;
    }
    if (e.data.__vigia === 'pedir-audios-recentes') {
      const lim = Date.now() - (e.data.ms || 900000);
      const lista = recentes.filter(r => r.quando >= lim).map(r => ({ mime: r.mime, size: r.size, quando: r.quando, bytes: r.bytes.slice(0) }));
      try { window.postMessage({ __vigia: 'audios-recentes', lista }, '*'); } catch (_) { try { window.postMessage({ __vigia: 'audios-recentes', lista: [] }, '*'); } catch (__) {} }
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
  });
  const armado = () => Date.now() < armadoAte && !entregue;
  function entregar(mime, buf) {
    guardarUltimo(mime, buf);
    if (entregue) return;
    conta.entregas++;
    entregue = true;
    armadoAte = 0;
    try { window.postMessage({ __vigia: 'audio-dados', mime: mime || 'audio/ogg', bytes: buf }, '*'); } catch (_) {}
  }
  const criarUrl = URL.createObjectURL;
  URL.createObjectURL = function (obj) {
    try {
      if (obj && typeof obj.type === 'string' && /^audio\//i.test(obj.type) && obj.size > 500) {
        conta.urlsAudio++;
        const tipo = obj.type;
        // v11a: guarda-se SEMPRE o ultimo blob de audio (rede de seguranca); entrega so com a captura armada
        obj.arrayBuffer().then((buf) => { if (armado()) entregar(tipo, buf); else guardarUltimo(tipo, buf); }).catch(() => {});
      }
    } catch (_) {}
    return criarUrl.apply(this, arguments);
  };
  const AC = window.AudioContext || window.webkitAudioContext;
  if (AC && AC.prototype.decodeAudioData) {
    const decodificar = AC.prototype.decodeAudioData;
    AC.prototype.decodeAudioData = function (buf) {
      try { if (buf && buf.byteLength > 500) { conta.decodes++; if (armado()) entregar('audio/ogg', buf.slice(0)); else guardarUltimo('audio/ogg', buf.slice(0)); } } catch (_) {}
      return decodificar.apply(this, arguments);
    };
  }
  HTMLMediaElement.prototype.play = function () {
    const src = this.currentSrc || this.src || '';
    conta.plays++; if (/^blob:/.test(src)) conta.playsBlob++;
    if (Date.now() < calarAte && /^blob:/.test(src)) {
      try { this.muted = true; this.volume = 0; } catch (_) {}
      const el = this;
      const repor = () => setTimeout(() => { try { el.pause(); el.currentTime = 0; el.muted = false; el.volume = 1; } catch (_) {} }, 300);
      if (armado()) {
        fetch(src).then(r => r.blob()).then(b => b.arrayBuffer().then(buf => entregar(b.type || 'audio/ogg', buf)))
          .catch(err => { if (!entregue) window.postMessage({ __vigia: 'audio-erro', erro: String(err && err.message || err) }, '*'); })
          .finally(repor);
      } else repor();
      calarAte = 0;
    }
    return playOriginal.apply(this, arguments);
  };
})();
