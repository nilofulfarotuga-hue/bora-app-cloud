/* Vigia Bora v9k (08/12/2026) — corre no MUNDO DA PAGINA (manifest world MAIN, document_start).
 * Provado pela Claude.ai (e2e 26126): o WhatsApp Web toca a nota de voz num <audio> FORA do DOM (isConnected=false)
 * com src blob:https://web.whatsapp.com/...; o content script nao o ve. Aqui embrulha-se HTMLMediaElement.play:
 * quando a extensao "arma" a captura, o som sai calado, le-se o blob (ogg/opus) e os bytes vao para o content script
 * por window.postMessage. Fora da captura armada, nada muda (o play segue normal e com som).
 */
(function () {
  if (window.__vigiaAudioPagina) return;
  window.__vigiaAudioPagina = true;
  let armadoAte = 0;
  const playOriginal = HTMLMediaElement.prototype.play;
  window.addEventListener('message', (e) => {
    if (e.source !== window || !e.data || e.data.__vigia !== 'armar-audio') return;
    armadoAte = Date.now() + (e.data.ms || 15000);
  });
  HTMLMediaElement.prototype.play = function () {
    const src = this.currentSrc || this.src || '';
    if (Date.now() < armadoAte && /^blob:/.test(src)) {
      armadoAte = 0;
      try { this.muted = true; this.volume = 0; } catch (_) {}
      const el = this;
      fetch(src).then(r => r.blob()).then(b => b.arrayBuffer().then(buf => {
        window.postMessage({ __vigia: 'audio-dados', mime: b.type || 'audio/ogg', bytes: buf }, '*');
      })).catch(err => window.postMessage({ __vigia: 'audio-erro', erro: String(err && err.message || err) }, '*'))
        .finally(() => { setTimeout(() => { try { el.pause(); el.currentTime = 0; el.muted = false; el.volume = 1; } catch (_) {} }, 300); });
    }
    return playOriginal.apply(this, arguments);
  };
})();
