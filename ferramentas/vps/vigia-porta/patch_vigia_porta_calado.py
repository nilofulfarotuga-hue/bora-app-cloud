#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""patch_vigia_porta_calado.py — o vigia da porta do WhatsApp cala-se enquanto a VPS não está emparelhada.

Missão voz-sem-dono-e-vigia-2026-12-15 (pedido da Claude.ai, 12:35). O /root/whatsapp-bora/vigia_porta.py
reinicia a porta do WhatsApp de 30 em 30 minutos e avisa no Telegram, mas whatsapp_settings.vps_emparelhada
está false desde 02/10: a porta nunca liga e cada aviso é falso. O código do vigia só existe na VPS, por isso
este instalador não reescreve nada dele: põe uma guarda no TOPO do ficheiro, antes de qualquer outra linha
que corra, que pergunta ao porta_emparelhada.py (ao lado) se a VPS está emparelhada.

Dois modos, escolhidos sozinhos:
  - "sair"   (o vigia é lançado pelo cron ou por um timer, uma volta de cada vez): sem emparelhar, sai logo
             com código 0 — não reinicia nada, não avisa ninguém. Na volta seguinte volta a perguntar.
  - "esperar" (o vigia é um serviço que fica a correr com um ciclo "while True"): sem emparelhar, fica parado
             e calado, a perguntar de 10 em 10 minutos; quando emparelhar, segue o vigia de sempre.

Uso (na VPS, como root, na pasta onde está este ficheiro e o porta_emparelhada.py):
  python3 patch_vigia_porta_calado.py --ver        # só diz como o vigia é lançado e o modo que escolheria
  python3 patch_vigia_porta_calado.py --ensaio     # prova numa cópia: sem emparelhar não corre nada
  python3 patch_vigia_porta_calado.py              # instala (cópia .bak-calado-2026-12-15 antes de mexer)
  python3 patch_vigia_porta_calado.py --desfazer   # repõe a cópia
Nunca imprime o conteúdo do vigia nem chaves.
"""
import os
import py_compile
import re
import shutil
import subprocess
import sys
import tempfile

AQUI = os.path.dirname(os.path.abspath(__file__))
ALVO_PADRAO = "/root/whatsapp-bora/vigia_porta.py"
MODULO = "porta_emparelhada.py"
BACKUP_SUFIXO = ".bak-calado-2026-12-15"
MARCA = "# --- vigia calado enquanto a VPS não está emparelhada (15/12/2026) ---"

GUARDA_SAIR = MARCA + """
import os as _os_calado, sys as _sys_calado
_sys_calado.path.insert(0, _os_calado.path.dirname(_os_calado.path.abspath(__file__)))
from porta_emparelhada import emparelhada as _emparelhada_calado
if not _emparelhada_calado():
    _sys_calado.exit(0)  # sem emparelhar: não reinicia a porta e não avisa no Telegram
# --- fim da guarda ---
"""

GUARDA_ESPERAR = MARCA + """
import os as _os_calado, sys as _sys_calado, time as _time_calado
_sys_calado.path.insert(0, _os_calado.path.dirname(_os_calado.path.abspath(__file__)))
from porta_emparelhada import emparelhada as _emparelhada_calado
while not _emparelhada_calado():
    _time_calado.sleep(600)  # sem emparelhar: parado e calado; volta a perguntar daqui a 10 minutos
# --- fim da guarda ---
"""


def _correr(cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=20).stdout
    except Exception:
        return ""


def como_e_lancado(alvo):
    """Onde aparece o vigia: cron, timers e serviços do systemd (só nomes, nunca conteúdo do vigia)."""
    nome = os.path.basename(alvo)
    cron = [ln for ln in _correr(["crontab", "-l"]).splitlines() if nome in ln and not ln.lstrip().startswith("#")]
    for pasta in ("/etc/cron.d",):
        if os.path.isdir(pasta):
            for f in os.listdir(pasta):
                try:
                    with open(os.path.join(pasta, f), encoding="utf-8", errors="replace") as fh:
                        cron += [f"{f}: {ln.strip()}" for ln in fh if nome in ln and not ln.lstrip().startswith("#")]
                except OSError:
                    pass
    unidades = []
    for pasta in ("/etc/systemd/system", "/lib/systemd/system"):
        if os.path.isdir(pasta):
            for f in os.listdir(pasta):
                p = os.path.join(pasta, f)
                if os.path.isfile(p) and f.endswith((".service", ".timer")):
                    try:
                        with open(p, encoding="utf-8", errors="replace") as fh:
                            if nome in fh.read():
                                unidades.append(f)
                    except OSError:
                        pass
    timers = []
    for u in unidades:
        base = u.rsplit(".", 1)[0]
        if os.path.exists(f"/etc/systemd/system/{base}.timer") or os.path.exists(f"/lib/systemd/system/{base}.timer"):
            timers.append(base + ".timer")
    return {"cron": cron, "unidades": unidades, "timers": timers}


def escolher_modo(fonte, lancado):
    if lancado["cron"] or lancado["timers"]:
        return "sair"
    if re.search(r"^\s*while\s+(True|1)\s*:", fonte, re.M):
        return "esperar"
    return "sair"


def ponto_de_insercao(fonte):
    """Depois do shebang, da linha de codificação, do docstring do módulo e dos `from __future__`."""
    linhas = fonte.splitlines(keepends=True)
    i = 0
    while i < len(linhas) and (linhas[i].startswith("#!") or re.match(r"^#.*coding[:=]", linhas[i]) or not linhas[i].strip()):
        i += 1
    if i < len(linhas) and re.match(r'^\s*[rRuU]?("""|\'\'\')', linhas[i]):
        aspas = '"""' if '"""' in linhas[i] else "'''"
        if linhas[i].count(aspas) >= 2:
            i += 1
        else:
            i += 1
            while i < len(linhas) and aspas not in linhas[i]:
                i += 1
            i += 1
    while i < len(linhas) and (linhas[i].startswith("from __future__") or not linhas[i].strip()):
        i += 1
    return sum(len(x) for x in linhas[:i])


def remendar(fonte, modo):
    if MARCA in fonte:
        return fonte
    k = ponto_de_insercao(fonte)
    guarda = GUARDA_SAIR if modo == "sair" else GUARDA_ESPERAR
    return fonte[:k] + guarda + fonte[k:]


def _corre(script, forcar, espera):
    env = dict(os.environ, PORTA_EMPARELHADA_FORCAR=forcar, VIGIA_CALADO_LOG=os.devnull)
    try:
        r = subprocess.run([sys.executable, script], cwd=os.path.dirname(script), env=env,
                           capture_output=True, text=True, timeout=espera)
        return r.returncode
    except subprocess.TimeoutExpired:
        return "a_correr"


FALSO_UMA_VOLTA = '''#!/usr/bin/env python3
"""vigia de ensaio (uma volta)."""
import os
open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "REINICIOU"), "w").write("x")
open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "AVISOU"), "w").write("x")
'''

FALSO_SERVICO = '''#!/usr/bin/env python3
import os, time
d = os.path.dirname(os.path.abspath(__file__))
while True:
    open(os.path.join(d, "REINICIOU"), "w").write("x")
    open(os.path.join(d, "AVISOU"), "w").write("x")
    time.sleep(1800)
'''


def ensaio(alvo):
    falhas = []
    with tempfile.TemporaryDirectory() as t:
        shutil.copy(os.path.join(AQUI, MODULO), t)
        for nome, fonte, modo in (("uma_volta.py", FALSO_UMA_VOLTA, "sair"), ("servico.py", FALSO_SERVICO, "esperar")):
            p = os.path.join(t, nome)
            with open(p, "w", encoding="utf-8") as fh:
                fh.write(remendar(fonte, modo))
            py_compile.compile(p, doraise=True)
            for f in ("REINICIOU", "AVISOU"):
                if os.path.exists(os.path.join(t, f)):
                    os.remove(os.path.join(t, f))
            r = _corre(p, "false", 4)
            if os.path.exists(os.path.join(t, "REINICIOU")) or os.path.exists(os.path.join(t, "AVISOU")):
                falhas.append(f"{nome}: sem emparelhar ainda reiniciou ou avisou")
            if modo == "sair" and r != 0:
                falhas.append(f"{nome}: sem emparelhar devia sair com 0 e deu {r}")
            if modo == "esperar" and r != "a_correr":
                falhas.append(f"{nome}: sem emparelhar devia ficar parado à espera e deu {r}")
            _corre(p, "true", 4)
            if not os.path.exists(os.path.join(t, "REINICIOU")):
                falhas.append(f"{nome}: emparelhada, o vigia devia trabalhar como sempre")
        if os.path.exists(alvo):
            lancado = como_e_lancado(alvo)
            with open(alvo, encoding="utf-8", errors="replace") as fh:
                fonte = fh.read()
            modo = escolher_modo(fonte, lancado)
            copia = os.path.join(t, os.path.basename(alvo))
            with open(copia, "w", encoding="utf-8") as fh:
                fh.write(remendar(fonte, modo))
            try:
                py_compile.compile(copia, doraise=True)
            except py_compile.PyCompileError as e:
                falhas.append(f"o vigia verdadeiro remendado não compila: {e.msg.splitlines()[0]}")
            else:
                r = _corre(copia, "false", 6)
                esperado = 0 if modo == "sair" else "a_correr"
                if r != esperado:
                    falhas.append(f"vigia verdadeiro (cópia, modo {modo}): sem emparelhar deu {r}, esperado {esperado}")
                else:
                    print(f"cópia do vigia verdadeiro, modo {modo}: sem emparelhar não passou da guarda")
        else:
            print(f"(sem {alvo} nesta máquina: ensaio só com os dois vigias de ensaio)")
    if falhas:
        print("ENSAIO FALHOU:\n  - " + "\n  - ".join(falhas))
        return 1
    print("ENSAIO OK — sem emparelhar: 0 reinícios e 0 avisos; emparelhada: o vigia trabalha como sempre.")
    return 0


def instalar(alvo):
    if not os.path.exists(alvo):
        print(f"não encontrei {alvo}")
        return 1
    with open(alvo, encoding="utf-8", errors="replace") as fh:
        fonte = fh.read()
    if MARCA in fonte:
        print("já estava instalado; nada a fazer")
        return 0
    if ensaio(alvo) != 0:
        print("não instalei: o ensaio falhou")
        return 1
    lancado = como_e_lancado(alvo)
    modo = escolher_modo(fonte, lancado)
    backup = alvo + BACKUP_SUFIXO
    if not os.path.exists(backup):
        shutil.copy2(alvo, backup)
    shutil.copy2(os.path.join(AQUI, MODULO), os.path.join(os.path.dirname(alvo), MODULO))
    with open(alvo, "w", encoding="utf-8") as fh:
        fh.write(remendar(fonte, modo))
    try:
        py_compile.compile(alvo, doraise=True)
    except py_compile.PyCompileError:
        shutil.copy2(backup, alvo)
        print("o remendo não compilou; repus a cópia e não mudou nada")
        return 1
    print(f"instalado (modo {modo}); cópia em {backup}")
    if modo == "esperar" and lancado["unidades"]:
        print("reinicia o serviço para a guarda entrar: systemctl restart " + " ".join(u for u in lancado["unidades"] if u.endswith(".service")))
    return 0


def desfazer(alvo):
    backup = alvo + BACKUP_SUFIXO
    if not os.path.exists(backup):
        print("não há cópia para repor")
        return 1
    shutil.copy2(backup, alvo)
    print("reposto a partir de " + backup)
    return 0


def main(argv):
    alvo = ALVO_PADRAO
    if "--alvo" in argv:
        alvo = argv[argv.index("--alvo") + 1]
    if "--ver" in argv:
        lancado = como_e_lancado(alvo)
        fonte = open(alvo, encoding="utf-8", errors="replace").read() if os.path.exists(alvo) else ""
        print("cron:", lancado["cron"] or "-")
        print("systemd:", lancado["unidades"] or "-", "| timers:", lancado["timers"] or "-")
        print("modo que seria usado:", escolher_modo(fonte, lancado) if fonte else "(sem ficheiro)")
        print("já instalado:", MARCA in fonte)
        return 0
    if "--ensaio" in argv:
        return ensaio(alvo)
    if "--desfazer" in argv:
        return desfazer(alvo)
    return instalar(alvo)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
