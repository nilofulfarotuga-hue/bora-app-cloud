-- Missão app-leve-sem-fechar (03/12/2026), Blocos 1 e 2.
-- log_client_crash passa a aceitar p_extra (jsonb), que vai para a coluna
-- debug_crash_logs.extra: motivo/memória do fecho da app (screen 'saida_app')
-- e o resumo das fotos que falharam (screen 'fotos_falhadas').
-- As apps antigas chamam sem p_extra e continuam a funcionar (tem DEFAULT).
-- O grant ao anon mantém-se de propósito: o crash pode acontecer antes do
-- login (ver 20261101120100_fechar_funcoes_anon_2026_11_01.sql, grupo (a)).
-- Aplicada pela Claude.ai a 03/12 20:52 SEM drop: a versão de 10 parâmetros
-- ficou com outro nome (log_client_crash_v10_antiga) e esta é a nova.

alter function public.log_client_crash(text, text, text, text, text, text, text, text, text, text)
  rename to log_client_crash_v10_antiga;

create or replace function public.log_client_crash(
  p_screen text default null,
  p_route text default null,
  p_error_message text default null,
  p_stack_trace text default null,
  p_platform text default null,
  p_app_version text default null,
  p_device_model text default null,
  p_android_version text default null,
  p_gms_status text default null,
  p_user_id text default null,
  p_extra jsonb default null
)
returns uuid
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_id uuid;
begin
  insert into public.debug_crash_logs
    (screen, route, error_message, stack_trace, platform, app_version,
     device_model, android_version, gms_status, user_id, extra)
  values
    (p_screen, p_route, left(p_error_message, 8000), left(p_stack_trace, 8000), p_platform, p_app_version,
     p_device_model, p_android_version, p_gms_status, nullif(p_user_id, '')::uuid,
     case when p_extra is null or pg_column_size(p_extra) > 16000 then null else p_extra end)
  returning id into v_id;
  return v_id;
end;
$function$;

grant execute on function public.log_client_crash(text, text, text, text, text, text, text, text, text, text, jsonb) to anon, authenticated, service_role;
