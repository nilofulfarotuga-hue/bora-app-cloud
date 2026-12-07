# B29 Porta certa — PROPOSTA sem DROP (06/12/2026)

Nada aplicado em produção (MCP Supabase só com SELECT). Interruptor `feature_porta_certa`
nasce `false`. Não mexe em dinheiro.

## Parte única, para aplicar

| # | Ficheiro | md5sum | O que faz |
|---|----------|--------|-----------|
| 1 | `supabase/migrations/PROPOSTA_20261206_nota90_b29_porta_certa.sql` | `c182fe31263b312a9ed8bbb0d054955c` | 3 definições (interruptor desligado, raio 25 m, distância máxima 150 m), tabela nova `portas_certas` (RLS), 8 ajudantes (o raio só junta moradas cujo texto não diga que são casas diferentes), `estafeta_porta_certa_ler/_guardar`, política NOVA `order_photos_select_porta_certa_estafeta` no balde `order-photos`, painel `admin_porta_certa_listar/_configurar/_editar_nota/_desativar`. |

Sem DROP, sem ALTER FUNCTION, sem REVOKE sobre objetos que já existem: os REVOKE são só
sobre a tabela e as funções NOVAS do ficheiro. A política do balde e a da tabela só se criam
se não existirem (`DO $$ ... if not exists (select 1 from pg_policies ...) ... $$`).
Idempotente (aplicada 2 vezes na base local, sem erro). O teste
`test/nota90_propostas_sem_drop_test.dart` passou a vigiar também este ficheiro.

SELECT de 06/12/2026 em produção (só leitura): nada com "porta_certa"/"portas_certas" existe;
existem `_haversine_km(float8 x4)`, `is_admin()`, `log_admin_action(text,text,text,jsonb)`,
extensão `unaccent` em `extensions`; colunas `orders.dropoff_address/dropoff_lat/dropoff_lng/
delivered_at/assigned_driver_id/status` e `drivers.user_id/name`. A Edge Function
`upload-order-photo` grava em `order-photos/<uid do estafeta>/<nome>` e não muda.

## Como aplicar (Claude.ai)

1. `apply_migration` com o conteúdo do ficheiro (nome sugerido
   `nota90_b29_porta_certa`). Conferir o md5 acima antes.
2. Copiar o ficheiro para `supabase/migrations/<timestamp de produção>_nota90_b29_porta_certa.sql`.
3. SELECT de volta:
   `select key, value from platform_settings where key like '%porta_certa%';` (3 linhas, interruptor `false`)
   `select policyname from pg_policies where policyname like '%porta_certa%';` (2)
4. `get_advisors` (security): a tabela nova nasce com RLS ligado.
5. Prova real com 2 pedidos `is_test_order` para a mesma morada: ligar no painel
   (Entregas → Porta certa), estafeta A guarda a porta "a caminho" no 1.º pedido, estafeta B
   abre o 2.º e vê o pino e a foto no cartão do pedido. Depois desligar se o Danilo ainda não
   quiser a função à vista.

## Como reverter

- Desligar já: `select public.admin_porta_certa_configurar(false);` (ou no painel).
- Tirar o esquema: `docs/propostas/nota-90-2026-12-05/b29/REVERTER_b29.sql` (à mão, não é migração).

## Provas

- `bash docs/propostas/nota-90-2026-12-05/b29/correr_prova.sh` (Postgres 16 local, base
  descartável): exit 0, 51 linhas OK, 0 FALHOU, tudo dentro de `begin … rollback` (no fim:
  0 portas e interruptor desligado), e o REVERTER não deixa nada. Saída em `saida_prova.txt`.
  Inclui o PRONTO do bloco: na 2.ª entrega para a mesma morada (escrita de outra maneira), o
  estafeta B vê o pino e a foto; o cliente, outro estafeta e o anónimo não veem.
- App: `test/nota90_b29_porta_certa_test.dart`.

## O que fica por fazer (fora deste ramo)

- Aplicar a PROPOSTA em produção (Claude.ai) e a prova com 2 pedidos de teste reais.
- Mapa da entrega (`lib/screens/driver_map_screen.dart`): o cartão `PortaCertaEstafeta`
  só está no cartão do pedido em curso do início do estafeta (`driver_home_screen.dart`). O
  ficheiro do mapa estava a ser mexido por outra sessão; o encaixe é uma linha
  `PortaCertaEstafeta(order: focusOrder)` no painel do pedido em foco, junto do aviso
  "Deixar à porta" (perto de `ProvaDeEntrega.info(focusOrder.id)`).
