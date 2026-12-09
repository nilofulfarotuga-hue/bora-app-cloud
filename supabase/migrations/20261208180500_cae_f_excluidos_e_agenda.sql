-- Missão cae-cadastro-2026-12-08 · bloco F: quem fica fora dos avisos de prazo e a varredura diária.
-- Fora: as contas de administrador (o Danilo não é cobaia — erros-aprendidos 08/12 12:36) e a lista
-- regra_excluidos (editável no painel), que nasce com a conta-modelo da Barbearia Ouro e Prata (fora do Bora).

insert into public.prestador_regras_definicoes (chave, valor, descricao) values
  ('regra_excluidos', '["29979b9f-69d9-458c-ada8-c9bf45e59bd2"]'::jsonb,
   'Contas que não recebem avisos nem prazo da regra (ex.: Barbearia Ouro e Prata, fora do Bora). As contas de administrador ficam sempre de fora.')
on conflict (chave) do nothing;

create or replace function public._prestador_regra_excluido(p_uid uuid)
returns boolean
language sql
stable security definer
set search_path to 'public'
as $function$
  select coalesce(public._prestador_regra_def('regra_excluidos') ? p_uid::text, false)
      or exists (select 1 from auth.users u where u.id = p_uid
                  and (coalesce(u.raw_app_meta_data ->> 'role', '') = 'admin'
                       or lower(u.email) in ('nilofulfarotuga@gmail.com', 'nilofulfaro@gmail.com', 'boraappbora@gmail.com')));
$function$;

create or replace function public._prestador_regra_bloqueado(p_uid uuid)
returns boolean
language sql
stable security definer
set search_path to 'public'
as $function$
  select coalesce((select p.prazo_ate < current_date and p.resolvido_em is null
                          and jsonb_array_length(p.faltas) > 0
                     from public.prestador_regra_prazos p where p.user_id = p_uid), false)
     and not public.is_demo_user(p_uid)
     and not public._prestador_regra_excluido(p_uid);
$function$;

create or replace function public.prestador_regra_varrer(p_avisar boolean default true)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  u uuid;
  itens jsonb;
  v_faltas jsonb;
  p public.prestador_regra_prazos;
  v_prazo_dias int := coalesce((public._prestador_regra_def('atividade_codigo_prazo_dias') #>> '{}')::int, 30);
  v_dias int[] := coalesce((select array_agg(x::int) from jsonb_array_elements_text(public._prestador_regra_def('regra_lembretes_dias')) x), array[1,7,21,27]);
  v_antes int := coalesce((public._prestador_regra_def('regra_aviso_danilo_dias_antes') #>> '{}')::int, 3);
  v_dia int;
  v_lista text;
  v_nome text;
  n_avisos int := 0;
  n_fora int := 0;
  n_ok int := 0;
begin
  if coalesce(auth.role(), '') in ('anon', 'authenticated') and not public.is_admin() then
    raise exception 'sem_permissao' using errcode = '42501';
  end if;
  if not coalesce((public._prestador_regra_def('regra_varredura_ativa') #>> '{}')::boolean, true) then
    return jsonb_build_object('ok', true, 'parado', true);
  end if;

  for u in
    select distinct x.u from (
      select user_id as u from public.drivers where deleted_at is null and approval_status = 'approved' and coalesce(vehicle_type, '') <> 'carro_passageiros'
      union select user_id from public.cleaners where approval_status = 'approved'
      union select user_id from public.washers where approval_status = 'approved'
      union select user_id from public.service_providers where approval_status = 'approved'
      union select user_id from public.casa_profissionais where approval_status = 'approved'
      union select user_id from public.prestador_regra_prazos where resolvido_em is null
    ) x
    where x.u is not null and not public.is_demo_user(x.u) and not public._prestador_regra_excluido(x.u)
  loop
    itens := public._prestador_regra_itens(u);
    select coalesce(jsonb_agg(i), '[]'::jsonb) into v_faltas from jsonb_array_elements(itens) i where i ->> 'estado' = 'falta';
    select * into p from public.prestador_regra_prazos where user_id = u;

    if jsonb_array_length(v_faltas) = 0 or not public._prestador_regra_aprovado(u) then
      if found and p.resolvido_em is null then
        update public.prestador_regra_prazos set faltas = v_faltas, resolvido_em = now(), updated_at = now() where user_id = u;
      end if;
      n_ok := n_ok + 1;
      continue;
    end if;

    n_fora := n_fora + 1;
    if not found then
      insert into public.prestador_regra_prazos (user_id, faltas) values (u, v_faltas) returning * into p;
    elsif p.resolvido_em is not null then
      -- voltou a faltar alguma coisa (ex.: seguro caducou): novo prazo
      update public.prestador_regra_prazos set faltas = v_faltas, resolvido_em = null, primeiro_aviso_em = null,
             prazo_ate = null, lembretes_dias = '{}', danilo_avisado_em = null, bloqueado_desde = null, updated_at = now()
       where user_id = u returning * into p;
    else
      update public.prestador_regra_prazos set faltas = v_faltas, updated_at = now() where user_id = u returning * into p;
    end if;

    if not coalesce(p_avisar, true) then continue; end if;

    if p.primeiro_aviso_em is null then
      update public.prestador_regra_prazos set primeiro_aviso_em = now(), prazo_ate = current_date + v_prazo_dias, updated_at = now()
       where user_id = u returning * into p;
    end if;
    v_dia := (current_date - (p.primeiro_aviso_em at time zone 'Europe/Lisbon')::date) + 1;
    select string_agg('- ' || (i ->> 'rotulo') || coalesce(': ' || nullif(i ->> 'detalhe', ''), ''), E'\n') into v_lista
      from jsonb_array_elements(v_faltas) i;

    if v_dia = any(v_dias) and not (v_dia = any(p.lembretes_dias)) and p.prazo_ate >= current_date then
      perform public._provider_atividade_avisar(u,
        case when v_dia = 1 then 'A tua conta precisa de documentos' else 'Lembrete: faltam documentos na tua conta' end,
        'A lei pede: ' || (select string_agg(i ->> 'rotulo', ', ') from jsonb_array_elements(v_faltas) i)
        || '. Tens até ' || to_char(p.prazo_ate, 'DD/MM/YYYY') || '. Toca aqui para enviar em "O que falta na tua conta".');
      perform public._robo_documentos_email(u, 'Bora: documentos em falta na tua conta (até ' || to_char(p.prazo_ate, 'DD/MM/YYYY') || ')',
        E'Olá!\n\nPara continuares a trabalhar na Bora, a lei pede estes documentos:\n' || v_lista
        || E'\n\nTens até ' || to_char(p.prazo_ate, 'DD/MM/YYYY')
        || E'. Abre a app Bora, vai a "O que falta na tua conta" e envia cada um. Depois desta data, sem os documentos, a conta fica sem poder ficar online.\n\nEquipa Bora');
      update public.prestador_regra_prazos set lembretes_dias = array_append(lembretes_dias, v_dia), updated_at = now() where user_id = u;
      n_avisos := n_avisos + 1;
    end if;

    if p.prazo_ate - current_date <= v_antes and p.prazo_ate >= current_date and p.danilo_avisado_em is null then
      v_nome := coalesce(public._robo_documentos_nome_conta(u), 'Um prestador');
      insert into public.lembretes_danilo (texto, link, quando, origem, urgente)
      values (v_nome || ': o prazo dos documentos acaba a ' || to_char(p.prazo_ate, 'DD/MM/YYYY') || '. Falta: '
              || (select string_agg(i ->> 'rotulo', ', ') from jsonb_array_elements(v_faltas) i) || '.',
              u::text, now(), 'regra-prazo-documentos', false);
      perform public.notify_admin_urgent_push('regra_prazo_documentos',
        v_nome || E': prazo dos documentos acaba a ' || to_char(p.prazo_ate, 'DD/MM/YYYY'),
        'prestador_regra_prazos', u::text, jsonb_build_object('user_id', u), '/admin/codigos-atividade');
      update public.prestador_regra_prazos set danilo_avisado_em = now() where user_id = u;
    end if;

    if p.prazo_ate < current_date and p.bloqueado_desde is null then
      update public.prestador_regra_prazos set bloqueado_desde = now() where user_id = u;
      perform public._provider_atividade_avisar(u, 'Não podes ficar online',
        'O prazo para enviares os documentos acabou. Envia o que falta em "O que falta na tua conta" e voltas a poder trabalhar.');
    end if;
  end loop;

  insert into public.e2e_log (fluxo, passo, estado, detalhe, device)
  values ('regra-prazo-documentos', 'varrer', 'ok', 'fora=' || n_fora || ' ok=' || n_ok || ' avisos=' || n_avisos
          || ' avisar=' || coalesce(p_avisar, true), 'servidor');
  return jsonb_build_object('ok', true, 'fora_da_regra', n_fora, 'em_regra', n_ok, 'avisos', n_avisos);
end $function$;

-- As excluídas que já tinham linha ficam resolvidas (não se apaga nada).
update public.prestador_regra_prazos set resolvido_em = now(), updated_at = now()
 where resolvido_em is null and public._prestador_regra_excluido(user_id);

-- Todos os dias às 10:13 (UTC; 10:13 em Lisboa no inverno).
select cron.schedule('prestador-regra-prazos', '13 10 * * *', $$select public.prestador_regra_varrer(true)$$);
