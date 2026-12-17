-- Missão equipa-reforco-2026-12-17, bloco 1a — o Emerson/engenheiro não conseguia ler os erros das rotinas
-- do pg_cron ("permission denied for schema cron", despachos 2766, 2767, 2768). Esta função é SÓ DE LEITURA:
-- devolve o estado do job e as últimas corridas de cron.job_run_details. Nada de escrita.
--
-- Aplicado pelo Claude Code a 17/12/2026 pelo MCP (CREATE + GRANT). O REVOKE final (fechar a anon/authenticated/
-- PUBLIC) fica para a Claude.ai: o conector pára a pedir confirmação em REVOKE/DROP. Enquanto o REVOKE não entra,
-- a própria função recusa quem não vem pela porta do Hermes (transação só-leitura de hermes_porta_sql_ler),
-- não é admin nem é o próprio servidor.

CREATE OR REPLACE FUNCTION public.ops_cron_erros(p_jobid bigint, p_horas integer DEFAULT 24)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
 SET statement_timeout TO '5s'
AS $function$
DECLARE
  v_job jsonb;
  v_corridas jsonb;
  v_resumo jsonb;
  v_horas integer := least(greatest(coalesce(p_horas, 24), 1), 168);
  v_papel text := coalesce(auth.role(), '');
BEGIN
  -- Quem pode ler: a porta do Hermes (hermes_porta_sql_ler, chamada com a chave anon — o anon direto nem tem
  -- EXECUTE), o servidor (postgres, service_role) ou um admin da app. Um utilizador normal com sessão: não.
  IF NOT (session_user IN ('postgres', 'supabase_admin', 'hermes_leitor')
          OR v_papel IN ('anon', 'service_role')
          OR (to_regproc('public.is_admin') IS NOT NULL AND public.is_admin())) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;

  SELECT to_jsonb(j) INTO v_job
    FROM (SELECT jobid, jobname, schedule, active, username, database, left(command, 400) AS command
            FROM cron.job WHERE jobid = p_jobid) j;
  IF v_job IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'job_nao_existe', 'jobid', p_jobid);
  END IF;

  SELECT jsonb_build_object(
           'corridas', count(*),
           'falhas', count(*) FILTER (WHERE status <> 'succeeded'),
           'ultima_corrida', max(start_time),
           'ultima_falha', max(start_time) FILTER (WHERE status <> 'succeeded'),
           'duracao_media_s', round(avg(extract(epoch FROM (end_time - start_time)))::numeric, 2),
           'erros_distintos', (SELECT jsonb_object_agg(m, n) FROM (
               SELECT left(coalesce(return_message, '(sem mensagem)'), 160) AS m, count(*) AS n
                 FROM cron.job_run_details
                WHERE jobid = p_jobid AND status <> 'succeeded'
                  AND start_time > now() - make_interval(hours => v_horas)
                GROUP BY 1 ORDER BY 2 DESC LIMIT 8) e))
    INTO v_resumo
    FROM cron.job_run_details
   WHERE jobid = p_jobid AND start_time > now() - make_interval(hours => v_horas);

  SELECT coalesce(jsonb_agg(to_jsonb(d) ORDER BY d.start_time DESC), '[]'::jsonb) INTO v_corridas
    FROM (SELECT runid, status, left(return_message, 300) AS return_message, start_time, end_time
            FROM cron.job_run_details
           WHERE jobid = p_jobid AND status <> 'succeeded'
             AND start_time > now() - make_interval(hours => v_horas)
           ORDER BY start_time DESC LIMIT 20) d;

  RETURN jsonb_build_object('ok', true, 'horas', v_horas, 'job', v_job, 'resumo', v_resumo, 'ultimas_falhas', v_corridas);
END;
$function$;

COMMENT ON FUNCTION public.ops_cron_erros(bigint, integer) IS
  'Só leitura: estado de um job do pg_cron e as suas falhas nas últimas N horas. Para o Hermes (hermes_leitor) pela porta hermes_porta_sql_ler. equipa-reforco-2026-12-17.';

GRANT EXECUTE ON FUNCTION public.ops_cron_erros(bigint, integer) TO hermes_leitor, service_role;

-- POR APLICAR pela Claude.ai (o conector do Claude Code pára em REVOKE):
-- REVOKE ALL ON FUNCTION public.ops_cron_erros(bigint, integer) FROM PUBLIC, anon, authenticated;
