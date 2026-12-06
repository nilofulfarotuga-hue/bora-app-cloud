-- B22 · REVERTER a PROPOSTA_20261206_nota90_b22_depois_da_entrega.sql
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO. NÃO APLICADO. Quem corre é o dono, e só se
-- quiser tirar o B22 da base. Para PARAR o agradecer e os cupões não é preciso nada
-- disto: basta desligar feature_agradecer_cliente / feature_cupoes_loja no painel.
--
-- O que faz, por ordem (tudo numa transação: ou volta tudo, ou nada):
--   0. RECUSA correr se algum cupão já foi gasto (linha 'cupao_loja' no razão ou cupão
--      'usado'): aí já houve dinheiro descontado a uma loja e tirar a linha do acerto
--      esconderia esse valor. Resolve-se primeiro, pedido a pedido.
--   1. Desliga os três interruptores.
--   2. Tira o gatilho orders_cupao_loja_razao.
--   3. compute_partner_weekly_settlement volta EXATAMENTE ao que era: o remendo do B22
--      desfeito pelas mesmas âncoras, ao contrário (cada uma tem de aparecer uma vez; se
--      não aparecer, rebenta e nada muda). A prova compara o md5 de antes e de depois.
--   4. ledger_entries_type_check volta à lista de antes (sem 'cupao_loja').
--   5. Tira a coluna partner_weekly_settlements.cupoes_loja_total (pela trava do passo 0
--      só tem zeros).
--   6. Tira as políticas RLS e as funções do bloco.
--   FICAM (nunca se apagam dados sem backup bkp_<nome>_AAAAMMDD): as 3 tabelas
--   parceiro_agradecimentos, cupoes_loja e cupoes_loja_clientes (com RLS ligada e sem
--   políticas = ninguém da app as lê), as notificações já enviadas e as 8 definições de
--   platform_settings (desligadas, não fazem nada sem as funções).
--
-- Provado na base local por correr_prova.sh (aplica, reverte, compara com o estado de
-- antes, volta a aplicar).

begin;

-- 0. Trava: dinheiro já mexido.
do $$
begin
  if exists (select 1 from public.ledger_entries where type = 'cupao_loja')
     or exists (select 1 from public.cupoes_loja_clientes where estado = 'usado') then
    raise exception 'B22: há cupões já gastos (razão ou cupoes_loja_clientes usado). Resolver um a um antes de reverter — nada mudou.';
  end if;
end $$;

-- 1. Interruptores.
update public.platform_settings set value = 'false'::jsonb
 where key in ('feature_agradecer_cliente', 'feature_cupoes_loja', 'cupoes_loja_desconto_no_pagamento');

-- 2. Gatilho do razão.
drop trigger if exists orders_cupao_loja_razao on public.orders;

-- 3. Acerto semanal: desfazer o remendo (pares NOVO → ANTIGO, o contrário da PROPOSTA).
create or replace function pg_temp._desremendar(p_func regprocedure, p_marca text, p_pares text[])
returns void language plpgsql as $function$
declare
  v_d text := pg_get_functiondef(p_func);
  v_i int;
  v_n int;
begin
  if position(p_marca in v_d) = 0 then
    raise notice '% já não tem o remendo do B22', p_func;
    return;
  end if;
  for v_i in 1 .. array_length(p_pares, 1) / 2 loop
    v_n := (length(v_d) - length(replace(v_d, p_pares[2 * v_i - 1], ''))) / length(p_pares[2 * v_i - 1]);
    if v_n <> 1 then
      raise exception '%: âncora % aparece % vezes (tem de ser 1) — nada revertido', p_func, v_i, v_n;
    end if;
    v_d := replace(v_d, p_pares[2 * v_i - 1], p_pares[2 * v_i]);
  end loop;
  if position(p_marca in v_d) > 0 then
    raise exception '%: ainda sobra % depois de reverter — nada revertido', p_func, p_marca;
  end if;
  execute v_d;
end;
$function$;

select pg_temp._desremendar('public.compute_partner_weekly_settlement(text,timestamptz,boolean)'::regprocedure, 'v_cupoes_loja', array[
E'  v_fidelidade numeric := 0; -- 05/12/2026 cartão de fidelidade: prémios que a loja paga (negativo)\n  v_cupoes_loja numeric := 0; -- 06/12/2026 B22: cupões pagos pela loja (negativo)\n',
E'  v_fidelidade numeric := 0; -- 05/12/2026 cartão de fidelidade: prémios que a loja paga (negativo)\n',

E'  -- 06/12/2026 B22: os cupões da loja descontados aos clientes saem da parte da loja (linha própria).\n' ||
E'  SELECT COALESCE(SUM(le.amount), 0) INTO v_cupoes_loja\n' ||
E'    FROM public.ledger_entries le\n' ||
E'    JOIN public.orders o ON o.id = le.order_id::text\n' ||
E'   WHERE le.user_type = ''restaurant'' AND le.type = ''cupao_loja''\n' ||
E'     AND o.restaurant_id = p_partner_id\n' ||
E'     AND o.status = ''delivered''\n' ||
E'     AND o.delivered_at >= v_bounds.week_start\n' ||
E'     AND o.delivered_at <= v_bounds.week_end;\n' ||
E'  v_net := ROUND(v_share + v_deposit + v_embalagem + v_fidelidade + v_cupoes_loja - v_cash_partner - v_extra_receitas, 2);',
E'  v_net := ROUND(v_share + v_deposit + v_embalagem + v_fidelidade - v_cash_partner - v_extra_receitas, 2);',

E'embalagem_total, cartao_fidelidade_total, cupoes_loja_total\n',
E'embalagem_total, cartao_fidelidade_total\n',

E'v_embalagem, v_fidelidade, v_cupoes_loja\n',
E'v_embalagem, v_fidelidade\n',

E'      cartao_fidelidade_total = EXCLUDED.cartao_fidelidade_total,\n      cupoes_loja_total       = EXCLUDED.cupoes_loja_total,\n',
E'      cartao_fidelidade_total = EXCLUDED.cartao_fidelidade_total,\n',

E'    ''cartao_fidelidade_total'', v_fidelidade,\n    ''cupoes_loja_total'', v_cupoes_loja,\n',
E'    ''cartao_fidelidade_total'', v_fidelidade,\n'
]);

-- 4. Tipos do razão: a lista de antes (PROPOSTA_20261205_cartao_fidelidade_b4_pagamento.sql).
alter table public.ledger_entries drop constraint if exists ledger_entries_type_check;
alter table public.ledger_entries add constraint ledger_entries_type_check
  check (type = any (array['earning', 'cash_adjustment', 'commission', 'payout',
                           'deposit_volta', 'embalagem', 'cartao_fidelidade']));

-- 5. Coluna do acerto (só zeros, pela trava do passo 0).
alter table public.partner_weekly_settlements drop column if exists cupoes_loja_total;

-- 6. Políticas e funções do bloco (as tabelas ficam, fechadas).
drop policy if exists parceiro_agradecimentos_ver on public.parceiro_agradecimentos;
drop policy if exists cupoes_loja_ver on public.cupoes_loja;
drop policy if exists cupoes_loja_clientes_ver on public.cupoes_loja_clientes;

drop function if exists public._cupao_loja_no_razao();
drop function if exists public.cupao_loja_usar_no_pedido(uuid, text, text, int, int);
drop function if exists public.cupao_loja_desconto_previsto(uuid, text, int, int);
drop function if exists public._cupao_loja_pagamento_ligado();
drop function if exists public.cupao_loja_desconto_calc(text, int, int, int, int);
drop function if exists public.admin_cupoes_loja_resumo();
drop function if exists public.parceiro_desligar_cupao(uuid);
drop function if exists public.parceiro_cupoes_da_loja(text);
drop function if exists public.parceiro_criar_cupao(text, text, int, int, int, int, int, text);
drop function if exists public.parceiro_cupao_previsto(text, int);
drop function if exists public._b22_clientes_da_loja(text, int);
drop function if exists public.parceiro_agradecer_cliente(text, text);
drop function if exists public.parceiro_pedidos_para_agradecer(text);
drop function if exists public._b22_euros(int);
drop function if exists public._b22_dono_da_loja(text);
drop function if exists public._b22_inteiro(text, int);
drop function if exists public._b22_ligado(text);

commit;
