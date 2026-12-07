-- Aplicada em produção a 2026-12-06; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b18_destaque_acerto.sql (texto igual ao de produção).
-- ============================================================================
-- PROPOSTA (NÃO APLICADA) · nota-90 B18 · DESTAQUE BORA — LINHA NO ACERTO SEMANAL
-- 06/12/2026 · ramo ai/2026-12-06-nota-90-b18
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO. Só se aplica com o "autorizo" do Danilo,
-- DEPOIS de PROPOSTA_20261206_nota90_b18_destaque_bora.sql.
--
-- O que faz (só acrescenta, nunca tira nada ao que o acerto já faz):
--   1. partner_weekly_settlements ganha a coluna destaque_bora_total (default 0):
--      a linha própria "Destaque Bora" do acerto, em negativo (a loja paga).
--   2. compute_partner_weekly_settlement: remendo ADITIVO por âncoras sobre a versão
--      que estiver na base (a de produção, com ou sem o remendo do B22) + 1 soma nova
--      (v_destaque) que entra no saldo da semana. Com o interruptor destaque_cobrar_no_acerto
--      DESLIGADO (o estado de fábrica), v_destaque = 0 e o resultado é igual,
--      número a número, ao de hoje (provado na base local).
--   3. close_partner_week_settlements: cópia fiel + as lojas que só têm destaque
--      a pagar nessa semana (sem pedidos entregues) também ganham acerto. Com o
--      interruptor desligado, a lista de lojas é a mesma de hoje.
-- A tranche conta na semana (segunda a domingo, Lisboa) em que começa.
-- Não toca em ledger_entries, orders, carteiras, tokens, Stripe.
-- Reverter: docs/propostas/nota-90-2026-12-05/b18/reverter_acerto.sql
-- ============================================================================

insert into public.platform_settings (key, value, description, category) values
  ('destaque_cobrar_no_acerto', 'false'::jsonb,
   'Destaque Bora: cobrar os destaques aprovados no acerto semanal da loja (linha própria "Destaque Bora"). MEXE EM DINHEIRO — só liga com AUTORIZO do Danilo.',
   'destaque_bora')
on conflict (key) do nothing;

alter table public.partner_weekly_settlements
  add column if not exists destaque_bora_total numeric not null default 0;

-- Soma das tranches a cobrar de uma loja numa semana (negativo = a loja paga).
create or replace function public._destaque_total_semana(p_partner_id text, p_week_start timestamptz, p_week_end timestamptz)
returns numeric language sql stable security definer set search_path = public as $$
  select case when coalesce((select value #>> '{}' from public.platform_settings
                               where key = 'destaque_cobrar_no_acerto') = 'true', false)
    then -coalesce((select sum(c.valor) from public.destaque_cobrancas c
                     where c.restaurant_id = p_partner_id and c.estado = 'a_cobrar'
                       and (c.semana_inicio::timestamp at time zone 'Europe/Lisbon') >= p_week_start
                       and (c.semana_inicio::timestamp at time zone 'Europe/Lisbon') <= p_week_end), 0)
    else 0 end;
$$;
revoke all on function public._destaque_total_semana(text, timestamptz, timestamptz) from public, anon, authenticated;

-- Rasto: as tranches que entraram no acerto guardam o settlement_id dele. Quando esse acerto
-- fica pago/recebido, a tranche conta como cobrada (painel: "Já cobrado" / "Falta cobrar").
create or replace function public._destaque_ligar_acerto(p_partner_id text, p_week_start timestamptz,
                                                         p_week_end timestamptz, p_settlement_id uuid)
returns void language sql volatile security definer set search_path = public as $$
  update public.destaque_cobrancas c set settlement_id = p_settlement_id
   where c.restaurant_id = p_partner_id and c.estado = 'a_cobrar'
     and coalesce((select value #>> '{}' from public.platform_settings
                    where key = 'destaque_cobrar_no_acerto') = 'true', false)
     and (c.semana_inicio::timestamp at time zone 'Europe/Lisbon') >= p_week_start
     and (c.semana_inicio::timestamp at time zone 'Europe/Lisbon') <= p_week_end;
$$;
revoke all on function public._destaque_ligar_acerto(text, timestamptz, timestamptz, uuid) from public, anon, authenticated;

-- compute_partner_weekly_settlement: REMENDO ADITIVO POR ÂNCORAS (06/12/2026, versão sem DROP).
-- Antes esta PROPOSTA trazia uma cópia inteira da função; aplicada DEPOIS do B22 apagava o remendo
-- do B22 (cupões da loja) sem ninguém dar por isso. Agora só acrescenta linhas em sítios que o B22
-- não toca (e o B22 não toca nestes): os dois blocos aplicam-se por qualquer ordem e cada um
-- reverte-se sozinho. Mesma função, mesma assinatura e mesmo tipo de retorno (CREATE OR REPLACE
-- gerado por pg_get_functiondef). Cada âncora tem de aparecer UMA vez; se não, rebenta e nada muda.
-- Âncoras conferidas na cópia de produção (_producao_funcoes_acerto.sql, md5
-- cb2ccd124d2f9c090d017e8cc5ee2d36).
create or replace function pg_temp._remendar_b18(p_func regprocedure, p_marca text, p_pares text[])
returns void language plpgsql as $remendo$
declare
  v_d text := pg_get_functiondef(p_func);
  v_i int;
  v_n int;
begin
  if position(p_marca in v_d) > 0 then
    raise notice '% já tem o remendo do B18', p_func;
    return;
  end if;
  for v_i in 1 .. array_length(p_pares, 1) / 2 loop
    v_n := (length(v_d) - length(replace(v_d, p_pares[2 * v_i - 1], ''))) / length(p_pares[2 * v_i - 1]);
    if v_n <> 1 then
      raise exception '%: âncora % aparece % vezes (tem de ser 1) — nada aplicado', p_func, v_i, v_n;
    end if;
    v_d := replace(v_d, p_pares[2 * v_i - 1], p_pares[2 * v_i]);
  end loop;
  execute v_d;
end;
$remendo$;

select pg_temp._remendar_b18('public.compute_partner_weekly_settlement(text,timestamptz,boolean)'::regprocedure, 'v_destaque', array[
E'  v_extra numeric := 0;     -- 14/11/2026',
E'  v_destaque numeric := 0;  -- 06/12/2026 nota-90 B18: Destaque Bora que a loja paga (negativo)\n  v_extra numeric := 0;     -- 14/11/2026',

E'  v_direction := CASE\n',
E'  -- 06/12/2026 nota-90 B18: Destaque Bora (linha própria). 0 com destaque_cobrar_no_acerto desligado.\n' ||
E'  v_destaque := public._destaque_total_semana(p_partner_id, v_bounds.week_start, v_bounds.week_end);\n' ||
E'  v_net := ROUND(v_net + v_destaque, 2);\n' ||
E'  v_direction := CASE\n',

E'      pago_em_mao_na_recolha, comissao_extra, comissao_extra_receitas,',
E'      destaque_bora_total, pago_em_mao_na_recolha, comissao_extra, comissao_extra_receitas,',

E'      v_pago_recolha, v_extra, v_extra_receitas,',
E'      v_destaque, v_pago_recolha, v_extra, v_extra_receitas,',

E'      direction               = EXCLUDED.direction\n',
E'      destaque_bora_total     = EXCLUDED.destaque_bora_total,\n      direction               = EXCLUDED.direction\n',

E'    RETURNING id INTO v_id;\n  END IF;\n',
E'    RETURNING id INTO v_id;\n' ||
E'    -- 06/12/2026 nota-90 B18: as tranches desta semana ficam ligadas a este acerto (rasto).\n' ||
E'    IF v_id IS NOT NULL THEN\n' ||
E'      PERFORM public._destaque_ligar_acerto(p_partner_id, v_bounds.week_start, v_bounds.week_end, v_id);\n' ||
E'    END IF;\n  END IF;\n',

E'    ''direction'', v_direction,\n',
E'    ''destaque_bora_total'', v_destaque,\n    ''direction'', v_direction,\n'
]);

CREATE OR REPLACE FUNCTION public.close_partner_week_settlements(p_anchor timestamp with time zone DEFAULT (now() - '1 day'::interval))
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_count int := 0;
  v_p RECORD;
BEGIN
  FOR v_p IN
    SELECT DISTINCT o.restaurant_id AS id
    FROM public.orders o, public.driver_settlement_week_bounds(p_anchor) b
    WHERE o.status = 'delivered'
      AND o.is_partner_store = true
      AND o.restaurant_id IS NOT NULL
      AND o.delivered_at >= b.week_start
      AND o.delivered_at <= b.week_end
    -- 06/12/2026 nota-90 B18: lojas que só têm Destaque Bora a pagar nesta semana.
    UNION
    SELECT DISTINCT c.restaurant_id
    FROM public.destaque_cobrancas c, public.driver_settlement_week_bounds(p_anchor) b
    WHERE c.estado = 'a_cobrar'
      AND coalesce((SELECT value #>> '{}' FROM public.platform_settings
                      WHERE key = 'destaque_cobrar_no_acerto') = 'true', false)
      AND (c.semana_inicio::timestamp AT TIME ZONE 'Europe/Lisbon') >= b.week_start
      AND (c.semana_inicio::timestamp AT TIME ZONE 'Europe/Lisbon') <= b.week_end
  LOOP
    PERFORM public.compute_partner_weekly_settlement(v_p.id, p_anchor, true);
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$function$;

-- (as permissões de compute_/close_ ficam como estão em produção: CREATE OR REPLACE não as muda)

-- Histórico do parceiro e "Acertos da semana" do admin passam a trazer destaque_bora_total, para
-- uma semana fechada explicar o net_balance mais baixo (mesma técnica da embalagem, 23/11/2026).
-- Só corre onde as funções existem (a base de prova local não as tem).
DO $mig$
DECLARE d text; d0 text; f text;
BEGIN
  FOREACH f IN ARRAY array['partner_my_weekly_closeout', 'admin_list_partner_settlements_for_week'] LOOP
    CONTINUE WHEN to_regproc('public.' || f) IS NULL;
    d := pg_get_functiondef(('public.' || f)::regproc); d0 := d;
    CONTINUE WHEN position('destaque_bora_total' in d) > 0;   -- já aplicado (idempotente)
    d := regexp_replace(d, '(\n\s*)''net_balance'',(\s*)s\.net_balance,',
                        '\1''destaque_bora_total'', COALESCE(s.destaque_bora_total, 0), -- 06/12/2026 nota-90 B18\1''net_balance'',\2s.net_balance,');
    IF d = d0 THEN RAISE EXCEPTION '%: texto nao encontrado', f; END IF;
    EXECUTE d;
  END LOOP;
END
$mig$;
