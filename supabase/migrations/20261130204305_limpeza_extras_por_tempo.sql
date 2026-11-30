-- Aplicada em produção pela Claude.ai a 30/11/2026 (versão 20261130204305), com o "eu autorizo os três" do Danilo (20:26).
-- Cópia da PROPOSTA-2 (texto de aplicação igual; só o cabeçalho e o bloco de provas do fim mudam).
-- PROPOSTA (NÃO APLICADA) · 30/11/2026 · missão limpeza-extras-2026-11-30, Bloco I (2)
-- Extras contados em TEMPO ao preço por hora da limpeza (ou do plano):
--   janelas por dentro, forno por dentro, frigorífico por dentro, engomar, varanda.
-- Minutos editáveis no painel. Proposta de minutos pela pesquisa já feita (Worten:
-- 30 min forno/frigorífico/janelas, 1 h roupa); varanda 30 min (igual às janelas).
--
-- MEXE EM DINHEIRO (o total da reserva sobe com os extras) → a Claude.ai revê e aplica.
-- Depende da PROPOSTA-1 (tabela cleaning_qualidade_definicoes).
-- Não muda nenhum preço existente: o preço/h usado é o que a reserva/plano já tem.
--
-- COMO APLICAR: apply_migration com o nome limpeza_extras_por_tempo; depois copiar este
-- ficheiro para supabase/migrations/<versão>_limpeza_extras_por_tempo.sql.
-- PROVAS (com rollback): ver o fim do ficheiro.

-- 1) Interruptor (nasce DESLIGADO: a app só mostra os extras quando o admin ligar)
insert into public.cleaning_qualidade_definicoes (chave, valor, descricao) values
  ('extras_ligados', 'false'::jsonb, 'O cliente pode escolher extras (contados em tempo ao preço/h)')
on conflict (chave) do nothing;

-- 2) Catálogo dos extras (o admin muda minutos, nome, ordem e liga/desliga)
create table if not exists public.cleaning_extras (
  codigo      text primary key check (codigo ~ '^[a-z_]{3,30}$'),
  nome        text not null,
  descricao   text,
  minutos     integer not null check (minutos between 5 and 240),
  ativo       boolean not null default true,
  ordem       integer not null default 0,
  updated_at  timestamptz not null default now(),
  updated_by  uuid
);
alter table public.cleaning_extras enable row level security;

insert into public.cleaning_extras (codigo, nome, descricao, minutos, ordem) values
  ('janelas',     'Janelas por dentro',     'Vidros e caixilhos pelo lado de dentro', 30, 10),
  ('forno',       'Forno por dentro',       'Tabuleiros, grelhas e paredes do forno', 30, 20),
  ('frigorifico', 'Frigorífico por dentro', 'Prateleiras e gavetas, com o frigorífico vazio', 30, 30),
  ('engomar',     'Engomar roupa',          'Até um cesto de roupa', 60, 40),
  ('varanda',     'Varanda',                'Varrer, lavar o chão e o parapeito', 30, 50)
on conflict (codigo) do nothing;

-- 3) Colunas na reserva (valores antigos ficam a 0 / vazio: nada muda nas reservas que existem)
alter table public.cleaning_bookings
  add column if not exists extras        jsonb   not null default '[]'::jsonb,
  add column if not exists extras_min    integer not null default 0,
  add column if not exists extras_cents  integer not null default 0,
  add column if not exists extras_pro_cents integer not null default 0;

-- 4) Preço por hora de uma reserva (cliente e profissional), sem inventar valores:
--    · visita de plano → client_cents_per_hour / pro_cents_per_hour do plano
--    · uma vez         → cleaning_hourly_cents e cleaning_bora_pct (os mesmos do cleaning_quote)
create or replace function public._cleaning_preco_hora(p_booking_id uuid)
returns table (cliente_cents integer, pro_cents integer)
language plpgsql stable security definer set search_path to 'public' as $$
declare v_b cleaning_bookings; v_p cleaning_plans; v_h int; v_pct int;
begin
  select * into v_b from cleaning_bookings where id = p_booking_id;
  if v_b.plan_id is not null then
    select * into v_p from cleaning_plans where id = v_b.plan_id;
    if v_p.id is not null and v_p.client_cents_per_hour > 0 then
      return query select v_p.client_cents_per_hour, v_p.pro_cents_per_hour; return;
    end if;
  end if;
  v_h   := public._cleaning_setting_int('cleaning_hourly_cents', 1200);
  v_pct := public._cleaning_setting_int('cleaning_bora_pct', 15);
  return query select v_h, (v_h * (100 - v_pct) / 100)::int;
end $$;

-- 5) Orçamento dos extras (puro: não grava nada) — a app mostra "+30 min · +6,00 €"
create or replace function public.cleaning_extras_quote(p_codigos text[], p_booking_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare v_cli int; v_pro int; v_itens jsonb; v_min int;
begin
  if p_booking_id is not null then
    select cliente_cents, pro_cents into v_cli, v_pro from public._cleaning_preco_hora(p_booking_id);
  else
    v_cli := public._cleaning_setting_int('cleaning_hourly_cents', 1200);
    v_pro := v_cli * (100 - public._cleaning_setting_int('cleaning_bora_pct', 15)) / 100;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('codigo', e.codigo, 'nome', e.nome, 'minutos', e.minutos,
                                               'cents', round(e.minutos * v_cli / 60.0)::int) order by e.ordem), '[]'::jsonb),
         coalesce(sum(e.minutos), 0)
    into v_itens, v_min
    from cleaning_extras e
   where e.ativo and e.codigo = any(coalesce(p_codigos, '{}'));
  return jsonb_build_object(
    'itens', v_itens, 'minutos', v_min,
    'cents', round(v_min * v_cli / 60.0)::int,
    'pro_cents', round(v_min * v_pro / 60.0)::int,
    'cents_por_hora', v_cli);
end $$;

-- 6) Catálogo para a app (só os ativos) e para o painel (todos)
create or replace function public.cleaning_extras_catalogo()
returns jsonb language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_agg(jsonb_build_object('codigo', codigo, 'nome', nome, 'descricao', descricao,
                                               'minutos', minutos, 'ativo', ativo, 'ordem', ordem)
                            order by ordem), '[]'::jsonb)
    from cleaning_extras
   where ativo or public.is_admin();
$$;

-- 7) O cliente junta os extras à reserva ANTES de pagar (idempotente: repetir com a mesma lista
--    não soma duas vezes — o valor é sempre recalculado de raiz a partir da lista).
--    Só a própria reserva, só 1 profissional (equipa fica para depois), só por pagar.
create or replace function public.cleaning_booking_set_extras(p_booking_id uuid, p_codigos text[])
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_b cleaning_bookings; v_q jsonb; v_min int; v_cents int; v_pro int;
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '42501'; end if;
  if not public._cleaning_q_bool('extras_ligados', false) then raise exception 'extras_desligados'; end if;
  select * into v_b from cleaning_bookings where id = p_booking_id for update;
  if v_b.id is null then raise exception 'booking_not_found'; end if;
  if v_b.client_user_id <> auth.uid() then raise exception 'booking_not_yours' using errcode = '42501'; end if;
  if v_b.status <> 'scheduled' then raise exception 'extras_so_antes_de_aceite: %', v_b.status; end if;
  if v_b.payment_status not in ('unpaid') and v_b.payment_method <> 'cash' then
    raise exception 'extras_so_antes_de_pagar: %', v_b.payment_status;
  end if;
  if coalesce(v_b.team_size, 1) > 1 then raise exception 'extras_so_com_uma_profissional'; end if;

  v_q     := public.cleaning_extras_quote(p_codigos, p_booking_id);
  v_min   := (v_q ->> 'minutos')::int;
  v_cents := (v_q ->> 'cents')::int;
  v_pro   := (v_q ->> 'pro_cents')::int;

  update cleaning_bookings set
    duration_min           = duration_min - extras_min + v_min,
    total_cents            = total_cents - extras_cents + v_cents,
    cleaner_earnings_cents = cleaner_earnings_cents - extras_pro_cents + v_pro,
    bora_fee_cents         = bora_fee_cents - (extras_cents - extras_pro_cents) + (v_cents - v_pro),
    extras                 = v_q -> 'itens',
    extras_min             = v_min,
    extras_cents           = v_cents,
    extras_pro_cents       = v_pro,
    updated_at             = now()
  where id = p_booking_id
  returning * into v_b;

  return to_jsonb(v_b);
end $$;

-- 8) Painel: mudar um extra (minutos, nome, ativo, ordem) com auditoria
create or replace function public.admin_cleaning_extra_set(
  p_codigo text, p_nome text, p_descricao text, p_minutos integer, p_ativo boolean, p_ordem integer,
  p_motivo text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_antes jsonb;
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  if p_minutos is null or p_minutos < 5 or p_minutos > 240 then raise exception 'minutos_fora_do_limite'; end if;
  select to_jsonb(e) into v_antes from cleaning_extras e where codigo = p_codigo;
  insert into cleaning_extras (codigo, nome, descricao, minutos, ativo, ordem, updated_at, updated_by)
  values (p_codigo, p_nome, p_descricao, p_minutos, coalesce(p_ativo, true), coalesce(p_ordem, 0), now(), auth.uid())
  on conflict (codigo) do update set nome = excluded.nome, descricao = excluded.descricao,
    minutos = excluded.minutos, ativo = excluded.ativo, ordem = excluded.ordem,
    updated_at = now(), updated_by = auth.uid();
  insert into admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  values (auth.uid(), 'cleaning_extra_set', 'cleaning_extras', p_codigo,
          jsonb_build_object('antes', v_antes, 'depois', (select to_jsonb(e) from cleaning_extras e where codigo = p_codigo),
                             'motivo', p_motivo));
  return public.cleaning_extras_catalogo();
end $$;

-- 9) Permissões
revoke execute on function public._cleaning_preco_hora(uuid) from public, anon, authenticated;
revoke execute on function public.cleaning_extras_quote(text[], uuid) from public, anon;
revoke execute on function public.cleaning_extras_catalogo() from public, anon;
revoke execute on function public.cleaning_booking_set_extras(uuid, text[]) from public, anon;
revoke execute on function public.admin_cleaning_extra_set(text, text, text, integer, boolean, integer, text) from public, anon;
grant execute on function public.cleaning_extras_quote(text[], uuid) to authenticated;
grant execute on function public.cleaning_extras_catalogo() to authenticated;
grant execute on function public.cleaning_booking_set_extras(uuid, text[]) to authenticated;
grant execute on function public.admin_cleaning_extra_set(text, text, text, integer, boolean, integer, text) to authenticated;

-- PROVAS (correr numa transação e acabar em ROLLBACK):
--   select cleaning_extras_quote(array['forno','engomar']);
--     → minutos 90, cents 1800 (12 €/h), pro_cents 1530 (85 %)
--   numa reserva 'scheduled'/'unpaid' de teste (is_test_order) com auth simulado do cliente:
--     select cleaning_booking_set_extras('<id>', array['forno']);   -- total +600, duração +30
--     select cleaning_booking_set_extras('<id>', array['forno']);   -- repetido: igual (não soma)
--     select cleaning_booking_set_extras('<id>', array[]::text[]);  -- volta ao total de origem
--   reservas antigas: select count(*) from cleaning_bookings where extras_cents <> 0;  → 0
-- NOTA para a Claude.ai: o cleaning-checkout / create-mbway leem total_cents da reserva, por isso o
-- valor cobrado já inclui os extras se o set_extras correr antes do pagamento (é o que a app faz).
-- Visitas de plano: o mesmo RPC serve, mas só antes da cobrança das 24 h (payment_status 'unpaid');
-- o ecrã "O meu plano" ainda não tem o botão (fica para a ronda seguinte).
