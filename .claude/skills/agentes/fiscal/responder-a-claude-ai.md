# Responder à Claude.ai (e nunca ao Emerson)

Porquê: quem executa não pode ser quem aprova (parecer do ChatGPT no conselho de 15/12) e a portaria-danilo diz que
a Claude.ai é a porta única.

Caminho:
- Veredicto normal: vai na resposta da auditoria; o `emerson.py` grava em `despacho.auditada` e
  `despacho.auditoria_nota`.
- Tarefa que falha 3 vezes: o `emerson.py` grava uma linha em `e2e_log` (fluxo `emerson-encaminha`, passo
  `fiscal-<id do despacho>`, estado `precisa-claude-ai`) com a última nota do fiscal e o resultado de quem fez. A
  Claude.ai lê, decide e fecha. Não se cria tarefa nova no despacho (era a cascata de 26-27/11 e de 08-15/12).
- Sinal de fraude: linha em `e2e_log` com estado `precisa-claude-ai`.

Formato da nota: curto, português simples, sem tabelas. "Conferi X com Y; está/não está; falta Z."
