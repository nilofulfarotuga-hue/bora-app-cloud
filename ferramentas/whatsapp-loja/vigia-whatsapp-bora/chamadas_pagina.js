/* Vigia Bora v9n (08/12/2026, adendo 2) — chamadas de VOZ do WhatsApp atendidas pela atendente de voz.
 * Corre no MUNDO DA PAGINA (manifest world MAIN, document_start), como o audio_pagina.js.
 * - Microfone falso: quando o robo atende, o getUserMedia de audio devolve um MediaStream feito num AudioContext,
 *   alimentado pela voz da central (slin 8 kHz que chega do content script).
 * - Som de quem liga: apanha-se a faixa de audio remota do RTCPeerConnection, desce-se para 8 kHz 16 bits e vai em
 *   blocos para o content script (que a manda a ponte do PC, ws://127.0.0.1:8791, pelo service worker).
 * - O altifalante do PC fica a zero durante a chamada do robo.
 * Fora de uma chamada do robo, nada muda (getUserMedia e RTCPeerConnection seguem os originais).
 * Mensagens com o content script (window.postMessage, campo __vigia):
 *   entrada: 'chamada-config' {atender}, 'chamada-iniciar', 'chamada-som' {bytes: ArrayBuffer slin 8k}, 'chamada-parar'
 *   saida:   'chamada-capturado' {bytes}, 'chamada-estado' {estado, detalhe}
 */
(function () {
  if (window.__vigiaChamadas) return;
  window.__vigiaChamadas = true;
  const TAXA = 8000;
  let atender = false;          // interruptor do painel (wa_chamadas_atender), vem do content script
  let ativa = false;            // ha uma chamada do robo a decorrer
  let ctx = null, destino = null, tocador = null, capt = null, fonte = null;
  let fila = [];                // Float32Array a taxa do ctx, prontos a tocar
  let resto = new Float32Array(0);
  const pcs = new Set();

  const estado = (e, detalhe) => window.postMessage({ __vigia: 'chamada-estado', estado: e, detalhe: detalhe || '' }, '*');

  function garantirCtx() {
    if (ctx) return ctx;
    ctx = new AudioContext();
    destino = ctx.createMediaStreamDestination();
    // tocador: tira da fila a voz da central e poe-a no microfone falso (silencio quando nao ha nada)
    tocador = ctx.createScriptProcessor(1024, 1, 1);
    tocador.onaudioprocess = (ev) => {
      const out = ev.outputBuffer.getChannelData(0);
      let i = 0;
      while (i < out.length && fila.length) {
        const b = fila[0];
        const n = Math.min(b.length, out.length - i);
        out.set(b.subarray(0, n), i);
        i += n;
        if (n < b.length) fila[0] = b.subarray(n); else fila.shift();
      }
      if (i < out.length) out.fill(0, i);
    };
    const mudo = ctx.createGain(); mudo.gain.value = 0;     // o ScriptProcessor so corre ligado ao destino do ctx
    tocador.connect(destino); tocador.connect(mudo); mudo.connect(ctx.destination);
    return ctx;
  }

  async function acordar() {
    garantirCtx();
    if (ctx.state !== 'running') { try { await ctx.resume(); } catch (_) {} }
    estado('audio', 'ctx ' + ctx.state + ' ' + ctx.sampleRate + ' Hz');
  }

  // --- microfone falso ---------------------------------------------------------------------------------------------
  const md = navigator.mediaDevices;
  if (md && md.getUserMedia) {
    const gumOriginal = md.getUserMedia.bind(md);
    const robo = () => {
      // a janela da chamada pode ser nova (o content script ainda nao chegou): le-se o atendimento no localStorage
      try { const p = JSON.parse(localStorage.getItem('bora_vigia_chamada_v9n') || 'null'); if (p && Date.now() - p.t < 120000) return true; } catch (_) {}
      return false;
    };
    // v9r (08/12/2026, decisao da Claude.ai 16:4x): a permissao real do Chrome fica como esta (nunca dada). Para o
    // WhatsApp Web se anunciar como aparelho que recebe ligacoes, a pagina passa a ver o microfone como permitido e
    // um microfone/altifalante com nome; qualquer pedido so de audio recebe o microfone falso (voz da central).
    if (navigator.permissions && navigator.permissions.query) {
      const pqOriginal = navigator.permissions.query.bind(navigator.permissions);
      navigator.permissions.query = async function (d) {
        const st = await pqOriginal(d);
        if (d && (d.name === 'microphone' || d.name === 'speaker-selection')) {
          try { Object.defineProperty(st, 'state', { get: () => 'granted', configurable: true }); } catch (_) {}
        }
        return st;
      };
    }
    if (md.enumerateDevices) {
      const edOriginal = md.enumerateDevices.bind(md);
      const falso = (kind, label) => ({ deviceId: 'bora-' + kind, kind, label, groupId: 'bora', toJSON() { return { deviceId: this.deviceId, kind, label, groupId: 'bora' }; } });
      md.enumerateDevices = async function () {
        const reais = await edOriginal();
        const outros = reais.filter((x) => x.kind !== 'audioinput' && x.kind !== 'audiooutput');
        return [falso('audioinput', 'Microfone Bora'), falso('audiooutput', 'Altifalante Bora'), ...outros];
      };
    }
    md.getUserMedia = async function (c) {
      if (c && c.audio && !c.video) {
        try { sessionStorage.setItem('bora_vigia_mic', String(Date.now())); localStorage.setItem('bora_vigia_mic_global', String(Date.now())); } catch (_) {}
        await acordar();
        estado('microfone-falso', 'getUserMedia de audio servido pelo robo');
        return new MediaStream(destino.stream.getAudioTracks().map((t) => t.clone()));
      }
      return gumOriginal(c);
    };
  }

  // --- som de quem liga ----------------------------------------------------------------------------------------------
  function captar(stream) {
    if (!ativa || capt) return;
    garantirCtx();
    // o Chrome so entrega o som remoto do WebRTC ao WebAudio se um <audio> estiver a "tocar" a stream (calado aqui)
    try { if (!window.__vigiaPuxar) window.__vigiaPuxar = new Audio(); window.__vigiaPuxar.srcObject = stream; window.__vigiaPuxar.volume = 0; window.__vigiaPuxar.play().catch(() => {}); } catch (_) {}
    fonte = ctx.createMediaStreamSource(stream);
    capt = ctx.createScriptProcessor(2048, 1, 1);
    const passo = ctx.sampleRate / TAXA;
    let pos = 0;
    capt.onaudioprocess = (ev) => {
      if (!ativa) return;
      const x = ev.inputBuffer.getChannelData(0);
      const n = Math.floor((x.length - pos) / passo);
      if (n <= 0) { pos -= x.length; return; }
      const s16 = new Int16Array(n);
      for (let k = 0; k < n; k++) {
        // media da janela (filtro simples contra o aliasing) e passagem para 16 bits
        const a = Math.floor(pos + k * passo), b = Math.min(x.length, Math.floor(pos + (k + 1) * passo));
        let m = 0; for (let j = a; j < b; j++) m += x[j];
        m = b > a ? m / (b - a) : 0;
        s16[k] = Math.max(-32768, Math.min(32767, Math.round(m * 32767)));
      }
      pos = pos + n * passo - x.length;
      window.postMessage({ __vigia: 'chamada-capturado', bytes: s16.buffer }, '*', [s16.buffer]);
    };
    const mudo = ctx.createGain(); mudo.gain.value = 0;
    fonte.connect(capt); capt.connect(mudo); mudo.connect(ctx.destination);
    estado('a-ouvir', 'faixa remota ligada');
  }

  const PC = window.RTCPeerConnection;
  if (PC) {
    const Embrulho = function (...a) {
      const pc = new PC(...a);
      pcs.add(pc);
      pc.addEventListener('track', (e) => {
        if (e.track && e.track.kind === 'audio') captar(e.streams && e.streams[0] ? e.streams[0] : new MediaStream([e.track]));
      });
      pc.addEventListener('connectionstatechange', () => {
        if (['closed', 'failed'].includes(pc.connectionState)) { pcs.delete(pc); if (ativa) estado('ligacao-acabou', pc.connectionState); }
      });
      return pc;
    };
    Embrulho.prototype = PC.prototype;
    Object.setPrototypeOf(Embrulho, PC);
    window.RTCPeerConnection = Embrulho;
  }

  function silenciarAltifalante() {
    document.querySelectorAll('audio,video').forEach((el) => { if (el.srcObject) { try { el.volume = 0; } catch (_) {} } });
  }

  function receberSom(buf) {
    if (!ativa || !ctx) return;
    const s16 = new Int16Array(buf);
    const passo = TAXA / ctx.sampleRate;               // sobe 8 kHz -> taxa do ctx (interpolacao linear)
    const x = new Float32Array(resto.length + s16.length);
    x.set(resto);
    for (let i = 0; i < s16.length; i++) x[resto.length + i] = s16[i] / 32768;
    const n = Math.floor((x.length - 1) / passo);
    const y = new Float32Array(n);
    for (let k = 0; k < n; k++) {
      const p = k * passo, i = Math.floor(p), f = p - i;
      y[k] = x[i] * (1 - f) + x[i + 1] * f;
    }
    resto = x.subarray(Math.floor(n * passo));
    fila.push(y);
    if (fila.length > 600) fila.splice(0, fila.length - 600);   // nunca mais de ~10 s atrasado
  }

  window.addEventListener('message', (e) => {
    if (e.source !== window || !e.data || typeof e.data.__vigia !== 'string') return;
    const d = e.data;
    if (d.__vigia === 'chamada-config') atender = !!d.atender;
    else if (d.__vigia === 'chamada-iniciar') {
      ativa = true; fila = []; resto = new Float32Array(0);
      acordar();
      silenciarAltifalante();
      setTimeout(silenciarAltifalante, 1500);
      // a faixa remota pode ja existir (o 'track' veio antes de o robo atender)
      for (const pc of pcs) {
        for (const r of pc.getReceivers ? pc.getReceivers() : []) {
          if (r.track && r.track.kind === 'audio' && r.track.readyState === 'live') { captar(new MediaStream([r.track])); break; }
        }
      }
    } else if (d.__vigia === 'chamada-som') receberSom(d.bytes);
    else if (d.__vigia === 'chamada-parar') {
      ativa = false; fila = [];
      try { if (fonte) fonte.disconnect(); if (capt) capt.disconnect(); } catch (_) {}
      fonte = capt = null;
      estado('parada', d.motivo || '');
    }
  });
})();
