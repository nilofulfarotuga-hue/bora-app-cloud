-- PROPOSTA · NÃO APLICADA · nota-90-2026-12-05 · B33 "Lista mais barata da Guarda" · parte 2 de 2
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO (só na conta mostrada: +1,50 € por loja a mais na mesma volta).
-- Autorização do Danilo: 05/12/2026 10:02. Interruptor feature_lista_mais_barata = false (parte 1).
--
-- Funções NOVAS (todas CREATE OR REPLACE com nome novo; nenhuma assinatura existente muda;
-- nenhum DROP; os REVOKE são só sobre estas funções novas, que no Supabase nascem abertas):
--   _lista_barata_tamanho(texto)      → 'ml:1000' / 'g:500' / 'un:12' (tamanho da embalagem) ou null
--   _lista_barata_palavras(texto)     → palavras a procurar (sem acentos, sem tamanho, singular)
--   _lista_barata_km(lat,lng,lat,lng) → km em linha reta (haversine)
--   _lista_barata_preco_cents(base, parceiro) → o MESMO preço por unidade que a app mostra
--                                       (PricingService.applyMarkup, conta em double como o Dart)
--   lista_mais_barata(itens, origem)  → a comparação (cliente com sessão; regista em lista_barata_comparacoes)
--   lista_barata_foto_reservar()      → ração das fotos (a Edge lista-barata-foto chama antes do Claude)
--   admin_lista_barata_resumo(dias), admin_lista_barata_lista(dias, limite),
--   admin_lista_barata_definir(...)   → painel admin (ver, editar, ligar/desligar, exportar)
--
-- Regras da conta (DINHEIRO.md tem cada conta feita à mão):
--   * Preço por unidade = o do cartão do produto na app: promoção ativa (product_promocao_ativa) senão
--     price; loja não parceira +15% arredondado ao cêntimo (como PricingService.applyMarkup).
--   * Linha = preço por unidade × unidades. Total da loja = soma das linhas que a loja tem.
--   * Tamanho: se o cliente o escreveu ("1l", "500 g", "12 un") só entra essa embalagem; senão a
--     embalagem que MAIS lojas têm. Em cada loja fica o produto mais barato dessa embalagem.
--   * Uma loja: a que tem mais produtos da lista; empate → a mais barata.
--   * Duas lojas: só pares a ≤ lista_barata_max_km_entre_lojas km; cada produto vai para a loja do
--     par onde é mais barato; total = soma + taxa (150 cêntimos por loja a mais). Recomenda-se
--     dividir se cobre mais produtos, ou se cobre os mesmos e fica mais barato JÁ COM a taxa.
--   * Poupança = total da loja mais cara (das que têm os mesmos produtos) − total recomendado.
--   * Poupança de UMA loja (poupanca_uma_loja_cents) = a mesma conta para a opção de uma loja só,
--     a que hoje se pode encomendar (a divisão por 2 lojas ainda não se encomenda). A app mostra
--     essa em cima; o painel mostra as duas (a da divisão como "teórica").
--   * A taxa de entrega base não entra: paga-se uma entrega só em qualquer das opções.

-- Ajudantes --------------------------------------------------------------------------------------
create or replace function public._lista_barata_tamanho(p_texto text)
returns text
language plpgsql
immutable
parallel safe
set search_path = public
as $$
declare
  s  text := replace(lower(coalesce(p_texto, '')), ',', '.');
  m  text[];
  n  numeric := 1;
  q  numeric;
  u  text;
  f  numeric;
  d  text;
begin
  m := regexp_match(s, '(\d+)\s*x\s*(\d+(?:\.\d+)?)\s*(ml|cl|dl|lt|l|kg|gr|g)\M');
  if m is not null then
    n := m[1]::numeric; q := m[2]::numeric; u := m[3];
  else
    m := regexp_match(s, '(\d+(?:\.\d+)?)\s*(ml|cl|dl|lt|l|kg|gr|g|un|und|unid|unidades|rolos)\M');
    if m is null then return null; end if;
    q := m[1]::numeric; u := m[2];
  end if;
  case u
    when 'ml' then f := 1;    d := 'ml';
    when 'cl' then f := 10;   d := 'ml';
    when 'dl' then f := 100;  d := 'ml';
    when 'l'  then f := 1000; d := 'ml';
    when 'lt' then f := 1000; d := 'ml';
    when 'g'  then f := 1;    d := 'g';
    when 'gr' then f := 1;    d := 'g';
    when 'kg' then f := 1000; d := 'g';
    else f := 1; d := 'un';
  end case;
  if n * q * f <= 0 then return null; end if;
  return d || ':' || round(n * q * f)::bigint::text;
end;
$$;

create or replace function public._lista_barata_palavras(p_texto text)
returns text[]
language sql
immutable
parallel safe
set search_path = public
as $$
  select coalesce(array_agg(distinct w2 order by w2), '{}'::text[])
    from (
      select case
               when length(w) >= 5 and w ~ '(oes|aes)$' then regexp_replace(w, '(oes|aes)$', 'ao')
               when length(w) >= 4 and w ~ 's$' then left(w, -1)
               else w
             end as w2
        from regexp_split_to_table(
               regexp_replace(public.f_unaccent(coalesce(p_texto, '')), '[^a-z0-9]+', ' ', 'g'),
               '\s+') as w
       where length(w) >= 2
         and w !~ '^[0-9]'
         and w not in ('de', 'da', 'do', 'das', 'dos', 'e', 'em', 'no', 'na', 'nos', 'nas',
                       'com', 'para', 'um', 'uma', 'ao', 'aos', 'as', 'os', 'x', 'emb',
                       'ml', 'cl', 'dl', 'lt', 'kg', 'gr', 'un', 'und', 'unid', 'unidade', 'unidades')
    ) t
   where length(w2) >= 2
$$;

create or replace function public._lista_barata_km(
  p_lat1 double precision, p_lng1 double precision, p_lat2 double precision, p_lng2 double precision)
returns double precision
language sql
immutable
parallel safe
as $$
  select 2 * 6371 * asin(sqrt(
           power(sin(radians(p_lat2 - p_lat1) / 2), 2)
           + cos(radians(p_lat1)) * cos(radians(p_lat2)) * power(sin(radians(p_lng2 - p_lng1) / 2), 2)))
$$;

-- O preço por unidade que a app mostra e mete no carrinho (PricingService.applyMarkup, 16/08/2026):
--   parceiro → o preço de catálogo; não parceiro → ((base * (1 + 0.15)) * 100).roundToDouble() / 100.
-- A conta faz-se em double, pela mesma ordem do Dart, e o empate arredonda para cima (como o Dart).
create or replace function public._lista_barata_preco_cents(p_base numeric, p_parceiro boolean)
returns integer
language sql
immutable
parallel safe
as $$
  select case
           when p_base is null or p_base <= 0 then null
           when coalesce(p_parceiro, false) then round(p_base * 100)::integer
           else floor((p_base::double precision * (1::double precision + 0.15::double precision))
                      * 100::double precision + 0.5::double precision)::integer
         end
$$;

-- A comparação ----------------------------------------------------------------------------------
create or replace function public.lista_mais_barata(p_itens jsonb, p_origem text default 'escrito')
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid        uuid := auth.uid();
  v_admin      boolean := coalesce(public.is_admin(), false);
  v_ligado     boolean;
  v_cfg_lojas  text[];
  v_taxa       integer;
  v_max_km     double precision;
  v_max_itens  integer;
  v_por_dia    integer;
  v_hoje       integer;
  v_lojas      jsonb;
  v_ids        text[];
  v_itens      jsonb := '[]'::jsonb;
  v_linhas     jsonb := '[]'::jsonb;
  v_e          jsonb;
  v_nome       text;
  v_unid       integer;
  v_i          integer := 0;
  v_tam        text;
  v_ref        text;
  v_pal        text[];
  v_w          text;
  v_sql        text;
  v_cand       jsonb;
  v_n_lojas    integer;
  v_uma        record;
  v_par        record;
  v_rec        text;
  v_total      integer;
  v_cob        integer;
  v_mc_loja    text;
  v_mc_total   integer;
  v_poupanca   integer;
  v_mcu_loja   text;
  v_mcu_total  integer;
  v_poup_uma   integer;
  v_vs_uma     integer;
  v_lojas_out  jsonb;
  v_par_out    jsonb;
  v_nao        jsonb;
  v_resumo     jsonb;
  v_id         uuid;
  v_origem     text := case when p_origem = 'foto' then 'foto' else 'escrito' end;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'erro', 'sem_sessao');
  end if;

  select coalesce((value #>> '{}')::boolean, false) into v_ligado
    from public.platform_settings where key = 'feature_lista_mais_barata';
  if not coalesce(v_ligado, false) and not v_admin then
    return jsonb_build_object('ok', false, 'erro', 'desligado');
  end if;

  select array_agg(x) into v_cfg_lojas
    from public.platform_settings s, jsonb_array_elements_text(
           case when jsonb_typeof(s.value) = 'array' then s.value else '[]'::jsonb end) x
   where s.key = 'lista_barata_lojas';
  v_cfg_lojas := coalesce(v_cfg_lojas,
    array['continente-guarda', 'pingodoce-guarda', 'auchan-guarda', 'mercadona-guarda']);
  select greatest(0, least(1000, (value #>> '{}')::integer)) into v_taxa
    from public.platform_settings where key = 'lista_barata_taxa_loja_extra_cents';
  v_taxa := coalesce(v_taxa, 150);
  select greatest(0, (value #>> '{}')::double precision) into v_max_km
    from public.platform_settings where key = 'lista_barata_max_km_entre_lojas';
  v_max_km := coalesce(v_max_km, 2);
  select greatest(1, (value #>> '{}')::integer) into v_max_itens
    from public.platform_settings where key = 'lista_barata_max_itens';
  v_max_itens := coalesce(v_max_itens, 40);
  select greatest(1, (value #>> '{}')::integer) into v_por_dia
    from public.platform_settings where key = 'lista_barata_comparacoes_por_dia';
  v_por_dia := coalesce(v_por_dia, 30);

  if p_itens is null or jsonb_typeof(p_itens) <> 'array' or jsonb_array_length(p_itens) = 0 then
    return jsonb_build_object('ok', false, 'erro', 'lista_vazia');
  end if;
  if jsonb_array_length(p_itens) > v_max_itens then
    return jsonb_build_object('ok', false, 'erro', 'lista_grande', 'max_itens', v_max_itens);
  end if;

  -- Tranca por cliente: dois pedidos ao mesmo tempo não passam o limite do dia.
  perform pg_advisory_xact_lock(hashtext('lista_barata_comparacao:' || v_uid::text));
  select count(*) into v_hoje
    from public.lista_barata_comparacoes c
   where c.user_id = v_uid
     and (c.criado_em at time zone 'Europe/Lisbon')::date = (now() at time zone 'Europe/Lisbon')::date;
  if v_hoje >= v_por_dia and not v_admin then
    return jsonb_build_object('ok', false, 'erro', 'limite_do_dia', 'por_dia', v_por_dia);
  end if;

  -- Lojas abertas à venda, pela ordem do painel.
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', r.id, 'nome', r.name, 'lat', r.lat, 'lng', r.lng,
           'parceiro', coalesce(r.is_partner, false)) order by k.ord), '[]'::jsonb)
    into v_lojas
    from unnest(v_cfg_lojas) with ordinality as k(id, ord)
    join public.restaurants r on r.id = k.id
   where coalesce(r.approval_status, 'approved') = 'approved'
     and coalesce(r.is_active_admin, true)
     and coalesce(r.is_online, true)
     and not coalesce(r.coming_soon, false)
     and not coalesce(r.so_lista_permissao, false)
     and (r.pausa_ate is null or r.pausa_ate <= now())
     and not public.is_demo_restaurant(r.id);
  select array_agg(x ->> 'id') into v_ids from jsonb_array_elements(v_lojas) x;
  v_n_lojas := coalesce(array_length(v_ids, 1), 0);
  if v_n_lojas = 0 then
    return jsonb_build_object('ok', false, 'erro', 'sem_lojas');
  end if;

  -- Cada produto da lista, resolvido em cada loja.
  for v_e in select value from jsonb_array_elements(p_itens) loop
    if jsonb_typeof(v_e) = 'string' then
      v_nome := btrim(v_e #>> '{}'); v_unid := 1;
    elsif jsonb_typeof(v_e) = 'object' then
      v_nome := btrim(coalesce(v_e ->> 'nome', ''));
      v_unid := case when coalesce(v_e ->> 'unidades', '') ~ '^\d{1,3}$'
                     then greatest(1, least(20, (v_e ->> 'unidades')::integer)) else 1 end;
    else
      continue;
    end if;
    v_nome := left(coalesce(v_nome, ''), 80);
    if v_nome = '' then continue; end if;
    v_i := v_i + 1;
    v_tam := public._lista_barata_tamanho(v_nome);
    v_pal := public._lista_barata_palavras(v_nome);
    v_ref := v_tam;
    v_cand := '[]'::jsonb;

    if coalesce(array_length(v_pal, 1), 0) > 0 then
      -- SQL dinâmico só para as palavras entrarem como texto fixo (o índice trigram de
      -- search_normalized só serve com o padrão escrito). As palavras são só [a-z0-9].
      v_sql := 'select coalesce(jsonb_agg(jsonb_build_object(''id'', p.id, ''loja'', p.restaurant_id,'
            || ' ''base'', b.base, ''tam'', public._lista_barata_tamanho(p.name))), ''[]''::jsonb)'
            || ' from public.products p'
            || ' cross join lateral (select case when public.product_promocao_ativa(p_product_id => p.id)'
            || ' then round(p.discount_price::numeric, 2) else round(p.price::numeric, 2) end as base) b'
            || ' where p.restaurant_id = any($1) and p.is_available and p.price > 0'
            || ' and not coalesce(p.sold_by_weight, false) and not coalesce(p.variable_weight, false)'
            || ' and (p.esgotado_ate is null or p.esgotado_ate <= now())'
            || ' and not exists (select 1 from public.product_option_groups g where g.product_id = p.id)';
      foreach v_w in array v_pal loop
        v_sql := v_sql || format(' and p.search_normalized like %L and p.search_normalized ~ %L',
                                 '%' || v_w || '%', '\m' || v_w);
      end loop;
      execute v_sql into v_cand using v_ids;

      if v_ref is null then
        select c ->> 'tam' into v_ref
          from jsonb_array_elements(v_cand) c
         where c ->> 'tam' is not null
         group by c ->> 'tam'
         order by count(distinct c ->> 'loja') desc, count(*) desc, c ->> 'tam'
         limit 1;
      end if;

      -- Em cada loja, o mais barato da embalagem certa.
      select v_linhas || coalesce(jsonb_agg(jsonb_build_object(
               'i', v_i, 'loja', z.loja, 'id', z.id, 'unidades', v_unid,
               'preco_cents', z.preco, 'linha_cents', z.preco * v_unid)), '[]'::jsonb)
        into v_linhas
        from (
          select distinct on (c ->> 'loja')
                 c ->> 'loja' as loja, c ->> 'id' as id,
                 public._lista_barata_preco_cents((c ->> 'base')::numeric,
                   (select (l ->> 'parceiro')::boolean from jsonb_array_elements(v_lojas) l
                     where l ->> 'id' = c ->> 'loja')) as preco
            from jsonb_array_elements(v_cand) c
           where v_ref is null or c ->> 'tam' = v_ref
           order by c ->> 'loja',
                    public._lista_barata_preco_cents((c ->> 'base')::numeric,
                      (select (l ->> 'parceiro')::boolean from jsonb_array_elements(v_lojas) l
                        where l ->> 'id' = c ->> 'loja')),
                    c ->> 'id'
        ) z
       where z.preco is not null;
    end if;

    v_itens := v_itens || jsonb_build_object('i', v_i, 'nome', v_nome, 'unidades', v_unid,
                 'tamanho', v_ref, 'palavras', to_jsonb(v_pal));
  end loop;

  if v_i = 0 then
    return jsonb_build_object('ok', false, 'erro', 'lista_vazia');
  end if;

  -- Uma loja: mais produtos; empate → mais barata; empate → ordem do painel.
  select l.loja, count(*)::int as cob, sum(l.linha)::int as total
    into v_uma
    from (select x.i, x.loja, x.linha_cents as linha from jsonb_to_recordset(v_linhas) as x(i int, loja text, linha_cents int)) as l
    join lateral (select k.ord from unnest(v_ids) with ordinality k(id, ord) where k.id = l.loja) o on true
   group by l.loja, o.ord
   order by count(*) desc, sum(l.linha) asc, o.ord
   limit 1;

  -- Duas lojas: pares a <= v_max_km; cada produto na loja mais barata do par (empate → a da
  -- "uma loja", depois a primeira do painel); as duas lojas têm de levar pelo menos um produto.
  with st as (
    select x ->> 'id' as id, (x ->> 'lat')::double precision as lat, (x ->> 'lng')::double precision as lng,
           o.ord
      from jsonb_array_elements(v_lojas) with ordinality as o(x, ord)
  ),
  pares as (
    select a.id as la, b.id as lb, a.ord as oa, b.ord as ob,
           public._lista_barata_km(a.lat, a.lng, b.lat, b.lng) as km
      from st a join st b on a.ord < b.ord
     where a.lat is not null and b.lat is not null
       and public._lista_barata_km(a.lat, a.lng, b.lat, b.lng) <= v_max_km
  ),
  l as (select x.i, x.loja, x.linha_cents as linha from jsonb_to_recordset(v_linhas) as x(i int, loja text, linha_cents int)),
  escolha as (
    select p.la, p.lb, p.oa, p.ob, p.km, l.i,
           (array_agg(l.loja order by l.linha,
                      case when l.loja = v_uma.loja then 0 else 1 end,
                      case when l.loja = p.la then 0 else 1 end))[1] as loja,
           min(l.linha) as linha
      from pares p join l on l.loja in (p.la, p.lb)
     group by p.la, p.lb, p.oa, p.ob, p.km, l.i
  )
  select e.la, e.lb, e.km, count(*)::int as cob, sum(e.linha)::int as sub
    into v_par
    from escolha e
   group by e.la, e.lb, e.oa, e.ob, e.km
  having count(distinct e.loja) = 2
   order by count(*) desc, sum(e.linha) asc, e.oa, e.ob
   limit 1;

  if v_uma.loja is null then
    v_rec := 'sem_resultado';
  elsif v_par.la is not null
        and (v_par.cob > v_uma.cob or (v_par.cob = v_uma.cob and v_par.sub + v_taxa < v_uma.total)) then
    v_rec := 'duas_lojas';
  else
    v_rec := 'uma_loja';
  end if;

  if v_rec = 'duas_lojas' then
    v_total := v_par.sub + v_taxa; v_cob := v_par.cob;
  elsif v_rec = 'uma_loja' then
    v_total := v_uma.total; v_cob := v_uma.cob;
  end if;

  -- A loja mais cara das que têm os mesmos produtos (o termo de comparação da poupança).
  if v_rec <> 'sem_resultado' then
    select l.loja, sum(l.linha)::int into v_mc_loja, v_mc_total
      from (select x.i, x.loja, x.linha_cents as linha from jsonb_to_recordset(v_linhas) as x(i int, loja text, linha_cents int)) as l
     group by l.loja
    having count(*) = v_cob
     order by sum(l.linha) desc, l.loja
     limit 1;
    v_poupanca := case when v_mc_loja is null then null else v_mc_total - v_total end;
    if v_rec = 'duas_lojas' and v_par.cob = v_uma.cob then
      v_vs_uma := v_uma.total - v_total;
    end if;
    -- O mesmo termo de comparação para a opção de UMA loja (a que se encomenda hoje).
    if v_rec = 'uma_loja' then
      v_mcu_loja := v_mc_loja; v_mcu_total := v_mc_total;
    else
      select l.loja, sum(l.linha)::int into v_mcu_loja, v_mcu_total
        from (select x.loja, x.linha_cents as linha from jsonb_to_recordset(v_linhas) as x(i int, loja text, linha_cents int)) as l
       group by l.loja
      having count(*) = v_uma.cob
       order by sum(l.linha) desc, l.loja
       limit 1;
    end if;
    v_poup_uma := case when v_mcu_loja is null then null else v_mcu_total - v_uma.total end;
  end if;

  -- Por loja: cobertura, total e os produtos (no formato do catálogo, para o carrinho).
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', s ->> 'id', 'nome', s ->> 'nome', 'parceiro', (s ->> 'parceiro')::boolean,
           'cobertura', coalesce(t.cob, 0), 'total_cents', coalesce(t.total, 0),
           'itens', coalesce(t.itens, '[]'::jsonb)) order by o.ord), '[]'::jsonb)
    into v_lojas_out
    from jsonb_array_elements(v_lojas) with ordinality as o(s, ord)
    left join lateral (
      select count(*)::int as cob, sum(l.linha_cents)::int as total,
             jsonb_agg(jsonb_build_object('i', l.i, 'unidades', l.unidades,
                         'preco_cents', l.preco_cents, 'linha_cents', l.linha_cents,
                         'produto', public.loja_produto_json(p) - 'partner_shelf_price' - 'shelf_price_per_kg')
                       order by l.i) as itens
        from jsonb_to_recordset(v_linhas) as l(i int, loja text, id text, unidades int,
                                               preco_cents int, linha_cents int)
        join public.products p on p.id = l.id
       where l.loja = s ->> 'id'
    ) t on true;

  if v_par.la is not null then
    with l as (select x.i, x.loja, x.linha_cents as linha from jsonb_to_recordset(v_linhas) as x(i int, loja text, linha_cents int)),
    esc as (
      select l.i,
             (array_agg(l.loja order by l.linha,
                        case when l.loja = v_uma.loja then 0 else 1 end,
                        case when l.loja = v_par.la then 0 else 1 end))[1] as loja
        from l where l.loja in (v_par.la, v_par.lb)
       group by l.i
    )
    select jsonb_build_object(
             'lojas', jsonb_build_array(v_par.la, v_par.lb),
             'km', round(v_par.km::numeric, 2),
             'cobertura', v_par.cob,
             'subtotal_cents', v_par.sub,
             'taxa_extra_cents', v_taxa,
             'total_cents', v_par.sub + v_taxa,
             'partes', jsonb_build_array(
               jsonb_build_object('loja', v_par.la,
                 'itens', coalesce((select jsonb_agg(e.i order by e.i) from esc e where e.loja = v_par.la), '[]'::jsonb)),
               jsonb_build_object('loja', v_par.lb,
                 'itens', coalesce((select jsonb_agg(e.i order by e.i) from esc e where e.loja = v_par.lb), '[]'::jsonb))))
      into v_par_out;
  end if;

  select coalesce(jsonb_agg(x ->> 'nome' order by (x ->> 'i')::int), '[]'::jsonb) into v_nao
    from jsonb_array_elements(v_itens) x
   where not exists (select 1 from jsonb_array_elements(v_linhas) l
                      where (l ->> 'i')::int = (x ->> 'i')::int);

  v_resumo := jsonb_build_object(
    'recomendacao', v_rec,
    'total_cents', v_total,
    'cobertura', v_cob,
    'n_itens', v_i,
    'uma_loja', case when v_uma.loja is null then null else
                  jsonb_build_object('loja', v_uma.loja, 'cobertura', v_uma.cob, 'total_cents', v_uma.total) end,
    'duas_lojas', case when v_par_out is null then null else v_par_out - 'partes' end,
    'mais_cara', case when v_mc_loja is null then null else
                   jsonb_build_object('loja', v_mc_loja, 'total_cents', v_mc_total) end,
    'poupanca_cents', v_poupanca,
    'poupanca_vs_uma_loja_cents', v_vs_uma,
    'mais_cara_uma_loja', case when v_mcu_loja is null then null else
                            jsonb_build_object('loja', v_mcu_loja, 'total_cents', v_mcu_total) end,
    'poupanca_uma_loja_cents', v_poup_uma,
    'nao_encontrados', v_nao);

  insert into public.lista_barata_comparacoes
    (user_id, origem, itens, n_itens, n_encontrados, recomendacao, lojas, total_cents,
     taxa_extra_cents, mais_cara_cents, poupanca_cents, poupanca_uma_loja_cents, resultado)
  values
    (v_uid, v_origem,
     (select coalesce(jsonb_agg(jsonb_build_object('nome', x ->> 'nome', 'unidades', (x ->> 'unidades')::int)
                                order by (x ->> 'i')::int), '[]'::jsonb) from jsonb_array_elements(v_itens) x),
     v_i, coalesce(v_cob, 0), v_rec,
     case v_rec when 'duas_lojas' then array[v_par.la, v_par.lb]
                when 'uma_loja' then array[v_uma.loja] else '{}'::text[] end,
     v_total, case when v_rec = 'duas_lojas' then v_taxa else 0 end,
     v_mc_total, v_poupanca, v_poup_uma, v_resumo)
  returning id into v_id;

  return v_resumo || jsonb_build_object(
    'ok', true,
    'id', v_id,
    'taxa_loja_extra_cents', v_taxa,
    'max_km_entre_lojas', v_max_km,
    'itens', (select jsonb_agg(x - 'palavras' order by (x ->> 'i')::int) from jsonb_array_elements(v_itens) x),
    'lojas', v_lojas_out,
    'duas_lojas', v_par_out);
end;
$$;

-- Ração das fotos (a Edge Function lista-barata-foto chama com o JWT do cliente, antes do Claude) --
create or replace function public.lista_barata_foto_reservar()
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid    uuid := auth.uid();
  v_admin  boolean := coalesce(public.is_admin(), false);
  v_ligado boolean;
  v_racao  integer;
  v_usadas integer;
begin
  if v_uid is null then
    return jsonb_build_object('pode', false, 'motivo', 'sem_sessao');
  end if;
  select coalesce((value #>> '{}')::boolean, false) into v_ligado
    from public.platform_settings where key = 'feature_lista_mais_barata';
  if not coalesce(v_ligado, false) and not v_admin then
    return jsonb_build_object('pode', false, 'motivo', 'desligado');
  end if;
  select greatest(0, (value #>> '{}')::integer) into v_racao
    from public.platform_settings where key = 'lista_barata_fotos_por_dia';
  v_racao := coalesce(v_racao, 5);
  -- Tranca por cliente: duas fotos ao mesmo tempo não passam as duas a ração.
  perform pg_advisory_xact_lock(hashtext('lista_barata_foto:' || v_uid::text));
  select count(*) into v_usadas
    from public.lista_barata_fotos f
   where f.user_id = v_uid
     and (f.criado_em at time zone 'Europe/Lisbon')::date = (now() at time zone 'Europe/Lisbon')::date;
  if v_usadas >= v_racao and not v_admin then
    return jsonb_build_object('pode', false, 'motivo', 'racao_esgotada', 'usadas', v_usadas, 'racao', v_racao);
  end if;
  insert into public.lista_barata_fotos (user_id) values (v_uid);
  return jsonb_build_object('pode', true, 'motivo', null, 'usadas', v_usadas + 1, 'racao', v_racao);
end;
$$;

-- Painel admin -----------------------------------------------------------------------------------
create or replace function public.admin_lista_barata_resumo(p_dias integer default 30)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_dias integer := greatest(1, least(coalesce(p_dias, 30), 365));
  v_out  jsonb;
begin
  if not coalesce(public.is_admin(), false) then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  with c as (
    select * from public.lista_barata_comparacoes
     where criado_em >= now() - make_interval(days => v_dias)
  )
  select jsonb_build_object(
    'dias', v_dias,
    'ligado', coalesce((select (value #>> '{}')::boolean from public.platform_settings
                         where key = 'feature_lista_mais_barata'), false),
    'definicoes', jsonb_build_object(
      'lojas', coalesce((select value from public.platform_settings where key = 'lista_barata_lojas'), '[]'::jsonb),
      'taxa_loja_extra_cents', coalesce((select (value #>> '{}')::int from public.platform_settings
                                          where key = 'lista_barata_taxa_loja_extra_cents'), 150),
      'max_km_entre_lojas', coalesce((select (value #>> '{}')::numeric from public.platform_settings
                                       where key = 'lista_barata_max_km_entre_lojas'), 2),
      'max_itens', coalesce((select (value #>> '{}')::int from public.platform_settings
                              where key = 'lista_barata_max_itens'), 40),
      'comparacoes_por_dia', coalesce((select (value #>> '{}')::int from public.platform_settings
                                        where key = 'lista_barata_comparacoes_por_dia'), 30),
      'fotos_por_dia', coalesce((select (value #>> '{}')::int from public.platform_settings
                                  where key = 'lista_barata_fotos_por_dia'), 5)),
    'comparacoes', (select count(*) from c),
    'clientes', (select count(distinct user_id) from c),
    'por_foto', (select count(*) from c where origem = 'foto'),
    'duas_lojas', (select count(*) from c where recomendacao = 'duas_lojas'),
    'sem_resultado', (select count(*) from c where recomendacao = 'sem_resultado'),
    'poupanca_media_cents', (select round(avg(poupanca_cents))::int from c where poupanca_cents is not null),
    'poupanca_total_cents', (select coalesce(sum(poupanca_cents), 0) from c where poupanca_cents is not null),
    'poupanca_uma_loja_media_cents', (select round(avg(poupanca_uma_loja_cents))::int from c where poupanca_uma_loja_cents is not null),
    'poupanca_uma_loja_total_cents', (select coalesce(sum(poupanca_uma_loja_cents), 0) from c where poupanca_uma_loja_cents is not null),
    'fotos_hoje', (select count(*) from public.lista_barata_fotos f
                    where (f.criado_em at time zone 'Europe/Lisbon')::date = (now() at time zone 'Europe/Lisbon')::date),
    'por_loja', coalesce((select jsonb_agg(jsonb_build_object('loja', x.loja, 'vezes', x.n) order by x.n desc, x.loja)
                            from (select unnest(lojas) as loja, count(*) as n from c group by 1) x), '[]'::jsonb)
  ) into v_out;
  return v_out;
end;
$$;

create or replace function public.admin_lista_barata_lista(p_dias integer default 30, p_limite integer default 200)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if not coalesce(public.is_admin(), false) then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', c.id,
             'criado_em', c.criado_em,
             'cliente', left(c.user_id::text, 8),
             'origem', c.origem,
             'n_itens', c.n_itens,
             'n_encontrados', c.n_encontrados,
             'recomendacao', c.recomendacao,
             'lojas', to_jsonb(c.lojas),
             'total_cents', c.total_cents,
             'taxa_extra_cents', c.taxa_extra_cents,
             'mais_cara_cents', c.mais_cara_cents,
             'poupanca_cents', c.poupanca_cents,
             'poupanca_uma_loja_cents', c.poupanca_uma_loja_cents,
             'itens', c.itens) order by c.criado_em desc)
      from (select * from public.lista_barata_comparacoes
             where criado_em >= now() - make_interval(days => greatest(1, least(coalesce(p_dias, 30), 365)))
             order by criado_em desc
             limit greatest(1, least(coalesce(p_limite, 200), 2000))) c), '[]'::jsonb);
end;
$$;

-- Editar no painel. Valores fora do intervalo são recusados; cada mudança fica em admin_audit_log.
create or replace function public.admin_lista_barata_definir(
  p_ligado               boolean default null,
  p_lojas                text[]  default null,
  p_taxa_cents           integer default null,
  p_max_km               numeric default null,
  p_fotos_por_dia        integer default null,
  p_comparacoes_por_dia  integer default null)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_mud jsonb := '{}'::jsonb;
begin
  if not coalesce(public.is_admin(), false) then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  if p_taxa_cents is not null and (p_taxa_cents < 0 or p_taxa_cents > 500) then
    raise exception 'taxa_invalida' using errcode = '22023';
  end if;
  if p_max_km is not null and (p_max_km < 0 or p_max_km > 10) then
    raise exception 'km_invalido' using errcode = '22023';
  end if;
  if p_fotos_por_dia is not null and (p_fotos_por_dia < 0 or p_fotos_por_dia > 50) then
    raise exception 'fotos_invalido' using errcode = '22023';
  end if;
  if p_comparacoes_por_dia is not null and (p_comparacoes_por_dia < 1 or p_comparacoes_por_dia > 500) then
    raise exception 'comparacoes_invalido' using errcode = '22023';
  end if;
  if p_lojas is not null and (cardinality(p_lojas) = 0 or exists (
       select 1 from unnest(p_lojas) x where not exists (select 1 from public.restaurants r where r.id = x))) then
    raise exception 'lojas_invalidas' using errcode = '22023';
  end if;

  if p_ligado is not null then
    insert into public.platform_settings (key, value, category, updated_at, updated_by)
    values ('feature_lista_mais_barata', to_jsonb(p_ligado), 'lista_barata', now(), v_uid)
    on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = v_uid;
    v_mud := v_mud || jsonb_build_object('ligado', p_ligado);
  end if;
  if p_lojas is not null then
    insert into public.platform_settings (key, value, category, updated_at, updated_by)
    values ('lista_barata_lojas', to_jsonb(p_lojas), 'lista_barata', now(), v_uid)
    on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = v_uid;
    v_mud := v_mud || jsonb_build_object('lojas', to_jsonb(p_lojas));
  end if;
  if p_taxa_cents is not null then
    insert into public.platform_settings (key, value, category, updated_at, updated_by)
    values ('lista_barata_taxa_loja_extra_cents', to_jsonb(p_taxa_cents), 'lista_barata', now(), v_uid)
    on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = v_uid;
    v_mud := v_mud || jsonb_build_object('taxa_loja_extra_cents', p_taxa_cents);
  end if;
  if p_max_km is not null then
    insert into public.platform_settings (key, value, category, updated_at, updated_by)
    values ('lista_barata_max_km_entre_lojas', to_jsonb(p_max_km), 'lista_barata', now(), v_uid)
    on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = v_uid;
    v_mud := v_mud || jsonb_build_object('max_km_entre_lojas', p_max_km);
  end if;
  if p_fotos_por_dia is not null then
    insert into public.platform_settings (key, value, category, updated_at, updated_by)
    values ('lista_barata_fotos_por_dia', to_jsonb(p_fotos_por_dia), 'lista_barata', now(), v_uid)
    on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = v_uid;
    v_mud := v_mud || jsonb_build_object('fotos_por_dia', p_fotos_por_dia);
  end if;
  if p_comparacoes_por_dia is not null then
    insert into public.platform_settings (key, value, category, updated_at, updated_by)
    values ('lista_barata_comparacoes_por_dia', to_jsonb(p_comparacoes_por_dia), 'lista_barata', now(), v_uid)
    on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = v_uid;
    v_mud := v_mud || jsonb_build_object('comparacoes_por_dia', p_comparacoes_por_dia);
  end if;

  if v_mud <> '{}'::jsonb then
    insert into public.admin_audit_log (admin_id, admin_email, action, entity_type, entity_id_text, details)
    values (v_uid, (select email from auth.users where id = v_uid), 'lista_barata_definir',
            'platform_settings', 'lista_barata', v_mud);
  end if;
  return jsonb_build_object('ok', true, 'mudou', v_mud);
end;
$$;

-- Permissões: só sobre as funções NOVAS deste ficheiro (no Supabase nascem abertas a anon).
revoke all on function public._lista_barata_tamanho(text) from public, anon, authenticated;
revoke all on function public._lista_barata_palavras(text) from public, anon, authenticated;
revoke all on function public._lista_barata_km(double precision, double precision, double precision, double precision) from public, anon, authenticated;
revoke all on function public._lista_barata_preco_cents(numeric, boolean) from public, anon, authenticated;
revoke all on function public.lista_mais_barata(jsonb, text) from public, anon;
revoke all on function public.lista_barata_foto_reservar() from public, anon;
revoke all on function public.admin_lista_barata_resumo(integer) from public, anon;
revoke all on function public.admin_lista_barata_lista(integer, integer) from public, anon;
revoke all on function public.admin_lista_barata_definir(boolean, text[], integer, numeric, integer, integer) from public, anon;
grant execute on function public.lista_mais_barata(jsonb, text) to authenticated, service_role;
grant execute on function public.lista_barata_foto_reservar() to authenticated, service_role;
grant execute on function public.admin_lista_barata_resumo(integer) to authenticated, service_role;
grant execute on function public.admin_lista_barata_lista(integer, integer) to authenticated, service_role;
grant execute on function public.admin_lista_barata_definir(boolean, text[], integer, numeric, integer, integer) to authenticated, service_role;
grant execute on function public._lista_barata_tamanho(text), public._lista_barata_palavras(text),
  public._lista_barata_km(double precision, double precision, double precision, double precision),
  public._lista_barata_preco_cents(numeric, boolean) to service_role;
