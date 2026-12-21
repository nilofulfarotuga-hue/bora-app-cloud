# -*- coding: utf-8 -*-
"""Servidor do PC (17/12/2026, equipa-reforco 4b): a nota de voz sai pela Baileys da VPS (modo SO_VOZ), que manda PTT
verdadeiro. O WhatsApp Web recusou ficheiros postos por programa em todas as vias (v11g-v11j).
- cerebro/voz_wa.py ganha enviar_pela_vps(numero, caminho, id_): ssh -> /root/whatsapp-bora/voz_fila.py enviar.
- emitir(): item de audio -> fio a parte tenta a VPS; ok -> regista "enviado" pelo proprio /enviado; nao ligada ou
  falhou -> o item vai para a fila da extensao como antes (que, sem conseguir o audio, manda o texto).
Uso: python -I -X utf8 patch_voz_pela_vps.py <pasta whatsapp-loja>"""
import io, os, shutil, sys

base = sys.argv[1]
sv = os.path.join(base, "servidor_cerebro.py")
vw = os.path.join(base, "cerebro", "voz_wa.py")
for f in (sv, vw):
    shutil.copy2(f, f + ".bak-20261217-vozvps")

v = io.open(vw, encoding="utf-8").read()
if "def enviar_pela_vps" not in v:
    anc = '\n\nif __name__ == "__main__":'
    assert anc in v
    func = '''


def enviar_pela_vps(numero, caminho, id_, espera=25):
    """17/12: nota de voz verdadeira (PTT) pela Baileys da VPS em modo SO_VOZ. Devolve o dict do voz_fila.py."""
    if not os.path.isfile(CHAVE):
        return {"ok": False, "erro": "sem chave ssh da VPS neste PC"}
    try:
        with open(caminho, "rb") as f:
            dados = f.read()
    except OSError as e:
        return {"ok": False, "erro": "ficheiro: %s" % str(e)[:120]}
    try:
        r = subprocess.run([SSH, "-i", CHAVE, "-o", "BatchMode=yes", "-o", "ConnectTimeout=15",
                            "-o", "StrictHostKeyChecking=accept-new", VPS,
                            "python3 /root/whatsapp-bora/voz_fila.py enviar %s %s %d" % (
                                "".join(c for c in str(numero) if c.isdigit()),
                                "".join(c for c in str(id_) if c.isalnum() or c == "-"), int(espera))],
                           input=dados, capture_output=True, timeout=espera + 30, creationflags=_SEM_JANELA)
    except Exception as e:  # noqa: BLE001
        return {"ok": False, "erro": "ssh: %s" % str(e)[:160]}
    saida = (r.stdout or b"").decode("utf-8", "replace").strip().splitlines()
    try:
        return json.loads(saida[-1]) if saida else {"ok": False, "erro": "sem resposta (rc %s)" % r.returncode}
    except ValueError:
        return {"ok": False, "erro": "resposta estranha: " + saida[-1][:120]}'''
    v = v.replace(anc, func + anc, 1)
    io.open(vw, "w", encoding="utf-8", newline="\n").write(v)

s = io.open(sv, encoding="utf-8").read()
if "_voz_pela_vps" not in s:
    anc = '''    with _saida_lock:
        _saida.append(item)
        _emitidos.append((numero, _norm(texto)))
        del _emitidos[:-300]
    registar({"evento": "saida-em-fila", "numero": numero, "texto": texto[:300], "motivo": motivo, "tipo": item["tipo"]})
    return item["id"]
'''
    assert anc in s, "fim do emitir"
    novo = '''    if item["tipo"] == "audio" and item.get("audio_path"):
        # 17/12 (4b): a nota de voz tenta primeiro a Baileys da VPS (PTT verdadeiro); so se falhar vai a extensao
        with _saida_lock:
            _emitidos.append((numero, _norm(texto)))
            del _emitidos[:-300]
        registar({"evento": "saida-voz-vps", "numero": numero, "texto": texto[:300], "motivo": motivo, "id": item["id"]})
        threading.Thread(target=_voz_pela_vps, args=(item,), daemon=True).start()
        return item["id"]
''' + anc + '''

def _voz_pela_vps(item):
    """17/12 (4b): fio a parte. ok -> /enviado deste servidor (mesmo registo que a extensao); senao -> fila da extensao."""
    from cerebro import voz_wa
    r = voz_wa.enviar_pela_vps(item["numero"], item["audio_path"], item["id"])
    registar({"evento": "voz-vps", "id": item["id"], "numero": item["numero"], "ok": bool(r.get("ok")),
              "erro": r.get("erro"), "msg_id": r.get("msg_id"), "estado_vps": r.get("ultimo") or r.get("estado")})
    if r.get("ok"):
        try:
            import urllib.request
            corpo = json.dumps({"id": item["id"], "numero": item["numero"], "ok": True, "estado": "a-caminho",
                                "msg_id": r.get("msg_id"), "tentativas": 1, "texto": item["texto"]}).encode()
            urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:8790/enviado", data=corpo, method="POST",
                                                          headers={"Content-Type": "application/json"}), timeout=10).read()
        except Exception as e:  # noqa: BLE001
            registar({"evento": "voz-vps-registo-erro", "id": item["id"], "erro": str(e)[:160]})
        return
    # a extensao nao consegue mandar audio (v11g-v11j provadas): vai logo o texto, sem trazer a janela para a frente
    item = dict(item, tipo="texto")
    for k in ("audio_b64", "mime", "audio_path"):
        item.pop(k, None)
    with _saida_lock:
        _saida.append(item)
    registar({"evento": "saida-em-fila", "numero": item["numero"], "texto": item["texto"][:300],
              "motivo": "voz-vps-falhou:" + str(r.get("erro"))[:60], "tipo": item["tipo"]})
'''
    s = s.replace(anc, novo, 1)
    io.open(sv, "w", encoding="utf-8", newline="\n").write(s)
print("voz pela VPS aplicada")
