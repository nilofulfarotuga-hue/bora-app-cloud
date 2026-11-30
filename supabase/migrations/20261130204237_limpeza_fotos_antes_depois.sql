-- Aplicada em produção pela Claude.ai a 30/11/2026 (versão 20261130204237), com o "eu autorizo os três" do Danilo (20:26).
-- Cópia da PROPOSTA-1 (texto de aplicação igual; só o cabeçalho e o bloco de provas do fim mudam).
-- 30/11/2026 · missão limpeza-planos-empresas, Bloco I (parte sem dinheiro)
-- Fotos ANTES e DEPOIS tiradas pela profissional (e fotos do cliente ao pedir a garantia).
--   · bucket privado cleaning-photos: <booking_id>/<antes|depois|garantia>/<ficheiro>.jpg
--   · tabela cleaning_photos (o registo de cada foto; só por RPC)
--   · definições editáveis da qualidade (fotos e garantia) em cleaning_qualidade_definicoes
--   · cleaning_mark_done passa a exigir as fotos SÓ quando fotos_obrigatorias = true
--     (fica false até a app nova estar nas 3 lojas; o admin liga no painel).
-- Não mexe em preços, pagamentos, carteira nem tokens.

-- 1) Definições da qualidade (tabela própria: platform_settings não se escreve por migração)
create table if not exists public.cleaning_qualidade_definicoes (
  chave       text primary key,
  valor       jsonb not null,
  descricao   text,
  updated_at  timestamptz not null default now(),
  updated_by  uuid
);
alter table public.cleaning_qualidade_definicoes enable row level security;

insert into public.cleaning_qualidade_definicoes (chave, valor, descricao) values
  ('fotos_obrigatorias',          'false'::jsonb, 'A profissional só consegue concluir a limpeza com fotos antes e depois'),
  ('fotos_min_antes',             '1'::jsonb,     'Mínimo de fotos ANTES de começar'),
  ('fotos_min_depois',            '1'::jsonb,     'Mínimo de fotos DEPOIS de acabar'),
  ('fotos_max_por_tipo',          '8'::jsonb,     'Máximo de fotos de cada tipo por limpeza'),
  ('garantia_ligada',             'false'::jsonb, 'Botão «Não ficou bem? Voltamos em 48 h sem custo» visível ao cliente'),
  ('garantia_horas',              '48'::jsonb,    'Horas, depois de concluída, em que o cliente pode pedir a garantia'),
  ('garantia_duracao_min',        '60'::jsonb,    'Duração da visita de garantia (minutos)'),
  ('garantia_antecedencia_horas', '12'::jsonb,    'Antecedência mínima para marcar a visita de garantia'),
  ('garantia_max_dias',           '7'::jsonb,     'Até quantos dias depois do pedido se pode marcar a visita')
on conflict (chave) do nothing;

create or replace function public._cleaning_q_int(p_chave text, p_default integer)
returns integer language sql stable security definer set search_path to 'public' as $$
  select coalesce((select (valor #>> '{}')::int from cleaning_qualidade_definicoes where chave = p_chave), p_default);
$$;

create or replace function public._cleaning_q_bool(p_chave text, p_default boolean)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select coalesce((select (valor #>> '{}')::boolean from cleaning_qualidade_definicoes where chave = p_chave), p_default);
$$;

-- leitura pública (cliente e profissional precisam de saber se a foto/garantia está ligada)
create or replace function public.cleaning_qualidade_definicoes_ler()
returns jsonb language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_object_agg(chave, valor), '{}'::jsonb) from cleaning_qualidade_definicoes;
$$;

create or replace function public.admin_cleaning_qualidade_set(p_chave text, p_valor jsonb, p_motivo text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_antes jsonb;
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  select valor into v_antes from cleaning_qualidade_definicoes where chave = p_chave for update;
  if not found then raise exception 'definicao_desconhecida: %', p_chave; end if;
  if jsonb_typeof(p_valor) is distinct from jsonb_typeof(v_antes) then
    raise exception 'tipo_errado: % espera %', p_chave, jsonb_typeof(v_antes);
  end if;
  if jsonb_typeof(p_valor) = 'number' and ((p_valor #>> '{}')::numeric < 0 or (p_valor #>> '{}')::numeric > 1000) then
    raise exception 'valor_fora_do_limite: %', p_valor;
  end if;
  update cleaning_qualidade_definicoes set valor = p_valor, updated_at = now(), updated_by = auth.uid()
   where chave = p_chave;
  insert into admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  values (auth.uid(), 'cleaning_qualidade_set', 'cleaning_qualidade_definicoes', p_chave,
          jsonb_build_object('antes', v_antes, 'depois', p_valor, 'motivo', p_motivo));
  return public.cleaning_qualidade_definicoes_ler();
end $$;

-- 2) Registo das fotos
create table if not exists public.cleaning_photos (
  id            uuid primary key default gen_random_uuid(),
  booking_id    uuid not null references public.cleaning_bookings(id) on delete cascade,
  kind          text not null check (kind in ('antes','depois','garantia')),
  path          text not null unique,
  uploaded_by   uuid not null,
  uploaded_role text not null check (uploaded_role in ('cleaner','client')),
  created_at    timestamptz not null default now()
);
create index if not exists cleaning_photos_booking_idx on public.cleaning_photos (booking_id, kind);
alter table public.cleaning_photos enable row level security;

-- quem pode mexer nas fotos de uma limpeza: o cliente, a profissional dela (qualquer vaga da equipa) ou o admin
create or replace function public._cleaning_photo_pode(p_booking text)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select auth.uid() is not null and (
    public.is_admin() or exists (
      select 1 from cleaning_bookings b
       where b.id::text = p_booking
         and (b.client_user_id = auth.uid()
              or exists (select 1 from cleaners c where c.id = b.cleaner_id and c.user_id = auth.uid()))));
$$;

-- 3) Bucket privado e regras de acesso ao Storage
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('cleaning-photos', 'cleaning-photos', false, 10485760,
        array['image/jpeg','image/png','image/webp','image/heic'])
on conflict (id) do nothing;

drop policy if exists cleaning_photos_insert on storage.objects;
create policy cleaning_photos_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'cleaning-photos'
              and (storage.foldername(name))[2] in ('antes','depois','garantia')
              and public._cleaning_photo_pode((storage.foldername(name))[1]));

drop policy if exists cleaning_photos_select on storage.objects;
create policy cleaning_photos_select on storage.objects for select to authenticated
  using (bucket_id = 'cleaning-photos' and public._cleaning_photo_pode((storage.foldername(name))[1]));

-- 4) RPC: registar uma foto já enviada para o Storage
create or replace function public.cleaning_photo_register(p_booking_id uuid, p_kind text, p_path text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_b cleaning_bookings; v_role text; v_max int := public._cleaning_q_int('fotos_max_por_tipo', 8); v_n int;
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '42501'; end if;
  select * into v_b from cleaning_bookings where id = p_booking_id;
  if v_b.id is null then raise exception 'booking_not_found'; end if;
  if p_kind not in ('antes','depois','garantia') then raise exception 'tipo_de_foto_invalido'; end if;
  if p_path is null or p_path not like p_booking_id::text || '/' || p_kind || '/%' then
    raise exception 'caminho_invalido';
  end if;

  if exists (select 1 from cleaners c where c.id = v_b.cleaner_id and c.user_id = auth.uid()) then
    v_role := 'cleaner';
    if p_kind = 'garantia' then raise exception 'foto_de_garantia_e_do_cliente'; end if;
    if p_kind = 'antes' and v_b.status not in ('accepted','on_the_way','in_progress') then
      raise exception 'fotos_antes_so_ate_comecar: %', v_b.status;
    end if;
    if p_kind = 'depois' and v_b.status not in ('in_progress','done') then
      raise exception 'fotos_depois_so_com_a_limpeza_em_curso: %', v_b.status;
    end if;
  elsif v_b.client_user_id = auth.uid() then
    v_role := 'client';
    if p_kind <> 'garantia' then raise exception 'cliente_so_envia_fotos_da_garantia'; end if;
    if v_b.status not in ('done','completed') then raise exception 'limpeza_ainda_nao_acabou'; end if;
  else
    raise exception 'booking_not_yours' using errcode = '42501';
  end if;

  select count(*) into v_n from cleaning_photos where booking_id = p_booking_id and kind = p_kind;
  if v_n >= v_max then raise exception 'fotos_a_mais: maximo % de %', v_max, p_kind; end if;

  insert into cleaning_photos (booking_id, kind, path, uploaded_by, uploaded_role)
  values (p_booking_id, p_kind, p_path, auth.uid(), v_role)
  on conflict (path) do nothing;

  return jsonb_build_object(
    'antes',    (select count(*) from cleaning_photos where booking_id = p_booking_id and kind = 'antes'),
    'depois',   (select count(*) from cleaning_photos where booking_id = p_booking_id and kind = 'depois'),
    'garantia', (select count(*) from cleaning_photos where booking_id = p_booking_id and kind = 'garantia'));
end $$;

-- 5) RPC: listar as fotos de uma limpeza (a equipa toda: cada profissional tira as suas)
create or replace function public.cleaning_photos_list(p_booking_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare v_b cleaning_bookings;
begin
  if not public._cleaning_photo_pode(p_booking_id::text) then
    raise exception 'booking_not_yours' using errcode = '42501';
  end if;
  select * into v_b from cleaning_bookings where id = p_booking_id;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', f.id, 'booking_id', f.booking_id, 'kind', f.kind,
                                        'path', f.path, 'role', f.uploaded_role, 'created_at', f.created_at)
                     order by f.kind, f.created_at)
      from cleaning_photos f join cleaning_bookings b on b.id = f.booking_id
     where b.id = p_booking_id
        or (v_b.team_group_id is not null and b.team_group_id = v_b.team_group_id)), '[]'::jsonb);
end $$;

-- 6) Concluir exige fotos quando a definição estiver ligada
create or replace function public.cleaning_mark_done(p_booking_id uuid)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare v jsonb; v_antes text; v_fa int; v_fd int; v_ma int; v_md int;
begin
  select status into v_antes from cleaning_bookings where id = p_booking_id;
  -- 30/11/2026: fotos antes e depois obrigatórias (só com fotos_obrigatorias = true)
  if v_antes is distinct from 'done' and public._cleaning_q_bool('fotos_obrigatorias', false) then
    v_ma := public._cleaning_q_int('fotos_min_antes', 1);
    v_md := public._cleaning_q_int('fotos_min_depois', 1);
    select count(*) filter (where kind = 'antes'), count(*) filter (where kind = 'depois')
      into v_fa, v_fd from cleaning_photos where booking_id = p_booking_id;
    if v_fa < v_ma or v_fd < v_md then
      raise exception 'faltam_fotos: antes %/%, depois %/%', v_fa, v_ma, v_fd, v_md;
    end if;
  end if;
  v := public._cleaning_transition(p_booking_id, 'on_the_way,in_progress', 'done', 'done_at');
  if v_antes is distinct from 'done' then
    perform public._cleaning_notify_user((v ->> 'client_user_id')::uuid, 'cleaning_done',
      'Limpeza concluída ✅',
      'A profissional marcou a limpeza como concluída. Confirma na app para libertar o pagamento.',
      p_booking_id::text);
  end if;
  return v;
end $function$;

-- 7) Permissões: as auxiliares não se chamam de fora; as RPCs só com sessão
revoke execute on function public._cleaning_q_int(text, integer) from public, anon, authenticated;
revoke execute on function public._cleaning_q_bool(text, boolean) from public, anon, authenticated;
revoke execute on function public.cleaning_qualidade_definicoes_ler() from public, anon;
revoke execute on function public.admin_cleaning_qualidade_set(text, jsonb, text) from public, anon;
revoke execute on function public.cleaning_photo_register(uuid, text, text) from public, anon;
revoke execute on function public.cleaning_photos_list(uuid) from public, anon;
-- a auxiliar das regras do Storage corre com o papel de quem pede: authenticated precisa dela
revoke execute on function public._cleaning_photo_pode(text) from public, anon;
grant execute on function public._cleaning_photo_pode(text) to authenticated;
grant execute on function public.cleaning_qualidade_definicoes_ler() to authenticated;
grant execute on function public.admin_cleaning_qualidade_set(text, jsonb, text) to authenticated;
grant execute on function public.cleaning_photo_register(uuid, text, text) to authenticated;
grant execute on function public.cleaning_photos_list(uuid) to authenticated;
