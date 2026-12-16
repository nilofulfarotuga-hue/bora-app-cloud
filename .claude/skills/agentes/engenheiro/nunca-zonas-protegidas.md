# Zonas protegidas (nunca sem ordem explícita do Danilo)

`dispatch_engine`, `pricing_service.dart`, `finalizePurchase`, `bora_tokens`, webhook Stripe (`stripe-webhook`),
RLS de `orders` / `wallets` / `ledger` (AGENTS.md regra 3).

Produção: nada de UPDATE/INSERT/DELETE direto em orders, drivers, carteiras, ledger, tokens, payouts. Pedidos a
estafetas só por `ops_reassign_order` / `ops_release_order_driver` (regras-operacao-agentes).

Migrações: aplicada em produção fica também em `supabase/migrations`; nada de DDL nas janelas 11:30-14:30 e
18:30-22:30 (erros-aprendidos 13/12). Migração ou Edge Function nova: escrever no ramo, linha no e2e_log
`precisa-claude-ai`; a Claude.ai aplica e prova (erros-aprendidos 14/12).

Um bug numa zona protegida: descreve-se e propõe-se; não se toca.
