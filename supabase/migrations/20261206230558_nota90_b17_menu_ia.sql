-- Aplicada em produção a 2026-12-06; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b17_menu_ia.sql (texto igual ao de produção).
-- PROPOSTA (06/12/2026) — missão nota-90-2026-12-05, bloco B17 "IA de menu".
-- NÃO aplicada por este bloco: o orquestrador revê e aplica tal como está.
-- Pode correr mais de uma vez (idempotente) sem desfazer o que o admin gravar.
--
-- O QUE FAZ
--   1. Interruptor `feature_menu_ia_descricoes` (nasce DESLIGADO aqui e na app)
--      e `menu_ia_racao_diaria` (quantas sugestões por loja e por dia; 20).
--   2. Tabela `menu_ia_pedidos` (uma linha por chamada ao Claude: é o que a
--      ração conta) e tabela `menu_ia_sugestoes`: a descrição e as etiquetas (vegetariano,
--      picante, sem glúten) que a IA SUGERE para um prato. Estado:
--        sugerido   -> só o dono da loja e o admin veem; o cliente NUNCA.
--        aprovado   -> o parceiro aprovou (com ou sem correções): o texto final
--                      passa para products.description e as etiquetas para
--                      products.diet_tags (origem 'parceiro'). Só aí o cliente vê.
--        rejeitado  -> o parceiro deitou fora. Nada muda no prato.
--        substituido-> pediu-se outra sugestão para o mesmo prato.
--      No máximo UMA sugestão pendente por prato.
--   3. Funções (todas fechadas a anon):
--        menu_ia_pode_pedir(loja)            dono/admin/serviço: ração de hoje.
--        menu_ia_reservar(prato)             SÓ service_role: gasta 1 da ração
--                                            ANTES de chamar o Claude (cada
--                                            chamada paga conta, mesmo que a IA
--                                            não devolva texto aproveitável).
--        menu_ia_guardar_sugestao(...)       SÓ service_role (a Edge Function
--                                            descricao-menu-ia, depois do Claude).
--        menu_ia_aprovar(id, texto, etiq.)   dono/admin: aprova (com correções).
--        menu_ia_rejeitar(id)                dono/admin.
--   4. Robô `edge-descricao-menu` na regra do porteiro (classe 'pessoas': o
--      parceiro fala com ele; Claude Haiku) e na lista claude_robos do painel.
--
-- FOTO: não há retoque. A foto real do prato nunca é trocada nem mexida por
-- esta migração (ver docs/propostas/nota-90-2026-12-05/b17/POR-DECIDIR.md).
--
-- NÃO MEXE EM DINHEIRO: nenhum preço, taxa, comissão, token ou carteira. Em
-- products só escreve description, diet_tags, diet_tags_source e diet_tags_at,
-- e só quando o dono da loja (ou o admin) aprova.
--
-- SEM ESTA MIGRAÇÃO a app nova funciona na mesma: o interruptor fica no valor
-- de recurso (desligado) e o cartão "Descrição com IA" não aparece.
--
-- COMO SE REVERTE
--   drop function if exists public.menu_ia_rejeitar(uuid);
--   drop function if exists public.menu_ia_aprovar(uuid, text, text[]);
--   drop function if exists public.menu_ia_guardar_sugestao(text, text, text[], text);
--   drop function if exists public.menu_ia_reservar(text);
--   drop function if exists public.menu_ia_pode_pedir(text);
--   drop function if exists public._menu_ia_dono(text);
--   drop table if exists public.menu_ia_sugestoes;
--   drop table if exists public.menu_ia_pedidos;
--   delete from public.platform_settings where key in ('feature_menu_ia_descricoes', 'menu_ia_racao_diaria');
--   delete from public.ia_robos_regra where robo = 'edge-descricao-menu';
--   -- (ou só desligar no painel: Parceiros > IA de menu > "IA de menu ligada")

-- ── 1. Interruptor e ração ──────────────────────────────────────────────────
insert into public.platform_settings (key, value, description, category) values
  ('feature_menu_ia_descricoes', 'false'::jsonb,
   'IA de menu: o parceiro pede ao Claude Haiku uma descrição e etiquetas para um prato, corrige e aprova. Só o que ele aprova aparece ao cliente. Desligado: o cartão some da app do parceiro. Não muda nenhum valor cobrado ou pago.',
   'partners'),
  ('menu_ia_racao_diaria', '20'::jsonb,
   'IA de menu: máximo de sugestões por loja e por dia (hora de Lisboa). Cada sugestão custa cerca de 0,0001 USD (Claude Haiku).',
   'partners')
on conflict (key) do nothing;

-- ── 2. Tabela ───────────────────────────────────────────────────────────────
create table if not exists public.menu_ia_sugestoes (
  id                   uuid primary key default gen_random_uuid(),
  product_id           text not null references public.products(id) on delete cascade,
  restaurant_id        text not null,
  descricao_sugerida   text not null check (char_length(descricao_sugerida) between 1 and 600),
  etiquetas_sugeridas  text[] not null default '{}',
  descricao_final      text,
  etiquetas_finais     text[],
  estado               text not null default 'sugerido'
                       check (estado in ('sugerido', 'aprovado', 'rejeitado', 'substituido')),
  motor                text,
  criado_em            timestamptz not null default now(),
  decidido_em          timestamptz,
  decidido_por         uuid
);
create index if not exists menu_ia_sugestoes_loja_idx on public.menu_ia_sugestoes (restaurant_id, criado_em desc);
create unique index if not exists menu_ia_sugestoes_um_pendente
  on public.menu_ia_sugestoes (product_id) where estado = 'sugerido';

alter table public.menu_ia_sugestoes enable row level security;

-- Cada chamada ao Claude (reservada antes de chamar). A ração conta estas
-- linhas, não as sugestões gravadas: uma resposta falhada também gastou.
create table if not exists public.menu_ia_pedidos (
  id             bigserial primary key,
  restaurant_id  text not null,
  product_id     text not null,
  criado_em      timestamptz not null default now()
);
create index if not exists menu_ia_pedidos_loja_idx on public.menu_ia_pedidos (restaurant_id, criado_em desc);
alter table public.menu_ia_pedidos enable row level security;
-- Sem políticas: só as funções (security definer) leem e escrevem.
revoke all on public.menu_ia_pedidos from anon, authenticated;

-- É dono da loja (ou admin)? As duas colunas de dono existem em produção
-- (`user_` e `user_id`), as políticas de products usam ambas.
create or replace function public._menu_ia_dono(p_restaurant_id text)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select coalesce(public.is_admin(), false)
      or exists (select 1 from public.restaurants r
                  where r.id = p_restaurant_id
                    and auth.uid() is not null
                    and (r.user_ = auth.uid() or r.user_id = auth.uid()))
$$;
revoke all on function public._menu_ia_dono(text) from public, anon;
grant execute on function public._menu_ia_dono(text) to authenticated, service_role;

do $pol$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'menu_ia_sugestoes' and policyname = 'menu_ia_sugestoes_dono_le') then
    create policy menu_ia_sugestoes_dono_le on public.menu_ia_sugestoes
      for select to authenticated using ((select public._menu_ia_dono(restaurant_id)));
  end if;
end $pol$;
-- Sem políticas de escrita: só as funções abaixo escrevem.
revoke all on public.menu_ia_sugestoes from anon;
revoke insert, update, delete, truncate on public.menu_ia_sugestoes from authenticated;
grant select on public.menu_ia_sugestoes to authenticated;

-- ── 3. Funções ──────────────────────────────────────────────────────────────
-- Ração de hoje (hora de Lisboa) para uma loja.
create or replace function public.menu_ia_pode_pedir(p_restaurant_id text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_racao int := coalesce((select (value #>> '{}')::int from public.platform_settings
                            where key = 'menu_ia_racao_diaria'), 20);
  v_ligado boolean := coalesce((select (value #>> '{}')::boolean from public.platform_settings
                                 where key = 'feature_menu_ia_descricoes'), false);
  v_usadas int;
begin
  if coalesce(auth.role(), '') <> 'service_role' and not public._menu_ia_dono(p_restaurant_id) then
    return jsonb_build_object('pode', false, 'motivo', 'nao_e_a_tua_loja');
  end if;
  select count(*) into v_usadas from public.menu_ia_pedidos
   where restaurant_id = p_restaurant_id
     and (criado_em at time zone 'Europe/Lisbon')::date = (now() at time zone 'Europe/Lisbon')::date;
  return jsonb_build_object(
    'pode', v_ligado and v_usadas < v_racao,
    'motivo', case when not v_ligado then 'desligado' when v_usadas >= v_racao then 'racao_esgotada' else null end,
    'usadas', v_usadas, 'racao', v_racao);
end $$;
revoke all on function public.menu_ia_pode_pedir(text) from public, anon;
grant execute on function public.menu_ia_pode_pedir(text) to authenticated, service_role;

-- Reserva 1 da ração ANTES de chamar o Claude (SÓ a Edge Function, chave de
-- serviço). Trinco por loja para dois pedidos ao mesmo tempo não passarem a ração.
create or replace function public.menu_ia_reservar(p_product_id text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_loja text;
  v_pode jsonb;
begin
  select restaurant_id into v_loja from public.products where id = p_product_id;
  if v_loja is null then return jsonb_build_object('ok', false, 'motivo', 'produto_nao_existe'); end if;
  perform pg_advisory_xact_lock(hashtext('menu_ia_racao:' || v_loja));
  v_pode := public.menu_ia_pode_pedir(v_loja);
  if not (v_pode->>'pode')::boolean then
    return jsonb_build_object('ok', false, 'motivo', v_pode->>'motivo',
                              'usadas', v_pode->'usadas', 'racao', v_pode->'racao');
  end if;
  insert into public.menu_ia_pedidos (restaurant_id, product_id) values (v_loja, p_product_id);
  return jsonb_build_object('ok', true, 'usadas', (v_pode->>'usadas')::int + 1, 'racao', v_pode->'racao');
end $$;
revoke all on function public.menu_ia_reservar(text) from public, anon, authenticated;
grant execute on function public.menu_ia_reservar(text) to service_role;

-- Guarda a sugestão que o Claude deu (SÓ a Edge Function, com a chave de serviço).
-- A ração já foi gasta em menu_ia_reservar; aqui só se confirma que está ligado.
create or replace function public.menu_ia_guardar_sugestao(
  p_product_id text, p_descricao text, p_etiquetas text[], p_motor text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_loja text;
  v_id uuid;
  v_texto text := btrim(coalesce(p_descricao, ''));
  v_etiq text[];
begin
  select restaurant_id into v_loja from public.products where id = p_product_id;
  if v_loja is null then return jsonb_build_object('ok', false, 'motivo', 'produto_nao_existe'); end if;
  if char_length(v_texto) < 1 then return jsonb_build_object('ok', false, 'motivo', 'texto_vazio'); end if;
  v_texto := left(v_texto, 600);
  if not coalesce((select (value #>> '{}')::boolean from public.platform_settings
                    where key = 'feature_menu_ia_descricoes'), false) then
    return jsonb_build_object('ok', false, 'motivo', 'desligado');
  end if;
  select coalesce(array_agg(t order by t), '{}') into v_etiq
    from (select distinct lower(btrim(x)) t from unnest(coalesce(p_etiquetas, '{}')) x) s
   where t in ('vegetariano', 'picante', 'sem_gluten');
  update public.menu_ia_sugestoes set estado = 'substituido', decidido_em = now()
   where product_id = p_product_id and estado = 'sugerido';
  insert into public.menu_ia_sugestoes (product_id, restaurant_id, descricao_sugerida, etiquetas_sugeridas, motor)
  values (p_product_id, v_loja, v_texto, v_etiq, left(p_motor, 80))
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id, 'descricao', v_texto, 'etiquetas', to_jsonb(v_etiq));
end $$;
revoke all on function public.menu_ia_guardar_sugestao(text, text, text[], text) from public, anon, authenticated;
grant execute on function public.menu_ia_guardar_sugestao(text, text, text[], text) to service_role;

-- O parceiro aprova (pode corrigir o texto e as etiquetas). Só aqui o prato muda.
create or replace function public.menu_ia_aprovar(p_sugestao_id uuid, p_descricao text, p_etiquetas text[])
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  s public.menu_ia_sugestoes%rowtype;
  v_texto text := btrim(coalesce(p_descricao, ''));
  v_etiq text[];
begin
  select * into s from public.menu_ia_sugestoes where id = p_sugestao_id for update;
  if not found then return jsonb_build_object('ok', false, 'motivo', 'nao_existe'); end if;
  if not public._menu_ia_dono(s.restaurant_id) then
    return jsonb_build_object('ok', false, 'motivo', 'nao_e_a_tua_loja');
  end if;
  if s.estado <> 'sugerido' then return jsonb_build_object('ok', false, 'motivo', 'ja_decidida'); end if;
  if char_length(v_texto) < 1 or char_length(v_texto) > 600 then
    return jsonb_build_object('ok', false, 'motivo', 'texto_invalido');
  end if;
  select coalesce(array_agg(t order by t), '{}') into v_etiq
    from (select distinct lower(btrim(x)) t from unnest(coalesce(p_etiquetas, s.etiquetas_sugeridas)) x) q
   where t in ('vegetariano', 'picante', 'sem_gluten');
  update public.products
     set description = v_texto, diet_tags = v_etiq, diet_tags_source = 'parceiro', diet_tags_at = now()
   where id = s.product_id;
  update public.menu_ia_sugestoes
     set estado = 'aprovado', descricao_final = v_texto, etiquetas_finais = v_etiq,
         decidido_em = now(), decidido_por = auth.uid()
   where id = s.id;
  return jsonb_build_object('ok', true, 'product_id', s.product_id, 'descricao', v_texto, 'etiquetas', to_jsonb(v_etiq));
end $$;
revoke all on function public.menu_ia_aprovar(uuid, text, text[]) from public, anon;
grant execute on function public.menu_ia_aprovar(uuid, text, text[]) to authenticated;

create or replace function public.menu_ia_rejeitar(p_sugestao_id uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare s public.menu_ia_sugestoes%rowtype;
begin
  select * into s from public.menu_ia_sugestoes where id = p_sugestao_id for update;
  if not found then return jsonb_build_object('ok', false, 'motivo', 'nao_existe'); end if;
  if not public._menu_ia_dono(s.restaurant_id) then
    return jsonb_build_object('ok', false, 'motivo', 'nao_e_a_tua_loja');
  end if;
  if s.estado <> 'sugerido' then return jsonb_build_object('ok', false, 'motivo', 'ja_decidida'); end if;
  update public.menu_ia_sugestoes set estado = 'rejeitado', decidido_em = now(), decidido_por = auth.uid()
   where id = s.id;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.menu_ia_rejeitar(uuid) from public, anon;
grant execute on function public.menu_ia_rejeitar(uuid) to authenticated;

-- ── 4. Robô no porteiro do Claude ───────────────────────────────────────────
insert into public.ia_robos_regra (robo, classe, nota)
values ('edge-descricao-menu', 'pessoas', 'IA de menu: descrições e etiquetas que o parceiro aprova (Haiku, sem motor grátis)')
on conflict (robo) do nothing;

update public.platform_settings
   set value = jsonb_set(value, '{edge-descricao-menu}',
         jsonb_build_object('nome', 'IA de menu (descricoes e etiquetas para o parceiro aprovar)',
                            'usar', true, 'modelo', 'claude-haiku-5-5', 'prioridade', 2))
 where key = 'claude_robos' and not (value ? 'edge-descricao-menu');
