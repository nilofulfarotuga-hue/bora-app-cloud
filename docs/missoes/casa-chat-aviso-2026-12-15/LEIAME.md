# casa-chat-aviso (15/12/2026)

Problema: `casa_mensagens` não tinha trigger; só a RPC `casa_enviar_mensagem` avisava (provado com a
mensagem admin 930bb1a4 ao pedido 7d87d9fc, que não avisou a cliente). O chat também só abria com
contacto aberto (aceite e pago), nunca no estado `orcamentos`.

O que mudou
- Migração `supabase/migrations/20261215213000_casa_chat_aviso.sql` (POR APLICAR — Claude.ai, fora das horas dos pedidos):
  trigger `casa_mensagens_aviso` (push via `_casa_notificar` → `notify-handyman`, título "Nova mensagem sobre o seu pedido",
  bookingId = pedido), chat aberto em `orcamentos`, convidado a orçar conta como profissional, `casa_mensagens_por_ler()` e
  `casa_marcar_mensagens_lidas()`. Não mexe em preços, comissões, pagamentos nem RLS.
- App cliente: cartão "Mensagens" no estado orçamentos, badge de por ler, "Equipa Bora" para mensagens admin.
- App profissional: botão Mensagens no convite a orçar e no trabalho, badge de por ler.
- Toque no aviso `casa_*` com id de pedido abre o pedido do lado de quem tocou (antes: sempre a casa do profissional).
- Painel admin (PT-BR): na ficha do pedido, escrever como Equipe Bora (RPC `casa_enviar_mensagem`).

Provas
- `prova_pglite.mjs` / `prova_pglite_saida.txt`: Postgres em memória (PGlite) com a migração real, 15/15.
- `test/casa_chat_aviso_test.dart` (8/8) e `test/casa_cliente_ecras_test.dart` atualizado (chat já aberto em orçamentos).
- Falta (depende da migração aplicada em produção): ver o push a chegar a um aparelho de teste; publicar nas 3.
