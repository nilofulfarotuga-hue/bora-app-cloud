# B31 Metas da semana — como aplicar (Claude.ai, por MCP)

Não há DROP, não há REVOKE sobre objetos que já existem, não se muda assinatura de nada que já
exista. Há linhas REVOKE, mas só sobre funções NOVAS dos próprios ficheiros (fechar a anon); se o MCP
pedir confirmação humana por elas (como pediu pelo DROP do B14), parar e pedir ao Danilo.
Interruptor nasce desligado.

Versão de 07/12/2026 (2.ª correção): PARTE 1 corrigida (bónus retroativo; valores mudados a meio da
semana; motivo obrigatório) e PARTE 2 com a sobrecarga de 9 fechada a anon (ver DINHEIRO.md). Usar SÓ
os sha256 abaixo; os anteriores (3ec98720…, 39cb03b1…, b2421dcd…, eb5c1a5b…) já não valem.

3.ª correção (07/12/2026, depois do B30 levantar já): na PARTE 2 a troca do net_balance procura
agora `- v_levantado, 2);` (o fim da conta viva) e mete `+ v_bonus_meta` a seguir, mantendo o
`- v_levantado`. Corpo vivo de `compute_driver_settlement` nessa data: md5(prosrc)
7635b4fee6ecaad2a1941a103000b73f (md5 do pg_get_functiondef 6255d1cc1d49e9498bb3ed10efafca23),
copiado para `01_funcoes_vivas.sql`; `00_base_local.sql` ganhou `levantamentos_ja` e `levantado_ja`.

## Ordem

1. `supabase/migrations/PROPOSTA_20261206_nota90_b31_parte1_metas_semana.sql`
   (sha256 709cb026c855ce0972520b0c44e588e12b3eb8edafb58e65bdfed8810d3a9cb3)
   — só cria coisas novas; ninguém recebe nada a mais com isto sozinho.
2. `supabase/migrations/PROPOSTA_20261206_nota90_b31_parte2_acerto_bonus_meta.sql`
   (sha256 1e80766d301ad0a0c3f869f190f89ce851eb8d2ff8bc597a1371b5dfcc0e03d7)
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
Ou `select admin_metas_semana_configurar(true, null, 'motivo');` com sessão de admin (o motivo só é obrigatório ao mudar valores).

## Prova

`bash docs/propostas/nota-90-2026-12-05/b31/correr_prova.sh` (Postgres local; `service postgresql start`).
Saída guardada em `saida_prova.txt`: 0 falhas, semana inteira em ROLLBACK. Contas em `DINHEIRO.md`.
