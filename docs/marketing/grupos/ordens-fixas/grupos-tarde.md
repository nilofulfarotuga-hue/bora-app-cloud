[MODELO: OPUS]

ORDEM FIXA — GRUPOS DA TARDE (dispara às 14:30, Agendador de Tarefas do Windows)

Lê primeiro `C:\BoraLocal\projetosflutter\bora_app\orquestracao\ordens-fixas\_COMUM.md`.
Tudo o que lá está manda sobre esta ordem (sobretudo "ROTAÇÃO MEDIDA E TECTO DE 10", 04/12).
Decide sozinho, não perguntes nada a ninguém.

O QUE TENS DE FAZER:

1. CONTA PRIMEIRO.
   SELECT da regra 1 do `_COMUM.md` (ok + pendente, hoje). O tecto do dia é 10. Se já houver 10,
   **cancela** com uma linha no `e2e_log` a dizer "tecto de 10 atingido, cancelado" e acaba aqui.

2. ATÉ TRÊS PUBLICAÇÕES EM GRUPOS (ou menos, se o tecto não der).
   Perfil do Facebook na página "Bora App Guarda". Para cada uma:
   `grupos_rotacao.py proximo --feitas-hoje N --ultima HH:MM` → publica no grupo e com a peça que ele der →
   confirma se está NO AR (visível) → `grupos_rotacao.py resultado` → linha no `e2e_log`.
   Se o JSON disser `esperar_minutos`, espera-os. Texto diferente dos da manhã.

3. FECHO.
   Volta a pôr o perfil "Danilo Silva". Uma linha no `e2e_log` por publicação e um resumo em
   `/opt/data/social/log.md` com o prefixo `grupos-tarde:` (NO AR e PENDENTES por nome). Se não publicaste,
   escreve o motivo.
