-- Aplicada em producao a 21/12/2026 pela Claude.ai (autorizada pelo Danilo, 21/12 02:16). Texto igual ao servidor.
-- 21/12/2026: o teste das 07:00 mandava 2 chamadas a cada função no mesmo segundo; a 2.ª caía no arranque a frio (503/504)
-- e dava falso alarme. Passa a mandar uma chave às 07:00 e a outra às 07:03. A verificação e os avisos ficam iguais.
create or replace function public._cron_saude_chaves_volta(p_modo text)
returns uuid
language plpgsql
security definer
set search_path to 'public', 'vault'
as $function$
declare
  v_ronda uuid := gen_random_uuid();
  v_url text;
  v_chave text;
  v_id bigint;
  v_n int := 0;
  r record;
begin
  if p_modo not in ('legada_bearer', 'nova_apikey') then raise exception 'modo_invalido'; end if;
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'project_url' limit 1;
  if p_modo = 'legada_bearer' then
    v_chave := nullif(public._service_role_key(), '');
  else
    select decrypted_secret into v_chave from vault.decrypted_secrets where name = 'sb_secret_backend' limit 1;
  end if;
  if v_url is null or v_chave is null then
    insert into public.e2e_log (fluxo, passo, estado, detalhe, device)
    values ('saude-chaves', 'ronda', 'erro', format('falta endereço ou chave (%s): vigia não correu', p_modo), 'pg_cron');
    return null;
  end if;
  for r in select * from public._saude_chaves_lista() loop
    v_id := net.http_post(
      url := v_url || '/functions/v1/' || r.funcao,
      body := r.corpo,
      headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_chave)
                 || case when p_modo = 'nova_apikey' then jsonb_build_object('apikey', v_chave) else '{}'::jsonb end,
      timeout_milliseconds := 20000);
    insert into public.saude_chaves_pings (ronda, funcao, modo, espera_pong, request_id)
    values (v_ronda, r.funcao, p_modo, r.espera_pong, v_id);
    v_n := v_n + 1;
  end loop;
  insert into public.e2e_log (fluxo, passo, estado, detalhe, device)
  values ('saude-chaves', 'ronda enviada', 'info', format('ronda %s: %s chamadas (%s)', v_ronda, v_n, p_modo), 'pg_cron');
  return v_ronda;
end;
$function$;
revoke all on function public._cron_saude_chaves_volta(text) from public, anon, authenticated;
select cron.schedule('saude_chaves_funcoes', '0 7 * * *', $$select public._cron_saude_chaves_volta('legada_bearer');$$);
select cron.schedule('saude_chaves_funcoes_nova', '3 7 * * *', $$select public._cron_saude_chaves_volta('nova_apikey');$$);
