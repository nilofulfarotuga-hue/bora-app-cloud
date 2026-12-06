-- nota-90-2026-12-05, Bloco 1 (MB WAY): o alerta passa a aceitar o dia (padrao: hoje), para se poder
-- provar com um dia que ja aconteceu e para o admin rever um dia. So leitura de pedidos + aviso.
-- Reverter: voltar a versao sem parametro (migracao 20261205104847).
drop function if exists public.mbway_alerta_falhas();

create or replace function public.mbway_alerta_falhas(p_dia date default null)
returns jsonb
language plpgsql security definer set search_path to 'public'
as $fn$
declare
  v_ativo boolean;
  v_pct numeric;
  v_min int;
  v_hoje date := (now() at time zone 'Europe/Lisbon')::date;
  v_dia date;
  r record;
  v_txt text;
  v_quando text;
begin
  -- Guarda: admin pelo JWT, ou ligacao direta (cron / MCP). Nunca current_user.
  if not (coalesce(public.is_admin(), false) or session_user = 'postgres') then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  v_dia := coalesce(p_dia, v_hoje);
  if v_dia > v_hoje or v_dia < v_hoje - 60 then
    return jsonb_build_object('enviado', false, 'motivo', 'dia_fora_do_intervalo');
  end if;

  select coalesce((select lower(value #>> '{}') = 'true' from public.platform_settings where key = 'mbway_alerta_falha_ativo'), true) into v_ativo;
  if not v_ativo then
    return jsonb_build_object('enviado', false, 'motivo', 'desligado');
  end if;
  begin
    select coalesce((select (value #>> '{}')::numeric from public.platform_settings where key = 'mbway_alerta_falha_pct'), 15) into v_pct;
    select coalesce((select (value #>> '{}')::int from public.platform_settings where key = 'mbway_alerta_falha_min_tentativas'), 1) into v_min;
  exception when others then
    -- Valor mal escrito no painel: vale o padrao e fica registado (nunca calar o erro).
    insert into public.notification_failures (user_id, kind, source, erro)
    values (null, 'mbway_alerta', 'mbway_alerta_falhas', 'definicao invalida: ' || sqlerrm);
    v_pct := 15; v_min := 1;
  end;

  select * into r from public.mbway_falhas_por_dia((v_hoje - v_dia) + 1) f where f.dia = v_dia;
  if not found or r.falhadas = 0 or r.tentativas < v_min or r.taxa_pct <= v_pct then
    return jsonb_build_object('enviado', false, 'motivo', 'abaixo_do_limite', 'dia', v_dia,
                              'tentativas', coalesce(r.tentativas, 0), 'falhadas', coalesce(r.falhadas, 0));
  end if;

  -- Um alerta por dia.
  if exists (select 1 from public.admin_notifications
             where event_type = 'mbway_falhas_dia' and entity_id = v_dia::text) then
    return jsonb_build_object('enviado', false, 'motivo', 'ja_avisado', 'dia', v_dia);
  end if;

  v_quando := case when v_dia = v_hoje then 'hoje' else 'em ' || to_char(v_dia, 'DD/MM') end;
  v_txt := 'MB WAY com falhas ' || v_quando || ': ' || r.falhadas || ' de ' || r.tentativas
        || ' pagamentos falharam (' || replace(r.taxa_pct::text, '.', ',') || ' por cento; limite '
        || replace(v_pct::text, '.', ',') || '). '
        || case when r.clientes_sem_pagar = 0 then 'Todos os clientes acabaram por conseguir pagar.'
                when r.clientes_sem_pagar = 1 then '1 cliente ainda nao conseguiu pagar.'
                else r.clientes_sem_pagar || ' clientes ainda nao conseguiram pagar.' end;

  insert into public.admin_notifications (event_type, severity, entity_type, entity_id, summary, payload, deep_link)
  values ('mbway_falhas_dia',
          case when r.clientes_sem_pagar > 0 then 'high' else 'medium' end,
          'pagamentos', v_dia::text, v_txt,
          jsonb_build_object('dia', v_dia, 'tentativas', r.tentativas, 'pagas', r.pagas, 'falhadas', r.falhadas,
                             'taxa_pct', r.taxa_pct, 'clientes_sem_pagar', r.clientes_sem_pagar, 'limite_pct', v_pct),
          '/admin/mbway-falhas');
  perform public._telegram_admin(v_txt || ' Painel: Pagamentos, MB WAY falhas por dia.');
  return jsonb_build_object('enviado', true, 'dia', v_dia, 'texto', v_txt);
end;
$fn$;

-- A guarda de admin esta dentro da funcao; o painel chama-a com a sessao do admin.
revoke all on function public.mbway_alerta_falhas(date) from public, anon;
grant execute on function public.mbway_alerta_falhas(date) to authenticated, service_role;
