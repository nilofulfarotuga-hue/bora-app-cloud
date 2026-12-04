#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""grupos_registar.py -- fecha o ciclo: regista o que foi mesmo publicado.

Escrito 2026-09-06, ordem "melhorias a maquina dos grupos".

Quem publica (sessao com o Facebook aberto) corre isto a seguir a cada
publicacao. Sem este passo o plano do dia seguinte nao sabe o que ja saiu, e a
regra de nao repetir o par (foto, texto) no mesmo grupo deixa de funcionar.

TRES USOS

  1. Registar uma publicacao feita:
     grupos_registar.py --grupo olx-guarda --url https://facebook.com/.../posts/123
     (--estado pendente  se ficou a espera do admin; --estado falhou se nao saiu)

  2. Travar o dia, quando o Facebook avisa, restringe ou apaga:
     grupos_registar.py --paragem "Apagaram a publicacao no grupo X"
     Isto cria grupos/PARAGEM-<hoje>. O plano de hoje passa a dizer PARADO e o de
     amanha anda a metade do ritmo. E' a trava de seguranca da ordem.

  3. Marcar a resposta de um grupo de negocio (mensagens recebidas):
     grupos_registar.py --grupo publicidade-da-guarda --contactos 2
"""
import argparse
import subprocess
import json
import os
import sys
from datetime import date

RAIZ = "/opt/data/social"
PASTA = os.path.join(RAIZ, "grupos")
ESTADO = os.path.join(RAIZ, "grupos-estado.json")
REGISTO = os.path.join(PASTA, "registo.json")


def carregar(caminho, por_defeito):
    if not os.path.exists(caminho):
        return por_defeito
    with open(caminho, encoding="utf-8") as f:
        return json.load(f)


def gravar(caminho, dados):
    with open(caminho, "w", encoding="utf-8") as f:
        json.dump(dados, f, ensure_ascii=False, indent=2)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--grupo")
    ap.add_argument("--url", default=None)
    ap.add_argument("--estado", default="feito",
                    choices=["feito", "pendente", "falhou"])
    ap.add_argument("--contactos", type=int, default=None,
                    help="mensagens de parceiros recebidas por causa deste grupo")
    ap.add_argument("--paragem", default=None,
                    help="trava o dia e escreve o motivo")
    ap.add_argument("--data", default=None)
    a = ap.parse_args()

    hoje = a.data or date.today().isoformat()
    os.makedirs(PASTA, exist_ok=True)

    if a.paragem:
        caminho = os.path.join(PASTA, "PARAGEM-%s" % hoje)
        with open(caminho, "w", encoding="utf-8") as f:
            f.write(a.paragem.strip() + "\n")
        print("PARAGEM %s escrita: %s" % (hoje, a.paragem.strip()))
        print("Hoje nao se publica mais. Amanha o plano anda a metade do ritmo.")
        return 0

    if not a.grupo:
        raise SystemExit("ERRO: falta --grupo (ou usa --paragem)")

    registo = carregar(REGISTO, {"publicacoes": []})
    estado = carregar(ESTADO, {})

    if a.contactos is not None:
        contactos = registo.setdefault("contactos", {})
        chave = "%s|%s" % (hoje, a.grupo)
        contactos[chave] = contactos.get(chave, 0) + a.contactos
        gravar(REGISTO, registo)
        print("CONTACTOS %s %s -> %d" % (hoje, a.grupo, contactos[chave]))
        return 0

    achou = None
    for p in registo.get("publicacoes", []):
        if p["data"] == hoje and p["grupo"] == a.grupo and p["estado"] == "planeado":
            achou = p
            break
    if achou is None:
        # publicou-se algo fora do plano: regista-se na mesma, com nota
        achou = {"data": hoje, "hora": None, "grupo": a.grupo, "grupo_nome": a.grupo,
                 "publico": None, "categoria": None, "foto": None, "texto": None,
                 "origem": "qr-grupo-" + a.grupo, "fora_do_plano": True}
        registo.setdefault("publicacoes", []).append(achou)
        print("AVISO: nao havia plano para %s hoje; registei na mesma." % a.grupo)

    # ---------------------------------------------------------- chumbo automatico
    # Ordem do Danilo, 2026-09-06: "uma peca sem QR, ou com a origem errada para
    # o destino a que se destina, nao pode sair". A cicatriz: nesse dia as seis
    # pecas planeadas levavam qr-carrossel e duas nem QR tinham, enquanto o
    # registo lhes escrevia uma origem qr-grupo-<slug> que nao existia na arte.
    # O relatorio prometia uma medicao que a arte nunca podia dar.
    #
    # As pecas do lado NEGOCIO nao levam QR de proposito (uma accao so: mandar
    # mensagem a pagina), por isso o portao nao lhes exige marcacao -- exige, sim,
    # que o registo NAO lhes invente uma origem que nunca vai existir.
    if a.estado in ("feito", "pendente"):
        publico = (achou.get("publico") or "cliente")
        foto = achou.get("foto") or ""
        caminho_foto = foto if os.path.isabs(foto) else os.path.join(RAIZ, foto)
        if publico == "cliente":
            r = subprocess.run(
                [os.path.join(RAIZ, "venv", "bin", "python"),
                 os.path.join(RAIZ, "portao_qr.py"),
                 "--peca", caminho_foto, "--para-grupo", a.grupo],
                cwd=RAIZ, capture_output=True, text=True)
            if r.returncode != 0:
                print("CHUMBO: nao registo esta publicacao.")
                print((r.stdout or r.stderr).strip())
                print("A peca %s nao leva a marcacao do grupo %s. Gera a peca "
                      "certa com:  grupos_peca.py --grupo %s --categoria %s"
                      % (foto, a.grupo, a.grupo, achou.get("categoria") or "<cat>"))
                return 3
        elif achou.get("origem"):
            print("CHUMBO: o grupo %s e do lado negocio e a peca nao leva QR de "
                  "proposito, mas o registo tem origem=%r -- uma marcacao que "
                  "nunca vai existir. Tira a origem do plano ou decide dar link "
                  "aos textos de negocio." % (a.grupo, achou.get("origem")))
            return 3

    achou["estado"] = a.estado
    achou["url"] = a.url
    gravar(REGISTO, registo)

    if a.estado in ("feito", "pendente"):
        for g in estado.get("grupos", []):
            if g.get("id") == a.grupo or g.get("slug") == a.grupo:
                g["last_published"] = hoje
                g["last_published_status"] = ("no_ar" if a.estado == "feito"
                                              else "pendente_aprovacao_admin")
                if a.url:
                    g["last_published_url"] = a.url
                break
        gravar(ESTADO, estado)

    print("REGISTADO %s %s estado=%s url=%s" % (hoje, a.grupo, a.estado, a.url or "-"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
