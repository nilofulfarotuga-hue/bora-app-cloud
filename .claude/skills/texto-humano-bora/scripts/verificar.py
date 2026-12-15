#!/usr/bin/env python3
"""Aponta vicios de texto de IA num texto do Bora. Nao reescreve: quem escreve decide.
  python verificar.py "texto"  |  python verificar.py --ficheiro post.txt   (rc 1 = ha vicios; 0 = limpo)"""
import re
import sys

sys.stdout.reconfigure(encoding="utf-8", errors="replace")

REGRAS = [
    ("impacto 'nao e' so X, e' Y'", r"n[ãa]o [ée] (s[óo]|apenas|mais)\b[^.!?]{1,80}[,:—-]\s*[ée]\b|mais do que (um|uma) "),
    ("frase de efeito", r"\b(inteir[oa]|tudo|o mundo) n(uma|um)( s[óo])? app\b|→"),
    ("travessao a ligar frases", r"\s[—–]\s"),
    ("palavra de IA", r"\b(descobr[ae]|experi[êe]ncia|solu[çc][ãa]o|plataforma|revolucion\w+|eleva\w*|mergulh\w+|"
                      r"na ponta dos dedos|sem complica[çc][õo]es|imperd[íi]vel|n[ãa]o percas|transform\w+ a forma)\b"),
    ("abertura vazia de robo", r"(que bom que|excelente pergunta|espero ter ajudado|estou aqui para ajudar)"),
    ("tres coisas seguidas", r"\b\w{4,}, \w{4,}(, | e )\w{4,}[.!]"),
    ("PT-BR", r"\b(celular|tela|geladeira|café da manhã|ônibus|sanduíche|você está \w+ndo|\w+ndo você|a gente te)\b"),
    ("condicao de parceiro", r"\b(comiss[ãa]o|comiss[õo]es|meses gr[áa]tis|\d{1,2}\s?% )"),
]
EMOJI = re.compile("[\U0001F300-\U0001FAFF☀-➿]")


def verificar(t):
    achados = []
    for nome, rx in REGRAS:
        m = re.search(rx, t, re.I)
        if m:
            achados.append("%s: \"%s\"" % (nome, m.group(0).strip()))
    n = len(EMOJI.findall(t))
    if n > 1:
        achados.append("%d emojis (no maximo 1)" % n)
    if t.count("!") > 2:
        achados.append("%d pontos de exclamacao" % t.count("!"))
    perg = len(re.findall(r"\?", t))
    if perg > 1:
        achados.append("%d perguntas (uma chega)" % perg)
    if len(t.split()) > 70:
        achados.append("%d palavras: cortar (os bons tem 20 a 45)" % len(t.split()))
    return achados


def main():
    a = sys.argv[1:]
    if not a:
        sys.exit(__doc__)
    t = open(a[1], encoding="utf-8").read() if a[0] == "--ficheiro" else " ".join(a)
    r = verificar(t)
    print("\n".join("- " + x for x in r) if r else "limpo")
    sys.exit(1 if r else 0)


if __name__ == "__main__":
    main()
