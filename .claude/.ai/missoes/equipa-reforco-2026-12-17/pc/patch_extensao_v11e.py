# -*- coding: utf-8 -*-
"""v11e (17/12/2026, equipa-reforco 4b): o menu Anexar abre (Documento, Fotos e vídeos, Câmara, Áudio, ...) e há um
input accept="*" (Documento), mas depois de lhe pôr o ficheiro a pré-visualização não foi encontrada em 4 s. Agora:
espera até 7 s por QUALQUER sinal (botão de enviar fora do rodapé da conversa, o nome do ficheiro no ecrã, um diálogo
novo), regista o que apareceu (rótulos com "enviar", ícones "send", diálogos) e clica no botão de enviar da
pré-visualização onde quer que esteja (fora de #main footer).
"""
import io, os, shutil, sys

BASE = sys.argv[1] if len(sys.argv) > 1 else r"C:\BoraLocal\Desktop-PC-antigo\ferramentas\whatsapp-loja\vigia-whatsapp-bora"
HOJE = "20261217e"
VERSAO_NOVA = "v11e-2026-12-17-voz5"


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


p = os.path.join(BASE, "content.js")
s = ler(p)
print(p)
s = trocar(s, "  const VERSION = 'v11d-2026-12-17-voz4';", "  const VERSION = '%s';" % VERSAO_NOVA, "VERSION")

s = trocar(s, '''  function botaoEnviarMedia() {
    const raizes = [...document.querySelectorAll('[role="dialog"], [data-animate-modal-body], [data-animate-modal-popup]')];
    for (const r of raizes.length ? raizes : [document]) {
      const b = r.querySelector('[aria-label="Enviar"], [aria-label="Send"], [data-icon="send"], [data-icon="wds-ic-send-filled"]');
      if (b && !b.closest('footer')) return b.closest('button,[role="button"]') || b;
    }
    return null;
  }''', '''  // v11e: o botao de enviar da pre-visualizacao (fora do rodape da conversa), onde quer que o WhatsApp o desenhe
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
  }''', "botaoEnviarMedia v11e + sinaisPreview")

s = trocar(s, '''    const esperarPreview = async (ms) => { let b = null; const t = Date.now(); while (Date.now() - t < ms && !(b = botaoEnviarMedia())) await espera(300); return b; };''',
'''    const esperarPreview = async (ms) => {
      let b = null; const t = Date.now();
      while (Date.now() - t < ms && !(b = botaoEnviarMedia())) await espera(300);
      if (!b) diag.push('sinais=' + JSON.stringify(sinaisPreview('nota-de-voz.ogg')));
      return b;
    };''', "esperarPreview com sinais")
s = trocar(s, '''    const fechar = () => document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
    const diag = [];''', '''    const diag = [];
    const fechar = () => document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));''', "diag antes de esperarPreview")
s = trocar(s, '''        btn = await esperarPreview(4000);
        if (btn) break;
      }
      if (!btn) { fechar(); await espera(300); }''', '''        btn = await esperarPreview(7000);
        if (btn) break;
      }
      if (!btn) { fechar(); await espera(300); }''', "7 s por input")
s = trocar(s, '''    if (!btn) { fechar(); return { ok: false, erro: ('audio: sem pre-visualizacao do ficheiro (' + diag.join(' ') + ')').slice(0, 190) }; }''',
'''    if (!btn) { fechar(); log('audio: sem pre-visualizacao; diagnostico:', diag.join(' ')); return { ok: false, erro: ('audio: sem pre-visualizacao do ficheiro (' + diag.join(' ') + ')').slice(0, 190) }; }''', "log do diagnostico inteiro")
gravar(p, s)

p = os.path.join(BASE, "manifest.json")
s = ler(p)
s = trocar(s, '"version": "3.3",', '"version": "3.4",', "manifest version")
gravar(p, s)
print("OK")
