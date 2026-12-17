# -*- coding: utf-8 -*-
"""v11f (17/12/2026, equipa-reforco 4b): largar o ficheiro a partir do MUNDO DA PÁGINA. Na v11e nada reagiu (paste,
input accept="*", drop): o File/DataTransfer criados no mundo isolado da extensão podem não ser lidos pelo React do
WhatsApp. Agora o content script manda os bytes ao audio_pagina.js (world MAIN), que cria o File e o DataTransfer lá e
faz, por ordem: drop no painel da conversa, paste no composer, files no input accept="*". O content script só espera a
pré-visualização e clica Enviar.
"""
import io, os, shutil, sys

BASE = sys.argv[1] if len(sys.argv) > 1 else r"C:\BoraLocal\Desktop-PC-antigo\ferramentas\whatsapp-loja\vigia-whatsapp-bora"
HOJE = "20261217f"
VERSAO_NOVA = "v11f-2026-12-17-voz6"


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


# ───────────── audio_pagina.js: largar ficheiro no mundo da pagina ─────────────
p = os.path.join(BASE, "audio_pagina.js")
s = ler(p)
print(p)
s = trocar(s, '''    if (e.data.__vigia === 'pedir-ultimo-audio') {''', '''    if (e.data.__vigia === 'largar-ficheiro') {
      // v11f: o File e o DataTransfer nascem AQUI (mundo da pagina) para o React do WhatsApp os ler
      const feito = [];
      try {
        const f = new File([e.data.bytes], e.data.nome || 'nota-de-voz.ogg', { type: e.data.mime || 'audio/ogg' });
        const dt = new DataTransfer(); dt.items.add(f);
        const via = e.data.via || 'drop';
        if (via === 'drop') {
          const alvo = document.querySelector('#main [role="application"]') || document.querySelector('#main');
          if (alvo) { for (const t of ['dragenter', 'dragover', 'drop']) alvo.dispatchEvent(new DragEvent(t, { bubbles: true, cancelable: true, dataTransfer: dt })); feito.push('drop'); }
          else feito.push('drop:sem #main');
        } else if (via === 'paste') {
          const c = document.querySelector('footer div[contenteditable="true"]');
          if (c) { c.focus(); c.dispatchEvent(new ClipboardEvent('paste', { clipboardData: dt, bubbles: true, cancelable: true })); feito.push('paste'); }
          else feito.push('paste:sem composer');
        } else if (via === 'input') {
          const inputs = [...document.querySelectorAll('input[type="file"]')];
          const inp = inputs.find(i => { const a = (i.getAttribute('accept') || '').trim(); return !a || a === '*' || a === '*/*'; }) || inputs[0];
          if (inp) { inp.files = dt.files; inp.dispatchEvent(new Event('change', { bubbles: true })); feito.push('input:' + (inp.getAttribute('accept') || '*')); }
          else feito.push('input:nenhum');
        }
      } catch (err) { feito.push('erro:' + String(err && err.message || err)); }
      try { window.postMessage({ __vigia: 'ficheiro-largado', feito }, '*'); } catch (_) {}
      return;
    }
    if (e.data.__vigia === 'pedir-ultimo-audio') {''', "largar-ficheiro no mundo da pagina")
gravar(p, s)

# ───────────── content.js ─────────────
p = os.path.join(BASE, "content.js")
s = ler(p)
print(p)
s = trocar(s, "  const VERSION = 'v11e-2026-12-17-voz5';", "  const VERSION = '%s';" % VERSAO_NOVA, "VERSION")

ini = s.index("    const dt = new DataTransfer(); dt.items.add(f);\n    // v11d: varios caminhos")
fim = s.index("    if (!certa(contextoAberto())) { document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); return { ok: false, erro: 'audio: conversa mudou antes de enviar' }; }")
novo = '''    // v11f: o ficheiro e largado pelo MUNDO DA PAGINA (audio_pagina.js), por ordem drop -> paste -> input; aqui so se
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
    for (via of ['drop', 'paste', 'input']) {
      if (via === 'input') {
        // abre o menu Anexar para o input accept="*" existir
        const btnAnexar = [...document.querySelectorAll('footer button, footer [role="button"], #main button, #main [role="button"]')]
          .find(b => /^(anexar|attach|adicionar|\\+)$/i.test(rotuloDe(b).trim()) || b.querySelector('[data-icon="plus-rounded"], [data-icon="clip"], [data-icon="attach-menu-plus"], [data-icon="plus"]'));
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
'''
s = s[:ini] + novo + s[fim:]
print("  aplicado: enviarAudio v11f (mundo da pagina)")
gravar(p, s)

p = os.path.join(BASE, "manifest.json")
s = ler(p)
s = trocar(s, '"version": "3.4",', '"version": "3.5",', "manifest version")
gravar(p, s)
print("OK")
