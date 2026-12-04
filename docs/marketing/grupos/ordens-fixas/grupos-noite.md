[MODELO: OPUS]

ORDEM FIXA — GRUPOS DA NOITE (dispara às 18:30, Agendador de Tarefas do Windows)

Lê primeiro `C:\BoraLocal\projetosflutter\bora_app\orquestracao\ordens-fixas\_COMUM.md`.
Tudo o que lá está manda sobre esta ordem. Decide sozinho, não perguntes nada a ninguém.

O QUE TENS DE FAZER:

1. CONTA PRIMEIRO.
   SELECT da regra 1 do `_COMUM.md` (ok + pendente, hoje). Tecto do dia: 10 (desde 04/12).
   Se já lá estiverem, salta o ponto 2 e vai directo ao 3.

2. ATÉ TRÊS PUBLICAÇÕES EM GRUPOS (como na tarde: perfil na página, `grupos_rotacao.py proximo`,
   publicar, confirmar NO AR, `grupos_rotacao.py resultado`, linha no `e2e_log`, ≥20 min entre elas).
   Texto diferente do da manhã e da tarde. Volta a pôr o perfil "Danilo Silva" no fim.

3. VERIFICAR O QUE O SERVIDOR DEVIA TER PUBLICADO ÀS 18:00.
   Na VPS, confirma se saiu o reel (segunda/quarta/sexta) ou o carrossel
   (terça/quinta/sábado):
   `ls /opt/data/social/.reel-feito-$(date +%F) /opt/data/social/.carrossel-feito-$(date +%F)`
   Se a guarda do dia não existir, vê o log (`/root/social-reel.log` ou
   `/root/social-carrossel.log`) para saber porquê, e **publica-o tu pelo clique**, com a
   peça que estava prevista. Regista no `e2e_log` que foi recuperado à mão e a causa real
   da falha do cron.

4. ESTADO DO WHATSAPP DO BORA.
   Vê se há sessão do WhatsApp Web no Chrome com o número 937 501 673
   (`navigate` para `https://web.whatsapp.com/` e olha). Se houver, publica o vídeo no
   estado. Se não houver sessão, **não peças nada ao Danilo** — escreve no `e2e_log` que
   não havia sessão e segue.

5. FECHO.
   Linha no `e2e_log` por cada coisa, e resumo em `/opt/data/social/log.md` com o
   prefixo `grupos-noite:`.
