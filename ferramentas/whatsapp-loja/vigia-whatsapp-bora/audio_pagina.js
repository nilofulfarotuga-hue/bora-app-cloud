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
  let armadoAte = 0;      // captura armada ate esta hora
  let calarAte = 0;       // o play desta janela sai calado (armado ou acabado de apanhar)
  let entregue = false;   // ja se mandaram bytes desta captura
  const playOriginal = HTMLMediaElement.prototype.play;
  window.addEventListener('message', (e) => {
    if (e.source !== window || !e.data || e.data.__vigia !== 'armar-audio') return;
    armadoAte = calarAte = Date.now() + (e.data.ms || 15000);
    entregue = false;
  });
  const armado = () => Date.now() < armadoAte && !entregue;
  function entregar(mime, buf) {
    if (entregue) return;
    entregue = true;
    armadoAte = 0;
    try { window.postMessage({ __vigia: 'audio-dados', mime: mime || 'audio/ogg', bytes: buf }, '*'); } catch (_) {}
  }
  const criarUrl = URL.createObjectURL;
  URL.createObjectURL = function (obj) {
    try {
      if (armado() && obj && typeof obj.type === 'string' && /^audio\//i.test(obj.type) && obj.size > 500) {
        const tipo = obj.type;
        obj.arrayBuffer().then((buf) => entregar(tipo, buf)).catch(() => {});
      }
    } catch (_) {}
    return criarUrl.apply(this, arguments);
  };
  const AC = window.AudioContext || window.webkitAudioContext;
  if (AC && AC.prototype.decodeAudioData) {
    const decodificar = AC.prototype.decodeAudioData;
    AC.prototype.decodeAudioData = function (buf) {
      try { if (armado() && buf && buf.byteLength > 500) entregar('audio/ogg', buf.slice(0)); } catch (_) {}
      return decodificar.apply(this, arguments);
    };
  }
  HTMLMediaElement.prototype.play = function () {
    const src = this.currentSrc || this.src || '';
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
