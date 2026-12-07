-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261205_nota90_b13_pedido_grupo.sql (texto igual ao de produção).
-- =====================================================================================
-- PROPOSTA (por aplicar) — nota-90-2026-12-05 · B13 Pedido em grupo
-- =====================================================================================
-- O QUE FAZ
--   1. Cria três tabelas, todas com RLS ligada e só com leitura para o admin (as apps
--      nunca as leem nem escrevem diretamente; tudo passa pelas funções com guarda):
--        public.pedido_grupo          o grupo: código do link, loja, anfitrião, prazo,
--                                     limite por pessoa, estado, pedido que gerou
--        public.pedido_grupo_pessoas  quem entrou (user_id + nome que a pessoa escreveu)
--        public.pedido_grupo_itens    o que cada pessoa pôs (produto, opções, quantidade,
--                                     nota, preço de catálogo na hora, só para o limite)
--   2. Cria as funções da app (todas SECURITY DEFINER, fechadas a anon, menos a 2.ª):
--        pedido_grupo_criar          o anfitrião abre o grupo de uma loja
--        pedido_grupo_espreitar      ABERTA A ANON: quem recebe o link vê só o nome da
--                                     loja, o primeiro nome de quem convidou e o estado
--        pedido_grupo_entrar         o convidado entra com o nome que escreve
--        pedido_grupo_ler            a lista do grupo (nomes e pratos de todos)
--        pedido_grupo_por_item       junta um prato (confere loja, opções, prazo e limite)
--        pedido_grupo_tirar_item     tira um prato SEU
--        pedido_grupo_sair           o convidado sai (os pratos dele saem com ele)
--        pedido_grupo_fechar         só o anfitrião: fecha e recebe os pratos de todos com
--                                     os dados de catálogo de agora, para o carrinho dele
--        pedido_grupo_cancelar       só o anfitrião
--        pedido_grupo_ligar_pedido   só o anfitrião: marca o grupo como "pago" com o
--                                     pedido normal que ele fez nas 2 horas a seguir ao
--                                     fecho (só LÊ orders)
--   3. Cria as funções do painel admin: admin_pedido_grupo_listar, _configurar, _cancelar.
--   4. Cria três definições em platform_settings (on conflict do nothing):
--        feature_pedido_grupo          false  liga/desliga a função toda (nasce DESLIGADO;
--                                             liga-se no painel depois da prova real)
--        pedido_grupo_max_pessoas      10     pessoas por grupo, com o anfitrião
--        pedido_grupo_validade_horas   24     um grupo aberto há mais tempo conta como
--                                             expirado (ninguém entra nem junta pratos)
--      Um grupo FECHADO que ninguém paga também expira: 2 horas depois do fecho (a janela
--      para pagar). Expirado não se grava, é só o que todos passam a ver; a app de cada
--      pessoa esquece então o grupo (a faixa "Tens um pedido em grupo a decorrer" sai).
--
-- PORQUÊ
--   Bloco 13 da missão nota-90: quem abre o grupo escolhe a loja e partilha um link;
--   cada pessoa junta o que quer no telemóvel dela; o anfitrião revê tudo, com cada prato
--   identificado pelo nome de quem o pediu, e paga pelo caminho normal (um só pedido).
--
-- NÃO MEXE EM DINHEIRO
--   Nenhum preço, taxa, comissão, token ou carteira muda. O pedido que sai do grupo é
--   um pedido normal, criado pelo checkout de sempre (create_order / quote_order_pricing
--   ficam como estão). O preço guardado em pedido_grupo_itens.preco_unit_cents serve SÓ
--   para recusar quem passa o limite por pessoa; nunca é cobrado nem enviado ao checkout.
--   A conta do limite usa as mesmas funções de leitura do orçamento
--   (product_promocao_ativa, order_line_options_extras, non_partner_markup_pct).
--   Não escreve em orders, drivers, carteiras, ledger_entries nem bora_tokens. Lê orders
--   em dois sítios (pedido_grupo_ligar_pedido e admin_pedido_grupo_listar) para saber
--   que pedido o grupo gerou.
--
-- DECISÕES QUE QUEM APLICA TEM DE CONHECER
--   a) Identidade: cada pessoa é o seu auth.uid(). A mesma conta em dois telemóveis é a
--      mesma pessoa (vê e muda os mesmos pratos nos dois). A conta partilhada de
--      convidado (guest@bora.com) é recusada: todos os visitantes seriam a mesma pessoa.
--      Sessão anónima do Supabase serve para convidado, mas não para abrir um grupo.
--   b) pedido_grupo_espreitar está aberta a anon DE PROPÓSITO (página pública por link):
--      só devolve o nome da loja, o primeiro nome do anfitrião, o estado e o prazo, e só
--      a quem tem o código (10 letras/números ao acaso, cerca de 8 × 10^14 combinações).
--   c) Tempo real: a app relê pedido_grupo_ler de 5 em 5 segundos enquanto o ecrã está à
--      frente. Não há Realtime nestas tabelas: assim nenhuma fica exposta por política
--      de leitura nem entra na publicação do Realtime.
--   d) O nome de cada pessoa viaja até à loja dentro das opções do prato (grupo "Para"),
--      posto pela app ao levar os pratos para o carrinho. order_line_options_extras dá
--      0 € a um grupo que não existe no produto, por isso não muda o preço.
--   e) Depois de fechado, o grupo não reabre. O anfitrião pode cancelar.
--   f) O grupo fechado só se liga a um pedido do anfitrião, nessa loja, feito entre o
--      fecho e 2 horas depois. Um pedido feito mais tarde na mesma loja (outro dia,
--      outra fome) nunca fica marcado como sendo do grupo. Conta a hora a que o PEDIDO
--      foi feito, não a hora a que se liga: se o anfitrião pagou dentro da janela mas a
--      app só pede a ligação depois das 2 horas (fechou a app, ficou sem rede), o grupo
--      liga-se na mesma e nunca aparece "expirado" a ninguém. Só expira o grupo fechado
--      que não tem pedido nenhum dentro da janela. Um pedido é de um grupo só: nunca se
--      liga um pedido que já é de outro grupo, e a janela acaba no fecho do grupo
--      seguinte do mesmo anfitrião na mesma loja (índice único em order_id).
--
-- COMO SE REVERTE
--   Para só desligar, sem reverter: no painel, Pedido em grupo → desligar
--   (feature_pedido_grupo = false). Para tirar tudo:
--     drop function if exists public.admin_pedido_grupo_cancelar(uuid);
--     drop function if exists public.admin_pedido_grupo_configurar(boolean);
--     drop function if exists public.admin_pedido_grupo_listar(integer);
--     drop function if exists public.pedido_grupo_ligar_pedido(text);
--     drop function if exists public.pedido_grupo_cancelar(text);
--     drop function if exists public.pedido_grupo_fechar(text);
--     drop function if exists public.pedido_grupo_sair(text);
--     drop function if exists public.pedido_grupo_tirar_item(text, uuid);
--     drop function if exists public.pedido_grupo_por_item(text, text, integer, jsonb, text);
--     drop function if exists public.pedido_grupo_ler(text);
--     drop function if exists public.pedido_grupo_entrar(text, text);
--     drop function if exists public.pedido_grupo_espreitar(text);
--     drop function if exists public.pedido_grupo_criar(text, text, integer, integer);
--     drop function if exists public._pedido_grupo_vista(uuid, uuid);
--     drop function if exists public._pedido_grupo_preco_cents(text, jsonb, boolean);
--     drop function if exists public._pedido_grupo_opcoes_ok(text, jsonb);
--     drop function if exists public._pedido_grupo_estado(text, timestamptz, timestamptz, uuid, text);
--     drop function if exists public._pedido_grupo_pedido_na_janela(uuid, text, timestamptz);
--     drop function if exists public._pedido_grupo_janela_pagar();
--     drop function if exists public._pedido_grupo_nome_limpo(text, integer);
--     drop function if exists public._pedido_grupo_codigo();
--     drop function if exists public._pedido_grupo_inteiro(text, integer);
--     drop function if exists public._pedido_grupo_ligado();
--     -- as tabelas guardam nomes e pratos de clientes: cópia antes de as tirar
--     -- create table public.bkp_pedido_grupo_AAAAMMDD as table public.pedido_grupo;
--     -- create table public.bkp_pedido_grupo_pessoas_AAAAMMDD as table public.pedido_grupo_pessoas;
--     -- create table public.bkp_pedido_grupo_itens_AAAAMMDD as table public.pedido_grupo_itens;
--     drop table if exists public.pedido_grupo_itens;
--     drop table if exists public.pedido_grupo_pessoas;
--     drop table if exists public.pedido_grupo;
--     delete from public.platform_settings
--      where key in ('feature_pedido_grupo', 'pedido_grupo_max_pessoas', 'pedido_grupo_validade_horas');
--
-- PROVA
--   docs/propostas/nota-90-2026-12-05/b13/ (Postgres 16 local, base descartável): a
--   PROPOSTA aplicada duas vezes e um grupo de 3 pessoas (anfitrião + 2 convidados) até
--   "fechado" e "pago", com as recusas. Saída em saida_prova.txt.
-- =====================================================================================


-- 1. Definições ---------------------------------------------------------------------
insert into public.platform_settings (key, value, description, category) values
  ('feature_pedido_grupo', 'false'::jsonb,
   'Pedido em grupo: quem abre partilha um link e cada pessoa junta o que quer; o anfitrião paga um pedido só. Desligado, a app não mostra nada disto.',
   'cliente'),
  ('pedido_grupo_max_pessoas', '10'::jsonb,
   'Pedido em grupo: número máximo de pessoas num grupo, a contar com quem abriu.',
   'cliente'),
  ('pedido_grupo_validade_horas', '24'::jsonb,
   'Pedido em grupo: horas que um grupo fica aberto. Depois disso conta como expirado.',
   'cliente')
on conflict (key) do nothing;


-- 2. Tabelas ------------------------------------------------------------------------
create table if not exists public.pedido_grupo (
  id                      uuid primary key default gen_random_uuid(),
  codigo                  text not null unique,
  restaurant_id           text not null,
  loja_nome               text not null,
  anfitriao_user_id       uuid not null references auth.users(id) on delete cascade,
  anfitriao_nome          text not null,
  prazo                   timestamptz,
  limite_por_pessoa_cents integer check (limite_por_pessoa_cents is null or limite_por_pessoa_cents > 0),
  estado                  text not null default 'aberto'
                          check (estado in ('aberto', 'fechado', 'pago', 'cancelado')),
  order_id                text,
  criado_em               timestamptz not null default now(),
  fechado_em              timestamptz,
  atualizado_em           timestamptz not null default now()
);

-- um grupo aberto por anfitrião (dois telemóveis da mesma conta caem no mesmo grupo)
create unique index if not exists pedido_grupo_um_aberto_por_anfitriao
  on public.pedido_grupo (anfitriao_user_id) where estado = 'aberto';
create index if not exists pedido_grupo_criado_em_idx on public.pedido_grupo (criado_em desc);
-- um pedido liga-se a um grupo só (fecha a corrida de duas ligações ao mesmo tempo)
create unique index if not exists pedido_grupo_um_pedido_por_grupo
  on public.pedido_grupo (order_id) where order_id is not null;

create table if not exists public.pedido_grupo_pessoas (
  grupo_id  uuid not null references public.pedido_grupo(id) on delete cascade,
  user_id   uuid not null references auth.users(id) on delete cascade,
  nome      text not null,
  entrou_em timestamptz not null default now(),
  saiu_em   timestamptz,
  primary key (grupo_id, user_id)
);

create table if not exists public.pedido_grupo_itens (
  id               uuid primary key default gen_random_uuid(),
  grupo_id         uuid not null references public.pedido_grupo(id) on delete cascade,
  user_id          uuid not null references auth.users(id) on delete cascade,
  product_id       text not null,
  produto_nome     text not null,
  opcoes           jsonb not null default '[]'::jsonb,
  quantidade       integer not null check (quantidade between 1 and 20),
  nota             text,
  preco_unit_cents integer not null check (preco_unit_cents >= 0),
  criado_em        timestamptz not null default now()
);
create index if not exists pedido_grupo_itens_grupo_idx on public.pedido_grupo_itens (grupo_id, user_id);

alter table public.pedido_grupo         enable row level security;
alter table public.pedido_grupo_pessoas enable row level security;
alter table public.pedido_grupo_itens   enable row level security;

revoke all on table public.pedido_grupo, public.pedido_grupo_pessoas, public.pedido_grupo_itens
  from public, anon, authenticated;
grant select on table public.pedido_grupo, public.pedido_grupo_pessoas, public.pedido_grupo_itens
  to authenticated;
grant all on table public.pedido_grupo, public.pedido_grupo_pessoas, public.pedido_grupo_itens
  to service_role;

-- Sem DROP (06/12/2026): cada política só se cria se ainda não existir.
do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                    and tablename = 'pedido_grupo' and policyname = 'pedido_grupo_admin_le') then
    create policy pedido_grupo_admin_le on public.pedido_grupo
      for select to authenticated using (public.is_admin());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public'
                    and tablename = 'pedido_grupo_pessoas' and policyname = 'pedido_grupo_pessoas_admin_le') then
    create policy pedido_grupo_pessoas_admin_le on public.pedido_grupo_pessoas
      for select to authenticated using (public.is_admin());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public'
                    and tablename = 'pedido_grupo_itens' and policyname = 'pedido_grupo_itens_admin_le') then
    create policy pedido_grupo_itens_admin_le on public.pedido_grupo_itens
      for select to authenticated using (public.is_admin());
  end if;
end $$;


-- 3. Funções de apoio (ninguém as chama de fora) --------------------------------------
create or replace function public._pedido_grupo_ligado()
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $fn$
  select coalesce(
    (select replace(value::text, '"', '') = 'true'
       from public.platform_settings where key = 'feature_pedido_grupo'),
    false);
$fn$;

create or replace function public._pedido_grupo_inteiro(p_chave text, p_recurso integer)
returns integer
language sql
stable
security definer
set search_path to 'public'
as $fn$
  select coalesce(
    (select case when replace(value::text, '"', '') ~ '^[0-9]{1,6}$'
                 then replace(value::text, '"', '')::integer end
       from public.platform_settings where key = p_chave),
    p_recurso);
$fn$;

-- Código do link: 10 símbolos de um alfabeto de 31 (sem 0/O nem 1/I/L, para se ditar
-- sem enganos). Os bytes vêm de gen_random_uuid() (gerador forte do Postgres); saltam-se
-- os bytes 6 e 8 de cada UUID, que levam a versão e a variante e não são ao acaso.
create or replace function public._pedido_grupo_codigo()
returns text
language plpgsql
volatile
set search_path to 'public'
as $fn$
declare
  v_alfabeto constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_bytes bytea := uuid_send(gen_random_uuid());
  v_out text := '';
  i integer;
begin
  foreach i in array array[0, 1, 2, 3, 4, 5, 9, 10, 11, 12] loop
    v_out := v_out || substr(v_alfabeto, (get_byte(v_bytes, i) % 31) + 1, 1);
  end loop;
  return v_out;
end;
$fn$;

-- Nome ou nota escritos por uma pessoa: sem quebras de linha nem controlos, espaços
-- juntos, cortado ao tamanho. Vazio devolve null.
create or replace function public._pedido_grupo_nome_limpo(p_texto text, p_max integer)
returns text
language sql
immutable
set search_path to 'public'
as $fn$
  select nullif(left(btrim(regexp_replace(regexp_replace(coalesce(p_texto, ''), '[[:cntrl:]]', ' ', 'g'),
                                           '\s+', ' ', 'g')), p_max), '');
$fn$;

-- Janela para pagar: depois de fechar, o anfitrião tem este tempo para fazer o pedido
-- pelo checkout normal. Passada a janela, o grupo fechado que não tem pedido feito
-- dentro dela expira (um pedido feito dentro dela liga-se mesmo que mais tarde).
create or replace function public._pedido_grupo_janela_pagar()
returns interval
language sql
immutable
set search_path to 'public'
as $fn$
  select interval '2 hours';
$fn$;

-- O pedido do anfitrião que pertence ao grupo fechado: o primeiro não cancelado nessa
-- loja feito entre o fecho e o fim da janela para pagar. Conta a hora do pedido, nunca
-- now(): um pedido feito dentro da janela é do grupo mesmo que se ligue mais tarde.
-- Um pedido é de UM grupo só:
--   - nunca um pedido que já está ligado a outro grupo;
--   - a janela corta-se no fecho do grupo seguinte do mesmo anfitrião na mesma loja
--     (não cancelado): o pedido pertence ao grupo fechado mais recente antes dele.
--     Assim um grupo que expirou sem pedido não "ressuscita" com o pedido de um grupo
--     que o anfitrião abriu e fechou a seguir.
-- O índice único pedido_grupo_um_pedido_por_grupo fecha a corrida de duas ligações.
-- Só LÊ orders.
create or replace function public._pedido_grupo_pedido_na_janela(
  p_anfitriao uuid, p_restaurant_id text, p_fechado_em timestamptz)
returns text
language sql
stable
security definer
set search_path to 'public'
as $fn$
  select o.id::text
    from public.orders o
   where o.user_id = p_anfitriao
     and o.restaurant_id::text = p_restaurant_id
     and o.created_at >= p_fechado_em
     and o.created_at <= p_fechado_em + public._pedido_grupo_janela_pagar()
     and coalesce(o.status, '') not in ('cancelled', 'rejected')
     and not exists (select 1 from public.pedido_grupo g2
                      where g2.order_id = o.id::text)
     and not exists (select 1 from public.pedido_grupo g3
                      where g3.anfitriao_user_id = p_anfitriao
                        and g3.restaurant_id = p_restaurant_id
                        and g3.estado <> 'cancelado'
                        and g3.fechado_em > p_fechado_em
                        and g3.fechado_em <= o.created_at)
   order by o.created_at asc
   limit 1;
$fn$;

-- Estado que a pessoa vê (não se escreve nada: é só leitura):
--   aberto há mais horas do que a validade                         → expirado
--   fechado há mais do que a janela para pagar, sem pedido nela    → expirado
--   fechado com pedido do anfitrião feito dentro da janela, mas ainda por ligar
--   (a app só pede a ligação depois das 2 h)                       → continua fechado,
--   para a app do anfitrião o ligar (pedido_grupo_ligar_pedido) em vez de o esquecer.
-- (06/12/2026) Só existe esta assinatura de cinco argumentos: a versão antiga de três
-- só existiu em rascunhos desta proposta, nunca em produção (SELECT a pg_proc de 06/12),
-- por isso não há nada a tirar e nenhuma chamada a usa.
create or replace function public._pedido_grupo_estado(
  p_estado text, p_criado_em timestamptz, p_fechado_em timestamptz,
  p_anfitriao uuid, p_restaurant_id text)
returns text
language sql
stable
security definer
set search_path to 'public'
as $fn$
  select case
    when p_estado = 'aberto'
     and now() > p_criado_em + make_interval(hours => public._pedido_grupo_inteiro('pedido_grupo_validade_horas', 24))
    then 'expirado'
    when p_estado = 'fechado'
     and now() > coalesce(p_fechado_em, p_criado_em) + public._pedido_grupo_janela_pagar()
     and public._pedido_grupo_pedido_na_janela(p_anfitriao, p_restaurant_id,
                                               coalesce(p_fechado_em, p_criado_em)) is null
    then 'expirado'
    else p_estado end;
$fn$;

-- As opções escolhidas batem com o produto? Devolve null se sim, ou a razão da recusa.
-- Mesma regra da ficha do produto na app: em cada grupo, pelo menos min_choices e no
-- máximo max_choices (1 quando o grupo é de escolha única).
create or replace function public._pedido_grupo_opcoes_ok(p_product_id text, p_opcoes jsonb)
returns text
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  v_falta integer;
  v_mais integer;
  v_estranhas integer;
begin
  -- escolha que não existe no produto, ou que está esgotada
  select count(*) into v_estranhas
    from jsonb_array_elements(p_opcoes) g
    cross join lateral jsonb_array_elements_text(coalesce(g.value->'items', '[]'::jsonb)) it(nome)
   where not exists (
     select 1
       from public.product_option_groups pog
       join public.product_option_items poi on poi.group_id = pog.id
      where pog.product_id = p_product_id
        and pog.name = g.value->>'group'
        and poi.name = it.nome
        and poi.is_available);
  if v_estranhas > 0 then return 'OPCAO_INVALIDA'; end if;

  select count(*) filter (where c.n < pog.min_choices),
         count(*) filter (where c.n > greatest(pog.max_choices, 1))
    into v_falta, v_mais
    from public.product_option_groups pog
    cross join lateral (
      select count(*)::integer as n
        from jsonb_array_elements(p_opcoes) g
        cross join lateral jsonb_array_elements_text(coalesce(g.value->'items', '[]'::jsonb)) it(nome)
       where g.value->>'group' = pog.name) c
   where pog.product_id = p_product_id;
  if v_falta > 0 then return 'OPCOES_EM_FALTA'; end if;
  if v_mais > 0 then return 'OPCOES_A_MAIS'; end if;
  return null;
end;
$fn$;

-- Preço de catálogo de UMA unidade, em cêntimos, pela mesma conta do orçamento
-- (quote_order_pricing): preço promocional se a promoção está ativa, mais as opções
-- pagas; loja não parceira leva a percentagem de non_partner_markup_pct, arredondada ao
-- cêntimo no produto e nas opções. SÓ para o limite por pessoa: nunca é cobrado.
create or replace function public._pedido_grupo_preco_cents(p_product_id text, p_opcoes jsonb, p_parceira boolean)
returns integer
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  v_base numeric;
  v_extras numeric;
  v_markup numeric;
begin
  -- Só leitura do preço para o limite: a promoção é vista pelo id do argumento,
  -- e a troca do preço no checkout continua só na migração autorizada (c4).
  select coalesce(
           case when public.product_promocao_ativa(p_product_id) then
             (select round(p.discount_price::numeric, 2) from public.products p
               where p.id = p_product_id)
           end,
           (select p.price from public.products p where p.id = p_product_id),
           0)
    into v_base;
  select t.extras_total into v_extras
    from public.order_line_options_extras(p_product_id, p_opcoes) t;
  v_extras := coalesce(v_extras, 0);
  if p_parceira then
    return round((v_base + v_extras) * 100)::integer;
  end if;
  select (value::text)::numeric into v_markup
    from public.platform_settings where key = 'non_partner_markup_pct';
  v_markup := coalesce(v_markup, 0.15);
  return round((round(v_base * (1 + v_markup), 2) + round(v_extras * (1 + v_markup), 2)) * 100)::integer;
end;
$fn$;

-- A lista do grupo tal como a pessoa p_uid a vê: os nomes e os pratos de todos; o id e o
-- preço só nos pratos dela. Nunca devolve o user_id de ninguém.
create or replace function public._pedido_grupo_vista(p_grupo_id uuid, p_uid uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  g public.pedido_grupo;
  v_pessoas jsonb;
  v_meu integer;
begin
  select * into g from public.pedido_grupo where id = p_grupo_id;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'NAO_ENCONTRADO');
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'nome', pe.nome,
           'eu', pe.user_id = p_uid,
           'anfitriao', pe.user_id = g.anfitriao_user_id,
           'itens', coalesce((
             select jsonb_agg(jsonb_build_object(
                      'id', case when it.user_id = p_uid then it.id end,
                      'product_id', it.product_id,
                      'produto', it.produto_nome,
                      'quantidade', it.quantidade,
                      'opcoes', it.opcoes,
                      'nota', it.nota,
                      'preco_unit_cents', case when it.user_id = p_uid then it.preco_unit_cents end)
                    order by it.criado_em, it.id)
               from public.pedido_grupo_itens it
              where it.grupo_id = g.id and it.user_id = pe.user_id), '[]'::jsonb))
         order by (pe.user_id = g.anfitriao_user_id) desc, pe.entrou_em, pe.user_id), '[]'::jsonb)
    into v_pessoas
    from public.pedido_grupo_pessoas pe
   where pe.grupo_id = g.id and pe.saiu_em is null;

  select coalesce(sum(it.preco_unit_cents * it.quantidade), 0)::integer into v_meu
    from public.pedido_grupo_itens it
   where it.grupo_id = g.id and it.user_id = p_uid;

  return jsonb_build_object(
    'ok', true,
    'codigo', g.codigo,
    'estado', public._pedido_grupo_estado(g.estado, g.criado_em, g.fechado_em, g.anfitriao_user_id, g.restaurant_id),
    'restaurant_id', g.restaurant_id,
    'loja_nome', g.loja_nome,
    'loja_aberta', coalesce((public.is_partner_open(g.restaurant_id, now())->>'is_open')::boolean, true),
    'anfitriao_nome', g.anfitriao_nome,
    'sou_anfitriao', g.anfitriao_user_id = p_uid,
    'prazo', g.prazo,
    'prazo_passado', g.prazo is not null and now() > g.prazo,
    'limite_por_pessoa_cents', g.limite_por_pessoa_cents,
    'meu_total_cents', v_meu,
    'pedido_id', case when g.anfitriao_user_id = p_uid then g.order_id end,
    'pessoas', v_pessoas);
end;
$fn$;

revoke all on function public._pedido_grupo_ligado() from public, anon, authenticated;
revoke all on function public._pedido_grupo_inteiro(text, integer) from public, anon, authenticated;
revoke all on function public._pedido_grupo_codigo() from public, anon, authenticated;
revoke all on function public._pedido_grupo_nome_limpo(text, integer) from public, anon, authenticated;
revoke all on function public._pedido_grupo_janela_pagar() from public, anon, authenticated;
revoke all on function public._pedido_grupo_pedido_na_janela(uuid, text, timestamptz) from public, anon, authenticated;
revoke all on function public._pedido_grupo_estado(text, timestamptz, timestamptz, uuid, text) from public, anon, authenticated;
revoke all on function public._pedido_grupo_opcoes_ok(text, jsonb) from public, anon, authenticated;
revoke all on function public._pedido_grupo_preco_cents(text, jsonb, boolean) from public, anon, authenticated;
revoke all on function public._pedido_grupo_vista(uuid, uuid) from public, anon, authenticated;
grant execute on function public._pedido_grupo_ligado() to service_role;
grant execute on function public._pedido_grupo_inteiro(text, integer) to service_role;
grant execute on function public._pedido_grupo_codigo() to service_role;
grant execute on function public._pedido_grupo_nome_limpo(text, integer) to service_role;
grant execute on function public._pedido_grupo_janela_pagar() to service_role;
grant execute on function public._pedido_grupo_pedido_na_janela(uuid, text, timestamptz) to service_role;
grant execute on function public._pedido_grupo_estado(text, timestamptz, timestamptz, uuid, text) to service_role;
grant execute on function public._pedido_grupo_opcoes_ok(text, jsonb) to service_role;
grant execute on function public._pedido_grupo_preco_cents(text, jsonb, boolean) to service_role;
grant execute on function public._pedido_grupo_vista(uuid, uuid) to service_role;


-- 4. Funções da app -------------------------------------------------------------------

-- 4.1 O anfitrião abre o grupo de uma loja.
create or replace function public.pedido_grupo_criar(
  p_restaurant_id text,
  p_nome text,
  p_prazo_minutos integer default null,
  p_limite_cents integer default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_uid uuid := auth.uid();
  v_nome text := public._pedido_grupo_nome_limpo(p_nome, 30);
  v_loja record;
  g public.pedido_grupo;
  v_codigo text;
  v_tentativa integer := 0;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'reason', 'SESSAO_NECESSARIA');
  end if;
  if not public._pedido_grupo_ligado() then
    return jsonb_build_object('ok', false, 'reason', 'DESLIGADO');
  end if;
  if public.is_conta_convidado()
     or exists (select 1 from auth.users u where u.id = v_uid and coalesce(u.is_anonymous, false)) then
    return jsonb_build_object('ok', false, 'reason', 'CONTA_NECESSARIA');
  end if;
  if v_nome is null then
    return jsonb_build_object('ok', false, 'reason', 'NOME_EM_FALTA');
  end if;
  if p_prazo_minutos is not null and p_prazo_minutos not between 5 and 720 then
    return jsonb_build_object('ok', false, 'reason', 'PRAZO_INVALIDO');
  end if;
  if p_limite_cents is not null and p_limite_cents not between 100 and 20000 then
    return jsonb_build_object('ok', false, 'reason', 'LIMITE_INVALIDO');
  end if;

  select r.id, r.name into v_loja
    from public.restaurants r
   where r.id = p_restaurant_id
     and r.approval_status = 'approved'
     and not coalesce(r.coming_soon, false);
  if not found or p_restaurant_id = any (coalesce(public.lojas_escondidas_para_mim(), '{}'::text[])) then
    return jsonb_build_object('ok', false, 'reason', 'LOJA_INDISPONIVEL');
  end if;

  -- grupos abertos deste anfitrião que já passaram a validade deixam de contar
  update public.pedido_grupo
     set estado = 'cancelado', atualizado_em = now()
   where anfitriao_user_id = v_uid
     and estado = 'aberto'
     and public._pedido_grupo_estado(estado, criado_em, fechado_em, anfitriao_user_id, restaurant_id) = 'expirado';

  loop
    select * into g from public.pedido_grupo
     where anfitriao_user_id = v_uid and estado = 'aberto';
    if found then
      if g.restaurant_id = p_restaurant_id then
        -- a mesma conta noutro telemóvel: é o mesmo grupo
        return public._pedido_grupo_vista(g.id, v_uid) || jsonb_build_object('ja_existia', true);
      end if;
      return jsonb_build_object('ok', false, 'reason', 'JA_TENS_GRUPO',
                                'codigo', g.codigo, 'loja_nome', g.loja_nome);
    end if;

    v_tentativa := v_tentativa + 1;
    if v_tentativa > 5 then
      raise exception 'pedido_grupo_criar: não foi possível gerar um código livre';
    end if;
    v_codigo := public._pedido_grupo_codigo();
    begin
      insert into public.pedido_grupo
        (codigo, restaurant_id, loja_nome, anfitriao_user_id, anfitriao_nome, prazo, limite_por_pessoa_cents)
      values
        (v_codigo, v_loja.id, coalesce(v_loja.name, 'Loja'), v_uid, v_nome,
         case when p_prazo_minutos is not null then now() + make_interval(mins => p_prazo_minutos) end,
         p_limite_cents)
      returning * into g;
      exit;
    exception when unique_violation then
      -- código repetido, ou o outro telemóvel da mesma conta abriu primeiro: volta ao início
      null;
    end;
  end loop;

  insert into public.pedido_grupo_pessoas (grupo_id, user_id, nome) values (g.id, v_uid, v_nome);
  return public._pedido_grupo_vista(g.id, v_uid) || jsonb_build_object('ja_existia', false);
end;
$fn$;

-- 4.2 Quem recebe o link espreita antes de entrar. ABERTA A ANON de propósito (página
-- pública por link): só o nome da loja, o primeiro nome de quem convidou, estado e prazo.
create or replace function public.pedido_grupo_espreitar(p_codigo text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  g public.pedido_grupo;
begin
  if not public._pedido_grupo_ligado() then
    return jsonb_build_object('ok', false, 'reason', 'DESLIGADO');
  end if;
  select * into g from public.pedido_grupo where codigo = upper(btrim(coalesce(p_codigo, '')));
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'NAO_ENCONTRADO');
  end if;
  return jsonb_build_object(
    'ok', true,
    'codigo', g.codigo,
    'estado', public._pedido_grupo_estado(g.estado, g.criado_em, g.fechado_em, g.anfitriao_user_id, g.restaurant_id),
    'loja_nome', g.loja_nome,
    'anfitriao_nome', split_part(g.anfitriao_nome, ' ', 1),
    'prazo', g.prazo,
    'prazo_passado', g.prazo is not null and now() > g.prazo,
    'limite_por_pessoa_cents', g.limite_por_pessoa_cents);
end;
$fn$;

-- 4.3 O convidado entra com o nome que escreve.
create or replace function public.pedido_grupo_entrar(p_codigo text, p_nome text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_uid uuid := auth.uid();
  v_nome text := public._pedido_grupo_nome_limpo(p_nome, 30);
  g public.pedido_grupo;
  v_estado text;
  v_ja boolean;
  v_pessoas integer;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'reason', 'SESSAO_NECESSARIA');
  end if;
  if not public._pedido_grupo_ligado() then
    return jsonb_build_object('ok', false, 'reason', 'DESLIGADO');
  end if;
  if public.is_conta_convidado() then
    return jsonb_build_object('ok', false, 'reason', 'CONTA_NECESSARIA');
  end if;
  -- "for update": duas entradas ao mesmo tempo contam-se uma a seguir à outra (lotação)
  select * into g from public.pedido_grupo
   where codigo = upper(btrim(coalesce(p_codigo, ''))) for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'NAO_ENCONTRADO');
  end if;

  select exists (select 1 from public.pedido_grupo_pessoas pe
                  where pe.grupo_id = g.id and pe.user_id = v_uid and pe.saiu_em is null)
    into v_ja;
  if v_ja then
    -- já lá está (o outro telemóvel da mesma conta, ou voltou ao link): só relê
    return public._pedido_grupo_vista(g.id, v_uid);
  end if;

  v_estado := public._pedido_grupo_estado(g.estado, g.criado_em, g.fechado_em, g.anfitriao_user_id, g.restaurant_id);
  if v_estado <> 'aberto' then
    return jsonb_build_object('ok', false, 'reason',
      case v_estado when 'cancelado' then 'GRUPO_CANCELADO'
                    when 'expirado' then 'GRUPO_EXPIRADO'
                    else 'GRUPO_FECHADO' end);
  end if;
  if g.prazo is not null and now() > g.prazo then
    return jsonb_build_object('ok', false, 'reason', 'PRAZO_PASSADO');
  end if;
  if v_nome is null then
    return jsonb_build_object('ok', false, 'reason', 'NOME_EM_FALTA');
  end if;

  select count(*) into v_pessoas from public.pedido_grupo_pessoas pe
   where pe.grupo_id = g.id and pe.saiu_em is null;
  if v_pessoas >= public._pedido_grupo_inteiro('pedido_grupo_max_pessoas', 10) then
    return jsonb_build_object('ok', false, 'reason', 'GRUPO_CHEIO');
  end if;

  insert into public.pedido_grupo_pessoas (grupo_id, user_id, nome)
  values (g.id, v_uid, v_nome)
  on conflict (grupo_id, user_id)
  do update set nome = excluded.nome, saiu_em = null, entrou_em = now();
  return public._pedido_grupo_vista(g.id, v_uid);
end;
$fn$;

-- 4.4 A lista do grupo. Só para quem lá está (ou o admin).
create or replace function public.pedido_grupo_ler(p_codigo text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  v_uid uuid := auth.uid();
  g public.pedido_grupo;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'reason', 'SESSAO_NECESSARIA');
  end if;
  select * into g from public.pedido_grupo where codigo = upper(btrim(coalesce(p_codigo, '')));
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'NAO_ENCONTRADO');
  end if;
  if not public.is_admin()
     and not exists (select 1 from public.pedido_grupo_pessoas pe
                      where pe.grupo_id = g.id and pe.user_id = v_uid and pe.saiu_em is null) then
    return jsonb_build_object('ok', false, 'reason', 'NAO_ES_DO_GRUPO');
  end if;
  return public._pedido_grupo_vista(g.id, v_uid);
end;
$fn$;

-- 4.5 Junta um prato ao grupo.
create or replace function public.pedido_grupo_por_item(
  p_codigo text,
  p_product_id text,
  p_quantidade integer,
  p_opcoes jsonb default '[]'::jsonb,
  p_nota text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_uid uuid := auth.uid();
  g public.pedido_grupo;
  v_estado text;
  v_prod record;
  v_parceira boolean;
  v_opcoes jsonb;
  v_motivo text;
  v_nota text := public._pedido_grupo_nome_limpo(p_nota, 140);
  v_unit integer;
  v_gasto integer;
  v_igual public.pedido_grupo_itens;
  v_linhas integer;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'reason', 'SESSAO_NECESSARIA');
  end if;
  if not public._pedido_grupo_ligado() then
    return jsonb_build_object('ok', false, 'reason', 'DESLIGADO');
  end if;
  -- "for share": vários pratos entram ao mesmo tempo, mas o fecho espera por eles (e
  -- quem chega depois do fecho já encontra o grupo fechado).
  select * into g from public.pedido_grupo
   where codigo = upper(btrim(coalesce(p_codigo, ''))) for share;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'NAO_ENCONTRADO');
  end if;
  -- "for update" na linha da pessoa: a mesma conta em dois telemóveis junta um prato de
  -- cada vez, para o limite nunca ser passado pelos dois ao mesmo tempo.
  perform 1 from public.pedido_grupo_pessoas pe
    where pe.grupo_id = g.id and pe.user_id = v_uid and pe.saiu_em is null for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'NAO_ES_DO_GRUPO');
  end if;
  v_estado := public._pedido_grupo_estado(g.estado, g.criado_em, g.fechado_em, g.anfitriao_user_id, g.restaurant_id);
  if v_estado <> 'aberto' then
    return jsonb_build_object('ok', false, 'reason',
      case v_estado when 'cancelado' then 'GRUPO_CANCELADO'
                    when 'expirado' then 'GRUPO_EXPIRADO'
                    else 'GRUPO_FECHADO' end);
  end if;
  if g.prazo is not null and now() > g.prazo then
    return jsonb_build_object('ok', false, 'reason', 'PRAZO_PASSADO');
  end if;
  if p_quantidade is null or p_quantidade not between 1 and 20 then
    return jsonb_build_object('ok', false, 'reason', 'QUANTIDADE_INVALIDA');
  end if;

  select p.id, p.name, p.is_available, p.esgotado_ate into v_prod
    from public.products p
   where p.id = p_product_id and p.restaurant_id = g.restaurant_id;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'PRODUTO_DE_OUTRA_LOJA');
  end if;
  if not coalesce(v_prod.is_available, true)
     or (v_prod.esgotado_ate is not null and v_prod.esgotado_ate > now())
     or p_product_id like 'premio-checkin-%' then
    return jsonb_build_object('ok', false, 'reason', 'PRODUTO_INDISPONIVEL');
  end if;

  -- só [{group, items:[nomes]}], sem mais nada do que veio do telemóvel
  if p_opcoes is null or jsonb_typeof(p_opcoes) <> 'array' then
    v_opcoes := '[]'::jsonb;
  else
    select coalesce(jsonb_agg(jsonb_build_object(
             'group', e.value->>'group',
             'items', (select coalesce(jsonb_agg(t.nome), '[]'::jsonb)
                         from jsonb_array_elements_text(
                                case when jsonb_typeof(e.value->'items') = 'array'
                                     then e.value->'items' else '[]'::jsonb end) t(nome)))
           order by e.ordinality), '[]'::jsonb)
      into v_opcoes
      from jsonb_array_elements(p_opcoes) with ordinality e
     where jsonb_typeof(e.value) = 'object'
       and jsonb_typeof(e.value->'items') = 'array'
       and jsonb_array_length(e.value->'items') > 0;
  end if;
  v_motivo := public._pedido_grupo_opcoes_ok(p_product_id, v_opcoes);
  if v_motivo is not null then
    return jsonb_build_object('ok', false, 'reason', v_motivo);
  end if;

  select r.is_partner into v_parceira from public.restaurants r where r.id = g.restaurant_id;
  v_unit := public._pedido_grupo_preco_cents(p_product_id, v_opcoes, coalesce(v_parceira, false));

  if g.limite_por_pessoa_cents is not null then
    select coalesce(sum(it.preco_unit_cents * it.quantidade), 0)::integer into v_gasto
      from public.pedido_grupo_itens it
     where it.grupo_id = g.id and it.user_id = v_uid;
    if v_gasto + v_unit * p_quantidade > g.limite_por_pessoa_cents then
      return jsonb_build_object('ok', false, 'reason', 'LIMITE_EXCEDIDO',
                                'limite_cents', g.limite_por_pessoa_cents,
                                'gasto_cents', v_gasto,
                                'falta_cents', greatest(g.limite_por_pessoa_cents - v_gasto, 0));
    end if;
  end if;

  select * into v_igual from public.pedido_grupo_itens it
   where it.grupo_id = g.id and it.user_id = v_uid
     and it.product_id = p_product_id
     and it.opcoes = v_opcoes
     and coalesce(it.nota, '') = coalesce(v_nota, '')
   limit 1;
  if found then
    if v_igual.quantidade + p_quantidade > 20 then
      return jsonb_build_object('ok', false, 'reason', 'QUANTIDADE_INVALIDA');
    end if;
    update public.pedido_grupo_itens
       set quantidade = quantidade + p_quantidade, preco_unit_cents = v_unit
     where id = v_igual.id;
  else
    select count(*) into v_linhas from public.pedido_grupo_itens it
     where it.grupo_id = g.id and it.user_id = v_uid;
    if v_linhas >= 30 then
      return jsonb_build_object('ok', false, 'reason', 'ITENS_A_MAIS');
    end if;
    insert into public.pedido_grupo_itens
      (grupo_id, user_id, product_id, produto_nome, opcoes, quantidade, nota, preco_unit_cents)
    values
      (g.id, v_uid, p_product_id, coalesce(v_prod.name, 'Produto'), v_opcoes, p_quantidade, v_nota, v_unit);
  end if;
  return public._pedido_grupo_vista(g.id, v_uid);
end;
$fn$;

-- 4.6 Tira um prato. Só o próprio.
create or replace function public.pedido_grupo_tirar_item(p_codigo text, p_item_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_uid uuid := auth.uid();
  g public.pedido_grupo;
  v_tirados integer;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'reason', 'SESSAO_NECESSARIA');
  end if;
  select * into g from public.pedido_grupo
   where codigo = upper(btrim(coalesce(p_codigo, ''))) for share;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'NAO_ENCONTRADO');
  end if;
  if not exists (select 1 from public.pedido_grupo_pessoas pe
                  where pe.grupo_id = g.id and pe.user_id = v_uid and pe.saiu_em is null) then
    return jsonb_build_object('ok', false, 'reason', 'NAO_ES_DO_GRUPO');
  end if;
  if g.estado <> 'aberto' then
    return jsonb_build_object('ok', false, 'reason', 'GRUPO_FECHADO');
  end if;
  delete from public.pedido_grupo_itens it
   where it.id = p_item_id and it.grupo_id = g.id and it.user_id = v_uid;
  get diagnostics v_tirados = row_count;
  if v_tirados = 0 then
    return jsonb_build_object('ok', false, 'reason', 'ITEM_NAO_E_TEU');
  end if;
  return public._pedido_grupo_vista(g.id, v_uid);
end;
$fn$;

-- 4.7 O convidado sai: os pratos dele saem com ele. O anfitrião não sai, cancela.
create or replace function public.pedido_grupo_sair(p_codigo text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_uid uuid := auth.uid();
  g public.pedido_grupo;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'reason', 'SESSAO_NECESSARIA');
  end if;
  select * into g from public.pedido_grupo
   where codigo = upper(btrim(coalesce(p_codigo, ''))) for share;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'NAO_ENCONTRADO');
  end if;
  if g.anfitriao_user_id = v_uid then
    return jsonb_build_object('ok', false, 'reason', 'ANFITRIAO_NAO_SAI');
  end if;
  if not exists (select 1 from public.pedido_grupo_pessoas pe
                  where pe.grupo_id = g.id and pe.user_id = v_uid and pe.saiu_em is null) then
    return jsonb_build_object('ok', false, 'reason', 'NAO_ES_DO_GRUPO');
  end if;
  if g.estado <> 'aberto' then
    -- já fechado: os pratos já estão no carrinho do anfitrião, sair não muda nada
    return jsonb_build_object('ok', false, 'reason', 'GRUPO_FECHADO');
  end if;
  delete from public.pedido_grupo_itens it where it.grupo_id = g.id and it.user_id = v_uid;
  update public.pedido_grupo_pessoas
     set saiu_em = now()
   where grupo_id = g.id and user_id = v_uid;
  return jsonb_build_object('ok', true, 'saiu', true);
end;
$fn$;

-- 4.8 Só o anfitrião: fecha o grupo e recebe os pratos de todos, com os dados de
-- catálogo de AGORA (nome, preço base, opções pagas, disponível ou não). A app monta o
-- carrinho com estes dados; quem cobra é o checkout normal, que volta a ler os preços.
-- Chamar outra vez num grupo já fechado devolve o mesmo (o outro telemóvel, ou a app
-- que fechou a meio).
create or replace function public.pedido_grupo_fechar(p_codigo text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_uid uuid := auth.uid();
  g public.pedido_grupo;
  v_estado text;
  v_ja boolean := false;
  v_parceira boolean;
  v_itens jsonb;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'reason', 'SESSAO_NECESSARIA');
  end if;
  if not public._pedido_grupo_ligado() then
    return jsonb_build_object('ok', false, 'reason', 'DESLIGADO');
  end if;
  select * into g from public.pedido_grupo
   where codigo = upper(btrim(coalesce(p_codigo, ''))) for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'NAO_ENCONTRADO');
  end if;
  if g.anfitriao_user_id <> v_uid then
    return jsonb_build_object('ok', false, 'reason', 'SO_O_ANFITRIAO');
  end if;
  v_estado := public._pedido_grupo_estado(g.estado, g.criado_em, g.fechado_em, g.anfitriao_user_id, g.restaurant_id);
  if v_estado = 'fechado' then
    v_ja := true;
  elsif v_estado <> 'aberto' then
    return jsonb_build_object('ok', false, 'reason',
      case v_estado when 'cancelado' then 'GRUPO_CANCELADO'
                    when 'expirado' then 'GRUPO_EXPIRADO'
                    else 'GRUPO_PAGO' end);
  end if;
  if not exists (select 1 from public.pedido_grupo_itens it where it.grupo_id = g.id) then
    return jsonb_build_object('ok', false, 'reason', 'SEM_ITENS');
  end if;

  if not v_ja then
    update public.pedido_grupo
       set estado = 'fechado', fechado_em = now(), atualizado_em = now()
     where id = g.id;
  end if;

  select coalesce(r.is_partner, false) into v_parceira
    from public.restaurants r where r.id = g.restaurant_id;

  select coalesce(jsonb_agg(jsonb_build_object(
           'pessoa', pe.nome,
           'product_id', it.product_id,
           'produto', coalesce(p.name, it.produto_nome),
           'quantidade', it.quantidade,
           'opcoes', it.opcoes,
           'nota', it.nota,
           'disponivel', (p.id is not null
                          and coalesce(p.is_available, true)
                          and (p.esgotado_ate is null or p.esgotado_ate <= now())
                          and public._pedido_grupo_opcoes_ok(it.product_id, it.opcoes) is null),
           'preco_base', coalesce(
              (select round(p2.discount_price::numeric, 2) from public.products p2
                where p2.id = it.product_id and public.product_promocao_ativa(p2.id)),
              p.price, 0),
           'extras', coalesce((select t.extras_total
                                 from public.order_line_options_extras(it.product_id, it.opcoes) t), 0),
           'deposit_units', coalesce(p.deposit_units, 0) + coalesce((
              select sum(poi.deposit_units)::integer
                from jsonb_array_elements(it.opcoes) og
                cross join lateral jsonb_array_elements_text(og.value->'items') oi(nome)
                join public.product_option_groups pog
                  on pog.product_id = it.product_id and pog.name = og.value->>'group'
                join public.product_option_items poi
                  on poi.group_id = pog.id and poi.name = oi.nome), 0),
           'age_restricted', coalesce(p.age_restricted, false),
           'variable_weight', coalesce(p.variable_weight, false))
         order by (pe.user_id = g.anfitriao_user_id) desc, pe.entrou_em, pe.user_id, it.criado_em, it.id),
         '[]'::jsonb)
    into v_itens
    from public.pedido_grupo_itens it
    join public.pedido_grupo_pessoas pe on pe.grupo_id = it.grupo_id and pe.user_id = it.user_id
    left join public.products p on p.id = it.product_id and p.restaurant_id = g.restaurant_id
   where it.grupo_id = g.id;

  return jsonb_build_object(
    'ok', true,
    'codigo', g.codigo,
    'estado', 'fechado',
    'ja_estava_fechado', v_ja,
    'restaurant_id', g.restaurant_id,
    'loja_nome', g.loja_nome,
    'loja_parceira', v_parceira,
    'itens', v_itens);
end;
$fn$;

-- 4.9 Só o anfitrião: cancela (aberto ou fechado; nunca depois de pago).
create or replace function public.pedido_grupo_cancelar(p_codigo text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_uid uuid := auth.uid();
  g public.pedido_grupo;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'reason', 'SESSAO_NECESSARIA');
  end if;
  select * into g from public.pedido_grupo
   where codigo = upper(btrim(coalesce(p_codigo, ''))) for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'NAO_ENCONTRADO');
  end if;
  if g.anfitriao_user_id <> v_uid then
    return jsonb_build_object('ok', false, 'reason', 'SO_O_ANFITRIAO');
  end if;
  if g.estado = 'pago' then
    return jsonb_build_object('ok', false, 'reason', 'GRUPO_PAGO');
  end if;
  if g.estado <> 'cancelado' then
    update public.pedido_grupo
       set estado = 'cancelado', atualizado_em = now()
     where id = g.id;
  end if;
  return jsonb_build_object('ok', true, 'estado', 'cancelado');
end;
$fn$;

-- 4.10 Só o anfitrião: depois do checkout normal, liga o grupo fechado ao pedido que ele
-- fez a seguir nessa loja: o primeiro não cancelado entre o fecho e o fim da janela para
-- pagar (2 horas). Procura-se o pedido PRIMEIRO, pela hora a que foi feito: um pedido
-- feito dentro da janela liga-se mesmo que a app só o peça depois das 2 horas. Só dá
-- GRUPO_EXPIRADO quando não há pedido na janela e a janela já passou. Só LÊ orders.
create or replace function public.pedido_grupo_ligar_pedido(p_codigo text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_uid uuid := auth.uid();
  g public.pedido_grupo;
  v_pedido text;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'reason', 'SESSAO_NECESSARIA');
  end if;
  select * into g from public.pedido_grupo
   where codigo = upper(btrim(coalesce(p_codigo, ''))) for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'NAO_ENCONTRADO');
  end if;
  if g.anfitriao_user_id <> v_uid then
    return jsonb_build_object('ok', false, 'reason', 'SO_O_ANFITRIAO');
  end if;
  if g.estado = 'pago' then
    return jsonb_build_object('ok', true, 'estado', 'pago', 'pedido_id', g.order_id);
  end if;
  if g.estado <> 'fechado' then
    -- aberto há mais do que a validade conta como expirado; o resto não está fechado
    if public._pedido_grupo_estado(g.estado, g.criado_em, g.fechado_em, g.anfitriao_user_id, g.restaurant_id) = 'expirado' then
      return jsonb_build_object('ok', false, 'reason', 'GRUPO_EXPIRADO');
    end if;
    return jsonb_build_object('ok', false, 'reason', 'GRUPO_NAO_FECHADO');
  end if;
  -- primeiro o pedido, pela hora a que foi feito (nunca pela hora de agora)
  v_pedido := public._pedido_grupo_pedido_na_janela(
    v_uid, g.restaurant_id, coalesce(g.fechado_em, g.criado_em));
  if v_pedido is null then
    if now() > coalesce(g.fechado_em, g.criado_em) + public._pedido_grupo_janela_pagar() then
      return jsonb_build_object('ok', false, 'reason', 'GRUPO_EXPIRADO');
    end if;
    return jsonb_build_object('ok', false, 'reason', 'PEDIDO_NAO_ENCONTRADO');
  end if;
  begin
    update public.pedido_grupo
       set estado = 'pago', order_id = v_pedido, atualizado_em = now()
     where id = g.id;
  exception when unique_violation then
    -- outro grupo ligou-se a este pedido no mesmo instante: não é deste
    return jsonb_build_object('ok', false, 'reason', 'PEDIDO_NAO_ENCONTRADO');
  end;
  return jsonb_build_object('ok', true, 'estado', 'pago', 'pedido_id', v_pedido);
end;
$fn$;

revoke all on function public.pedido_grupo_criar(text, text, integer, integer) from public, anon;
revoke all on function public.pedido_grupo_espreitar(text) from public, anon;
revoke all on function public.pedido_grupo_entrar(text, text) from public, anon;
revoke all on function public.pedido_grupo_ler(text) from public, anon;
revoke all on function public.pedido_grupo_por_item(text, text, integer, jsonb, text) from public, anon;
revoke all on function public.pedido_grupo_tirar_item(text, uuid) from public, anon;
revoke all on function public.pedido_grupo_sair(text) from public, anon;
revoke all on function public.pedido_grupo_fechar(text) from public, anon;
revoke all on function public.pedido_grupo_cancelar(text) from public, anon;
revoke all on function public.pedido_grupo_ligar_pedido(text) from public, anon;

grant execute on function public.pedido_grupo_criar(text, text, integer, integer) to authenticated, service_role;
grant execute on function public.pedido_grupo_entrar(text, text) to authenticated, service_role;
grant execute on function public.pedido_grupo_ler(text) to authenticated, service_role;
grant execute on function public.pedido_grupo_por_item(text, text, integer, jsonb, text) to authenticated, service_role;
grant execute on function public.pedido_grupo_tirar_item(text, uuid) to authenticated, service_role;
grant execute on function public.pedido_grupo_sair(text) to authenticated, service_role;
grant execute on function public.pedido_grupo_fechar(text) to authenticated, service_role;
grant execute on function public.pedido_grupo_cancelar(text) to authenticated, service_role;
grant execute on function public.pedido_grupo_ligar_pedido(text) to authenticated, service_role;
-- ABERTA A ANON, com motivo: é a página pública do link. Quem ainda não entrou na conta
-- vê "A Ana convidou-te para pedir de <loja>" antes de lhe pedirmos para entrar. Só lê.
grant execute on function public.pedido_grupo_espreitar(text) to anon, authenticated, service_role;


-- 5. Painel admin ---------------------------------------------------------------------
create or replace function public.admin_pedido_grupo_listar(p_limite integer default 100)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  v_grupos jsonb;
begin
  if not public.is_admin() then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  select coalesce(jsonb_agg(x.linha order by x.criado_em desc), '[]'::jsonb) into v_grupos
    from (
      select g.criado_em,
             jsonb_build_object(
               'id', g.id,
               'codigo', g.codigo,
               'loja', g.loja_nome,
               'anfitriao', g.anfitriao_nome,
               'pessoas', (select count(*) from public.pedido_grupo_pessoas pe
                            where pe.grupo_id = g.id and pe.saiu_em is null),
               'itens', (select coalesce(sum(it.quantidade), 0) from public.pedido_grupo_itens it
                          where it.grupo_id = g.id),
               'estado', public._pedido_grupo_estado(g.estado, g.criado_em, g.fechado_em, g.anfitriao_user_id, g.restaurant_id),
               'pedido_id', g.order_id,
               'pedido_estado', (select o.status from public.orders o where o.id::text = g.order_id),
               'criado_em', to_char(g.criado_em at time zone 'Europe/Lisbon', 'DD/MM/YYYY HH24:MI'),
               'prazo', case when g.prazo is not null
                             then to_char(g.prazo at time zone 'Europe/Lisbon', 'DD/MM HH24:MI') end,
               'limite_por_pessoa_cents', g.limite_por_pessoa_cents) as linha
        from public.pedido_grupo g
       order by g.criado_em desc
       limit greatest(1, least(coalesce(p_limite, 100), 500))) x;
  return jsonb_build_object(
    'ok', true,
    'ligado', public._pedido_grupo_ligado(),
    'max_pessoas', public._pedido_grupo_inteiro('pedido_grupo_max_pessoas', 10),
    'validade_horas', public._pedido_grupo_inteiro('pedido_grupo_validade_horas', 24),
    'grupos', v_grupos);
end;
$fn$;

create or replace function public.admin_pedido_grupo_configurar(p_ligado boolean)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
begin
  if not public.is_admin() then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  if p_ligado is null then
    raise exception 'valor_em_falta';
  end if;
  update public.platform_settings
     set value = to_jsonb(p_ligado), updated_at = now(), updated_by = auth.uid()
   where key = 'feature_pedido_grupo';
  perform public.log_admin_action(
    'pedido_grupo_configurar'::text, 'platform_setting'::text, 'feature_pedido_grupo'::text,
    jsonb_build_object('ligado', p_ligado));
  return public.admin_pedido_grupo_listar(100);
end;
$fn$;

create or replace function public.admin_pedido_grupo_cancelar(p_grupo_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  g public.pedido_grupo;
begin
  if not public.is_admin() then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  select * into g from public.pedido_grupo where id = p_grupo_id for update;
  if not found then
    raise exception 'grupo_nao_encontrado';
  end if;
  if g.estado = 'pago' then
    raise exception 'grupo_ja_pago';
  end if;
  if g.estado <> 'cancelado' then
    update public.pedido_grupo
       set estado = 'cancelado', atualizado_em = now()
     where id = g.id;
    perform public.log_admin_action(
      'pedido_grupo_cancelar'::text, 'pedido_grupo'::text, g.id::text,
      jsonb_build_object('codigo', g.codigo, 'estado_antes', g.estado));
  end if;
  return public.admin_pedido_grupo_listar(100);
end;
$fn$;

revoke all on function public.admin_pedido_grupo_listar(integer) from public, anon;
revoke all on function public.admin_pedido_grupo_configurar(boolean) from public, anon;
revoke all on function public.admin_pedido_grupo_cancelar(uuid) from public, anon;
grant execute on function public.admin_pedido_grupo_listar(integer) to authenticated, service_role;
grant execute on function public.admin_pedido_grupo_configurar(boolean) to authenticated, service_role;
grant execute on function public.admin_pedido_grupo_cancelar(uuid) to authenticated, service_role;
