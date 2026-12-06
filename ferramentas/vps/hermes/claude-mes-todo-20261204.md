# Hermes no Claude o mês todo (missão claude-mes-todo-2026-12-04)

Regra do Danilo (04/12/2026 07:21): tudo pelo Claude, nada grátis; Haiku no automático; o crédito chega ao mês
todo. Substitui a de 29/11 ("interno só nos grátis"). NÃO aplicar `motor-bora/aplicar_economia_20261129.sh` nem
`motor-bora/patch_economia_20261129.py`: fazem o contrário.

O que mudou na VPS (cada ficheiro tem cópia `.bak-04-12` ao lado):

- `/opt/motor-bora/motor_bora/porteiro.py`, `catalogo.py`, `servidor_motor.py` (cópias aqui em `../motor-bora/`):
  classes pessoas (Sonnet), conversa (`claude-so-decisao`, Sonnet), jai (Opus dentro da ração), interno (Haiku,
  sobe ao Sonnet só quando o Haiku falha 2 vezes no mesmo pedido). Ração do dia lida da RPC `ia_claude_pode`
  de 5 em 5 min; passada, o interno fica todo no Haiku. Travão por hora (interno 1 USD ou 40 chamadas Sonnet;
  conversa 3 USD) com uma linha por hora ao Telegram. Perfil novo `claude-so-ronda`. `so_clientes` e a poupança
  dos 85 % deixaram de valer. Prova offline: `../motor-bora/prova_regra_20261204.py`.
- OmniRoute (`/opt/omniroute/or_combos.py`, cópia em `../omniroute/`): combos novos `ronda` e `ronda-privado`
  (primeiro `motor/perfil:claude-so-ronda`); o mapa `perfil:raciocinio` (despachante, plano do emerson) passou do
  combo `agentes` para `ronda`. Base de dados do OmniRoute copiada para `data/storage.sqlite.bak-04-12`.
- `/opt/data/config.yaml`: `cron.model: ronda` (os crons do Hermes sem modelo próprio vão ao Haiku); a conversa
  do Telegram continua no `model.default: agentes` (Sonnet).
- `/opt/data/profiles/torre/config.yaml`: `ronda-privado`; `critico` e `vendedor`: `ronda`.
- `/opt/data/rotinas/despachante.py` (cópia em `../rotinas/`): o Emerson a fazer tarefas da fila corre com
  `hermes -m ${EMERSON_MODELO:-ronda}`.
- `/opt/data/ferramentas/comunidade-24h/comum.py` (cópia em `../comunidade-24h/`): a Comunidade 24h (crons :07/:37 e 0,2,4 :13) chamava o OmniRoute direto com o modelo `agentes`; agora `ronda`.
- `/opt/data/rotinas/emerson.py` (cópia em `../rotinas/`): `EMERSON_MODELO=agentes` só nas tarefas complexas
  pedidas pelo Danilo ou pela Claude.ai; a tarefa nascida de um aviso do Fiscal nunca cria outra (profundidade 1),
  à 2.ª falha fica "falhou" e sai uma mensagem só ao Danilo. Prova: `../rotinas/prova_b3_fiscal_sem_cascata_20261204.py`.
