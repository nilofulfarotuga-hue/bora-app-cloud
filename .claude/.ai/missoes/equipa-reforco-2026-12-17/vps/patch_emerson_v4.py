# -*- coding: utf-8 -*-
"""emerson.py v4 (17/12/2026 09:30): o despacho 2786 ficou "sem-acao" com a resposta a começar por "NÃO SEM-ACAO: …" — a
procura no texto apanhava a palavra no meio da frase. Agora só conta quando SEM-ACAO abre uma LINHA (nos primeiros 400
caracteres) e não vem precedido de NÃO/NAO/NOT."""
import io, re, sys

p = sys.argv[1] if len(sys.argv) > 1 else r"C:\BoraLocal\projetosflutter\_wt-equipa\ferramentas\vps\rotinas\emerson.py"
s = io.open(p, encoding="utf-8").read()
padrao = re.compile(r"^[ \t]*sem_acao = bool\(ok\) and bool\(re\.(match|search)\(.*$", re.M)
m = padrao.search(s)
assert m, "linha sem_acao nao encontrada"
nova = ('        sem_acao = bool(ok) and bool(re.search(r"(?m)^[^\\w\u00c0-\u00ff]{0,6}SEM[- _]A[C\u00c7][A\u00c3]O\\b", (saida or "")[:400], re.I)) \\\n'
        '            and not re.search(r"(?mi)^[^\\w\u00c0-\u00ff]{0,6}N[A\u00c3]O\\s+SEM[- _]A[C\u00c7][A\u00c3]O", (saida or "")[:400])')
if "N[A\u00c3]O\\s+SEM" in s:
    print("ja feito")
else:
    s = s[:m.start()] + nova + s[m.end():]
    s = s.replace("        # 09:10: o Emerson respondeu em ingles e com o SEM-ACAO a meio -> procura-se nos primeiros 400 caracteres\n",
                  "        # 09:30: SEM-ACAO so conta a abrir uma linha (primeiros 400 caracteres) e nunca depois de NAO (despacho 2786)\n", 1)
    io.open(p, "w", encoding="utf-8", newline="\n").write(s)
    print("aplicado")
print("OK")
