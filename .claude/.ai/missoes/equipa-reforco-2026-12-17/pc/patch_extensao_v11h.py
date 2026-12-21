# -*- coding: utf-8 -*-
"""Vigia WhatsApp Bora v11h (17/12/2026). A v11g fez o arrasto pelo depurador (ok=true) mas o WhatsApp nao abriu a
pre-visualizacao: o separador esta escondido e o Chrome nao encontra o alvo do arrasto. A v11h acrescenta a via
'input_cdp': abre o menu Anexar e o depurador poe o ficheiro no <input type=file> (DOM.setFileInputFiles, evento
change verdadeiro, sem depender do ecra). Regista os accept de todos os inputs para diagnostico.
Tambem: depois da via cdp ja nao se carrega Escape (fechava a conversa e as vias seguintes ficavam 'sem #main').
Uso: python -I -X utf8 patch_extensao_v11h.py <pasta da extensao>"""
import io, json, os, re, shutil, sys

pasta = sys.argv[1]
cj = os.path.join(pasta, "content.js")
mf = os.path.join(pasta, "manifest.json")
bg_velho = os.path.join(pasta, "background_v11g.js")
bg_novo = os.path.join(pasta, "background_v11h.js")
for f in (cj, mf):
    shutil.copy2(f, f + ".bak-20261217h")

bg = io.open(bg_velho, encoding="utf-8").read()
ancora = "      if (req.tipo === 'largar_cdp')"
assert ancora in bg
bg = bg.replace(ancora, "      if (req.tipo === 'input_cdp') return sendResponse(await ficheiroNoInputCdp(_sender && _sender.tab ? _sender.tab.id : null, req));\n" + ancora, 1)
bg = bg.replace("/* Service worker da Vigia Bora v11g (17/12/2026: largar_cdp", "/* Service worker da Vigia Bora v11h (17/12/2026: input_cdp = ficheiro no input de anexo pelo depurador; v11g largar_cdp", 1)
bg += r"""

// v11h: o ficheiro entra pelo <input type=file> do menu Anexar (DOM.setFileInputFiles), sem depender do ecra.
// Preferencia: accept com audio -> accept "*" -> o primeiro. Devolve a lista dos accept para diagnostico.
async function ficheiroNoInputCdp(tabId, req) {
  if (tabId == null) return { ok: false, erro: 'sem separador' };
  if (!req || !req.caminho) return { ok: false, erro: 'sem caminho do ficheiro' };
  const alvo = { tabId };
  try {
    await new Promise((ok, falha) => chrome.debugger.attach(alvo, '1.3', () => {
      const e = chrome.runtime.lastError;
      if (e && !/already attached/i.test(e.message)) falha(new Error('attach: ' + e.message)); else ok();
    }));
    const doc = await cdp(alvo, 'DOM.getDocument', { depth: -1, pierce: true });
    const q = await cdp(alvo, 'DOM.querySelectorAll', { nodeId: doc.root.nodeId, selector: 'input[type="file"]' });
    const inputs = [];
    for (const nodeId of (q.nodeIds || [])) {
      const a = await cdp(alvo, 'DOM.getAttributes', { nodeId });
      const at = {}; for (let i = 0; i < (a.attributes || []).length; i += 2) at[a.attributes[i]] = a.attributes[i + 1];
      inputs.push({ nodeId, accept: at.accept || '', multiple: 'multiple' in at });
    }
    const escolhido = inputs.find(i => /audio/i.test(i.accept)) || inputs.find(i => i.accept === '*' || i.accept === '') || inputs[0];
    if (!escolhido) return { ok: false, erro: 'sem input de ficheiro (menu Anexar fechado?)', inputs: [] };
    if (req.so_listar) return { ok: true, inputs: inputs.map(i => i.accept) };
    await cdp(alvo, 'DOM.setFileInputFiles', { nodeId: escolhido.nodeId, files: [String(req.caminho)] });
    post('/log', { versao: 'bg-v11h', linha: 'input_cdp ok accept=' + escolhido.accept + ' inputs=' + inputs.map(i => i.accept).join(' | ') }, 5000).catch(() => {});
    return { ok: true, accept: escolhido.accept, inputs: inputs.map(i => i.accept) };
  } catch (e) {
    post('/log', { versao: 'bg-v11h', linha: 'input_cdp falhou: ' + (e.message || e) }, 5000).catch(() => {});
    return { ok: false, erro: String(e.message || e).slice(0, 200) };
  } finally {
    setTimeout(() => chrome.debugger.detach(alvo, () => { void chrome.runtime.lastError; }), 1500);
  }
}
"""
io.open(bg_novo, "w", encoding="utf-8", newline="\n").write(bg)

m = json.load(io.open(mf, encoding="utf-8"))
m["background"]["service_worker"] = "background_v11h.js"
m["version"] = "3.7"
m["description"] = m["description"].replace("(v11g, 17/12/2026: nota de voz enviada por arrasto verdadeiro pelo depurador do Chrome;",
                                            "(v11h, 17/12/2026: nota de voz pelo depurador do Chrome, arrasto ou input de anexo;")
io.open(mf, "w", encoding="utf-8", newline="\n").write(json.dumps(m, ensure_ascii=False, indent=2) + "\n")

c = io.open(cj, encoding="utf-8").read()
c, n = re.subn(r"const VERSION = '[^']*';", "const VERSION = 'v11h-2026-12-17-input';", c, count=1)
assert n == 1
velho = "      btn = await esperarPreview(9000);\n      if (btn) via = 'cdp'; else { fechar(); await espera(300); }\n    }"
assert velho in c, "ancora v11g"
novo = r"""      btn = await esperarPreview(9000);
      if (btn) via = 'cdp';
      if (!btn) {
        // v11h: o arrasto nao pegou (separador escondido) -> menu Anexar + ficheiro no input pelo depurador
        const btnAnexar = [...document.querySelectorAll('footer button, footer [role="button"], #main button, #main [role="button"]')]
          .find(b => /^(anexar|attach|adicionar|\+)$/i.test(rotuloDe(b).trim()) || b.querySelector('[data-icon="plus-rounded"], [data-icon="clip"], [data-icon="attach-menu-plus"], [data-icon="plus"]'));
        if (btnAnexar) { btnAnexar.click(); await espera(900); }
        const resp2 = await new Promise((ok) => {
          try {
            chrome.runtime.sendMessage({ tipo: 'input_cdp', caminho: item.audio_path },
              (x) => { void chrome.runtime.lastError; ok(x || { ok: false, erro: 'sem resposta do worker' }); });
          } catch (e) { ok({ ok: false, erro: e.message }); }
        });
        diag.push('anexar=' + !!btnAnexar + ' input_cdp=' + JSON.stringify(resp2).slice(0, 220));
        btn = await esperarPreview(10000);
        if (btn) via = 'input_cdp';
      }
      if (!btn) { log('audio v11h: sem pre-visualizacao;', diag.join(' ')); return { ok: false, erro: ('audio: sem pre-visualizacao (' + diag.join(' ') + ')').slice(0, 190) }; }
    }"""
c = c.replace(velho, novo, 1)
io.open(cj, "w", encoding="utf-8", newline="\n").write(c)
print("v11h aplicada")
