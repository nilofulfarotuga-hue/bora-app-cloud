-- Missão loja-semanal-terca-2026-12-13, parte 3: rota de terça (B3), avisos (B4), painel admin (B7),
-- painel do parceiro e cartão do estafeta. Ganho da rota pela tabela da loja (1=3 € 2=4 € 3=6 € 4=8 €,
-- +2 € por cada a mais; autorização do Danilo no texto da missão). Com menos de rota_minimo_estafeta (3)
-- encomendas, ou se forem pedidos de teste, entrega o Danilo (danilo_user_id) sem ganho de estafeta.
-- Os pedidos passam ao estafeta pelo caminho oficial ops_reassign_order (com motivo e agente).

create or replace function public._es_admin_guard()
returns record language plpgsql stable security definer set search_path to 'public' as $$
declare r record;
begin
  if not public.is_admin() then
    raise exception 'ADMIN_ONLY: só o painel admin pode fazer isto.' using errcode = '42501';
  end if;
  select auth.uid() as admin_id, coalesce(auth.jwt()->>'email', '') as admin_email into r;
  return r;
end $$;

-- Passa um pedido de terça a um estafeta (ou ao Danilo) pelo caminho oficial.
create or replace function public._es_atribuir_pedido(p_order text, p_driver uuid, p_motivo text)
returns jsonb language plpgsql volatile security definer set search_path to 'public' as $$
declare v_st text; v_res jsonb;
begin
  select status into v_st from public.orders where id = p_order for update;
  if v_st is null then return jsonb_build_object('ok', false, 'error', 'pedido_nao_encontrado'); end if;
  if v_st in ('delivered', 'cancelled', 'rejected') then
    return jsonb_build_object('ok', false, 'error', 'pedido_ja_terminal', 'status', v_st);
  end if;
  perform set_config('app.entrega_semanal_rota', 'on', true);
  if v_st = 'created' then
    update public.orders set status = 'preparing' where id = p_order;
  end if;
  if v_st in ('created', 'preparing') then
    update public.orders set status = 'callingDriver' where id = p_order;
  end if;
  v_res := public.ops_reassign_order(p_order, p_driver::text, p_motivo, 'entrega-semanal', true);
  perform set_config('app.entrega_semanal_rota', '', true);
  return v_res;
end $$;

-- Reparte o ganho total da rota pelos pedidos (cêntimo a cêntimo) depois de todos atribuídos.
create or replace function public._es_definir_ganhos(p_rota uuid)
returns void language plpgsql volatile security definer set search_path to 'public' as $$
declare r record; v_n int; v_base int; v_resto int; v_i int := 0; o record;
begin
  select * into r from public.entrega_semanal_rotas where id = p_rota;
  select count(*) into v_n from public.pedido_entrega_semanal s join public.orders x on x.id = s.order_id
   where s.rota_id = p_rota and x.status not in ('cancelled', 'rejected');
  if v_n = 0 then return; end if;
  v_base := r.ganho_total_cents / v_n;
  v_resto := r.ganho_total_cents - v_base * v_n;
  perform set_config('app.financial_bypass', 'true', true);
  for o in select s.order_id from public.pedido_entrega_semanal s join public.orders x on x.id = s.order_id
            where s.rota_id = p_rota and x.status not in ('cancelled', 'rejected') order by s.inicio, s.order_id loop
    update public.orders
       set driver_earnings = round((v_base + case when v_i < v_resto then 1 else 0 end) / 100.0, 2)
     where id = o.order_id and status not in ('delivered');
    v_i := v_i + 1;
  end loop;
  perform set_config('app.financial_bypass', 'false', true);
end $$;

create or replace function public._es_lista_texto(p_rid text, p_data date, p_moradas boolean default false)
returns text language plpgsql stable security definer set search_path to 'public' as $$
declare v text := ''; j record; o record; v_n int := 0;
begin
  for j in select s.janela_id, max(s.janela_nome) nome, min(s.inicio) ini, max(s.fim) fim, count(*) n
             from public.pedido_entrega_semanal s join public.orders x on x.id = s.order_id
            where s.restaurant_id = p_rid and s.data_entrega = p_data and s.modo = 'terca'
              and x.status not in ('cancelled', 'rejected')
            group by s.janela_id order by min(s.inicio) loop
    v := v || E'\n' || coalesce(j.nome, j.janela_id) || ' ('
           || to_char(j.ini at time zone 'Europe/Lisbon', 'HH24:MI') || '-'
           || to_char(j.fim at time zone 'Europe/Lisbon', 'HH24:MI') || '): ' || j.n;
    v_n := v_n + j.n;
    if p_moradas then
      for o in select x.customer_name, x.dropoff_address, x.client_phone, x.is_test_order, x.price, x.payment_method
                 from public.pedido_entrega_semanal s join public.orders x on x.id = s.order_id
                where s.restaurant_id = p_rid and s.data_entrega = p_data and s.janela_id = j.janela_id
                  and s.modo = 'terca' and x.status not in ('cancelled', 'rejected')
                order by x.created_at loop
        v := v || E'\n  · ' || coalesce(o.customer_name, 'Cliente') || ' — ' || coalesce(o.dropoff_address, '?')
               || coalesce(' — ' || o.client_phone, '')
               || case when o.payment_method = 'cash' then ' — dinheiro ' || to_char(o.price, 'FM990D00') || ' €' else '' end
               || case when o.is_test_order then ' (teste)' else '' end;
      end loop;
    end if;
  end loop;
  if v_n = 0 then return 'Sem encomendas.'; end if;
  return 'Total: ' || v_n || v;
end $$;

create or replace function public._es_avisar(p_rid text, p_data date, p_motivo text, p_moradas boolean default false)
returns void language plpgsql volatile security definer set search_path to 'public' as $$
declare v_nome text;
begin
  select name into v_nome from public.restaurants where id = p_rid;
  perform public.notify_admin_urgent_push(
    'entrega_semanal',
    coalesce(v_nome, p_rid) || ' — ' || public._es_rotulo_data(p_data) || E'\n'
      || p_motivo || E'\n' || public._es_lista_texto(p_rid, p_data, p_moradas),
    'restaurant', p_rid,
    jsonb_build_object('data', p_data, 'motivo', p_motivo, 'push_ref', 'entrega_semanal_' || p_rid),
    '/admin/entregas-semanais');
exception when others then
  raise warning '_es_avisar falhou (%): %', p_rid, sqlerrm;
end $$;

-- Dá a rota a alguém (Danilo ou estafeta): atribui todos os pedidos, fixa o ganho e avisa.
create or replace function public._es_rota_entregar_a(p_rota uuid, p_driver uuid, p_por text)
returns jsonb language plpgsql volatile security definer set search_path to 'public' as $$
declare
  r record; c record; o record; v_res jsonb; v_falhas jsonb := '[]'::jsonb; v_n int; v_danilo boolean;
  v_primeiro text; v_nome text;
begin
  select * into r from public.entrega_semanal_rotas where id = p_rota for update;
  if r.id is null then return jsonb_build_object('ok', false, 'error', 'rota_nao_encontrada'); end if;
  select * into c from public.loja_entrega_semanal where restaurant_id = r.restaurant_id;
  v_danilo := p_driver = c.danilo_user_id;

  for o in select s.order_id, x.status, x.assigned_driver_id
             from public.pedido_entrega_semanal s join public.orders x on x.id = s.order_id
            where s.rota_id = p_rota and x.status not in ('cancelled', 'rejected', 'delivered')
            order by s.inicio, s.order_id loop
    v_primeiro := coalesce(v_primeiro, o.order_id);
    if o.assigned_driver_id is distinct from p_driver::text or o.status not in ('driverAccepted', 'pickedUp', 'onTheWay') then
      v_res := public._es_atribuir_pedido(o.order_id, p_driver,
                 'Entrega semanal ' || r.data_entrega || ' ' || r.janela_id || ' (' || p_por || ')');
      if not coalesce((v_res->>'ok')::boolean, false) then
        v_falhas := v_falhas || jsonb_build_array(jsonb_build_object('pedido', o.order_id, 'resultado', v_res));
      end if;
    end if;
  end loop;

  select count(*) into v_n from public.pedido_entrega_semanal s join public.orders x on x.id = s.order_id
   where s.rota_id = p_rota and x.status not in ('cancelled', 'rejected');
  update public.entrega_semanal_rotas
     set estado = 'atribuida', responsavel = case when v_danilo then 'danilo' else 'estafeta' end,
         estafeta_user_id = p_driver, n_pedidos = v_n,
         ganho_total_cents = case when v_danilo then 0 else public._es_ganho_rota_cents(c.rota_tabela, v_n) end,
         atribuida_em = now(), atribuida_por = p_por
   where id = p_rota;
  perform public._es_definir_ganhos(p_rota);

  select name into v_nome from public.restaurants where id = r.restaurant_id;
  if v_danilo then
    perform public._es_avisar(r.restaurant_id, r.data_entrega,
      'A rota da janela ' || r.janela_id || ' é tua (' || v_n || ' encomenda(s)' ||
      case when r.teste then ', teste' else '' end || ').', true);
  elsif v_primeiro is not null then
    begin
      perform public._notify_driver_assigned_http(p_driver::text, v_primeiro, 'rota_semanal',
        '📦 Rota de terça atribuída',
        'Levantas em ' || coalesce(v_nome, 'loja') || ' e entregas ' || v_n || ' encomenda(s). Ganho: '
          || to_char(public._es_ganho_rota_cents(c.rota_tabela, v_n) / 100.0, 'FM990D00') || ' €.');
    exception when others then null;
    end;
  end if;
  return jsonb_build_object('ok', jsonb_array_length(v_falhas) = 0, 'rota', p_rota, 'n_pedidos', v_n,
                            'responsavel', case when v_danilo then 'danilo' else 'estafeta' end, 'falhas', v_falhas);
end $$;

-- Cron de 5 em 5 minutos: junta os pedidos de cada janela e decide quem entrega.
create or replace function public.entrega_semanal_rotas_processar()
returns jsonb language plpgsql volatile security definer set search_path to 'public' as $$
declare
  c record; g record; r record; v_n int; v_feitas int := 0; d record; v_nome text;
begin
  for c in select * from public.loja_entrega_semanal where ligado loop
    select name into v_nome from public.restaurants where id = c.restaurant_id;

    -- Ofertas que ninguém aceitou a tempo: vão para o Danilo.
    for r in select * from public.entrega_semanal_rotas
              where restaurant_id = c.restaurant_id and estado = 'oferecida' and oferta_expira_em < now() loop
      perform public._es_rota_entregar_a(r.id, c.danilo_user_id, 'ninguém aceitou a oferta');
      v_feitas := v_feitas + 1;
    end loop;

    for g in select s.data_entrega, s.janela_id, s.teste, min(s.inicio) ini
               from public.pedido_entrega_semanal s join public.orders x on x.id = s.order_id
              where s.restaurant_id = c.restaurant_id and s.modo = 'terca' and s.rota_id is null
                and x.status in ('created', 'preparing')
                and (x.payment_status = 'paid' or x.payment_method = 'cash')
                and now() >= s.inicio - make_interval(mins => c.rota_antecedencia_min)
                and now() < s.fim
              group by s.data_entrega, s.janela_id, s.teste loop
      insert into public.entrega_semanal_rotas (restaurant_id, data_entrega, janela_id, teste)
      values (c.restaurant_id, g.data_entrega, g.janela_id, g.teste)
      on conflict (restaurant_id, data_entrega, janela_id, teste) do nothing;
      select * into r from public.entrega_semanal_rotas
       where restaurant_id = c.restaurant_id and data_entrega = g.data_entrega
         and janela_id = g.janela_id and teste = g.teste for update;

      update public.pedido_entrega_semanal s set rota_id = r.id
        from public.orders x
       where x.id = s.order_id and s.restaurant_id = c.restaurant_id and s.modo = 'terca' and s.rota_id is null
         and s.data_entrega = g.data_entrega and s.janela_id = g.janela_id and s.teste = g.teste
         and x.status in ('created', 'preparing')
         and (x.payment_status = 'paid' or x.payment_method = 'cash');

      select count(*) into v_n from public.pedido_entrega_semanal s join public.orders x on x.id = s.order_id
       where s.rota_id = r.id and x.status not in ('cancelled', 'rejected');

      if r.estado = 'aberta' then
        if g.teste or v_n < c.rota_minimo_estafeta then
          perform public._es_rota_entregar_a(r.id, c.danilo_user_id,
            case when g.teste then 'pedidos de teste' else 'menos de ' || c.rota_minimo_estafeta || ' encomendas' end);
        else
          update public.entrega_semanal_rotas
             set estado = 'oferecida', n_pedidos = v_n,
                 ganho_total_cents = public._es_ganho_rota_cents(c.rota_tabela, v_n),
                 oferecida_em = now(),
                 oferta_expira_em = greatest(now() + interval '10 minutes', g.ini - interval '15 minutes')
           where id = r.id;
          for d in select dr.user_id from public.drivers dr
                    where dr.approval_status = 'approved' and dr.user_id is not null
                      and not coalesce(dr.is_banned, false)
                      and (dr.banned_until is null or dr.banned_until < now())
                    limit 60 loop
            begin
              perform public._notify_driver_assigned_http(d.user_id::text, null, 'rota_semanal_oferta',
                '📦 Rota de terça disponível',
                coalesce(v_nome, 'Loja') || ': ' || v_n || ' entregas na janela ' || g.janela_id || '. Ganho '
                  || to_char(public._es_ganho_rota_cents(c.rota_tabela, v_n) / 100.0, 'FM990D00')
                  || ' €. Abre a app para aceitar.');
            exception when others then null;
            end;
          end loop;
        end if;
      elsif r.estado = 'oferecida' then
        update public.entrega_semanal_rotas
           set n_pedidos = v_n, ganho_total_cents = public._es_ganho_rota_cents(c.rota_tabela, v_n)
         where id = r.id;
      elsif r.estado = 'atribuida' and r.estafeta_user_id is not null then
        perform public._es_rota_entregar_a(r.id, r.estafeta_user_id, 'encomenda nova na rota');
      end if;
      v_feitas := v_feitas + 1;
    end loop;

    -- Rotas com tudo entregue.
    update public.entrega_semanal_rotas t set estado = 'entregue', entregue_em = now()
     where t.restaurant_id = c.restaurant_id and t.estado = 'atribuida'
       and not exists (select 1 from public.pedido_entrega_semanal s join public.orders x on x.id = s.order_id
                        where s.rota_id = t.id and x.status not in ('delivered', 'cancelled', 'rejected'));
  end loop;
  return jsonb_build_object('ok', true, 'rotas_tratadas', v_feitas);
end $$;

-- Avisos ao Danilo: segunda 09:00 (lista da semana) e no dia da entrega de manhã (moradas e janelas).
create or replace function public.entrega_semanal_avisos_cron()
returns jsonb language plpgsql volatile security definer set search_path to 'public' as $$
declare
  c record; v_agora timestamp := now() at time zone 'Europe/Lisbon'; v_hoje date; v_data date;
  v_chave text; v_enviados int := 0;
begin
  v_hoje := v_agora::date;
  for c in select * from public.loja_entrega_semanal where ligado loop
    v_data := v_hoje + ((c.dia_semana - extract(isodow from v_hoje)::int + 7) % 7);
    if extract(isodow from v_hoje) = 1 and extract(hour from v_agora) between 9 and 11
       and v_data <> v_hoje and public._es_corte(c.restaurant_id, v_data) < now() then
      v_chave := 'segunda:' || c.restaurant_id || ':' || v_data;
      insert into public.entrega_semanal_avisos (chave) values (v_chave) on conflict do nothing;
      if found then
        perform public._es_avisar(c.restaurant_id, v_data, 'Lista da semana (o corte já passou).', false);
        v_enviados := v_enviados + 1;
      end if;
    end if;
    if extract(isodow from v_hoje) = c.dia_semana and extract(hour from v_agora) between 8 and 11
       and exists (select 1 from public.pedido_entrega_semanal s join public.orders x on x.id = s.order_id
                    where s.restaurant_id = c.restaurant_id and s.data_entrega = v_hoje and s.modo = 'terca'
                      and x.status not in ('cancelled', 'rejected')) then
      v_chave := 'dia:' || c.restaurant_id || ':' || v_hoje;
      insert into public.entrega_semanal_avisos (chave) values (v_chave) on conflict do nothing;
      if found then
        perform public._es_avisar(c.restaurant_id, v_hoje, 'Hoje há entregas. Moradas e janelas:', true);
        v_enviados := v_enviados + 1;
      end if;
    end if;
  end loop;
  return jsonb_build_object('ok', true, 'enviados', v_enviados);
end $$;

-- Encomenda nova depois do corte (ou rápida): avisa o Danilo logo.
create or replace function public._pedido_entrega_semanal_aviso()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare v_semana date; v_hoje date := (now() at time zone 'Europe/Lisbon')::date; c record; v_nome text;
begin
  select * into c from public.loja_entrega_semanal where restaurant_id = NEW.restaurant_id;
  if c.restaurant_id is null then return NEW; end if;
  if NEW.modo = 'rapida' then
    select name into v_nome from public.restaurants where id = NEW.restaurant_id;
    perform public.notify_admin_urgent_push('entrega_semanal_rapida',
      coalesce(v_nome, NEW.restaurant_id) || E' — entrega rápida\nEncomenda nova para entregar até 1 hora'
        || case when NEW.teste then ' (teste)' else '' end || '. Vai pelo despacho normal.',
      'restaurant', NEW.restaurant_id, jsonb_build_object('order_id', NEW.order_id), '/admin/entregas-semanais');
    return NEW;
  end if;
  v_semana := v_hoje + ((c.dia_semana - extract(isodow from v_hoje)::int + 7) % 7);
  if public._es_corte(NEW.restaurant_id, v_semana) < now() then
    perform public._es_avisar(NEW.restaurant_id, NEW.data_entrega,
      'Encomenda nova depois do corte' || case when NEW.movido_do_dia is not null
        then ' (passou de ' || public._es_rotulo_data(NEW.movido_do_dia) || ')' else '' end || '.', false);
  end if;
  return NEW;
exception when others then
  raise warning '_pedido_entrega_semanal_aviso: %', sqlerrm;
  return NEW;
end $$;
drop trigger if exists trg_pedido_entrega_semanal_aviso on public.pedido_entrega_semanal;
create trigger trg_pedido_entrega_semanal_aviso after insert on public.pedido_entrega_semanal
  for each row execute function public._pedido_entrega_semanal_aviso();

-- ===== Estafeta: ver e aceitar a rota ======================================================================
create or replace function public.estafeta_rotas_semanais()
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null or not exists (select 1 from public.drivers d where d.user_id = v_uid
                                   and d.approval_status = 'approved' and not coalesce(d.is_banned, false)) then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', t.id, 'loja', rs.name, 'morada_loja', rs.address, 'data', t.data_entrega,
      'rotulo', public._es_rotulo_data(t.data_entrega), 'janela', coalesce(j->>'nome', t.janela_id),
      'inicio', j->>'inicio', 'fim', j->>'fim', 'n_pedidos', t.n_pedidos,
      'ganho', round(t.ganho_total_cents / 100.0, 2), 'estado', t.estado,
      'minha', t.estafeta_user_id = v_uid, 'expira_em', t.oferta_expira_em) order by t.data_entrega, j->>'inicio')
      from public.entrega_semanal_rotas t
      join public.restaurants rs on rs.id = t.restaurant_id
      left join lateral (select public._es_janela(t.restaurant_id, t.janela_id) j) jj on true
     where not t.teste
       and ((t.estado = 'oferecida' and t.oferta_expira_em > now())
            or (t.estado = 'atribuida' and t.estafeta_user_id = v_uid))), '[]'::jsonb);
end $$;

create or replace function public.estafeta_rota_semanal_aceitar(p_rota uuid)
returns jsonb language plpgsql volatile security definer set search_path to 'public' as $$
declare v_uid uuid := auth.uid(); r record; v_res jsonb;
begin
  if v_uid is null or not exists (select 1 from public.drivers d where d.user_id = v_uid
                                   and d.approval_status = 'approved' and not coalesce(d.is_banned, false)) then
    return jsonb_build_object('ok', false, 'error', 'estafeta_nao_aprovado');
  end if;
  select * into r from public.entrega_semanal_rotas where id = p_rota for update;
  if r.id is null or r.teste then return jsonb_build_object('ok', false, 'error', 'rota_nao_encontrada'); end if;
  if r.estado <> 'oferecida' or r.oferta_expira_em < now() then
    return jsonb_build_object('ok', false, 'error', 'rota_ja_atribuida');
  end if;
  v_res := public._es_rota_entregar_a(p_rota, v_uid, 'estafeta aceitou na app');
  return v_res || jsonb_build_object('ganho', (select round(ganho_total_cents / 100.0, 2)
                                                 from public.entrega_semanal_rotas where id = p_rota));
end $$;

-- ===== Parceiro: lista da semana no painel (só se avisar_parceiro) ========================================
create or replace function public.parceiro_entregas_semanais(p_restaurant_id text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare c record;
begin
  if not (public.is_admin() or exists (select 1 from public.restaurants r
                                        where r.id = p_restaurant_id and r.user_id = auth.uid())) then
    return jsonb_build_object('ok', false, 'error', 'sem_acesso');
  end if;
  select * into c from public.loja_entrega_semanal where restaurant_id = p_restaurant_id and ligado;
  if c.restaurant_id is null or not c.avisar_parceiro then
    return jsonb_build_object('ok', true, 'ligado', false, 'pedidos', '[]'::jsonb);
  end if;
  return jsonb_build_object('ok', true, 'ligado', true, 'pedidos', coalesce((
    select jsonb_agg(jsonb_build_object(
      'order_id', s.order_id, 'data', s.data_entrega,
      'rotulo', case when s.modo = 'rapida' then 'Entrega rápida' else public._es_rotulo_data(s.data_entrega) end,
      'janela', s.janela_nome, 'modo', s.modo, 'cliente', split_part(coalesce(x.customer_name, ''), ' ', 1),
      'items', x.items, 'subtotal', x.subtotal, 'estado', x.status, 'teste', s.teste)
      order by s.data_entrega nulls first, s.inicio)
      from public.pedido_entrega_semanal s join public.orders x on x.id = s.order_id
     where s.restaurant_id = p_restaurant_id and x.status not in ('cancelled', 'rejected')
       and (s.data_entrega is null or s.data_entrega >= (now() at time zone 'Europe/Lisbon')::date - 7)
       and x.created_at > now() - interval '21 days'), '[]'::jsonb));
end $$;

-- ===== Painel admin (PT-BR) ===============================================================================
create or replace function public.admin_entrega_semanal_configs()
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
begin
  perform public._es_admin_guard();
  return coalesce((select jsonb_agg(to_jsonb(c) || jsonb_build_object('loja', r.name, 'is_partner', r.is_partner,
                                    'coming_soon', r.coming_soon, 'escondida', r.so_lista_permissao,
                                    'iban_preenchido', coalesce(r.iban, '') <> '') order by r.name)
                     from public.loja_entrega_semanal c join public.restaurants r on r.id = c.restaurant_id), '[]'::jsonb);
end $$;

create or replace function public.admin_entrega_semanal_config_guardar(p_restaurant_id text, p_cfg jsonb)
returns jsonb language plpgsql volatile security definer set search_path to 'public' as $$
declare a record; v_antes jsonb; v_depois jsonb; j jsonb; k text;
begin
  select * into a from public._es_admin_guard() as (admin_id uuid, admin_email text);
  if not exists (select 1 from public.restaurants where id = p_restaurant_id) then
    return jsonb_build_object('ok', false, 'error', 'loja_nao_encontrada');
  end if;
  for k in select jsonb_object_keys(coalesce(p_cfg, '{}'::jsonb)) loop
    if k not in ('ligado','dia_semana','janelas','corte_dia','corte_hora','taxa_entrega_cents','taxa_servico_cents',
                 'entrega_rapida_ligada','taxa_rapida_cents','ganho_rapida_cents','rota_tabela','rota_minimo_estafeta',
                 'rota_antecedencia_min','danilo_user_id','avisar_parceiro','loja_da_bora') then
      return jsonb_build_object('ok', false, 'error', 'campo_desconhecido', 'campo', k);
    end if;
  end loop;
  if p_cfg ? 'janelas' then
    if jsonb_typeof(p_cfg->'janelas') <> 'array' or jsonb_array_length(p_cfg->'janelas') = 0 then
      return jsonb_build_object('ok', false, 'error', 'janelas_invalidas');
    end if;
    for j in select e.value from jsonb_array_elements(p_cfg->'janelas') e loop
      if coalesce(j->>'id', '') = '' or coalesce(j->>'nome', '') = ''
         or coalesce(j->>'inicio', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
         or coalesce(j->>'fim', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
         or (j->>'fim')::time <= (j->>'inicio')::time then
        return jsonb_build_object('ok', false, 'error', 'janela_invalida', 'janela', j);
      end if;
    end loop;
  end if;
  if p_cfg ? 'rota_tabela' and jsonb_typeof(p_cfg->'rota_tabela') <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'tabela_invalida');
  end if;
  if p_cfg ? 'danilo_user_id' and not exists (select 1 from public.drivers d
       where d.user_id = (p_cfg->>'danilo_user_id')::uuid and d.approval_status = 'approved') then
    return jsonb_build_object('ok', false, 'error', 'estafeta_do_danilo_nao_aprovado');
  end if;

  select to_jsonb(c) into v_antes from public.loja_entrega_semanal c where restaurant_id = p_restaurant_id;
  insert into public.loja_entrega_semanal (restaurant_id) values (p_restaurant_id) on conflict do nothing;
  update public.loja_entrega_semanal c set
    ligado = coalesce((p_cfg->>'ligado')::boolean, c.ligado),
    dia_semana = coalesce((p_cfg->>'dia_semana')::smallint, c.dia_semana),
    janelas = coalesce(p_cfg->'janelas', c.janelas),
    corte_dia = coalesce((p_cfg->>'corte_dia')::smallint, c.corte_dia),
    corte_hora = coalesce((p_cfg->>'corte_hora')::time, c.corte_hora),
    taxa_entrega_cents = coalesce((p_cfg->>'taxa_entrega_cents')::int, c.taxa_entrega_cents),
    taxa_servico_cents = coalesce((p_cfg->>'taxa_servico_cents')::int, c.taxa_servico_cents),
    entrega_rapida_ligada = coalesce((p_cfg->>'entrega_rapida_ligada')::boolean, c.entrega_rapida_ligada),
    taxa_rapida_cents = coalesce((p_cfg->>'taxa_rapida_cents')::int, c.taxa_rapida_cents),
    ganho_rapida_cents = coalesce((p_cfg->>'ganho_rapida_cents')::int, c.ganho_rapida_cents),
    rota_tabela = coalesce(p_cfg->'rota_tabela', c.rota_tabela),
    rota_minimo_estafeta = coalesce((p_cfg->>'rota_minimo_estafeta')::int, c.rota_minimo_estafeta),
    rota_antecedencia_min = coalesce((p_cfg->>'rota_antecedencia_min')::int, c.rota_antecedencia_min),
    danilo_user_id = coalesce((p_cfg->>'danilo_user_id')::uuid, c.danilo_user_id),
    avisar_parceiro = coalesce((p_cfg->>'avisar_parceiro')::boolean, c.avisar_parceiro),
    loja_da_bora = coalesce((p_cfg->>'loja_da_bora')::boolean, c.loja_da_bora),
    atualizado_em = now(), atualizado_por = a.admin_email
  where c.restaurant_id = p_restaurant_id;
  select to_jsonb(c) into v_depois from public.loja_entrega_semanal c where restaurant_id = p_restaurant_id;

  insert into public.admin_audit_log (admin_id, admin_email, action, entity_type, entity_id_text, details)
  values (a.admin_id, a.admin_email, 'entrega_semanal_config', 'restaurant', p_restaurant_id,
          jsonb_build_object('antes', v_antes, 'depois', v_depois));
  return jsonb_build_object('ok', true, 'config', v_depois);
end $$;

create or replace function public.admin_entrega_semanal_pedidos(p_restaurant_id text default null, p_desde date default null)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
begin
  perform public._es_admin_guard();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'order_id', s.order_id, 'restaurant_id', s.restaurant_id, 'loja', r.name, 'modo', s.modo,
      'data', s.data_entrega, 'rotulo', case when s.modo = 'rapida' then 'Entrega rápida' else public._es_rotulo_data(s.data_entrega) end,
      'janela_id', s.janela_id, 'janela', s.janela_nome, 'inicio', s.inicio, 'fim', s.fim,
      'cliente', x.customer_name, 'telefone', x.client_phone, 'morada', x.dropoff_address,
      'items', x.items, 'subtotal', x.subtotal, 'entrega', x.delivery_fee, 'servico', x.service_fee,
      'total', x.price, 'pagamento', x.payment_method, 'pago', x.payment_status, 'estado', x.status,
      'estafeta', x.assigned_driver_id, 'estafeta_nome', (select d.name from public.drivers d where d.user_id::text = x.assigned_driver_id limit 1),
      'ganho_estafeta', x.driver_earnings, 'rota_id', s.rota_id, 'rota_estado', t.estado,
      'rota_responsavel', t.responsavel, 'teste', s.teste, 'movido_do_dia', s.movido_do_dia, 'criado_em', x.created_at)
      order by s.data_entrega nulls first, s.inicio nulls first, x.created_at)
      from public.pedido_entrega_semanal s
      join public.orders x on x.id = s.order_id
      join public.restaurants r on r.id = s.restaurant_id
      left join public.entrega_semanal_rotas t on t.id = s.rota_id
     where (p_restaurant_id is null or s.restaurant_id = p_restaurant_id)
       and (p_desde is null or coalesce(s.data_entrega, (x.created_at at time zone 'Europe/Lisbon')::date) >= p_desde)), '[]'::jsonb);
end $$;

-- Atribuir a rota de uma janela à mão (ao Danilo se p_driver_user_id for null).
create or replace function public.admin_entrega_semanal_atribuir(
  p_restaurant_id text, p_data date, p_janela text, p_driver_user_id uuid default null, p_teste boolean default false)
returns jsonb language plpgsql volatile security definer set search_path to 'public' as $$
declare a record; c record; r record; v_driver uuid; v_res jsonb;
begin
  select * into a from public._es_admin_guard() as (admin_id uuid, admin_email text);
  select * into c from public.loja_entrega_semanal where restaurant_id = p_restaurant_id;
  if c.restaurant_id is null then return jsonb_build_object('ok', false, 'error', 'loja_sem_entrega_semanal'); end if;
  v_driver := coalesce(p_driver_user_id, c.danilo_user_id);
  if not exists (select 1 from public.drivers d where d.user_id = v_driver and d.approval_status = 'approved') then
    return jsonb_build_object('ok', false, 'error', 'estafeta_nao_aprovado');
  end if;
  insert into public.entrega_semanal_rotas (restaurant_id, data_entrega, janela_id, teste)
  values (p_restaurant_id, p_data, p_janela, p_teste) on conflict do nothing;
  select * into r from public.entrega_semanal_rotas
   where restaurant_id = p_restaurant_id and data_entrega = p_data and janela_id = p_janela and teste = p_teste;
  update public.pedido_entrega_semanal s set rota_id = r.id
    from public.orders x
   where x.id = s.order_id and s.restaurant_id = p_restaurant_id and s.modo = 'terca'
     and s.data_entrega = p_data and s.janela_id = p_janela and s.teste = p_teste
     and (s.rota_id is null or s.rota_id = r.id)
     and x.status not in ('cancelled', 'rejected', 'delivered')
     and (x.payment_status = 'paid' or x.payment_method = 'cash');
  v_res := public._es_rota_entregar_a(r.id, v_driver, 'admin:' || a.admin_email);
  insert into public.admin_audit_log (admin_id, admin_email, action, entity_type, entity_id_text, details)
  values (a.admin_id, a.admin_email, 'entrega_semanal_atribuir', 'restaurant', p_restaurant_id,
          jsonb_build_object('data', p_data, 'janela', p_janela, 'estafeta', v_driver, 'resultado', v_res));
  return v_res;
end $$;

-- Marcar entregue (o estafeta/Danilo entregou e esqueceu-se do código).
create or replace function public.admin_entrega_semanal_marcar_entregue(p_order_id text, p_motivo text default null)
returns jsonb language plpgsql volatile security definer set search_path to 'public' as $$
declare a record; v_st text; v_res jsonb; v_motivo text;
begin
  select * into a from public._es_admin_guard() as (admin_id uuid, admin_email text);
  if not exists (select 1 from public.pedido_entrega_semanal where order_id = p_order_id) then
    return jsonb_build_object('ok', false, 'error', 'nao_e_entrega_semanal');
  end if;
  v_motivo := coalesce(nullif(btrim(p_motivo), ''), 'Entrega semanal entregue (painel)');
  select status into v_st from public.orders where id = p_order_id;
  if v_st in ('created', 'preparing', 'callingDriver') then
    return jsonb_build_object('ok', false, 'error', 'atribua_a_rota_primeiro', 'status', v_st);
  end if;
  if v_st = 'driverAccepted' then
    v_res := public.admin_estafeta_avancar(p_order_id, 'pickedUp', v_motivo);
    if not coalesce((v_res->>'ok')::boolean, false) then return v_res; end if;
    v_st := 'pickedUp';
  end if;
  if v_st in ('pickedUp', 'onTheWay') then
    v_res := public.admin_marcar_entregue_sem_codigo(p_order_id, v_motivo);
    return coalesce(v_res, '{}'::jsonb);
  end if;
  return jsonb_build_object('ok', v_st = 'delivered', 'status', v_st);
end $$;

-- Interruptores/ações da cron (para o painel poder correr à mão).
create or replace function public.admin_entrega_semanal_processar_agora()
returns jsonb language plpgsql volatile security definer set search_path to 'public' as $$
begin
  perform public._es_admin_guard();
  return public.entrega_semanal_rotas_processar();
end $$;

-- Permissões: tudo fechado a anon; RPCs do cliente/estafeta/parceiro/admin abertas a authenticated
-- (cada uma confere quem é por dentro).
revoke all on function public._es_admin_guard() from public, anon, authenticated;
revoke all on function public._es_atribuir_pedido(text, uuid, text) from public, anon, authenticated;
revoke all on function public._es_definir_ganhos(uuid) from public, anon, authenticated;
revoke all on function public._es_lista_texto(text, date, boolean) from public, anon, authenticated;
revoke all on function public._es_avisar(text, date, text, boolean) from public, anon, authenticated;
revoke all on function public._es_rota_entregar_a(uuid, uuid, text) from public, anon, authenticated;
revoke all on function public.entrega_semanal_rotas_processar() from public, anon, authenticated;
revoke all on function public.entrega_semanal_avisos_cron() from public, anon, authenticated;
revoke all on function public._pedido_entrega_semanal_aviso() from public, anon, authenticated;
revoke all on function public.estafeta_rotas_semanais() from public, anon;
revoke all on function public.estafeta_rota_semanal_aceitar(uuid) from public, anon;
revoke all on function public.parceiro_entregas_semanais(text) from public, anon;
revoke all on function public.admin_entrega_semanal_configs() from public, anon;
revoke all on function public.admin_entrega_semanal_config_guardar(text, jsonb) from public, anon;
revoke all on function public.admin_entrega_semanal_pedidos(text, date) from public, anon;
revoke all on function public.admin_entrega_semanal_atribuir(text, date, text, uuid, boolean) from public, anon;
revoke all on function public.admin_entrega_semanal_marcar_entregue(text, text) from public, anon;
revoke all on function public.admin_entrega_semanal_processar_agora() from public, anon;
grant execute on function public.estafeta_rotas_semanais() to authenticated;
grant execute on function public.estafeta_rota_semanal_aceitar(uuid) to authenticated;
grant execute on function public.parceiro_entregas_semanais(text) to authenticated;
grant execute on function public.admin_entrega_semanal_configs() to authenticated;
grant execute on function public.admin_entrega_semanal_config_guardar(text, jsonb) to authenticated;
grant execute on function public.admin_entrega_semanal_pedidos(text, date) to authenticated;
grant execute on function public.admin_entrega_semanal_atribuir(text, date, text, uuid, boolean) to authenticated;
grant execute on function public.admin_entrega_semanal_marcar_entregue(text, text) to authenticated;
grant execute on function public.admin_entrega_semanal_processar_agora() to authenticated;

-- Crons (pg_cron substitui pelo nome).
select cron.schedule('entrega-semanal-rotas', '*/5 * * * *', $c$select public.entrega_semanal_rotas_processar()$c$);
select cron.schedule('entrega-semanal-avisos', '7 * * * *', $c$select public.entrega_semanal_avisos_cron()$c$);
