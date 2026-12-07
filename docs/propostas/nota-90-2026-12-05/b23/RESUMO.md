# B23 · Assistente do parceiro (nota-90, 06/12/2026)

## O que faz
Na app do parceiro (PT-PT) aparece o cartão "Pergunta ao assistente", no separador do fecho semanal, logo
por baixo do cartão do fecho. Abre o ecrã "Assistente da loja" com 5 perguntas rápidas ("Como correu a
semana?", "Que prato devo pôr em promoção?", "Qual foi o prato mais vendido?", "A que horas vendo mais?",
"Quanto vou receber esta semana?") e um campo para escrever uma pergunta livre.

A resposta é escrita pelo Claude Haiku com os números da PRÓPRIA loja e, por baixo, ficam sempre "Os números
da tua loja" (linhas fixas, calculadas na app a partir dos factos do servidor). Se a IA não responder (sem
crédito, porteiro, conta de teste), o parceiro vê só os números com um aviso: nunca fica em branco e nunca
se usa um motor grátis.

Só leitura: nada mexe em pedidos, produtos, preços ou dinheiro.

## Ligação ao relatório semanal
Os números vêm de `partner_weekly_report_data` (a função do relatório semanal de segunda, já em produção):
semana passada (`NULL`) e semana em curso (`now()`). A função nova `partner_assistente_contexto` junta os
dois, calcula a variação face à semana antes, o prato mais vendido, a hora mais forte e o prato para
promoção (o mais visto, fora o que já está em destaque, com pelo menos 5 vistas e menos de 20 % de
conversão), e escreve o texto que vai ao modelo.

## Peças
- PROPOSTA SQL (NÃO aplicada): `supabase/migrations/PROPOSTA_20261206_nota90_b23_assistente_parceiro.sql`
  - `platform_settings.feature_assistente_parceiro_ia` = false (interruptor) e
    `assistente_parceiro_racao_diaria` = 20 (perguntas por loja por dia, hora de Lisboa).
  - Tabela `partner_assistente_perguntas` (RLS ligada: o dono lê as suas, o admin lê tudo, só o servidor escreve).
    Dono = `restaurants.user_` OU `restaurants.user_id` (o padrão da casa), na RLS e em `partner_assistente_pode`.
  - `partner_assistente_contexto`, `partner_assistente_pode`, `partner_assistente_reservar` (só servidor/admin;
    a reserva verifica e grava a pergunta na mesma transação, com tranca por loja, para pedidos em paralelo
    não passarem a ração), `admin_assistente_parceiro_resumo`,
    `admin_assistente_parceiro_configurar` (auditado em `admin_audit_log`). Todas fechadas a `anon`.
- Edge Function nova: `supabase/functions/partner-assistente/` (verify_jwt = true). Usa `_shared/claude.ts`
  (o mesmo caminho do client-assistant e do resumo-avaliacoes): porteiro `ia_claude_pode`, cada chamada em
  `ia_gastos` (robô `edge-assistente-parceiro`, modelo forçado `claude-haiku-5-5`, prioridade 1).
- App: `lib/models/assistente_parceiro_model.dart`, `lib/services/assistente_parceiro_service.dart`,
  `lib/screens/partner/assistente_parceiro_screen.dart` (ecrã + cartão), ligado em `partner_dashboard_screen.dart`.
- Interruptor na app: `InterruptoresApp.assistenteParceiroIa` (recurso `false`), na lista `kInterruptoresApp`
  do painel e no teste de paridade `test/adendo4_habituais_avaliacao_funil_mapa_test.dart`.
- Traduções: `tool/l10n/traducoes/pt-en-53-nota-90-b23.json` (+ `lib/l10n/strings_en.dart` regenerado).

## Onde está no painel admin
Painel admin → secção Parceiros → **"Assistente do parceiro (IA)"** (`admin_menu_registry.dart`, id
`parceiros_assistente_ia`; ecrã `lib/screens/admin/admin_assistente_parceiro_screen.dart`, PT-BR):
ver (perguntas, sem resposta, custo em USD, por loja, últimas perguntas e respostas; período hoje/7/30 dias),
ligar/desligar, configurar a ração diária, exportar CSV (planilha) para a área de transferência.
O interruptor também aparece em Configurações da plataforma (lista `kInterruptoresApp`).

## Prova
- SQL local (Postgres do contentor): `bash docs/propostas/nota-90-2026-12-05/b23/correr_prova.sh` →
  `saida_prova.txt`: PROPOSTA aplicada 2 vezes (idempotente) e 51 afirmações a passar, entre elas as
  **5 perguntas de teste com números certos** no texto que vai ao modelo (duplo de
  `partner_weekly_report_data` com números conhecidos: 12 pedidos, +50 %, 340,50 €, Temaki salmão 40 vistas /
  2 pedidos / 5 %, Gyoza 9, 20h com 5 pedidos, acerto 120,25 € o Bora paga, semana em curso 4 / 98,00 €),
  permissões (anon fora, dono não chama o contexto direto), interruptor desligado à nascença, ração por loja,
  RLS por dono (também só por `user_id`), reserva atómica da ração e o painel admin. O duplo de
  `partner_weekly_report_data` tem a mesma guarda de sessão da função real.
- Limite conhecido: `partner_weekly_report_data` só devolve os 15 pratos com mais pedidos (LIMIT 15). O prato
  para promoção é escolhido entre esses 15 e o texto para o modelo diz isso.
- Flutter: `test/nota90_b23_assistente_parceiro_test.dart` (as mesmas 5 perguntas sobre os mesmos factos,
  modelo, serviço, ecrã, cartão com interruptor, CSV do admin).

## O que falta (para quem publica)
1. Aplicar a PROPOSTA em produção (cria a tabela e as funções; o interruptor nasce DESLIGADO).
2. Fazer deploy da Edge Function `partner-assistente`.
3. Ligar no painel admin quando o Danilo quiser (com o Jyosmi, a pergunta em inglês responde em inglês).
4. A Edge Function não tem teste Deno (o contentor não tem `deno`); a lógica de números está no SQL (provada)
   e na app (testada).
