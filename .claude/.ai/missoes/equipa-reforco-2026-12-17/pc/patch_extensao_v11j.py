# -*- coding: utf-8 -*-
"""Vigia WhatsApp Bora v11j (17/12/2026). v11i: com a pagina visivel o arrasto continua sem pre-visualizacao e o menu
Anexar nao abre com eventos sinteticos (menu= vazio, sem input "*"). v11j: o botao Anexar e clicado com rato VERDADEIRO
pelo depurador (Input.dispatchMouseEvent, pagina a frente) e o ficheiro vai para o input que aparecer (audio > "*").
Regista os itens do menu e os accept dos inputs. Uso: python -I -X utf8 patch_extensao_v11j.py <pasta>"""
import io, json, os, re, shutil, sys

pasta = sys.argv[1]
cj = os.path.join(pasta, "content.js")
mf = os.path.join(pasta, "manifest.json")
bg_velho = os.path.join(pasta, "background_v11i.js")
bg_novo = os.path.join(pasta, "background_v11j.js")
for f in (cj, mf):
    shutil.copy2(f, f + ".bak-20261217j")

bg = io.open(bg_velho, encoding="utf-8").read()
anc = "      if (req.tipo === 'input_cdp')"
assert anc in bg
bg = bg.replace(anc, "      if (req.tipo === 'clicar_cdp') return sendResponse(await clicarCdp(_sender && _sender.tab ? _sender.tab.id : null, req));\n" + anc, 1)
bg = bg.replace("/* Service worker da Vigia Bora v11i", "/* Service worker da Vigia Bora v11j (clicar_cdp = rato verdadeiro); v11i", 1)
bg += r"""

// v11j: clique de rato VERDADEIRO num ponto da pagina (com a pagina a frente), para abrir o menu Anexar.
async function clicarCdp(tabId, req) {
  if (tabId == null) return { ok: false, erro: 'sem separador' };
  const alvo = { tabId };
  const passos = [];
  try {
    await new Promise((ok, falha) => chrome.debugger.attach(alvo, '1.3', () => {
      const e = chrome.runtime.lastError;
      if (e && !/already attached/i.test(e.message)) falha(new Error('attach: ' + e.message)); else ok();
    }));
    try { await cdp(alvo, 'Page.bringToFront', {}); passos.push('frente'); } catch (e) { passos.push('frente-falhou'); }
    try { await cdp(alvo, 'Emulation.setFocusEmulationEnabled', { enabled: true }); } catch (e) {}
    await new Promise(r => setTimeout(r, 500));
    const x = Math.round(Number(req.x) || 0), y = Math.round(Number(req.y) || 0);
    await cdp(alvo, 'Input.dispatchMouseEvent', { type: 'mouseMoved', x, y });
    await cdp(alvo, 'Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'left', clickCount: 1 });
    await cdp(alvo, 'Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'left', clickCount: 1 });
    passos.push('clique ' + x + ',' + y);
    return { ok: true, passos };
  } catch (e) {
    return { ok: false, erro: String(e.message || e).slice(0, 200), passos };
  } finally {
    setTimeout(() => chrome.debugger.detach(alvo, () => { void chrome.runtime.lastError; }), 4000);
  }
}
"""
io.open(bg_novo, "w", encoding="utf-8", newline="\n").write(bg)

m = json.load(io.open(mf, encoding="utf-8"))
m["background"]["service_worker"] = "background_v11j.js"
m["version"] = "3.9"
m["description"] = m["description"].replace("(v11i, 17/12/2026:", "(v11j, 17/12/2026: clique verdadeiro no Anexar;", 1)
io.open(mf, "w", encoding="utf-8", newline="\n").write(json.dumps(m, ensure_ascii=False, indent=2) + "\n")

c = io.open(cj, encoding="utf-8").read()
c, n = re.subn(r"const VERSION = '[^']*';", "const VERSION = 'v11j-2026-12-17-clique';", c, count=1)
assert n == 1
i = c.index("          // v11i: o menu abre com a sequencia completa do rato")
j = c.index("          await espera(1200);", i)
novo = r"""          // v11j: clique VERDADEIRO pelo depurador (os eventos sinteticos nao abriam o menu)
          const r0 = btnAnexar.getBoundingClientRect();
          const rc = await new Promise((ok) => { try { chrome.runtime.sendMessage({ tipo: 'clicar_cdp', x: r0.left + r0.width / 2, y: r0.top + r0.height / 2 }, (x) => { void chrome.runtime.lastError; ok(x || { ok: false }); }); } catch (e) { ok({ ok: false, erro: e.message }); } });
          diag.push('clique=' + JSON.stringify(rc).slice(0, 80));
"""
c = c[:i] + novo + c[j:]
io.open(cj, "w", encoding="utf-8", newline="\n").write(c)
print("v11j aplicada")
