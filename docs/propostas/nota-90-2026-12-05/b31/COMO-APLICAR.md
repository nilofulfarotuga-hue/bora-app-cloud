# B31 Metas da semana — como aplicar (Claude.ai, por MCP)

Nada disto pede confirmação humana: não há DROP, não há REVOKE sobre objetos que já existem, não se
muda assinatura nenhuma. Interruptor nasce desligado.

Versão de 07/12/2026: a PARTE 1 foi corrigida (bónus retroativo; ver DINHEIRO.md). Usar SÓ o sha256
abaixo; o da versão de 06/12 (3ec98720…) já não vale. A PARTE 2 não mudou.

## Ordem

1. `supabase/migrations/PROPOSTA_20261206_nota90_b31_parte1_metas_semana.sql`
   (sha256 39cb03b16706f3d5c3260348d031d98209227d0bc7f99fb9b455b4df8774c86d)
   — só cria coisas novas; ninguém recebe nada a mais com isto sozinho.
2. `supabase/migrations/PROPOSTA_20261206_nota90_b31_parte2_acerto_bonus_meta.sql`
   (sha256 b2421dcd55298c3c43e1b9435059e37b48e18de56412c2d5f7df4185b21436cd)
   — ISTO MEXE EM PAGAMENTO/DINHEIRO (acerto semanal). Autorizado pelo Danilo 05/12/2026 10:02.
   Faz três trocas de texto nas funções vivas; se algum texto não aparecer exatamente 1 vez a
   migração pára e nada fica aplicado (por exemplo, se outra missão mexeu entretanto no
   `compute_driver_settlement`). Nesse caso: ler a função viva e ajustar o texto procurado.

Os textos procurados foram contados na produção a 06/12/2026 (SELECT): todos 1 vez; nenhuma das três
funções tinha `bonus_meta`. md5 do `compute_driver_settlement` vivo nesse dia:
583372e58c75d23d98bb1a21eedfb7c4.

## Conferir depois de aplicar (SELECT)

```sql
select key, value from platform_settings where key in ('feature_metas_semana','metas_semana_config');
-- feature_metas_semana = false
select count(*) from bkp_b31_funcoes_20261206;  -- 3
select proname, strpos(prosrc,'bonus_meta') > 0 from pg_proc
 where proname in ('compute_driver_settlement','extrato_prestador','weekly_closeout_compile');  -- todas true
-- desligado = acerto igual: bonus_meta 0 para quem quer que seja
select public.compute_driver_settlement(user_id, now(), false)->>'bonus_meta' from drivers limit 3;
```

## Para ligar (depois do Danilo ver o painel)

Painel admin › Dinheiro e acertos › Mais dinheiro › Metas da semana (entregador) › interruptor.
Ou `select admin_metas_semana_configurar(true, null);` com sessão de admin.

## Prova

`bash docs/propostas/nota-90-2026-12-05/b31/correr_prova.sh` (Postgres local; `service postgresql start`).
Saída guardada em `saida_prova.txt`: 0 falhas, semana inteira em ROLLBACK. Contas em `DINHEIRO.md`.
