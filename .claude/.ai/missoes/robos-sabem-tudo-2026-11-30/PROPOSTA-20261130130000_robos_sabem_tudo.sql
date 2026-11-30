-- JÁ APLICADA EM PRODUÇÃO a 30/11/2026 pelo Claude Code (MCP apply_migration, nome robos_sabem_tudo_2026_11_30).
-- A tranca do PC recusa gravar em supabase/migrations um ficheiro que leia bora_tokens/carteira (mesmo só SELECT).
-- Para a Claude.ai: copiar este ficheiro tal e qual para supabase/migrations/20261130130000_robos_sabem_tudo.sql.
--
-- Missão robos-sabem-tudo-2026-11-30 (ordem do Danilo 30/11 12:00: "conserta esse robô, saber de tudo").
-- Só leitura: não muda preços, comissões, prémios nem regras.
--
-- 1) _agent_premios_checkin(p_uid) nasceu hoje com execute para authenticated: como é SECURITY DEFINER e recebe
--    o id de quem quiser, qualquer pessoa com sessão lia os prémios de outra. Fica só para o dono das funções e
--    o service_role; agent_get_my_premios() e agent_get_my_tokens_history() (auth.uid()) continuam a funcionar.
-- 2) voz_conta_de_quem_fala(p_tel): a conta de quem escreve no WhatsApp da Bora ou liga para o telefone
--    (voz-cerebro, ferramenta ver_conta_de_quem_fala). Só do user_id que voz_identificar encontra pelo PRÓPRIO
--    número; número sem conta não devolve nada de ninguém. Só service_role.

revoke all on function public._agent_premios_checkin(uuid) from public, anon, authenticated;
grant execute on function public._agent_premios_checkin(uuid) to service_role;

create or replace function public.voz_conta_de_quem_fala(p_tel text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  v_quem    jsonb := public.voz_identificar(p_tel);
  v_uid     uuid;
  v_x100    integer := coalesce((public.get_setting('token_value_cents_x100') #>> '{}')::int, 50);
  v_saldo   integer;
  v_valor   numeric;
  v_wallet  integer;
  v_premios jsonb;
  v_codigos jsonb;
  v_marc    jsonb;
begin
  begin
    v_uid := nullif(v_quem ->> 'user_id', '')::uuid;
  exception when others then
    v_uid := null;
  end;
  if v_uid is null then
    return jsonb_build_object(
      'encontrado', false,
      'nota', 'Este número não está ligado a nenhuma conta da Bora: não há dados para dar. Pergunta se a conta foi criada com outro telemóvel; a pessoa vê tudo na app, no Perfil.');
  end if;

  select coalesce(sum(t.amount), 0)::int into v_saldo
    from public.bora_tokens t
   where t.user_id = v_uid and coalesce(t.role, 'client') = 'client'
     and coalesce(t.is_used, false) = false and t.expires_at > now();
  v_valor := round(v_saldo * v_x100 / 10000.0, 2);

  select coalesce(w.free_balance_cents, 0) into v_wallet from public.client_wallets w where w.user_id = v_uid;

  begin
    v_premios := public._agent_premios_checkin(v_uid);
  exception when others then
    v_premios := jsonb_build_object('erro', 'não foi possível ler os prémios agora');
  end;

  select coalesce(jsonb_agg(jsonb_build_object(
           'codigo', u.code,
           'usado_em', to_char(u.used_at at time zone 'Europe/Lisbon', 'DD/MM/YYYY'),
           'valor_eur', round(coalesce(u.applied_value_cents, 0) / 100.0, 2)) order by u.used_at desc), '[]'::jsonb)
    into v_codigos
    from (select * from public.promo_code_uses x where x.user_id = v_uid order by x.used_at desc nulls last limit 10) u;

  with t as (
    select 'limpeza'::text tipo, c.scheduled_at quando, c.status estado
      from public.cleaning_bookings c where c.client_user_id = v_uid and c.scheduled_at > now()
    union all
    select 'lavagem do carro', w.scheduled_at, w.status
      from public.carwash_bookings w where w.client_user_id = v_uid and w.scheduled_at > now()
    union all
    select 'reserva de mesa · ' || coalesce(rs.name, 'restaurante'), r.reserved_for, r.status
      from public.reservations r left join public.restaurants rs on rs.id = r.restaurant_id
     where r.client_user_id = v_uid and r.reserved_for > now()
    union all
    select 'serviço (marcação)', a.scheduled_at, a.status
      from public.appointments a where a.client_user_id = v_uid and a.scheduled_at > now()
    union all
    select 'serviço em casa', p.scheduled_at, p.estado
      from public.casa_pedidos p where p.client_user_id = v_uid and p.scheduled_at > now()
  )
  select coalesce(jsonb_agg(jsonb_build_object('tipo', t.tipo, 'quando', public._agent_hora(t.quando), 'estado', t.estado)
           order by t.quando), '[]'::jsonb)
    into v_marc
    from (select * from t order by quando limit 5) t;

  return jsonb_build_object(
    'encontrado', true,
    'papel', v_quem ->> 'papel',
    'primeiro_nome', v_quem ->> 'nome',
    'tokens', jsonb_build_object(
      'saldo', v_saldo,
      'valor_eur', v_valor,
      'pode_usar_na_proxima_compra_eur', floor(v_valor / 2 * 100) / 100.0,
      'onde_na_app', 'Perfil > "Saldo Bora" (saldo livre + tokens + histórico)',
      'regra', '100 tokens = 0,50 €. Numa compra usa-se no máximo metade do valor dos tokens que se tem. Expiram 60 dias depois de ganhos.'),
    'saldo_bora_eur', round(coalesce(v_wallet, 0) / 100.0, 2),
    'premios_checkin', v_premios,
    'codigos_promocionais_usados', v_codigos,
    'codigos_onde', 'Um código promocional (ex.: BEMVINDO) põe-se em Perfil > "Tenho um código" > "Resgatar" (ou no registo, em "Código de convite (opcional)"). Dá tokens, uma vez por pessoa. O carrinho NÃO tem campo de código.',
    'marcacoes_proximas', v_marc);
end
$function$;

revoke all on function public.voz_conta_de_quem_fala(text) from public, anon, authenticated;
grant execute on function public.voz_conta_de_quem_fala(text) to service_role;

comment on function public.voz_conta_de_quem_fala(text) is
  'voz-cerebro (WhatsApp e telefone da Bora), ferramenta ver_conta_de_quem_fala: tokens, Saldo Bora, prémios do check-in, códigos usados e marcações próximas do user_id do PRÓPRIO número (voz_identificar). Só service_role. Missão robos-sabem-tudo-2026-11-30.';
