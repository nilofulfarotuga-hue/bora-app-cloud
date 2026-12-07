# Como aplicar — nota-90 B24 (app do estafeta em inglês)

Para a Claude.ai (`precisa-claude-ai`). Nada disto mexe em dinheiro nem no despacho.
Não há DROP nenhum. Não há REVOKE na parte 1.

## Parte 1 — `PROPOSTA_20261206_nota90_b24_estafeta_ingles.sql`

Só acrescenta:
- `platform_settings.feature_estafeta_ingles = false` (insert `on conflict do nothing`);
- coluna `drivers.driver_lang text` (anulável; `add column if not exists`);
- restrição `drivers_driver_lang_check` (só `pt`/`en`), criada só se não existir (`DO $$ … if not exists`);
- funções novas `driver_set_lang(text)` e `admin_set_driver_lang(uuid, text)` (`create or replace`).

Aplicar com `apply_migration` (nome `nota90_b24_estafeta_ingles`). Depois copiar o ficheiro para
`supabase/migrations/<timestamp de produção>_nota90_b24_estafeta_ingles.sql`.

## Parte 2 (recomendada, logo a seguir à parte 1) — `PROPOSTA_20261206_nota90_b24_estafeta_ingles_parte2_permissoes.sql`

Fecha a `anon` e a `PUBLIC` as duas funções novas (regra CLAUDE.md §5 "função nova nasce fechada
a anon"). Sem ela, as duas ficam executáveis por `anon` pelo privilégio por defeito. São funções
acabadas de criar na parte 1: o REVOKE não tira nada a ninguém. Aplicar sempre junto com a
parte 1 (as funções já recusam quem não tem sessão com `auth_required` / `admin_only`, mas a
regra manda fechá-las).

## Prova em rollback (06/12/2026, feita por SELECT/DO, nada ficou)

`DO $prova$ … raise exception 'RESULT …'` com a coluna, a função e o interruptor criados dentro
da transação e a sessão de um estafeta real (`request.jwt.claims.sub` = `drivers.user_id`):

```
RESULT anon=auth_required | set_lang={"lang": "en", "contas": 1, "success": true}
       | lido=en | invalido=idioma_invalido | interruptor=false
```

Conferido a seguir: `driver_lang` colunas = 0, funções = 0, interruptor = 0 (nada ficou).

## Impressões digitais (sha256)

Ver o relatório do bloco (calculadas no commit). Recalcular com
`sha256sum supabase/migrations/PROPOSTA_20261206_nota90_b24_*.sql`.

## Depois de aplicar

1. `select key, value from platform_settings where key = 'feature_estafeta_ingles';` → `false`.
2. `select column_name from information_schema.columns where table_name='drivers' and column_name='driver_lang';` → 1 linha.
3. Ligar no painel (Definições → `feature_estafeta_ingles`) quando o Danilo quiser: aparece a linha
   "Idioma da app" no separador Conta do estafeta, e o cartão "Idioma do app do entregador" na
   ficha do entregador (ver, mudar, exportar CSV) deixa de dizer "indisponível".
