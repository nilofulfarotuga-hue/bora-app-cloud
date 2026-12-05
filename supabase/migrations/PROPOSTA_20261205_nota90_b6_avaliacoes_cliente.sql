-- PROPOSTA — nota-90-2026-12-05 · bloco B6 · Avaliações que os clientes leem
--
-- NÃO APLICADA. Quem aplica é o orquestrador, tal como está (é idempotente:
-- pode correr duas vezes).
--
-- O QUE FAZ
--   1. Interruptores (platform_settings):
--        feature_avaliacoes_cliente          (true)  página de avaliações da loja para o cliente
--        avaliacoes_mais_gostado_min_votos   (5)     votos mínimos para um prato ser "Mais gostado"
--   2. Tabela rating_reports (denúncias de avaliações), com RLS: cada um lê as
--      suas, o admin lê todas; ninguém escreve direto (só pelas funções).
--   3. avaliacao_denunciada(uuid): a avaliação tem denúncia por analisar?
--   4. Uma avaliação PRIVADA, ESCONDIDA (flagged_inappropriate) ou DENUNCIADA
--      (denúncia por analisar) deixa de aparecer em TODOS os caminhos públicos:
--        - política ratings_public_read (leitura direta da tabela)
--        - política order_photos_select_avaliacao (a foto do prato)
--        - get_restaurant_ratings_summary (lista antiga, do parceiro)
--        - avaliacoes_loja_cliente (a página nova)
--   5. restaurant_review_summary.so_publicas: o resumo por IA só vai ao cliente
--      se foi escrito só com avaliações públicas (a Edge resumo-avaliacoes, na
--      versão deste bloco, marca-o). Os resumos antigos ficam a false.
--      achado-34: a Edge lê as avaliações por _avaliacoes_loja_visiveis, a
--      mesma função da página do cliente (uma regra só).
--      Um resumo já escrito deixa de ir ao cliente (so_publicas volta a false)
--      no momento em que uma avaliação dessa loja sai da vista: passou a
--      privada, foi escondida, apagada ou denunciada. Volta quando a Edge o
--      refizer (gatilho trg_resumo_ia_so_publicas em ratings + denunciar_avaliacao).
--   6. Tabela product_votes (polegar para cima/baixo por prato) com RLS, e as
--      funções votar_prato e pratos_mais_gostados (até 3 por loja).
--      achado-33: não há polegar em farmácias (restaurants.category =
--      'pharmacy') nem em pedidos de teste, e um prato indisponível não leva
--      "Mais gostado". polegar_pratos_aplicavel diz à app se o bloco aparece.
--   7. avaliacoes_loja_cliente: o que a página do cliente mostra. Só entra a
--      avaliação cujo pedido é dessa loja, desse cliente e foi entregue; do
--      autor sai só o primeiro nome (nunca apelido, telefone, morada ou id).
--      A nota da comida (avaliação da loja) vem separada da nota da entrega
--      (avaliação do estafeta nos pedidos dessa loja).
--   8. denunciar_avaliacao: o cliente denuncia; a avaliação sai logo da vista
--      até o admin decidir. Trava de abuso (achado-32): a denúncia do DONO da
--      loja avaliada e a denúncia de uma avaliação que o admin JÁ REPÔS ficam
--      registadas mas não escondem (rating_reports.esconde = false). Cada
--      denúncia nova deixa um aviso no painel (admin_notifications,
--      event_type 'avaliacao_denunciada').
--   9. Painel admin: admin_avaliacoes_moderacao (ver) e
--      admin_moderar_avaliacao (esconder / repor, fecha as denúncias).
--
-- PORQUÊ
--   As estrelas existiam mas o cliente não conseguia ler as avaliações dos
--   outros. Não mexe em dinheiro: nenhum preço, taxa, comissão, token ou
--   carteira. Não toca em orders, drivers, wallets, ledger_entries nem
--   bora_tokens (só os lê).
--
-- ORDEM
--   Primeiro este ficheiro, depois o deploy da Edge Function resumo-avaliacoes
--   (ela escreve a coluna so_publicas, que nasce aqui).
--
-- COMO SE REVERTE
--   update public.platform_settings set value = 'false'::jsonb
--    where key = 'feature_avaliacoes_cliente';          -- desliga já, sem migração
--   Para desfazer tudo:
--     drop function if exists public.admin_moderar_avaliacao(uuid, boolean);
--     drop function if exists public.admin_avaliacoes_moderacao(text, integer);
--     drop function if exists public.denunciar_avaliacao(uuid, text, text);
--     drop function if exists public.avaliacoes_loja_cliente(text, integer, integer);
--     drop function if exists public._avaliacoes_loja_visiveis(text);
--     drop function if exists public.pratos_mais_gostados(text);
--     drop function if exists public.votar_prato(text, text, integer);
--     drop function if exists public.polegar_pratos_aplicavel(text);
--     drop function if exists public._pedido_sem_polegar(text, uuid);
--     drop function if exists public._loja_e_farmacia(text);
--     drop function if exists public._primeiro_nome_publico(text);
--     drop function if exists public._definicao_ligada(text, boolean);
--     -- repor as duas políticas e a função antiga sem "avaliacao_denunciada":
--     --   ratings_public_read:  (is_private is not true) and (flagged_inappropriate is not true)
--     --   order_photos_select_avaliacao e get_restaurant_ratings_summary: como em
--     --   20261029152054_adendo4_b_... e 20261029154525_adendo4_f_...
--     drop function if exists public.avaliacao_denunciada(uuid);
--     drop trigger if exists trg_resumo_ia_so_publicas on public.ratings;
--     drop function if exists public._resumo_ia_deixa_de_ser_publico();
--     alter table public.restaurant_review_summary drop column if exists so_publicas;
--     drop table if exists public.product_votes;
--     drop table if exists public.rating_reports;
--     delete from public.platform_settings
--      where key in ('feature_avaliacoes_cliente', 'avaliacoes_mais_gostado_min_votos');

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. Interruptores
-- ─────────────────────────────────────────────────────────────────────────────
insert into public.platform_settings (key, value, description, category) values
  ('feature_avaliacoes_cliente', 'true'::jsonb,
   'Página de avaliações da loja para o cliente: ler as avaliações dos outros, denunciar, polegar por prato e etiqueta "Mais gostado".',
   'cliente'),
  ('avaliacoes_mais_gostado_min_votos', '5'::jsonb,
   'Votos mínimos (polegares para cima e para baixo somados) para um prato poder levar a etiqueta "Mais gostado". No máximo 3 pratos por loja.',
   'cliente')
on conflict (key) do nothing;

-- Lê um interruptor (true/false) de platform_settings. Só para uso das funções
-- deste ficheiro: ninguém a chama de fora.
create or replace function public._definicao_ligada(p_key text, p_defeito boolean)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $$
  select coalesce(
    (select case
              when s.value = 'true'::jsonb  or s.value = '"true"'::jsonb  then true
              when s.value = 'false'::jsonb or s.value = '"false"'::jsonb then false
            end
       from public.platform_settings s
      where s.key = p_key),
    p_defeito);
$$;
revoke all on function public._definicao_ligada(text, boolean) from public, anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. Denúncias de avaliações
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists public.rating_reports (
  id               uuid primary key default gen_random_uuid(),
  rating_id        uuid not null references public.ratings (id) on delete cascade,
  reporter_user_id uuid not null,
  motivo           text not null
                   check (motivo in ('ofensiva', 'falsa', 'spam', 'dados_pessoais', 'outro')),
  detalhe          text,
  estado           text not null default 'pendente'
                   check (estado in ('pendente', 'procedente', 'improcedente')),
  created_at       timestamptz not null default now(),
  resolvida_em     timestamptz,
  resolvida_por    uuid,
  -- achado-32: false = fica registada para o admin ver, mas NÃO tira a
  -- avaliação da vista (denúncia do dono da loja, ou avaliação já reposta).
  esconde          boolean not null default true,
  -- achado-32: quem denunciou era, nesse momento, o dono da loja avaliada.
  do_dono          boolean not null default false,
  unique (rating_id, reporter_user_id)
);
create index if not exists rating_reports_pendentes
  on public.rating_reports (rating_id) where estado = 'pendente';
create index if not exists rating_reports_quem_quando
  on public.rating_reports (reporter_user_id, created_at desc);

alter table public.rating_reports enable row level security;
revoke all on table public.rating_reports from anon, authenticated;
grant select on table public.rating_reports to authenticated;

drop policy if exists rating_reports_ler on public.rating_reports;
create policy rating_reports_ler
  on public.rating_reports for select to authenticated
  using (reporter_user_id = auth.uid() or public.is_admin());
-- Sem políticas de escrita: só as funções SECURITY DEFINER abaixo escrevem.

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. A avaliação está fora da vista por causa de uma denúncia por analisar?
--    Só contam as denúncias que escondem (rating_reports.esconde).
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function public.avaliacao_denunciada(p_rating_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $$
  select exists (
    select 1 from public.rating_reports d
     where d.rating_id = p_rating_id and d.estado = 'pendente' and d.esconde);
$$;
revoke all on function public.avaliacao_denunciada(uuid) from public, anon;
grant execute on function public.avaliacao_denunciada(uuid) to authenticated, service_role;
-- ABERTA A anon DE PROPÓSITO: a política ratings_public_read (abaixo) chama-a e
-- essa política também vale para o visitante sem sessão, que já hoje lê as
-- avaliações públicas. Só devolve verdadeiro/falso; sem ela, toda a leitura de
-- ratings sem sessão passava a dar "permission denied".
grant execute on function public.avaliacao_denunciada(uuid) to anon;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. Privada, escondida ou denunciada: fora de todos os caminhos públicos
-- ─────────────────────────────────────────────────────────────────────────────
-- 4a. Leitura direta da tabela (era: não privada e não escondida).
drop policy if exists ratings_public_read on public.ratings;
create policy ratings_public_read
  on public.ratings for select to public
  using (
    (is_private is not true)
    and (flagged_inappropriate is not true)
    and (not public.avaliacao_denunciada(id))
  );

-- 4b. Foto do prato (balde privado order-photos). Igual à de 29/10/2026, mais
--     "não denunciada" no ramo de quem não é o autor nem o dono da loja.
drop policy if exists order_photos_select_avaliacao on storage.objects;
create policy order_photos_select_avaliacao
  on storage.objects for select to authenticated
  using (
    bucket_id = 'order-photos'
    and name like '%avaliacao\_%'
    and exists (
      select 1 from public.ratings r
       where r.photo_url is not null
         and r.photo_url = any (array[
               'order-photos/' || objects.name,
               objects.name,
               'https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/order-photos/' || objects.name
             ])
         and (
               r.rater_user_id = auth.uid()
            or (r.is_private is not true
                and r.flagged_inappropriate is not true
                and not public.avaliacao_denunciada(r.id))
            or exists (select 1 from public.restaurants rest
                        where rest.id = r.subject_id
                          and r.subject_type = 'partner'
                          and rest.user_ = auth.uid())
         )
    )
  );

-- 4c. Lista antiga (a que o parceiro abre pelo aviso). Igual à de 29/10/2026,
--     mais "não denunciada". Mesma assinatura, mesmas permissões.
create or replace function public.get_restaurant_ratings_summary(p_restaurant_id text)
returns jsonb
language sql
stable
security definer
set search_path to 'public'
as $function$
  WITH base AS (
    SELECT stars, comment, tags, response_text, response_at, created_at, photo_url
    FROM public.ratings
    WHERE subject_type='partner'
      AND subject_id = p_restaurant_id
      AND (is_private IS NOT TRUE)
      AND (flagged_inappropriate IS NOT TRUE)
      AND (NOT public.avaliacao_denunciada(id))
  ),
  agg AS (
    SELECT
      COUNT(*)                                AS total,
      ROUND(AVG(stars)::numeric, 2)           AS avg_stars,
      COUNT(*) FILTER (WHERE stars=5)::int    AS s5,
      COUNT(*) FILTER (WHERE stars=4)::int    AS s4,
      COUNT(*) FILTER (WHERE stars=3)::int    AS s3,
      COUNT(*) FILTER (WHERE stars=2)::int    AS s2,
      COUNT(*) FILTER (WHERE stars=1)::int    AS s1
    FROM base
  ),
  recent AS (
    SELECT jsonb_agg(
             jsonb_build_object(
               'stars', stars, 'comment', comment, 'tags', tags,
               'response_text', response_text, 'response_at', response_at,
               'created_at', created_at, 'photo_url', photo_url
             ) ORDER BY created_at DESC
           ) AS list
    FROM (SELECT * FROM base ORDER BY created_at DESC LIMIT 20) t
  )
  SELECT jsonb_build_object(
    'total',       agg.total,
    'avg_stars',   agg.avg_stars,
    'distribution', jsonb_build_object(
      '5', agg.s5, '4', agg.s4, '3', agg.s3, '2', agg.s2, '1', agg.s1
    ),
    'recent',      COALESCE(recent.list, '[]'::jsonb)
  )
  FROM agg, recent;
$function$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. Resumo por IA: só vai ao cliente o que foi escrito só com públicas
-- ─────────────────────────────────────────────────────────────────────────────
alter table public.restaurant_review_summary
  add column if not exists so_publicas boolean not null default false;
comment on column public.restaurant_review_summary.so_publicas is
  'true = resumo escrito só com avaliações públicas, não escondidas e não denunciadas (Edge resumo-avaliacoes v2, 05/12/2026). Só estes vão à página do cliente.';

-- Um resumo já escrito pode citar uma avaliação que entretanto saiu da vista.
-- Assim que uma avaliação de loja passa a privada, é escondida ou é apagada, o
-- resumo dessa loja deixa de ir ao cliente até a Edge o refazer (ela refaz
-- sempre que encontra so_publicas=false). Apanha todos os caminhos: o autor
-- (submit_rating), o painel antigo (admin_flag_rating) e o novo
-- (admin_moderar_avaliacao). A denúncia trata-se em denunciar_avaliacao.
create or replace function public._resumo_ia_deixa_de_ser_publico()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $$
begin
  if tg_op = 'DELETE' then
    if old.subject_type = 'partner' then
      update public.restaurant_review_summary
         set so_publicas = false
       where restaurant_id = old.subject_id and so_publicas is true;
    end if;
  elsif new.subject_type = 'partner'
        and ((new.is_private is true and old.is_private is not true)
          or (new.flagged_inappropriate is true and old.flagged_inappropriate is not true)) then
    update public.restaurant_review_summary
       set so_publicas = false
     where restaurant_id = new.subject_id and so_publicas is true;
  end if;
  return null;
end;
$$;
revoke all on function public._resumo_ia_deixa_de_ser_publico() from public, anon, authenticated;

drop trigger if exists trg_resumo_ia_so_publicas on public.ratings;
create trigger trg_resumo_ia_so_publicas
  after delete or update of is_private, flagged_inappropriate on public.ratings
  for each row execute function public._resumo_ia_deixa_de_ser_publico();

-- ─────────────────────────────────────────────────────────────────────────────
-- 6. Polegar por prato e "Mais gostado"
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists public.product_votes (
  user_id       uuid not null,
  product_id    text not null,
  restaurant_id text not null,
  order_id      text not null,
  -- 1 = gostei · -1 = não gostei · 0 = voto retirado (não se apaga a linha)
  vote          smallint not null check (vote in (-1, 0, 1)),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  primary key (user_id, product_id)
);
create index if not exists product_votes_loja_prato
  on public.product_votes (restaurant_id, product_id);

alter table public.product_votes enable row level security;
revoke all on table public.product_votes from anon, authenticated;
grant select on table public.product_votes to authenticated;

drop policy if exists product_votes_ler on public.product_votes;
create policy product_votes_ler
  on public.product_votes for select to authenticated
  using (user_id = auth.uid() or public.is_admin());
-- Sem políticas de escrita: só votar_prato escreve.

-- achado-33: a loja é farmácia? Em produção a categoria está em
-- restaurants.category e a das farmácias é 'pharmacy' (lido por SELECT a
-- 05/12/2026; a coluna não tem nulos). Não se dá polegar a medicamentos.
-- Só leitura, sem SECURITY DEFINER, e ninguém a chama de fora: corre dentro
-- das funções abaixo.
create or replace function public._loja_e_farmacia(p_restaurant_id text)
returns boolean
language sql
stable
set search_path to 'public'
as $$
  select exists (select 1 from public.restaurants x
                  where x.id = p_restaurant_id and x.category = 'pharmacy');
$$;
revoke all on function public._loja_e_farmacia(text) from public, anon, authenticated;

-- achado-33: porque é que este pedido NÃO dá direito a polegar por prato
-- (null = dá). A regra num sítio só, para votar_prato e polegar_pratos_aplicavel:
--   · o pedido é de quem pede e foi entregue  -> senão 'pedido_nao_entregue'
--   · não é pedido de teste                   -> senão 'nao_aplicavel'
--   · a loja não é farmácia                   -> senão 'nao_aplicavel'
-- Só lê orders. Sem SECURITY DEFINER e fechada a todos: só corre dentro das
-- duas funções abaixo, que já confirmaram quem pede (auth.uid()).
create or replace function public._pedido_sem_polegar(p_order_id text, p_uid uuid)
returns text
language sql
stable
set search_path to 'public'
as $$
  select case
           when o.id is null
             or o.user_id is distinct from p_uid
             or o.status is distinct from 'delivered' then 'pedido_nao_entregue'
           when o.is_test_order is true then 'nao_aplicavel'
           when public._loja_e_farmacia(o.restaurant_id) then 'nao_aplicavel'
         end
    from (select 1) um
    left join public.orders o on o.id = p_order_id;
$$;
revoke all on function public._pedido_sem_polegar(text, uuid) from public, anon, authenticated;

-- achado-33: o bloco "Gostaste de cada prato?" faz sentido neste pedido? A app
-- pergunta antes de o desenhar; em farmácia ou pedido de teste não aparece.
create or replace function public.polegar_pratos_aplicavel(p_order_id text)
returns boolean
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  return public._definicao_ligada('feature_avaliacoes_cliente', false)
     and public._pedido_sem_polegar(p_order_id, v_uid) is null;
end;
$$;
revoke all on function public.polegar_pratos_aplicavel(text) from public, anon;
grant execute on function public.polegar_pratos_aplicavel(text) to authenticated;

-- Um voto por cliente e por prato (o último vale). Só vota quem recebeu um
-- pedido com esse prato. p_voto: 1 gostei, -1 não gostei, 0 retirar.
-- achado-33: farmácia e pedido de teste respondem 'nao_aplicavel' (a app
-- esconde o bloco sem mostrar erro).
create or replace function public.votar_prato(p_order_id text, p_product_id text, p_voto integer)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_uid    uuid := auth.uid();
  v_ped    record;
  v_motivo text;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  if public.is_conta_convidado() then
    return jsonb_build_object('ok', false, 'error', 'convidado');
  end if;
  if not public._definicao_ligada('feature_avaliacoes_cliente', false) then
    return jsonb_build_object('ok', false, 'error', 'desligado');
  end if;
  if p_voto is null or p_voto not in (-1, 0, 1) then
    return jsonb_build_object('ok', false, 'error', 'voto_invalido');
  end if;

  v_motivo := public._pedido_sem_polegar(p_order_id, v_uid);
  if v_motivo is not null then
    return jsonb_build_object('ok', false, 'error', v_motivo);
  end if;

  select o.restaurant_id, o.items
    into v_ped
    from public.orders o
   where o.id = p_order_id;
  if v_ped.restaurant_id is null or jsonb_typeof(v_ped.items) is distinct from 'array' then
    return jsonb_build_object('ok', false, 'error', 'prato_fora_do_pedido');
  end if;
  if not exists (
       select 1 from jsonb_array_elements(v_ped.items) as i(item)
        where i.item ->> 'productId' = p_product_id)
     or not exists (
       select 1 from public.products p
        where p.id = p_product_id and p.restaurant_id = v_ped.restaurant_id) then
    return jsonb_build_object('ok', false, 'error', 'prato_fora_do_pedido');
  end if;

  insert into public.product_votes (user_id, product_id, restaurant_id, order_id, vote)
  values (v_uid, p_product_id, v_ped.restaurant_id, p_order_id, p_voto::smallint)
  on conflict (user_id, product_id) do update
     set vote          = excluded.vote,
         order_id      = excluded.order_id,
         restaurant_id = excluded.restaurant_id,
         updated_at    = now();
  return jsonb_build_object('ok', true, 'voto', p_voto);
end;
$$;
revoke all on function public.votar_prato(text, text, integer) from public, anon;
grant execute on function public.votar_prato(text, text, integer) to authenticated;

-- Até 3 pratos "Mais gostado" de uma loja: votos somados >= mínimo do painel
-- e pelo menos 70% de polegares para cima. Ordem: mais gostos primeiro.
-- achado-33: farmácia devolve vazio; prato indisponível
-- (products.is_available = false) não leva a etiqueta.
create or replace function public.pratos_mais_gostados(p_restaurant_id text)
returns table (product_id text, nome text, gostos integer, nao_gostos integer)
language plpgsql
stable
security definer
set search_path to 'public'
as $$
#variable_conflict use_column
declare
  v_min integer;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  if not public._definicao_ligada('feature_avaliacoes_cliente', false) then
    return;
  end if;
  if public._loja_e_farmacia(p_restaurant_id) then
    return;
  end if;

  select greatest(1, least(coalesce(
           (select case
                     when jsonb_typeof(s.value) = 'number' then floor((s.value #>> '{}')::numeric)::integer
                     when (s.value #>> '{}') ~ '^[0-9]{1,6}$' then (s.value #>> '{}')::integer
                   end
              from public.platform_settings s
             where s.key = 'avaliacoes_mais_gostado_min_votos'), 5), 100000))
    into v_min;

  return query
  select t.pid, t.prato, t.g, t.n
    from (
      select v.product_id                                  as pid,
             p.name::text                                  as prato,
             (count(*) filter (where v.vote = 1))::integer  as g,
             (count(*) filter (where v.vote = -1))::integer as n
        from public.product_votes v
        join public.products p
          on p.id = v.product_id and p.restaurant_id = v.restaurant_id
         and p.is_available is not false
       where v.restaurant_id = p_restaurant_id
         and v.vote <> 0
       group by v.product_id, p.name
    ) t
   where t.g + t.n >= v_min
     and t.g * 100 >= (t.g + t.n) * 70
   order by t.g desc, t.n asc, t.prato asc
   limit 3;
end;
$$;
revoke all on function public.pratos_mais_gostados(text) from public, anon;
grant execute on function public.pratos_mais_gostados(text) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 7. A página do cliente
-- ─────────────────────────────────────────────────────────────────────────────
-- Do nome que o cliente deu no pedido sai só a primeira palavra, e só se for
-- um nome (só letras, hífen ou apóstrofo). Senão devolve null e a app escreve
-- "Cliente". Nunca apelido, telefone, email ou morada.
-- A palavra acaba em QUALQUER espaço: tabulação, mudança de linha e os espaços
-- que não partem (chr 160, 8199, 8239) também contam, senão "João<tab>Silva"
-- saía inteiro.
create or replace function public._primeiro_nome_publico(p_nome text)
returns text
language sql
immutable
set search_path to 'public'
as $$
  select case
           when t.n is null or char_length(t.n) < 2 or char_length(t.n) > 20 then null
           when t.n ~ '[0-9@+_/.,;:()#]' then null
           when t.n !~ '^[[:alpha:]''-]+$' then null
           else upper(left(t.n, 1)) || lower(substr(t.n, 2))
         end
    from (select nullif(split_part(btrim(regexp_replace(
                   coalesce(p_nome, ''),
                   '[[:space:]' || chr(160) || chr(8199) || chr(8239) || ']+', ' ', 'g')), ' ', 1), '') as n) t;
$$;
revoke all on function public._primeiro_nome_publico(text) from public, anon, authenticated;

-- A REGRA, num sítio só: o que o cliente pode ver de uma loja.
--   · avaliação à loja, 1 a 5 estrelas
--   · não privada, não escondida pelo admin, sem denúncia por analisar
--   · o pedido existe, é dessa loja, é de quem avaliou e foi entregue
--     (só quem recebeu o pedido avalia) e não é pedido de teste
create or replace function public._avaliacoes_loja_visiveis(p_restaurant_id text)
returns table (
  id uuid, stars smallint, comment text, tags text[], photo_url text,
  response_text text, response_at timestamptz, created_at timestamptz,
  rater_user_id uuid, autor text
)
language sql
stable
security definer
set search_path to 'public'
as $$
  select r.id,
         r.stars,
         nullif(btrim(r.comment), ''),
         coalesce(r.tags, '{}'::text[]),
         nullif(btrim(r.photo_url), ''),
         nullif(btrim(r.response_text), ''),
         r.response_at,
         r.created_at,
         r.rater_user_id,
         public._primeiro_nome_publico(o.customer_name)
    from public.ratings r
    join public.orders o on o.id = r.order_id::text
   where r.subject_type = 'partner'
     and r.subject_id = p_restaurant_id
     and r.stars between 1 and 5
     and r.is_private is not true
     and r.flagged_inappropriate is not true
     and not public.avaliacao_denunciada(r.id)
     and o.restaurant_id = r.subject_id
     and o.user_id = r.rater_user_id
     and o.status = 'delivered'
     and o.is_test_order is not true;
$$;
revoke all on function public._avaliacoes_loja_visiveis(text) from public, anon, authenticated;
-- achado-34: a Edge resumo-avaliacoes (chave de serviço) lê as avaliações por
-- esta mesma função, para o resumo por IA e a página do cliente terem UMA regra
-- só. Em produção a chave de serviço já a podia chamar (permissão por defeito
-- das funções novas); fica escrito para não depender disso.
grant execute on function public._avaliacoes_loja_visiveis(text) to service_role;

create or replace function public.avaliacoes_loja_cliente(
  p_restaurant_id text,
  p_limite integer default 20,
  p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_uid    uuid := auth.uid();
  v_limite integer := greatest(1, least(coalesce(p_limite, 20), 50));
  v_offset integer := greatest(0, coalesce(p_offset, 0));
  v_out    jsonb;
  v_resumo record;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  if not public._definicao_ligada('feature_avaliacoes_cliente', false) then
    return jsonb_build_object('ligado', false);
  end if;

  with visiveis as materialized (
    select v.* from public._avaliacoes_loja_visiveis(p_restaurant_id) v
  ),
  agg as (
    select count(*)::integer                              as total,
           round(avg(v.stars)::numeric, 1)                as media,
           (count(*) filter (where v.stars = 5))::integer as s5,
           (count(*) filter (where v.stars = 4))::integer as s4,
           (count(*) filter (where v.stars = 3))::integer as s3,
           (count(*) filter (where v.stars = 2))::integer as s2,
           (count(*) filter (where v.stars = 1))::integer as s1
      from visiveis v
  ),
  -- Nota da ENTREGA: o que os clientes deram ao estafeta nos pedidos desta
  -- loja (mesmas regras: pública, não escondida, pedido entregue e do próprio).
  entrega as (
    select count(*)::integer               as total,
           round(avg(r.stars)::numeric, 1) as media
      from public.ratings r
      join public.orders o on o.id = r.order_id::text
     where r.subject_type = 'driver'
       and r.stars between 1 and 5
       and r.is_private is not true
       and r.flagged_inappropriate is not true
       and o.restaurant_id = p_restaurant_id
       and o.user_id = r.rater_user_id
       and o.status = 'delivered'
       and o.is_test_order is not true
  ),
  pagina as (
    select v.* from visiveis v
     order by v.created_at desc, v.id
     limit v_limite offset v_offset
  )
  select jsonb_build_object(
           'ligado', true,
           'total', a.total,
           'media_comida', a.media,
           'distribuicao', jsonb_build_object(
             '5', a.s5, '4', a.s4, '3', a.s3, '2', a.s2, '1', a.s1),
           'entrega', jsonb_build_object('total', e.total, 'media', e.media),
           'avaliacoes', coalesce((
             select jsonb_agg(jsonb_build_object(
                      'id', p.id,
                      'estrelas', p.stars,
                      'comentario', p.comment,
                      'etiquetas', to_jsonb(p.tags),
                      'data', to_char(p.created_at at time zone 'Europe/Lisbon', 'DD/MM/YYYY'),
                      'autor', p.autor,
                      'foto', p.photo_url,
                      'resposta', p.response_text,
                      'resposta_data', case
                        when p.response_text is not null and p.response_at is not null
                        then to_char(p.response_at at time zone 'Europe/Lisbon', 'DD/MM/YYYY') end,
                      'minha', (p.rater_user_id = v_uid)
                    ) order by p.created_at desc, p.id)
               from pagina p), '[]'::jsonb),
           'tem_mais', a.total > v_offset + v_limite
         )
    into v_out
    from agg a cross join entrega e;

  -- Resumo por IA: só com o interruptor ligado e só o que foi escrito com
  -- avaliações públicas. Quem o escreve é a Edge resumo-avaliacoes; aqui só se lê.
  if public._definicao_ligada('feature_resumo_avaliacoes_ia', false) then
    select rs.summary, rs.generated_at
      into v_resumo
      from public.restaurant_review_summary rs
     where rs.restaurant_id = p_restaurant_id
       and rs.so_publicas is true;
    if found and btrim(coalesce(v_resumo.summary, '')) <> '' then
      v_out := v_out || jsonb_build_object(
        'resumo_ia', btrim(v_resumo.summary),
        'resumo_data', to_char(v_resumo.generated_at at time zone 'Europe/Lisbon', 'DD/MM/YYYY'));
    end if;
  end if;

  v_out := v_out || jsonb_build_object(
    'mais_gostados', coalesce((
      select jsonb_agg(jsonb_build_object(
               'product_id', m.product_id, 'nome', m.nome,
               'gostos', m.gostos, 'nao_gostos', m.nao_gostos) order by m.ord)
        from public.pratos_mais_gostados(p_restaurant_id)
             with ordinality as m(product_id, nome, gostos, nao_gostos, ord)), '[]'::jsonb));

  return v_out;
end;
$$;
revoke all on function public.avaliacoes_loja_cliente(text, integer, integer) from public, anon;
grant execute on function public.avaliacoes_loja_cliente(text, integer, integer) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 8. Denunciar uma avaliação
-- ─────────────────────────────────────────────────────────────────────────────
-- A avaliação sai logo da vista de todos até o admin decidir. Trava de abuso:
-- uma denúncia por pessoa e por avaliação, no máximo 10 por dia por pessoa.
--
-- achado-32: uma só denúncia de qualquer conta escondia a avaliação de todos.
-- Duas denúncias ficam REGISTADAS (o admin vê-as) mas NÃO escondem:
--   · a do dono da loja avaliada (restaurants tem duas colunas de dono, user_ e
--     user_id, as duas uuid: leem-se as duas);
--   · a de uma avaliação que o admin já repôs (existe denúncia 'improcedente').
-- A resposta a quem denuncia é a mesma nos dois casos (não se revela).
-- Cada denúncia nova deixa um aviso no painel (admin_notifications). Se o aviso
-- falhar, a denúncia fica gravada na mesma e a falha vai para o registo do
-- servidor (raise warning).
create or replace function public.denunciar_avaliacao(
  p_rating_id uuid,
  p_motivo text,
  p_detalhe text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_uid     uuid := auth.uid();
  v_autor   uuid;
  v_loja    text;
  v_n       integer;
  v_nome    text;
  v_do_dono boolean;
  v_reposta boolean;
  v_esconde boolean;
  v_novas   integer;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  if public.is_conta_convidado() then
    return jsonb_build_object('ok', false, 'error', 'convidado');
  end if;
  if not public._definicao_ligada('feature_avaliacoes_cliente', false) then
    return jsonb_build_object('ok', false, 'error', 'desligado');
  end if;
  if p_motivo is null
     or p_motivo not in ('ofensiva', 'falsa', 'spam', 'dados_pessoais', 'outro') then
    return jsonb_build_object('ok', false, 'error', 'motivo_invalido');
  end if;

  -- Só se denuncia o que é público (não se confirma a existência do resto).
  select r.rater_user_id, r.subject_id
    into v_autor, v_loja
    from public.ratings r
   where r.id = p_rating_id
     and r.subject_type = 'partner'
     and r.is_private is not true
     and r.flagged_inappropriate is not true;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'avaliacao_nao_encontrada');
  end if;
  if v_autor = v_uid then
    return jsonb_build_object('ok', false, 'error', 'propria_avaliacao');
  end if;

  if exists (select 1 from public.rating_reports d
              where d.rating_id = p_rating_id and d.reporter_user_id = v_uid) then
    return jsonb_build_object('ok', true, 'ja_denunciada', true);
  end if;

  select count(*) into v_n
    from public.rating_reports d
   where d.reporter_user_id = v_uid
     and d.created_at > now() - interval '24 hours';
  if v_n >= 10 then
    return jsonb_build_object('ok', false, 'error', 'limite_diario');
  end if;

  -- Esta denúncia esconde? Não, se vem do dono da loja ou se o admin já repôs.
  select nullif(btrim(x.name), ''), (x.user_ = v_uid or x.user_id = v_uid)
    into v_nome, v_do_dono
    from public.restaurants x
   where x.id = v_loja;
  v_nome    := coalesce(v_nome, 'sem nome');
  v_do_dono := coalesce(v_do_dono, false);
  v_reposta := exists (select 1 from public.rating_reports d
                        where d.rating_id = p_rating_id and d.estado = 'improcedente');
  v_esconde := not v_do_dono and not v_reposta;

  insert into public.rating_reports (rating_id, reporter_user_id, motivo, detalhe, esconde, do_dono)
  values (p_rating_id, v_uid, p_motivo,
          nullif(left(btrim(coalesce(p_detalhe, '')), 500), ''), v_esconde, v_do_dono)
  on conflict (rating_id, reporter_user_id) do nothing;
  get diagnostics v_novas = row_count;
  if v_novas = 0 then
    -- dois toques ao mesmo tempo: a outra chamada já a gravou (e já avisou)
    return jsonb_build_object('ok', true, 'ja_denunciada', true);
  end if;

  if v_esconde then
    -- A avaliação saiu da vista: o resumo por IA da loja pode citá-la, por isso
    -- deixa de ir ao cliente até a Edge o refazer sem ela.
    update public.restaurant_review_summary
       set so_publicas = false
     where restaurant_id = v_loja and so_publicas is true;
  end if;

  -- Aviso no painel (PT-BR). Sem dados pessoais: só a loja, o motivo e se ficou
  -- escondida; nem quem denunciou, nem o texto livre, nem o cliente.
  begin
    insert into public.admin_notifications
      (event_type, severity, entity_type, entity_id, summary, payload, deep_link)
    values (
      'avaliacao_denunciada',
      case when v_esconde then 'medium' else 'low' end,
      'rating',
      p_rating_id::text,
      'Avaliação da loja ' || v_nome || ' denunciada. Motivo: '
        || case p_motivo
             when 'ofensiva'       then 'linguagem ofensiva'
             when 'falsa'          then 'avaliação falsa ou enganosa'
             when 'spam'           then 'propaganda (spam)'
             when 'dados_pessoais' then 'mostra dados pessoais de alguém'
             else 'outro motivo'
           end
        || '. '
        || case
             when v_esconde then 'Ficou escondida dos clientes até você analisar.'
             when v_do_dono then 'A denúncia é do dono da loja: a avaliação não foi escondida, continua visível.'
             else 'Você já tinha reposto esta avaliação: não foi escondida de novo, continua visível.'
           end,
      jsonb_build_object(
        'rating_id', p_rating_id, 'loja_id', v_loja, 'loja', v_nome, 'motivo', p_motivo,
        'escondida', v_esconde, 'do_dono_da_loja', v_do_dono, 'ja_reposta', v_reposta),
      '/admin/avaliacoes-lojas');
  exception when others then
    raise warning 'denunciar_avaliacao: a denuncia ficou gravada mas o aviso ao painel nao (%: %)',
      sqlstate, sqlerrm;
  end;

  return jsonb_build_object('ok', true, 'ja_denunciada', false);
end;
$$;
revoke all on function public.denunciar_avaliacao(uuid, text, text) from public, anon;
grant execute on function public.denunciar_avaliacao(uuid, text, text) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 9. Painel admin: ver e moderar
-- ─────────────────────────────────────────────────────────────────────────────
-- p_filtro: 'denunciadas' (com denúncia por analisar) · 'escondidas' · 'todas'.
-- 'denunciadas' traz TODAS as que têm denúncia por analisar, também as que não
-- esconderam (cada denúncia diz 'esconde' e 'do_dono').
create or replace function public.admin_avaliacoes_moderacao(
  p_filtro text default 'denunciadas',
  p_limite integer default 100
)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_filtro text := coalesce(nullif(btrim(p_filtro), ''), 'denunciadas');
  v_limite integer := greatest(1, least(coalesce(p_limite, 100), 500));
begin
  if not public.is_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  if v_filtro not in ('denunciadas', 'escondidas', 'todas') then
    raise exception 'filtro_invalido: %', v_filtro;
  end if;

  return coalesce((
    select jsonb_agg(l.linha order by l.pendentes desc, l.criada desc)
      from (
        select jsonb_build_object(
                 'id', r.id,
                 'loja_id', r.subject_id,
                 'loja', coalesce(rest.name, r.subject_id),
                 'estrelas', r.stars,
                 'comentario', r.comment,
                 'etiquetas', to_jsonb(coalesce(r.tags, '{}'::text[])),
                 'foto', r.photo_url,
                 'resposta', r.response_text,
                 'data', to_char(r.created_at at time zone 'Europe/Lisbon', 'DD/MM/YYYY HH24:MI'),
                 'cliente', o.customer_name,
                 'pedido', r.order_id,
                 'privada', (r.is_private is true),
                 'escondida', (r.flagged_inappropriate is true),
                 'denuncias_pendentes', d.pendentes,
                 'denuncias', d.lista
               )            as linha,
               d.pendentes  as pendentes,
               r.created_at as criada
          from public.ratings r
          left join public.restaurants rest on rest.id = r.subject_id
          left join public.orders o on o.id = r.order_id::text
          cross join lateral (
            select (count(*) filter (where x.estado = 'pendente'))::integer as pendentes,
                   coalesce(jsonb_agg(jsonb_build_object(
                              'motivo', x.motivo,
                              'detalhe', x.detalhe,
                              'estado', x.estado,
                              'esconde', x.esconde,
                              'do_dono', x.do_dono,
                              'data', to_char(x.created_at at time zone 'Europe/Lisbon', 'DD/MM/YYYY HH24:MI')
                            ) order by x.created_at desc), '[]'::jsonb) as lista
              from public.rating_reports x
             where x.rating_id = r.id
          ) d
         where r.subject_type = 'partner'
           and case v_filtro
                 when 'denunciadas' then d.pendentes > 0
                 when 'escondidas'  then r.flagged_inappropriate is true
                 else true
               end
         order by d.pendentes desc, r.created_at desc
         limit v_limite
      ) l
  ), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_avaliacoes_moderacao(text, integer) from public, anon;
grant execute on function public.admin_avaliacoes_moderacao(text, integer) to authenticated;

-- Esconder (true) ou repor (false) uma avaliação de loja. Fecha as denúncias
-- por analisar: procedentes se escondeu, improcedentes se repôs. Fica no
-- registo de ações do admin.
-- achado-32: repor também passa a 'improcedente' as denúncias que uma decisão
-- antiga de esconder tinha deixado 'procedente' (a última decisão do admin é
-- que a avaliação fica). É essa marca que impede denúncias novas de a voltarem
-- a esconder sozinhas.
create or replace function public.admin_moderar_avaliacao(p_rating_id uuid, p_esconder boolean)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_uid      uuid := auth.uid();
  v_id       uuid;
  v_fechadas integer;
begin
  if not public.is_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  if p_esconder is null then
    raise exception 'falta_decisao';
  end if;

  update public.ratings r
     set flagged_inappropriate = p_esconder,
         flagged_at            = case when p_esconder then now() end,
         flagged_by            = case when p_esconder then v_uid end
   where r.id = p_rating_id
     and r.subject_type = 'partner'
  returning r.id into v_id;
  if v_id is null then
    raise exception 'RATING_NOT_FOUND';
  end if;

  update public.rating_reports d
     set estado        = case when p_esconder then 'procedente' else 'improcedente' end,
         resolvida_em  = now(),
         resolvida_por = v_uid
   where d.rating_id = p_rating_id
     and d.estado = 'pendente';
  get diagnostics v_fechadas = row_count;

  if not p_esconder then
    update public.rating_reports d
       set estado        = 'improcedente',
           resolvida_em  = now(),
           resolvida_por = v_uid
     where d.rating_id = p_rating_id
       and d.estado = 'procedente';
  end if;

  perform public.log_admin_action(
    'avaliacao_moderada'::text, 'rating'::text, p_rating_id::text,
    jsonb_build_object('escondida', p_esconder, 'denuncias_fechadas', v_fechadas));

  return jsonb_build_object(
    'ok', true, 'escondida', p_esconder, 'denuncias_fechadas', v_fechadas);
end;
$$;
revoke all on function public.admin_moderar_avaliacao(uuid, boolean) from public, anon;
grant execute on function public.admin_moderar_avaliacao(uuid, boolean) to authenticated;
