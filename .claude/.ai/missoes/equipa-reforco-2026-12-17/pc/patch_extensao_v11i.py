# -*- coding: utf-8 -*-
"""Vigia WhatsApp Bora v11i (17/12/2026). v11g/v11h: o arrasto do depurador chega (ok) mas nao abre a
pre-visualizacao, e o menu Anexar nao abre com .click() (so existia o input image/*). Hipotese: o separador esta
escondido (visibilityState hidden) e o Chrome nao faz hit-test. v11i: antes do arrasto, Page.bringToFront +
Emulation.setFocusEmulationEnabled, e regista visibilityState antes/depois; o menu Anexar abre com
pointerdown/mousedown/pointerup/mouseup/click; no input prefere accept com audio, depois "*".
Uso: python -I -X utf8 patch_extensao_v11i.py <pasta da extensao>"""
import io, json, os, re, shutil, sys

pasta = sys.argv[1]
cj = os.path.join(pasta, "content.js")
mf = os.path.join(pasta, "manifest.json")
bg_velho = os.path.join(pasta, "background_v11h.js")
bg_novo = os.path.join(pasta, "background_v11i.js")
for f in (cj, mf):
    shutil.copy2(f, f + ".bak-20261217i")

bg = io.open(bg_velho, encoding="utf-8").read()
velho = "    passos.push('ligado');\n    const data = { items: [], files: [String(req.caminho)], dragOperationsMask: 1 };"
assert velho in bg, "ancora largar"
novo = r"""    passos.push('ligado');
    // v11i: separador a frente e com foco, para o Chrome saber onde cai o arrasto
    const vis = async () => { try { const r = await cdp(alvo, 'Runtime.evaluate', { expression: 'document.visibilityState + "/" + document.hasFocus()', returnByValue: true }); return r.result.value; } catch (e) { return 'erro'; } };
    passos.push('antes=' + await vis());
    try { await cdp(alvo, 'Page.bringToFront', {}); passos.push('frente'); } catch (e) { passos.push('frente-falhou'); }
    try { await cdp(alvo, 'Emulation.setFocusEmulationEnabled', { enabled: true }); passos.push('foco'); } catch (e) { passos.push('foco-falhou'); }
    await new Promise(r => setTimeout(r, 700));
    passos.push('depois=' + await vis());
    const data = { items: [], files: [String(req.caminho)], dragOperationsMask: 1 };"""
bg = bg.replace(velho, novo, 1)
bg = bg.replace("const escolhido = inputs.find(i => /audio/i.test(i.accept)) || inputs.find(i => i.accept === '*' || i.accept === '') || inputs[0];",
                "const escolhido = inputs.find(i => /audio/i.test(i.accept)) || inputs.find(i => i.accept === '*' || i.accept === '');", 1)
bg = bg.replace("/* Service worker da Vigia Bora v11h", "/* Service worker da Vigia Bora v11i (separador a frente antes do arrasto); v11h", 1)
io.open(bg_novo, "w", encoding="utf-8", newline="\n").write(bg)

m = json.load(io.open(mf, encoding="utf-8"))
m["background"]["service_worker"] = "background_v11i.js"
m["version"] = "3.8"
m["description"] = m["description"].replace("(v11h, 17/12/2026:", "(v11i, 17/12/2026: separador a frente antes do arrasto;", 1)
io.open(mf, "w", encoding="utf-8", newline="\n").write(json.dumps(m, ensure_ascii=False, indent=2) + "\n")

c = io.open(cj, encoding="utf-8").read()
c, n = re.subn(r"const VERSION = '[^']*';", "const VERSION = 'v11i-2026-12-17-frente';", c, count=1)
assert n == 1
velho_c = "        if (btnAnexar) { btnAnexar.click(); await espera(900); }\n        const resp2"
assert velho_c in c, "ancora anexar v11h"
novo_c = r"""        if (btnAnexar) {
          // v11i: o menu abre com a sequencia completa do rato (o .click() sozinho nao chegava)
          const r0 = btnAnexar.getBoundingClientRect(), o = { bubbles: true, cancelable: true, view: window, clientX: r0.left + r0.width / 2, clientY: r0.top + r0.height / 2, button: 0 };
          for (const t of ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click']) btnAnexar.dispatchEvent(t.startsWith('pointer') ? new PointerEvent(t, { ...o, pointerId: 1, pointerType: 'mouse', isPrimary: true }) : new MouseEvent(t, o));
          await espera(1200);
          diag.push('menu=' + [...document.querySelectorAll('[role="application"] li, [role="menu"] li, ul li [role="button"], [data-animate-dropdown-item]')].map(x => (x.innerText || '').trim()).filter(Boolean).slice(0, 8).join('/'));
        }
        const resp2"""
c = c.replace(velho_c, novo_c, 1)
io.open(cj, "w", encoding="utf-8", newline="\n").write(c)
print("v11i aplicada")
