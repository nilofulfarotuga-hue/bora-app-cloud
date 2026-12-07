-- B33 · PROVA EM ROLLBACK para produção (Claude.ai, depois de aplicar as 2 partes).
-- Só lê o catálogo real; a única escrita (a linha em lista_barata_comparacoes) é desfeita no fim
-- pela exceção. O interruptor fica como está (desligado): corre como admin, que pode testar.
-- Antes de correr: trocar ADMIN_UUID pelo id de uma conta admin (auth.users.raw_app_meta_data.role
-- = 'admin' ou o email do dono). Tem de acabar em
--   ERROR:  RESULT TUDO CERTO | ...
-- e depois disto:  select count(*) from lista_barata_comparacoes;  → igual ao de antes.
do $prova$
declare
  v_admin uuid := 'ADMIN_UUID';
  v_lista jsonb := '[{"nome":"leite meio gordo 1l","unidades":6},{"nome":"ovos 12 un","unidades":1},{"nome":"arroz agulha 1kg","unidades":2},{"nome":"esparguete 500g","unidades":2},{"nome":"azeite virgem extra 750ml","unidades":1},{"nome":"açúcar 1kg","unidades":1},{"nome":"pão de forma","unidades":1},{"nome":"manteiga 250g","unidades":1},{"nome":"iogurte natural 4x120g","unidades":1},{"nome":"bananas","unidades":1},{"nome":"café moído 250g","unidades":1},{"nome":"papel higiénico 12 rolos","unidades":1},{"nome":"detergente roupa","unidades":1},{"nome":"atum","unidades":3},{"nome":"água 1,5l","unidades":6}]';
  v_t0 timestamptz := clock_timestamp();
  r jsonb;
  v_ms int;
  v_mal int;
  v_soma int;
begin
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  if not public.is_admin() then raise exception 'FALHOU: ADMIN_UUID não é admin'; end if;
  r := public.lista_mais_barata(v_lista);
  v_ms := extract(milliseconds from clock_timestamp() - v_t0)::int;
  if not coalesce((r ->> 'ok')::boolean, false) then raise exception 'FALHOU: %', r; end if;

  -- Cada linha devolvida tem o preço que a app mostra para esse produto (promoção + 15%).
  select count(*) into v_mal
    from jsonb_array_elements(r -> 'lojas') l, jsonb_array_elements(l -> 'itens') it
    join public.products p on p.id = it -> 'produto' ->> 'id'
   where (it ->> 'preco_cents')::int <> public._lista_barata_preco_cents(
           case when public.product_promocao_ativa(p.id) then round(p.discount_price::numeric, 2)
                else round(p.price::numeric, 2) end, (l ->> 'parceiro')::boolean)
      or (it ->> 'linha_cents')::int <> (it ->> 'preco_cents')::int * (it ->> 'unidades')::int
      or p.restaurant_id <> l ->> 'id' or not p.is_available;
  if v_mal > 0 then raise exception 'FALHOU: % linhas com preço diferente do da app', v_mal; end if;

  -- O total de cada loja é a soma das suas linhas.
  select count(*) into v_mal from jsonb_array_elements(r -> 'lojas') l
   where (l ->> 'total_cents')::int <> coalesce((select sum((it ->> 'linha_cents')::int) from jsonb_array_elements(l -> 'itens') it), 0);
  if v_mal > 0 then raise exception 'FALHOU: total de loja diferente da soma das linhas'; end if;

  -- Dividir: subtotal = soma da linha mais barata de cada produto nas duas lojas; total = + taxa; ≤ 2 km.
  if r -> 'duas_lojas' is not null and jsonb_typeof(r -> 'duas_lojas') = 'object' then
    select sum(m) into v_soma from (
      select min((it ->> 'linha_cents')::int) m
        from jsonb_array_elements(r -> 'lojas') l, jsonb_array_elements(l -> 'itens') it
       where l ->> 'id' in (r -> 'duas_lojas' -> 'lojas' ->> 0, r -> 'duas_lojas' -> 'lojas' ->> 1)
       group by (it ->> 'i')::int) x;
    if v_soma <> (r -> 'duas_lojas' ->> 'subtotal_cents')::int
       or (r -> 'duas_lojas' ->> 'total_cents')::int <> v_soma + (r -> 'duas_lojas' ->> 'taxa_extra_cents')::int
       or (r -> 'duas_lojas' ->> 'km')::numeric > (r ->> 'max_km_entre_lojas')::numeric then
      raise exception 'FALHOU: conta de dividir errada: %', r -> 'duas_lojas';
    end if;
  end if;
  if r ->> 'poupanca_cents' is not null
     and (r ->> 'poupanca_cents')::int <> (r -> 'mais_cara' ->> 'total_cents')::int - (r ->> 'total_cents')::int then
    raise exception 'FALHOU: poupança diferente de mais cara − total';
  end if;

  raise exception 'RESULT TUDO CERTO | ms=% recomendacao=% total=% poupanca=% vs_uma_loja=% uma_loja=% duas_lojas=% nao_encontrados=%',
    v_ms, r ->> 'recomendacao', r ->> 'total_cents', r ->> 'poupanca_cents', r ->> 'poupanca_vs_uma_loja_cents',
    r -> 'uma_loja', r -> 'duas_lojas' -> 'lojas', r -> 'nao_encontrados';
end
$prova$;
