# -*- coding: utf-8 -*-
"""Vigia WhatsApp Bora v11g (17/12/2026, equipa-reforco 4b, segunda volta).
A pagina do WhatsApp Web ignora drop/paste/input.files sinteticos (isTrusted=false; 6 versoes provadas). O arrasto
verdadeiro vem do depurador do Chrome: o service worker liga chrome.debugger ao separador, manda
Input.dispatchDragEvent (dragEnter, dragOver, drop) com o caminho do .ogg que o servidor ja grava em audios/saida,
e desliga-se. O content.js espera a pre-visualizacao e clica Enviar como antes.
Uso: python -I -X utf8 patch_extensao_v11g.py <pasta da extensao>"""
import io, json, os, shutil, sys

pasta = sys.argv[1]
cj = os.path.join(pasta, "content.js")
mf = os.path.join(pasta, "manifest.json")
bg_velho = os.path.join(pasta, "background_v9j.js")
bg_novo = os.path.join(pasta, "background_v11g.js")

for f in (cj, mf):
    shutil.copy2(f, f + ".bak-20261217g")

# 1) service worker novo = v9j + largar_cdp
bg = io.open(bg_velho, encoding="utf-8").read()
ancora = "      if (req.tipo === 'recarregar') {"
assert ancora in bg, "ancora do worker"
bg = bg.replace(ancora, "      if (req.tipo === 'largar_cdp') return sendResponse(await largarPorCdp(_sender && _sender.tab ? _sender.tab.id : null, req));\n" + ancora, 1)
bg = bg.replace("/* Service worker da Vigia Bora v9j", "/* Service worker da Vigia Bora v11g (17/12/2026: largar_cdp = nota de voz por arrasto verdadeiro pelo depurador); v9j", 1)
bg += r"""

// v11g (17/12/2026, equipa-reforco 4b): a pagina ignora eventos de ficheiro sinteticos. O depurador do Chrome faz um
// arrasto VERDADEIRO (Input.dispatchDragEvent com o caminho do ficheiro no disco) sobre o painel da conversa.
// Liga-se so durante o arrasto (aparece a barra amarela do Chrome uns segundos) e desliga-se logo.
function cdp(alvo, metodo, params) {
  return new Promise((ok, falha) => chrome.debugger.sendCommand(alvo, metodo, params || {}, (r) => {
    const e = chrome.runtime.lastError; if (e) falha(new Error(metodo + ': ' + e.message)); else ok(r);
  }));
}
async function largarPorCdp(tabId, req) {
  if (tabId == null) return { ok: false, erro: 'sem separador' };
  if (!req || !req.caminho) return { ok: false, erro: 'sem caminho do ficheiro' };
  const alvo = { tabId };
  const passos = [];
  try {
    await new Promise((ok, falha) => chrome.debugger.attach(alvo, '1.3', () => {
      const e = chrome.runtime.lastError;
      if (e && !/already attached/i.test(e.message)) falha(new Error('attach: ' + e.message)); else ok();
    }));
    passos.push('ligado');
    const data = { items: [], files: [String(req.caminho)], dragOperationsMask: 1 };
    const x = Math.round(Number(req.x) || 0), y = Math.round(Number(req.y) || 0);
    for (const type of ['dragEnter', 'dragOver', 'dragOver', 'drop']) {
      await cdp(alvo, 'Input.dispatchDragEvent', { type, x, y, data });
      passos.push(type);
      await new Promise(r => setTimeout(r, 200));
    }
    post('/log', { versao: 'bg-v11g', linha: 'largar_cdp ok ' + passos.join(',') + ' em ' + x + ',' + y }, 5000).catch(() => {});
    return { ok: true, passos };
  } catch (e) {
    post('/log', { versao: 'bg-v11g', linha: 'largar_cdp falhou: ' + (e.message || e) + ' passos=' + passos.join(',') }, 5000).catch(() => {});
    return { ok: false, erro: String(e.message || e).slice(0, 200), passos };
  } finally {
    setTimeout(() => chrome.debugger.detach(alvo, () => { void chrome.runtime.lastError; }), 1500);
  }
}
"""
io.open(bg_novo, "w", encoding="utf-8", newline="\n").write(bg)

# 2) manifesto: worker novo, permissao debugger, versao
m = json.load(io.open(mf, encoding="utf-8"))
m["background"]["service_worker"] = "background_v11g.js"
if "debugger" not in m["permissions"]:
    m["permissions"].append("debugger")
m["version"] = "3.6"
m["description"] = ("Atendimento do Bora no WhatsApp Web (v11g, 17/12/2026: nota de voz enviada por arrasto verdadeiro "
                    "pelo depurador do Chrome; v11a: captura de audio, grupos fechados antes de enviar; v10c: sempre ligado).")
io.open(mf, "w", encoding="utf-8", newline="\n").write(json.dumps(m, ensure_ascii=False, indent=2) + "\n")

# 3) content.js: VERSION e via 'cdp' antes das vias antigas
c = io.open(cj, encoding="utf-8").read()
import re
c, n = re.subn(r"const VERSION = '[^']*';", "const VERSION = 'v11g-2026-12-17-cdp';", c, count=1)
assert n == 1, "VERSION"
velho = "    let btn = null, via = '';\n    for (via of ['drop', 'paste', 'input']) {"
assert velho in c, "ancora do enviarAudio"
novo = r"""    let btn = null, via = '';
    // v11g: primeiro o arrasto VERDADEIRO pelo depurador (service worker), com o .ogg que o servidor gravou no disco
    if (item.audio_path) {
      const r = alvo.getBoundingClientRect();
      const resp = await new Promise((ok) => {
        try {
          chrome.runtime.sendMessage({ tipo: 'largar_cdp', caminho: item.audio_path, x: r.left + r.width / 2, y: r.top + r.height / 2 },
            (x) => { void chrome.runtime.lastError; ok(x || { ok: false, erro: 'sem resposta do worker' }); });
        } catch (e) { ok({ ok: false, erro: e.message }); }
      });
      diag.push('cdp=' + JSON.stringify(resp).slice(0, 160));
      btn = await esperarPreview(9000);
      if (btn) via = 'cdp'; else { fechar(); await espera(300); }
    }
    if (!btn) for (via of ['drop', 'paste', 'input']) {"""
c = c.replace(velho, novo, 1)
io.open(cj, "w", encoding="utf-8", newline="\n").write(c)
print("v11g aplicada:", bg_novo, "| manifest", m["version"], m["permissions"])
