# nota-90 · fase 3 (B16–B23) · PROPOSTAs sem DROP — partes e impressões digitais

06/12/2026 · ramo `ai/2026-12-06-nota-90-fase3` · **nada aplicado em produção**, interruptores
nascem `false`.

Regra da Claude.ai (06/12, 21:15): nenhuma PROPOSTA por aplicar pode fazer o Supabase pedir
confirmação humana. Por isso estes ficheiros não têm DROP (de nada), nem ALTER FUNCTION, nem
`cron.unschedule`, nem REVOKE sobre objetos que já existem em produção; não mudam a assinatura de
funções que já existem; políticas e gatilhos nascem dentro de `do $$ ... if not exists ... $$`.
O teste `test/nota90_propostas_sem_drop_test.dart` guarda isto (B16–B23 e partes do B14/B15).

REVOKE conferidos contra produção (MCP Supabase, só SELECT em `pg_proc`/`pg_class`, 06/12/2026):
nenhuma das funções, tabelas e sequências que estes ficheiros fecham existe hoje em produção. As
únicas funções de produção tocadas são as do acerto no B18 (`compute_partner_weekly_settlement`,
`close_partner_week_settlements`), com a MESMA assinatura e o mesmo tipo de retorno
(`jsonb` / `integer`), e o remendo do B22 ao `compute_partner_weekly_settlement` (mesma função,
CREATE OR REPLACE gerado por `pg_get_functiondef`). Sem REVOKE sobre elas.

## Ordem de aplicação

| # | Bloco | Ficheiro (`supabase/migrations/`) | md5sum | O que faz | Dinheiro? |
|---|-------|-----------------------------------|--------|-----------|-----------|
| 1 | B16 | `PROPOSTA_20261206_nota90_b16_saude_loja.sql` | `70650d9e60c0a88e2366bf6052f2d9bc` | Saúde da loja e relatórios: 3 funções só de leitura (parceiro e painel). | Não (só lê) |
| 2 | B17 | `PROPOSTA_20261206_nota90_b17_menu_ia.sql` | `67076d89e87cf62eded33a8479c7c8f1` | IA de menu: tabelas de sugestões/pedidos, funções de pedir, aprovar e rejeitar descrições. Política RLS só se não existir. | Não |
| 3 | B19 | `PROPOSTA_20261206_nota90_b19_talao_cozinha.sql` | `531f33735a3687bf9195cfa8d3f37ab6` | Talão de cozinha: registo das impressões e resumo do painel. Política RLS só se não existir. | Não |
| 4 | B20 | `PROPOSTA_20261206_nota90_b20_equipa_lojas.sql` | `6f38a052de14d243933f0e580188319b` | Equipa e várias lojas: `restaurant_members`, convites e permissões; 2 políticas novas em `products` para a equipa com permissão de menu (só se não existirem). | Não (só mostra vendas a quem tem permissão) |
| 5 | B21 | `PROPOSTA_20261206_nota90_b21_horarios_especiais.sql` | `52709f2ab59c9a27040da014931379c7` | Horários especiais e feriados em `business_hours.special_dates` + lista do painel. | Não |
| 6 | B22 | `PROPOSTA_20261206_nota90_b22_depois_da_entrega.sql` | `8c85ed53164c7bfad2e700b2dc9b5e62` | Agradecer ao cliente + cupões pagos pela loja. Tabela nova `cupoes_loja_razao` (razão próprio do cupão), gatilho em `orders` só se não existir, remendo aditivo por âncoras no acerto semanal. `ledger_entries` e a sua restrição de tipos **não** são tocados. | **SIM** ⚠️ |
| 7 | B23 | `PROPOSTA_20261206_nota90_b23_assistente_parceiro.sql` | `d8657aa80e7904c64f8399cedeecf695` | Assistente do parceiro: registo de perguntas, contexto só de leitura, limites e resumo do painel. Políticas só se não existirem. | Não (só lê) |
| 8a | B18 | `PROPOSTA_20261206_nota90_b18_destaque_bora.sql` | `756701d38acd92c9c012d681ecce8b28` | Destaque Bora: pedidos de destaque, aprovação do admin, tranches "a cobrar", métricas. Não cobra nada. | **SIM** ⚠️ (o parceiro passa a dever) |
| 8b | B18 | `PROPOSTA_20261206_nota90_b18_destaque_acerto.sql` | `61de7500753f17edc546ff70ecd5d65e` | Linha "Destaque Bora" no acerto semanal: remendo aditivo por âncoras ao `compute_partner_weekly_settlement` (convive com o do B22) + `close_partner_week_settlements` com a mesma assinatura. Desligado = igual a hoje. | **SIM** ⚠️ |

⚠️ B22 e B18 MEXEM EM PAGAMENTO/DINHEIRO. Está tudo pronto — só se aplicam com o "autorizo" do
Danilo, com data.

## O que mudou nesta ronda (sem DROP)

- **B17, B19, B20, B22, B23:** `drop policy if exists X; create policy X ...` passou a
  `do $pol$ begin if not exists (select 1 from pg_policies ...) then create policy X ...; end if; end $pol$;`.
- **B22:** saiu o `alter table public.ledger_entries drop constraint ... / add constraint` (tipo
  novo `cupao_loja`). O cupão gasto num pedido entregue vai para a tabela nova
  `cupoes_loja_razao` (`order_id` chave primária, valor negativo, RLS ligada, fechada a
  public/anon/authenticated) e o remendo do acerto soma dali. O `drop trigger if exists` passou a
  `if not exists (select 1 from pg_trigger ...)`. Prova, reverter e RESUMO atualizados.
- **B18 (acerto):** a cópia inteira do `compute_partner_weekly_settlement` passou a remendo por
  âncoras. Antes, aplicado depois do B22 (ordem acima), apagava a linha dos cupões do acerto sem
  aviso. Os dois remendos não partilham âncoras: aplicam-se e revertem-se cada um sozinho
  (`correr_prova_b22_b18_juntos.sh`). O `reverter_acerto.sql` desfaz só o remendo do B18.
- **B16, B21:** já estavam sem DROP; não mudaram.
- Os REVERTER (`docs/propostas/.../reverter_*.sql`) continuam a ter DROP: não se aplicam.

## Provas (Postgres 16 local, base descartável, PROPOSTA aplicada 2 vezes)

`bash docs/propostas/nota-90-2026-12-05/<bloco>/correr_prova.sh` para b16…b23, mais
`b18/correr_prova_acerto.sh` e `fase3-sem-drop/correr_prova_b22_b18_juntos.sh`. Tudo exit 0.
As linhas OK são as mesmas de antes da mudança (só mudam ids aleatórios e horas; o B18 ganha a
linha "OK remendo do B18: 7 ancoras"). Desapareceram só avisos
`policy/trigger ... does not exist, skipping`; o B22 ganha `relation "cupoes_loja_razao" already
exists, skipping` na 2.ª aplicação. Saídas em `<bloco>/saida_prova.txt`.
