# -*- coding: utf-8 -*-
"""v11c (17/12/2026, equipa-reforco 4b): enviar a nota de voz pelo botão "Anexar" (input[type=file]) em vez do
arrastar-e-largar. Prova das 08:09: o drop com DataTransfer não abriu a pré-visualização ("sem pre-visualizacao em 8 s").
Caminho novo: clica em Anexar (clip/+), escolhe o input de ficheiro (o de documentos, que aceita tudo), mete o File pelo
DataTransfer e dispara 'change'; depois espera o botão Enviar da pré-visualização e confirma a bolha nova. Se não houver
input, cai no drop antigo.
"""
import io, os, shutil, sys

BASE = sys.argv[1] if len(sys.argv) > 1 else r"C:\BoraLocal\Desktop-PC-antigo\ferramentas\whatsapp-loja\vigia-whatsapp-bora"
HOJE = "20261217c"
VERSAO_NOVA = "v11c-2026-12-17-voz3"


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
s = trocar(s, "  const VERSION = 'v11b-2026-12-17-voz2';", "  const VERSION = '%s';" % VERSAO_NOVA, "VERSION")

s = trocar(s, '''    const dt = new DataTransfer(); dt.items.add(f);
    for (const tipo of ['dragenter', 'dragover', 'drop']) alvo.dispatchEvent(new DragEvent(tipo, { bubbles: true, cancelable: true, dataTransfer: dt }));
    let btn = null; const t0 = Date.now();
    while (Date.now() - t0 < 8000 && !(btn = botaoEnviarMedia())) await espera(300);
    if (!btn) { document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); return { ok: false, erro: 'audio: sem pre-visualizacao do ficheiro em 8 s' }; }''',
'''    const dt = new DataTransfer(); dt.items.add(f);
    // v11c: primeiro pelo botao Anexar + input[type=file] (o caminho que o WhatsApp Web mesmo usa); o drop fica de reserva
    let via = 'input';
    const inputsAntes = new Set([...document.querySelectorAll('input[type="file"]')]);
    const btnAnexar = [...document.querySelectorAll('footer button, footer [role="button"], #main button, #main [role="button"]')]
      .find(b => /^(anexar|attach|adicionar|\\+)$/i.test(rotuloDe(b).trim()) || b.querySelector('[data-icon="plus-rounded"], [data-icon="clip"], [data-icon="attach-menu-plus"], [data-icon="plus"]'));
    if (btnAnexar) { btnAnexar.click(); await espera(700); }
    let inputs = [...document.querySelectorAll('input[type="file"]')];
    const novos = inputs.filter(i => !inputsAntes.has(i));
    if (novos.length) inputs = novos;
    // o input dos DOCUMENTOS aceita tudo (accept vazio ou "*"); o das fotos so image/video
    const inputDoc = inputs.find(i => { const a = (i.getAttribute('accept') || '').trim(); return !a || a === '*' || a === '*/*' || /audio/i.test(a); }) || inputs.find(i => !/image|video/i.test(i.getAttribute('accept') || '')) || null;
    if (inputDoc) {
      try { inputDoc.files = dt.files; inputDoc.dispatchEvent(new Event('change', { bubbles: true })); } catch (e) { log('audio: input.files falhou', e.message); }
    } else {
      via = 'drop';
      log('audio: sem input[type=file] (anexar=' + !!btnAnexar + ', inputs=' + inputs.length + '): tento o drop');
      document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
      await espera(300);
      for (const tipo of ['dragenter', 'dragover', 'drop']) alvo.dispatchEvent(new DragEvent(tipo, { bubbles: true, cancelable: true, dataTransfer: dt }));
    }
    let btn = null; const t0 = Date.now();
    while (Date.now() - t0 < 8000 && !(btn = botaoEnviarMedia())) await espera(300);
    if (!btn) { document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); return { ok: false, erro: 'audio: sem pre-visualizacao do ficheiro em 8 s (via ' + via + ', anexar=' + !!btnAnexar + ', inputs=' + inputs.length + ')' }; }''', "enviarAudio: anexar + input[type=file]")
gravar(p, s)

p = os.path.join(BASE, "manifest.json")
s = ler(p)
s = trocar(s, '"version": "3.1",', '"version": "3.2",', "manifest version")
gravar(p, s)
print("OK")
