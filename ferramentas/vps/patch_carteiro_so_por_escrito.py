#!/usr/bin/env python3
"""Remendo do carteiro do caça-clientes: SÓ POR ESCRITO (missão erros-visitante-2026-12-15, ponto 6).

Porque existe: a 15/12/2026 o carteiro mandou 5 emails a hotéis de Lisboa com "Em vez de pedir uma
reunião, preparámos…" e "Faz sentido conversarmos uns minutos esta semana?". Regras do Danilo:
  - nunca apontar falhas legais nem falar de coimas;
  - nunca pedir reunião nem telefonema (o contacto é só por escrito);
  - assinar sempre Bora e nunca o nome do Danilo;
  - mostrar trabalho feito em vez de pedir;
  - começar pela Guarda (isto é na base de dados: carteiro_fila põe a Guarda primeiro).

O que muda em /opt/data/rotinas/carteiro_caca.py:
  1. guarda em enviar_email(): texto com reunião/chamada/telefone/lei/coima/Danilo NUNCA sai (rebenta antes do Gmail);
  2. validar() reprova esses textos (o redator não os grava);
  3. moldes novos: o email mostra a página já feita e fecha com "basta responder a este email";
     seguimento 1 sem "conversar"; parceiro sem "passamos aí"; secretário sem "conversarmos";
     a frase do livro de reclamações ("que a lei exige") sai dos ganchos;
  4. carteiro_fila com p_versao = 2 — o servidor (migração 20261215…_erros_visitante_abrir_ao_visitante)
     não dá nada a enviar ao carteiro antigo.
No fim faz o ENSAIO sozinho (nada é enviado: o Gmail fica trocado por um que só conta); se o ensaio
falhar, repõe a cópia e sai com erro.

Uso na VPS:   python3 patch_carteiro_so_por_escrito.py
Só ensaio:    python3 patch_carteiro_so_por_escrito.py --ensaio --ficheiro /caminho/carteiro_caca.py
Cópia antes:  carteiro_caca.py.bak-so-escrito-2026-12-15
"""
import importlib.util
import io
import os
import re
import shutil
import sys
import tempfile
import types

MARCA = "# 15/12/2026 SO POR ESCRITO"

# A mesma lista da base de dados (public._caca_texto_proibido). Mudar nos dois sítios.
PROIBIDO_RE = (r"reuni[aã]o|reunir|\bconvers(a|ar|armos|amos)\b|telefon|\bchamada|\bligar\b|\bligamos\b|"
               r"\bliguem\b|liga[- ]vos|ligar[- ]vos|passamos a[ií]|passar a[ií]|visit[aá]-?los|\bencontro\b|"
               r"\blei\b|\bleis\b|\blegal|ilegal|coima|\bmultas?\b|livro de reclama|obrigat[oó]rio por|\bdanilo\b")

BLOCO_GUARDA = '''
%s — regras do Danilo: nunca reunião nem telefonema, nunca leis nem coimas, nunca o nome dele.
PROIBIDO_RE = re.compile(%r, re.I)


def texto_proibido(texto):
    return bool(PROIBIDO_RE.search(texto or ""))


def _guarda_so_por_escrito(assunto, texto):
    if texto_proibido((assunto or "") + " " + (texto or "")):
        raise RuntimeError("texto pede reunião/telefonema ou fala de lei/coima/Danilo — nao envio")
''' % (MARCA, PROIBIDO_RE)

MOLDE_SITE_NOVO = '''        texto = ("Bom dia,<P>Somos a Bora, da Guarda: fazemos sites e tratamos da presença online de negócios da região.<P>"
                 "Ao ver %s na internet reparámos numa coisa: %s.<P>"
                 "Por isso preparámos já uma página só para vocês, com o que faríamos:<L>%s<P>"
                 "Se gostarem, basta responder a este email e tratamos de tudo por escrito.") % (curto, observacao(p), link)'''

TROCAS_MOLDES = [
    # (velho, novo) — o velho é o texto do molde que mandou os emails de 15/12.
    ('''                 "Em vez de pedir uma reunião, preparámos primeiro uma página só para vocês, com o que vimos e o que faríamos:<L>%s<P>"
                 "Faz sentido conversarmos uns minutos esta semana?") % (curto, observacao(p), link)''',
     None),  # tratado à parte (precisa das duas linhas anteriores)
    ('"Querem ser parceiros? Passamos aí e explicamos em dez minutos."',
     '"Se quiserem entrar, basta responder a este email e enviamos tudo por escrito."'),
    ('"Faz sentido conversarmos uns minutos?"',
     '"Se quiserem ativá-lo, basta responder a este email."'),
    ('Uma palavra vossa chega para sabermos se faz sentido conversar.',
     'Se quiserem avançar, basta responder a este email e tratamos de tudo por escrito.'),
    ('Escrevemos há uns dias sobre o que preparámos para vocês. Sabemos que o dia a dia de um negócio não deixa muito '
     'tempo, por isso fica só a pergunta: conseguiram espreitar?',
     'Escrevemos há uns dias com a página que preparámos para vocês; continua no mesmo link.'),
    ('    ("livro de reclamacoes", "falta no vosso site a ligação ao livro de reclamações eletrónico, que a lei exige"),\n',
     ''),
    ('e uma pergunta de fecho.',
     'e fecha a dizer que basta responder a este email. Nunca peças reunião, chamada, telefonema nem visita: '
     'o contacto é só por escrito. Nunca fales de leis, obrigações legais nem coimas.'),
]


def remendar(s):
    avisos = []
    if MARCA in s:
        return s, ["ja remendado"]
    # 1. bloco da guarda depois do PROIBIDO = (...) (linha única no ficheiro de 03/10).
    m = re.search(r"^PROIBIDO = \(.*\)\n", s, re.M)
    if not m:
        raise SystemExit("nao achei PROIBIDO = (...) — remendo à mão")
    s = s[:m.end()] + BLOCO_GUARDA + s[m.end():]
    # 2. guarda na primeira linha de enviar_email (qualquer assinatura).
    m = re.search(r"^def enviar_email\(.*\):\n", s, re.M)
    if not m:
        raise SystemExit("nao achei def enviar_email — remendo à mão")
    s = s[:m.end()] + "    _guarda_so_por_escrito(assunto, texto)\n" + s[m.end():]
    # 3. validar() reprova.
    m = re.search(r"^def validar\(assunto, texto, link\):\n    erros = \[\]\n", s, re.M)
    if not m:
        raise SystemExit("nao achei def validar — remendo à mão")
    s = (s[:m.end()] + '    if texto_proibido(assunto + " " + texto):\n'
         '        erros.append("pede reunião/telefonema ou fala de lei/coima/Danilo")\n' + s[m.end():])
    # 4. versão 2 na fila.
    velho = 'rpc("carteiro_fila", {"p_forcar": forcar})'
    if s.count(velho) != 1:
        raise SystemExit("nao achei a chamada a carteiro_fila — remendo à mão")
    s = s.replace(velho, 'rpc("carteiro_fila", {"p_forcar": forcar, "p_versao": 2})')
    # 5. moldes.
    m = re.search(r'        texto = \("Bom dia,<P>Somos a Bora, da Guarda: fazemos sites.*?\) % \(curto, observacao\(p\), link\)',
                  s, re.S)
    if m:
        s = s[:m.start()] + MOLDE_SITE_NOVO + s[m.end():]
    else:
        avisos.append("molde do site não encontrado (o ensaio diz se o que está lá passa)")
    for velho, novo in TROCAS_MOLDES[1:]:
        if velho in s:
            s = s.replace(velho, novo)
        else:
            avisos.append("não encontrei: %s" % velho[:60].strip())
    return s, avisos


AMOSTRAS = [
    {"id": 1, "nome": "Hotel Vanguarda", "concelho": "Guarda", "categoria": "alojamento", "cliente_tipo": "site",
     "gancho": "nao tem ligacao segura; livro de reclamacoes", "link": "https://boraguarda.com/demo/a/"},
    {"id": 2, "nome": "Feel Lisbon B&B", "concelho": "Lisboa", "categoria": "alojamento", "cliente_tipo": "site",
     "gancho": "", "link": "https://boraguarda.com/demo/b/"},
    {"id": 3, "nome": "Pastelaria da Sé", "concelho": "Guarda", "categoria": "restaurante",
     "cliente_tipo": "parceiro-bora", "gancho": "", "link": "https://boraguarda.com/demo/c/"},
    {"id": 4, "nome": "Barbearia Central", "concelho": "Guarda", "categoria": "barbearia",
     "cliente_tipo": "secretario-virtual", "gancho": "Os pedidos por WhatsApp têm resposta fora de horas?",
     "codigo": "AB12", "numero_teste": "+351 900 000 000", "link": "https://boraguarda.com/secretario"},
]


def ensaio(caminho):
    """Carrega o carteiro remendado SEM rede e sem Gmail e prova as regras. Nada é enviado."""
    pasta = tempfile.mkdtemp(prefix="ensaio-carteiro-")
    comum = types.ModuleType("comum")
    comum.E, comum.SUPA_URL = {}, "http://ensaio.invalido"
    comum.dizer = lambda *a, **k: None
    comum.registar_erro = lambda *a, **k: None
    sys.modules["comum"] = comum
    alvo = os.path.join(pasta, "carteiro_ensaio.py")
    shutil.copy2(caminho, alvo)
    spec = importlib.util.spec_from_file_location("carteiro_ensaio", alvo)
    c = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(c)
    enviados = []

    def gmail_falso(metodo, caminho_api, corpo=None):
        enviados.append(caminho_api)
        raise AssertionError("ENSAIO: o Gmail nunca pode ser chamado")

    def rede_falsa(*a, **k):
        raise AssertionError("ENSAIO: sem rede")

    c.gmail = gmail_falso
    c.token = rede_falsa
    c.urllib.request.urlopen = rede_falsa
    c.site_abre = lambda url: True
    erros = []
    print("=== ENSAIO do carteiro (nada é enviado) ===")
    for p in AMOSTRAS:
        assunto, texto = c.escrever(p)
        problemas = c.validar(assunto, texto, p.get("link") or "")
        print("\n--- %s (%s) ---\nAssunto: %s\n%s\n%s" % (p["nome"], p["cliente_tipo"], assunto, texto, c.RODAPE))
        if problemas:
            erros.append("%s: %s" % (p["nome"], "; ".join(problemas)))
        if c.texto_proibido(assunto + " " + texto):
            erros.append("%s: texto proibido" % p["nome"])
        if "danilo" in (texto + c.RODAPE).lower():
            erros.append("%s: fala do Danilo" % p["nome"])
        if "Bora" not in c.RODAPE:
            erros.append("rodapé sem Bora")
    for n, t in sorted(c.SEGUIMENTO.items()):
        print("\n--- seguimento %d ---\n%s" % (n, t))
        if c.texto_proibido(t):
            erros.append("seguimento %d: texto proibido" % n)
    # A guarda: um texto a pedir reunião rebenta ANTES do Gmail.
    for mau in ("Faz sentido conversarmos uns minutos esta semana?",
                "Em vez de pedir uma reunião, preparámos isto.",
                "Falta o livro de reclamações, que a lei exige, e arriscam uma coima.",
                "Ligamos-vos amanhã. Danilo"):
        try:
            c.enviar_email("ensaio@exemplo.invalido", "Ensaio", mau)
            erros.append("a guarda deixou passar: %s" % mau)
        except RuntimeError:
            pass
        except AssertionError as ex:
            erros.append("chegou ao Gmail/rede: %s (%s)" % (mau, ex))
    print("\nGmail chamado: %d vezes" % len(enviados))
    if enviados:
        erros.append("o Gmail foi chamado")
    shutil.rmtree(pasta, ignore_errors=True)
    if erros:
        print("ENSAIO FALHOU:\n  " + "\n  ".join(erros))
        return False
    print("ENSAIO OK — 0 emails enviados; %d moldes e %d seguimentos dentro das regras; "
          "4 textos proibidos travados antes do Gmail." % (len(AMOSTRAS), len(c.SEGUIMENTO)))
    return True


def main():
    args = sys.argv[1:]
    caminho = "/opt/data/rotinas/carteiro_caca.py"
    if "--ficheiro" in args:
        caminho = args[args.index("--ficheiro") + 1]
    s = io.open(caminho, encoding="utf-8").read()
    novo, avisos = remendar(s)
    for a in avisos:
        print("aviso:", a)
    if "--ensaio" in args:
        tmp = tempfile.NamedTemporaryFile("w", suffix=".py", delete=False, encoding="utf-8")
        tmp.write(novo)
        tmp.close()
        ok = ensaio(tmp.name)
        os.unlink(tmp.name)
        raise SystemExit(0 if ok else 1)
    if novo == s:
        print("nada a fazer")
        return
    copia = caminho + ".bak-so-escrito-2026-12-15"
    shutil.copy2(caminho, copia)
    io.open(caminho, "w", encoding="utf-8").write(novo)
    if not ensaio(caminho):
        shutil.copy2(copia, caminho)
        raise SystemExit("ensaio falhou — ficou a cópia de antes (%s)" % copia)
    print("remendado; cópia em", copia)


if __name__ == "__main__":
    main()
