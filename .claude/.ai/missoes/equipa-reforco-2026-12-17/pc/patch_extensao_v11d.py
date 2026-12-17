# -*- coding: utf-8 -*-
"""v11d (17/12/2026, equipa-reforco 4b): enviar a nota de voz por COLAR (paste com o File no composer), com diagnóstico
do menu Anexar. Prova das 08:18 (v11c): Anexar abriu mas só há 1 input[type=file] (o das fotos/vídeos) e o drop não abre
a pré-visualização. Ordem agora: 1) paste do ficheiro no composer; 2) input que aceite tudo; 3) o único input que houver
(a atribuição de files ignora o accept); 4) drop. Cada passo espera 4 s pela pré-visualização. Nunca se clica em
"Documento" (abriria a janela de ficheiros do Windows e prendia o separador).
"""
import io, os, shutil, sys

BASE = sys.argv[1] if len(sys.argv) > 1 else r"C:\BoraLocal\Desktop-PC-antigo\ferramentas\whatsapp-loja\vigia-whatsapp-bora"
HOJE = "20261217d"
VERSAO_NOVA = "v11d-2026-12-17-voz4"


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
s = trocar(s, "  const VERSION = 'v11c-2026-12-17-voz3';", "  const VERSION = '%s';" % VERSAO_NOVA, "VERSION")

ini = s.index("    const dt = new DataTransfer(); dt.items.add(f);\n    // v11c: primeiro pelo botao Anexar")
fim = s.index("    if (!certa(contextoAberto())) { document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); return { ok: false, erro: 'audio: conversa mudou antes de enviar' }; }")
novo = '''    const dt = new DataTransfer(); dt.items.add(f);
    // v11d: varios caminhos, cada um com 4 s para a pre-visualizacao aparecer. Nunca se clica em "Documento" (abriria a
    // janela de ficheiros do Windows e prendia o separador).
    const esperarPreview = async (ms) => { let b = null; const t = Date.now(); while (Date.now() - t < ms && !(b = botaoEnviarMedia())) await espera(300); return b; };
    const fechar = () => document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
    const diag = [];
    let btn = null, via = '';
    // 1) colar o ficheiro no composer
    const comp = document.querySelector('footer div[contenteditable="true"]');
    if (comp) {
      via = 'paste'; comp.focus();
      comp.dispatchEvent(new ClipboardEvent('paste', { clipboardData: dt, bubbles: true, cancelable: true }));
      btn = await esperarPreview(4000);
      diag.push('paste=' + !!btn);
    }
    // 2) o menu Anexar e os seus inputs
    if (!btn) {
      const inputsAntes = new Set([...document.querySelectorAll('input[type="file"]')]);
      const btnAnexar = [...document.querySelectorAll('footer button, footer [role="button"], #main button, #main [role="button"]')]
        .find(b => /^(anexar|attach|adicionar|\\+)$/i.test(rotuloDe(b).trim()) || b.querySelector('[data-icon="plus-rounded"], [data-icon="clip"], [data-icon="attach-menu-plus"], [data-icon="plus"]'));
      if (btnAnexar) { btnAnexar.click(); await espera(800); }
      const itens = [...document.querySelectorAll('[role="application"] li, [role="menu"] li, [role="menuitem"], li[data-animate-dropdown-item], [data-animate-dropdown-item], [role="listbox"] [role="option"]')].map(rotuloDe).filter(Boolean).slice(0, 12);
      let inputs = [...document.querySelectorAll('input[type="file"]')];
      diag.push('anexar=' + !!btnAnexar, 'itens=' + JSON.stringify(itens), 'inputs=' + JSON.stringify(inputs.map(i => (i.getAttribute('accept') || '').slice(0, 40))));
      const novos = inputs.filter(i => !inputsAntes.has(i));
      const aceitaTudo = (inputs.filter(i => { const a = (i.getAttribute('accept') || '').trim(); return !a || a === '*' || a === '*/*' || /audio|\\.ogg|\\*\\/\\*/i.test(a); }));
      const ordem = [...aceitaTudo, ...novos.filter(i => !aceitaTudo.includes(i)), ...inputs.filter(i => !aceitaTudo.includes(i) && !novos.includes(i))];
      for (const inp of ordem) {
        via = 'input:' + ((inp.getAttribute('accept') || '*').slice(0, 20));
        try { inp.files = dt.files; inp.dispatchEvent(new Event('change', { bubbles: true })); inp.dispatchEvent(new Event('input', { bubbles: true })); } catch (e) { diag.push('files falhou ' + e.message); continue; }
        btn = await esperarPreview(4000);
        if (btn) break;
      }
      if (!btn) { fechar(); await espera(300); }
    }
    // 3) arrastar-e-largar
    if (!btn) {
      via = 'drop';
      for (const tipo of ['dragenter', 'dragover', 'drop']) alvo.dispatchEvent(new DragEvent(tipo, { bubbles: true, cancelable: true, dataTransfer: dt }));
      btn = await esperarPreview(4000);
    }
    if (!btn) { fechar(); return { ok: false, erro: ('audio: sem pre-visualizacao do ficheiro (' + diag.join(' ') + ')').slice(0, 190) }; }
    log('audio: pre-visualizacao aberta via', via, diag.join(' '));
'''
s = s[:ini] + novo + s[fim:]
print("  aplicado: enviarAudio v11d (paste -> inputs -> drop)")
gravar(p, s)

p = os.path.join(BASE, "manifest.json")
s = ler(p)
s = trocar(s, '"version": "3.2",', '"version": "3.3",', "manifest version")
gravar(p, s)
print("OK")
