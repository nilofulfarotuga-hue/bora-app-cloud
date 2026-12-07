-- Aplicada em produção a 2026-12-04; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/20261204193000_tvde_antes_20_09_dado_como_pago_2026_12_04.sql (igual ao de produção ignorando comentários e espaços).
-- Ordem do Danilo 04/12/2026 19:25: as corridas TVDE de antes de 20/09 que nenhum acerto contou
-- dão-se como pagas; deixam de aparecer como dívida (app do estafeta e painel, nos dois sentidos).
-- Nenhum dado apagado: só o filtro de data nas contas.
-- Aplicada em produção pelo Claude.ai por MCP; este ficheiro é a cópia fiel.
DO $$
DECLARE d text; n int; a text; b text;
BEGIN
  a := '     AND r.created_at < v_sem_ini' || chr(10);
  d := pg_get_functiondef('public.extrato_prestador(integer,uuid)'::regprocedure);
  n := (length(d) - length(replace(d, a, ''))) / length(a);
  IF n <> 1 THEN RAISE EXCEPTION 'extrato_prestador: esperava 1 ocorrência, achei %', n; END IF;
  d := replace(d, a, a || '     AND r.created_at >= timestamptz ''2026-09-20 00:00:00+00''  -- 04/12/2026: Danilo deu tudo antes de 20/09 como pago' || chr(10));
  EXECUTE d;

  b := 'AND r.created_at < date_trunc(''week'', now() AT TIME ZONE ''Europe/Lisbon'') AT TIME ZONE ''Europe/Lisbon''';
  d := pg_get_functiondef('public.admin_extrato_dono(date,date)'::regprocedure);
  n := (length(d) - length(replace(d, b, ''))) / length(b);
  IF n <> 2 THEN RAISE EXCEPTION 'admin_extrato_dono: esperava 2 ocorrências (bora deve / deve à bora), achei %', n; END IF;
  d := replace(d, b, b || ' AND r.created_at >= timestamptz ''2026-09-20 00:00:00+00''');
  EXECUTE d;
END $$;
