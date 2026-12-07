-- B18 · desfaz PROPOSTA_20261206_nota90_b18_destaque_acerto.sql (se um dia tiver sido aplicada).
-- ⚠️ MEXE EM DINHEIRO: só com ordem do Danilo. Corre com psql a partir desta pasta:
--   psql ... -f reverter_acerto.sql
-- 1) compute_partner_weekly_settlement: desfaz o remendo do B18 pelas mesmas âncoras, ao contrário
--    (cada uma tem de aparecer uma vez; se não, rebenta e nada muda). O remendo do B22 (cupões da
--    loja), se lá estiver, FICA: os dois remendos não partilham âncoras.
-- 2) close_partner_week_settlements volta exatamente à de produção a 06/12/2026
--    (_producao_funcoes_acerto.sql: md5 conferido pelo correr_prova.sh; o B22 não lhe toca).
-- 3) Desliga a cobrança e apaga a função da linha nova.
-- A coluna partner_weekly_settlements.destaque_bora_total FICA (guarda o que já se cobrou;
-- com as funções repostas deixa de ser escrita). O histórico do parceiro e a lista do admin
-- continuam a mostrar essa coluna (só leitura; 0 nas semanas novas).
\set ON_ERROR_STOP 1
begin;

create or replace function pg_temp._desremendar_b18(p_func regprocedure, p_marca text, p_pares text[])
returns void language plpgsql as $remendo$
declare
  v_d text := pg_get_functiondef(p_func);
  v_i int;
  v_n int;
begin
  if position(p_marca in v_d) = 0 then
    raise notice '% já não tem o remendo do B18', p_func;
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
$remendo$;

select pg_temp._desremendar_b18('public.compute_partner_weekly_settlement(text,timestamptz,boolean)'::regprocedure, 'v_destaque', array[
E'  v_destaque numeric := 0;  -- 06/12/2026 nota-90 B18: Destaque Bora que a loja paga (negativo)\n  v_extra numeric := 0;     -- 14/11/2026',
E'  v_extra numeric := 0;     -- 14/11/2026',

E'  -- 06/12/2026 nota-90 B18: Destaque Bora (linha própria). 0 com destaque_cobrar_no_acerto desligado.\n' ||
E'  v_destaque := public._destaque_total_semana(p_partner_id, v_bounds.week_start, v_bounds.week_end);\n' ||
E'  v_net := ROUND(v_net + v_destaque, 2);\n' ||
E'  v_direction := CASE\n',
E'  v_direction := CASE\n',

E'      destaque_bora_total, pago_em_mao_na_recolha, comissao_extra, comissao_extra_receitas,',
E'      pago_em_mao_na_recolha, comissao_extra, comissao_extra_receitas,',

E'      v_destaque, v_pago_recolha, v_extra, v_extra_receitas,',
E'      v_pago_recolha, v_extra, v_extra_receitas,',

E'      destaque_bora_total     = EXCLUDED.destaque_bora_total,\n      direction               = EXCLUDED.direction\n',
E'      direction               = EXCLUDED.direction\n',

E'    RETURNING id INTO v_id;\n' ||
E'    -- 06/12/2026 nota-90 B18: as tranches desta semana ficam ligadas a este acerto (rasto).\n' ||
E'    IF v_id IS NOT NULL THEN\n' ||
E'      PERFORM public._destaque_ligar_acerto(p_partner_id, v_bounds.week_start, v_bounds.week_end, v_id);\n' ||
E'    END IF;\n  END IF;\n',
E'    RETURNING id INTO v_id;\n  END IF;\n',

E'    ''destaque_bora_total'', v_destaque,\n    ''direction'', v_direction,\n',
E'    ''direction'', v_direction,\n'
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
  LOOP
    PERFORM public.compute_partner_weekly_settlement(v_p.id, p_anchor, true);
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$function$;

update public.platform_settings set value = 'false'::jsonb, updated_at = now()
 where key = 'destaque_cobrar_no_acerto';
drop function if exists public._destaque_total_semana(text, timestamptz, timestamptz);
drop function if exists public._destaque_ligar_acerto(text, timestamptz, timestamptz, uuid);
commit;
