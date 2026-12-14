-- 14/12/2026 (Danilo, teste no iPhone; pedido da Claude.ai às 05:05): o cliente
-- preenche TUDO no site do clube (camisola, nome, email, telemóvel, morada) e o
-- botão amarelo "Pagar na Bora" leva direto ao pagamento da Bora com o carrinho
-- e os dados já carregados.
--
-- Como funciona:
--   1. O site chama site_checkout_criar (anon pode, com limite por IP e minuto).
--      O servidor valida produtos e opções (o PREÇO NUNCA vem do site: a app
--      volta a ler produto e opções da loja), guarda tudo nesta tabela fechada
--      e devolve um código de uso único que expira em 30 minutos e o link
--      https://app.boraguarda.com/l/loja/<loja>?checkout=<código>.
--      Os dados pessoais NUNCA vão no link: só o código.
--   2. A app abre o link, chama site_checkout_ler(código) UMA vez, enche o
--      carrinho, preenche o contacto e a morada e segue para o pagamento.
--
-- Linhas (p_itens): o MESMO formato do link que enche o carrinho
-- (services/link_carrinho.dart), em JSON:
--   [{"add":"gfc-camisola-principal-2026-27","kit":"principal","tam":"M",
--     "nome":"SILVA","num":"7","qtd":1}, ...]   (1 a 10 linhas)
-- Contacto (p_contacto): {"nome","email","telefone","morada","codigo_postal"}.
-- Entrega (p_entrega, opcional): {"modo":"terca","data":"2026-12-22","janela":"tarde"}
--   ou {"modo":"levantar"} / {"modo":"rapida"}; a app confere-a com as opções
--   da loja e, se já não valer, pede a janela no carrinho.
--
-- Nada mexe em dinheiro, preços ou pedidos: o pedido nasce como sempre, no
-- ecrã de pagamento, pelo create_order (que continua a recusar lojas em
-- "Abre em breve" com STORE_COMING_SOON).

create table if not exists public.site_checkout (
  codigo        text primary key,
  restaurant_id text not null references public.restaurants(id) on delete cascade,
  itens         jsonb not null,
  contacto      jsonb not null,
  entrega       jsonb,
  ip            text,
  criado_em     timestamptz not null default now(),
  expira_em     timestamptz not null default (now() + interval '30 minutes'),
  usado_em      timestamptz
);

alter table public.site_checkout enable row level security;
-- RLS fechada: sem políticas. Só as funções abaixo (security definer) lhe tocam.
revoke all on public.site_checkout from anon, authenticated;

create table if not exists public.site_checkout_limite (
  ip      text not null,
  minuto  timestamptz not null,
  acao    text not null,
  n       int not null default 1,
  primary key (ip, minuto, acao)
);
alter table public.site_checkout_limite enable row level security;
revoke all on public.site_checkout_limite from anon, authenticated;

-- IP de quem chama (Cloudflare/PostgREST) e o limite por minuto.
create or replace function public._site_checkout_dentro_do_limite(p_acao text, p_max int)
returns boolean
language plpgsql
volatile
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_h json := coalesce(nullif(current_setting('request.headers', true), ''), '{}')::json;
  v_ip text := coalesce(nullif(v_h->>'cf-connecting-ip', ''),
                        nullif(trim(split_part(coalesce(v_h->>'x-forwarded-for', ''), ',', 1)), ''),
                        'desconhecido');
  v_min timestamptz := date_trunc('minute', now());
  v_n int;
begin
  delete from public.site_checkout_limite where minuto < now() - interval '10 minutes';
  insert into public.site_checkout_limite (ip, minuto, acao, n)
  values (v_ip, v_min, p_acao, 1)
  on conflict (ip, minuto, acao) do update set n = site_checkout_limite.n + 1
  returning n into v_n;
  return v_n <= p_max;
end;
$function$;

revoke all on function public._site_checkout_dentro_do_limite(text, int) from public, anon, authenticated;

create or replace function public.site_checkout_criar(
  p_restaurant_id text,
  p_itens jsonb,
  p_contacto jsonb,
  p_entrega jsonb default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_loja public.restaurants;
  v_linhas jsonb := '[]'::jsonb;
  v_l jsonb;
  v_i int := 0;
  v_id text;
  v_kit text;
  v_tam text;
  v_nome text;
  v_num text;
  v_qtd int;
  v_prod record;
  v_g record;
  v_nome_c text;
  v_email text;
  v_tel text;
  v_morada text;
  v_cp text;
  v_codigo text;
  v_chave text;
  v_h json := coalesce(nullif(current_setting('request.headers', true), ''), '{}')::json;
begin
  if not public._site_checkout_dentro_do_limite('criar', 10) then
    return jsonb_build_object('ok', false, 'error', 'demasiados_pedidos');
  end if;

  select * into v_loja from public.restaurants where id = p_restaurant_id;
  if not found or coalesce(v_loja.approval_status, '') <> 'approved' then
    return jsonb_build_object('ok', false, 'error', 'loja_inexistente');
  end if;

  -- ── Linhas do carrinho ────────────────────────────────────────────────
  if jsonb_typeof(p_itens) <> 'array' or jsonb_array_length(p_itens) < 1 then
    return jsonb_build_object('ok', false, 'error', 'sem_itens');
  end if;
  if jsonb_array_length(p_itens) > 10 then
    return jsonb_build_object('ok', false, 'error', 'itens_a_mais', 'max', 10);
  end if;

  for v_l in select * from jsonb_array_elements(p_itens) loop
    v_i := v_i + 1;
    if jsonb_typeof(v_l) <> 'object' then
      return jsonb_build_object('ok', false, 'error', 'linha_invalida', 'linha', v_i);
    end if;
    v_id := nullif(trim(v_l->>'add'), '');
    v_kit := lower(nullif(trim(v_l->>'kit'), ''));
    v_tam := upper(nullif(trim(v_l->>'tam'), ''));
    v_nome := upper(nullif(trim(v_l->>'nome'), ''));
    v_num := nullif(trim(v_l->>'num'), '');
    begin
      v_qtd := coalesce(nullif(trim(v_l->>'qtd'), '')::int, 1);
    exception when others then
      return jsonb_build_object('ok', false, 'error', 'qtd_invalida', 'linha', v_i);
    end;
    if v_id is null then
      return jsonb_build_object('ok', false, 'error', 'produto_em_falta', 'linha', v_i);
    end if;
    if v_qtd < 1 or v_qtd > 10 then
      return jsonb_build_object('ok', false, 'error', 'qtd_invalida', 'linha', v_i);
    end if;
    -- kit (camisolas do clube): escolhe a principal ou a de guarda-redes.
    if v_kit is not null then
      if v_kit not in ('principal', 'gr') then
        return jsonb_build_object('ok', false, 'error', 'kit_invalido', 'linha', v_i);
      end if;
      if v_id in ('gfc-camisola-principal-2026-27', 'gfc-camisola-gr-2026-27') then
        v_id := case v_kit when 'gr' then 'gfc-camisola-gr-2026-27' else 'gfc-camisola-principal-2026-27' end;
      end if;
    end if;

    select p.id, p.name, coalesce(p.is_available, false) as disponivel
      into v_prod
      from public.products p
     where p.id = v_id and p.restaurant_id = p_restaurant_id;
    if not found then
      return jsonb_build_object('ok', false, 'error', 'produto_inexistente', 'linha', v_i, 'produto', v_id);
    end if;
    if not v_prod.disponivel then
      return jsonb_build_object('ok', false, 'error', 'produto_esgotado', 'linha', v_i, 'produto', v_id);
    end if;

    -- Os mesmos limites da app (montarItensDoLink): no máximo um grupo de
    -- escolha obrigatório (o tamanho) e nenhum campo de texto obrigatório.
    if (select count(*) from public.product_option_groups g
         where g.product_id = v_id and g.is_required and g.input_tipo is null) > 1
       or exists (select 1 from public.product_option_groups g
                   where g.product_id = v_id and g.is_required and g.input_tipo is not null) then
      return jsonb_build_object('ok', false, 'error', 'produto_com_opcoes', 'linha', v_i, 'produto', v_id);
    end if;

    -- Tamanho.
    select g.id into v_g from public.product_option_groups g
     where g.product_id = v_id and g.is_required and g.input_tipo is null limit 1;
    if found then
      if v_tam is null then
        return jsonb_build_object('ok', false, 'error', 'tamanho_em_falta', 'linha', v_i);
      end if;
      if not exists (select 1 from public.product_option_items i
                      where i.group_id = v_g.id and coalesce(i.is_available, true)
                        and upper(i.name) = v_tam) then
        return jsonb_build_object('ok', false, 'error', 'tamanho_invalido', 'linha', v_i);
      end if;
    else
      v_tam := null;
    end if;

    -- Nome (até input_max_len letras, só letras, espaço, ponto, apóstrofo, hífen).
    if v_nome is not null then
      select g.input_max_len into v_g from public.product_option_groups g
       where g.product_id = v_id and g.input_tipo = 'texto'
         and exists (select 1 from public.product_option_items i where i.group_id = g.id)
       limit 1;
      if not found
         or length(v_nome) > coalesce(v_g.input_max_len, 12)
         or v_nome !~ '^[A-Za-zÀ-ÖØ-öø-ÿ .''-]+$' then
        return jsonb_build_object('ok', false, 'error', 'nome_invalido', 'linha', v_i);
      end if;
    end if;

    -- Número (inteiro entre input_min e input_max).
    if v_num is not null then
      select g.input_min, g.input_max into v_g from public.product_option_groups g
       where g.product_id = v_id and g.input_tipo = 'numero'
         and exists (select 1 from public.product_option_items i where i.group_id = g.id)
       limit 1;
      if not found or v_num !~ '^[0-9]{1,3}$'
         or v_num::int < coalesce(v_g.input_min, 0) or v_num::int > coalesce(v_g.input_max, 999) then
        return jsonb_build_object('ok', false, 'error', 'numero_invalido', 'linha', v_i);
      end if;
      v_num := (v_num::int)::text;
    end if;

    v_linhas := v_linhas || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
      'add', v_id, 'tam', v_tam, 'nome', v_nome, 'num', v_num, 'qtd', v_qtd)));
  end loop;

  -- ── Contacto ──────────────────────────────────────────────────────────
  if jsonb_typeof(p_contacto) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'contacto_em_falta');
  end if;
  v_nome_c := trim(coalesce(p_contacto->>'nome', ''));
  v_email := lower(trim(coalesce(p_contacto->>'email', '')));
  v_tel := regexp_replace(coalesce(p_contacto->>'telefone', ''), '[\s().-]', '', 'g');
  v_morada := trim(coalesce(p_contacto->>'morada', ''));
  v_cp := trim(coalesce(p_contacto->>'codigo_postal', ''));
  if length(v_nome_c) < 2 or length(v_nome_c) > 80 then
    return jsonb_build_object('ok', false, 'error', 'nome_contacto_invalido');
  end if;
  if length(v_email) > 120 or v_email !~ '^[^@\s]+@[^@\s]+\.[a-z]{2,}$' then
    return jsonb_build_object('ok', false, 'error', 'email_invalido');
  end if;
  if v_tel !~ '^\+?[0-9]{9,15}$' then
    return jsonb_build_object('ok', false, 'error', 'telefone_invalido');
  end if;
  if length(v_morada) < 5 or length(v_morada) > 200 then
    return jsonb_build_object('ok', false, 'error', 'morada_invalida');
  end if;
  if v_cp <> '' and v_cp !~ '^[0-9]{4}-?[0-9]{3}$' then
    return jsonb_build_object('ok', false, 'error', 'codigo_postal_invalido');
  end if;
  if v_cp ~ '^[0-9]{7}$' then
    v_cp := substr(v_cp, 1, 4) || '-' || substr(v_cp, 5, 3);
  end if;

  -- ── Entrega (opcional; a app confere-a com as opções da loja) ─────────
  if p_entrega is not null and jsonb_typeof(p_entrega) = 'object' then
    if coalesce(p_entrega->>'modo', '') not in ('terca', 'rapida', 'levantar')
       or (p_entrega->>'modo' = 'terca' and (
             coalesce(p_entrega->>'data', '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
             or length(coalesce(p_entrega->>'janela', '')) not between 1 and 40)) then
      return jsonb_build_object('ok', false, 'error', 'entrega_invalida');
    end if;
    p_entrega := jsonb_strip_nulls(jsonb_build_object(
      'modo', p_entrega->>'modo',
      'data', case when p_entrega->>'modo' = 'terca' then p_entrega->>'data' end,
      'janela', case when p_entrega->>'modo' = 'terca' then p_entrega->>'janela' end));
  else
    p_entrega := null;
  end if;

  delete from public.site_checkout where expira_em < now() - interval '1 day';

  v_codigo := replace(gen_random_uuid()::text, '-', '');
  insert into public.site_checkout (codigo, restaurant_id, itens, contacto, entrega, ip)
  values (v_codigo, p_restaurant_id, v_linhas,
          jsonb_build_object('nome', v_nome_c, 'email', v_email, 'telefone', v_tel,
                             'morada', v_morada, 'codigo_postal', v_cp),
          p_entrega,
          coalesce(nullif(v_h->>'cf-connecting-ip', ''),
                   nullif(trim(split_part(coalesce(v_h->>'x-forwarded-for', ''), ',', 1)), '')));

  -- Loja ainda escondida (so_lista_permissao) com demonstração ativa: o link
  -- leva a chave, senão quem vem do site não via a loja.
  select v.chave into v_chave from public.loja_vitrine_chave v
   where v.restaurant_id = p_restaurant_id and v.ativa and v.expira_em > now();

  return jsonb_build_object(
    'ok', true,
    'codigo', v_codigo,
    'expira_em', now() + interval '30 minutes',
    'link', 'https://app.boraguarda.com/l/loja/' || p_restaurant_id || '?checkout=' || v_codigo
            || case when coalesce(v_loja.so_lista_permissao, false) and v_chave is not null
                    then '&demo=' || v_chave else '' end);
end;
$function$;

-- A app troca o código pelo carrinho e pelo contacto. Uso único.
create or replace function public.site_checkout_ler(p_codigo text)
returns jsonb
language plpgsql
volatile
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v public.site_checkout;
begin
  if not public._site_checkout_dentro_do_limite('ler', 30) then
    return jsonb_build_object('ok', false, 'error', 'demasiados_pedidos');
  end if;
  if coalesce(p_codigo, '') !~ '^[0-9a-f]{32}$' then
    return jsonb_build_object('ok', false, 'error', 'codigo_invalido');
  end if;
  update public.site_checkout
     set usado_em = now()
   where codigo = p_codigo and usado_em is null and expira_em > now()
  returning * into v;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'codigo_expirado');
  end if;
  return jsonb_build_object('ok', true, 'restaurant_id', v.restaurant_id,
    'itens', v.itens, 'contacto', v.contacto, 'entrega', v.entrega);
end;
$function$;

revoke all on function public.site_checkout_criar(text, jsonb, jsonb, jsonb) from public;
revoke all on function public.site_checkout_ler(text) from public;
-- Abertas a anon de propósito (regra: funções novas nascem fechadas): o site do
-- clube chama sem conta; a app lê antes de a pessoa entrar. Limite por IP.
grant execute on function public.site_checkout_criar(text, jsonb, jsonb, jsonb) to anon, authenticated;
grant execute on function public.site_checkout_ler(text) to anon, authenticated;
