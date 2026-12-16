# Fontes do placar (recolha diária: nada novo a construir)

Conferido a 15/12/2026 (missão organograma-agentes, bloco 13) com o ensaio da semana de 08 a 14/12.

| Número | Fonte | Chega? |
|---|---|---|
| erros sem ok | `e2e_log` (fluxo, passo, estado, created_at) | sim |
| despacho falhado por agente | `despacho` (para, estado, created_at, resultado) | sim |
| gasto de IA | `ia_gastos` (custo_usd, robo, modelo, auto_degrau, poupado_usd desde 15/12) | sim; a sincronização do Motor Bora esteve parada de 15/12 17:28 a 18:24 (conserto feito) |
| reclamações | `livro_reclamacoes_registo` (recebida_em), `support_tickets` (created_at), `support_escalations` (created_at) | em parte: `support_tickets` não diz se é reclamação ou dúvida (só `subject`); conta-se tudo. PROPOSTA: coluna `tipo` (reclamacao/duvida/pedido) em `support_tickets`, preenchida pelo robô do suporte ao abrir o ticket, e o mesmo para as conversas do WhatsApp da loja que o atendimento marca como queixa |
| tempo de entrega | `orders` (created_at, delivered_at, is_test_order) | sim, mas é do pedido criado à entrega (inclui a preparação da loja). PROPOSTA: segundo número da recolha à entrega (`takeaway_picked_up_at` ou `driver_assigned_at` → `delivered_at`) para separar loja de estafeta |
| causas | `erros-aprendidos`, `docs/TRANCAS.md`, `digest-*` | sim |
| novidades | `radar_videos` e os playbooks do livro | sim |

Regra: ler sempre com filtro de data e `statement_timeout`; nada de `count(*)` sobre tudo nem `list_tables` (13/12).
