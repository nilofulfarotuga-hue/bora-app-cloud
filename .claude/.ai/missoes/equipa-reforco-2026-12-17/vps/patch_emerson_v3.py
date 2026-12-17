# -*- coding: utf-8 -*-
"""emerson.py v3 (17/12/2026 09:10). Causa real do 'feita' em vez de 'sem-acao': a linha da detecao tinha um caracter
BACKSPACE (0x08) dentro da expressao regular (veio de um "\\b" mal escapado pelo heredoc), por isso nunca batia.
(1) linha da detecao reescrita: SEM-ACAO procurado nos primeiros 400 caracteres, sem lixo;
(2) todos os pedidos aos agentes levam um prefixo fixo com a lingua (portugues de Portugal) e a regra do SEM-ACAO
    (a alma nao chegou para o one-shot do Emerson: respondeu em ingles as 08:59)."""
import io, re, sys

p = sys.argv[1] if len(sys.argv) > 1 else r"C:\BoraLocal\projetosflutter\_wt-equipa\ferramentas\vps\rotinas\emerson.py"
s = io.open(p, encoding="utf-8").read()

linha_nova = ('        # 09:10: o Emerson respondeu em ingles e com o SEM-ACAO a meio -> procura-se nos primeiros 400 caracteres\n'
              '        sem_acao = bool(ok) and bool(re.search(r"\\bSEM[- _]A[C\u00c7][A\u00c3]O\\b", (saida or "")[:400], re.I))')
padrao = re.compile(r"^[ \t]*sem_acao = bool\(ok\) and bool\(re\.(match|search)\(.*$", re.M)
m = padrao.search(s)
assert m, "linha sem_acao nao encontrada"
if "re.search(r\"\\bSEM" in s and "\x08" not in s:
    print("ja feito: regex")
else:
    s = s[:m.start()] + linha_nova + s[m.end():]
    # tira a linha de comentario antiga, se tiver ficado duplicada
    s = s.replace("        # 08:59: o Emerson respondeu em ingles e com o SEM-ACAO a meio -> procura-se nos primeiros 400 caracteres\n"
                  "        # 09:10", "        # 09:10", 1)
    print("aplicado: regex (sem backspace)")
assert "\x08" not in s, "ainda ha backspace"

a2 = '            ok, saida, rc = D.invocar(s["agente"], pedido)'
n2 = ('            # 17/12 (equipa-reforco 1c/1d): a lingua e o estado "sem-acao" vao no proprio pedido, para todos os agentes\n'
      '            ok, saida, rc = D.invocar(s["agente"], PREFIXO_PEDIDO + pedido)')
if n2 in s:
    print("ja feito: prefixo")
else:
    assert s.count(a2) == 1, "invocar"
    s = s.replace(a2, n2, 1)
    print("aplicado: prefixo no invocar")

a3 = "def tocar(id_, campos):"
n3 = ('PREFIXO_PEDIDO = ("[Regras fixas 17/12/2026: responde SEMPRE em portugues de Portugal (nunca em ingles, mesmo que a tarefa ou o erro "\n'
      '                  "venham em ingles). Se o evento for falso alarme ou ja estiver tratado, a PRIMEIRA linha da resposta e exatamente "\n'
      '                  "SEM-ACAO: seguida da prova numa frase.]\\n\\n")\n\n\ndef tocar(id_, campos):')
if "PREFIXO_PEDIDO = (" in s:
    print("ja feito: PREFIXO_PEDIDO")
else:
    assert s.count(a3) == 1, "tocar"
    s = s.replace(a3, n3, 1)
    print("aplicado: PREFIXO_PEDIDO")
io.open(p, "w", encoding="utf-8", newline="\n").write(s)
print("OK")
