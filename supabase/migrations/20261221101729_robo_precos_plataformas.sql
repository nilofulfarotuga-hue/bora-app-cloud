-- Aplicada em produção a 21/12/2026 pela Claude.ai (versão 20261221101729, só com menos comentários).
-- Missão robo-precos-2026-12-21 (Claude Code no PC, 21/12/2026).
-- Autorização do Danilo (21/12 09:32 e 09:34): "É só entrar na Glovo, na Uber, pegar os preços (...) nunca baixar.
-- Sempre manter, só aumentar" e "Conserta tudo (...) deixa a regra certa". Regra: página regra-unica-precos-nao-parceiros.
-- NÃO mexe na margem (non_partner_markup_pct, só a lê), nas taxas, comissões nem ganhos.
-- Aplica a Claude.ai, fora das 11:30-14:30 e 18:30-22:30. Ordem: este SQL ANTES de publicar as Edge
-- robo-mercados, robo-glovo-restaurantes, robo-glovo-farmacias e update-products deste ramo.
-- Tudo nasce em ENSAIO (ensaio = true): a 1.ª corrida de cada loja só conta, não grava preços. Sair do
-- ensaio é no painel (Robôs de preços) ou: update ... set ensaio = false where loja = '...'.
set local lock_timeout = '5s';

-- ============ 1. Colunas novas ============
alter table public.catalog_price_updates add column if not exists fonte text;        -- talao | glovo | uber
alter table public.catalog_price_updates add column if not exists corrida_id bigint;
alter table public.robo_glovo_corridas add column if not exists ensaio boolean not null default false;
alter table public.robo_glovo_corridas add column if not exists ligados integer;
alter table public.robo_glovo_corridas add column if not exists subiram integer;
alter table public.robo_glovo_corridas add column if not exists por_confirmar integer;
alter table public.robo_glovo_corridas add column if not exists media_subida numeric;
alter table public.robo_glovo_corridas add column if not exists max_subida numeric;
-- estados novos: a_ler (motor dos mercados a ler), ensaio (corrida que só contou), parcial (farmácia lida
-- toda sem falhas mas com menos de 80% dos conhecidos: só mexe nos que a Glovo mostra)
alter table public.robo_glovo_corridas drop constraint if exists robo_glovo_corridas_estado_check;
alter table public.robo_glovo_corridas add constraint robo_glovo_corridas_estado_check
  check (estado = any (array['a_correr', 'em_curso', 'a_ler', 'ok', 'parcial', 'ensaio', 'abortada', 'erro']));
alter table public.robo_glovo_rest_config add column if not exists ensaio boolean not null default true;
-- Farmácias (parceiras, regra própria) continuam a gravar como hoje: o código novo só as torna mais cuidadosas
-- (modo parcial: não esconde nem insere). O interruptor de ensaio fica no painel, desligado.
alter table public.robo_glovo_config add column if not exists ensaio boolean not null default false;

-- ============ 2. Lojas dos mercados (Glovo) e do Intermarché (Uber, lido pelo Chrome do PC) ============
create table if not exists public.robo_mercados_config (
  loja text primary key,
  nome text not null,
  fonte text not null check (fonte in ('glovo', 'uber')),
  ligado boolean not null default false,
  ensaio boolean not null default true,
  glovo_store_id text, glovo_address_id text, glovo_slug text,
  uber_url text,
  prefixos text[] not null,            -- id na Bora = prefixo + código da loja (externalId no Glovo, uuid na Uber)
  agenda_dia integer,                  -- 0 = domingo … 6 = sábado (hora de Lisboa)
  agenda_hora integer,
  atualizado_em timestamptz not null default now(),
  atualizado_por uuid);
alter table public.robo_mercados_config enable row level security;
revoke all on public.robo_mercados_config from public, anon, authenticated;

-- Intermarché nasce DESLIGADO: a 21/12 a Uber recusou a leitura no Chrome do PC (headless: 403 "Um momento…";
-- Chrome visível: redirecionado para def.uber.com/pt/PT/challenge). Não se contorna (ordem do Danilo): fica à espera
-- de decisão da Claude.ai. robo_precos_receber_pc fica pronta para quando houver uma leitura aceite.
insert into public.robo_mercados_config (loja, nome, fonte, ligado, glovo_store_id, glovo_address_id, glovo_slug, uber_url, prefixos, agenda_dia, agenda_hora) values
  ('continente-guarda', 'Continente', 'glovo', true, '295687', '470732', 'continente-grd1', null, array['cnt-', 'cont-'], 3, 9),
  ('auchan-guarda', 'Auchan', 'glovo', true, '124961', '226966', 'auchan-grd', null, array['auc-'], 4, 9),
  ('intermarche-guarda', 'Intermarché', 'uber', false, null, null, null,
   'https://www.ubereats.com/pt/store/intermarche-guarda/oP4f-UBCVaOaKK4dhLk1dg', array['int-'], 5, 9)
on conflict (loja) do nothing;

-- Burger King no robô dos restaurantes (a seguir ao McDonald's, à segunda; nasce em ensaio)
insert into public.robo_glovo_rest_config (loja, nome, ligado, ensaio, glovo_store_id, glovo_address_id, glovo_slug, glovo_cidade, glovo_lat, glovo_lng,
  site_base, site_paginas, site_campanhas, site_excluir, divisor, so_sobe, salto_max, prefixo_id, pasta_fotos, mapa_seccoes, seccoes_meta, seccoes_excluir, agenda_dia, agenda_hora)
values ('burgerking-guarda', 'Burger King', true, true, '279991', '427202', 'burger-king-grd', 'GRD', '40.5373', '-7.2674',
  null, '{}', false, '{}', 1.15, true, 0.5, 'bk-', 'burgerking-guarda',
  '{"Na grelha":"Na grelha","Frango":"Frango e outros","King Jr.®":"King JR","Euroking":"Euroking","Hambúrgueres":"Hambúrgueres","Entradas e Snacks":"Entradas","100% Vegetal":"Vegetal","Bebidas":"Bebidas","Sem Glúten":"Sem glúten","Molhos":"Molhos","Sobremesas":"Sobremesas","Bolo King":"Sobremesas"}'::jsonb,
  array['Promoções', 'Mais vendidos', 'Novidades'], array['Outros'], 1, 16)
on conflict (loja) do nothing;

-- McDonald's: às 06:30 a loja está fechada e o menu vem vazio. Passa para as 15:30 de Lisboa.
update public.robo_glovo_rest_config set agenda_hora = 15 where loja = 'mcdonalds-guarda' and agenda_hora = 6;
select cron.alter_job(jobid, schedule := '30 14-16 * * 1') from cron.job where jobname = 'robo-glovo-restaurantes-semanal';

-- ============ 3. Cópia antes de mexer ============
create table if not exists public.robo_precos_backup (
  id bigserial primary key,
  corrida_id bigint, loja text not null, product_id text not null, fonte text not null,
  price_antes numeric not null, balcao_antes numeric, price_depois numeric not null, plataforma numeric,
  em timestamptz not null default now());
alter table public.robo_precos_backup enable row level security;
revoke all on public.robo_precos_backup from public, anon, authenticated;
create index if not exists robo_precos_backup_prod_idx on public.robo_precos_backup (product_id, em desc);

-- ============ 4. A regra única numa função ============
-- Base = o maior valor (em cêntimos) cujo ×(1+margem), arredondado como a app arredonda, não passa o preço da plataforma.
create or replace function public.preco_base_da_plataforma(p_plataforma numeric, p_markup numeric default 0.15)
returns numeric language sql immutable set search_path to 'public' as $f$
  select case when p_plataforma is null or p_plataforma <= 0 or p_markup is null or p_markup < 0 then null else
    round(floor(p_plataforma / (1 + p_markup) * 100) / 100
    + case when round((floor(p_plataforma / (1 + p_markup) * 100) / 100 + 0.01) * (1 + p_markup), 2) <= p_plataforma then 0.01 else 0 end, 2)
  end
$f$;

-- Uma função para todas as fontes (Glovo, Uber). Nunca baixa; sobe até à base; > 50% fica por confirmar;
-- cópia em robo_precos_backup antes de gravar; registo em catalog_price_updates com a fonte.
-- p_itens: [{"id": "<products.id>", "plataforma": 2.49, "nome": "<nome na plataforma>"}]
create or replace function public.robo_precos_aplicar(p_fonte text, p_loja text, p_itens jsonb,
  p_ensaio boolean default true, p_corrida bigint default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare
  v_mk numeric;
  v_r record;
  v_lidos int; v_lig int := 0; v_peso int := 0; v_sobe int := 0; v_pc int := 0; v_abaixo int := 0; v_igual int := 0;
  v_pct numeric; v_soma numeric := 0; v_max numeric := 0;
  v_ex jsonb := '[]'; v_ex_pc jsonb := '[]'; v_ap jsonb := '[]';
  v_res jsonb;
begin
  if p_fonte is null or p_fonte not in ('glovo', 'uber') then raise exception 'fonte desconhecida: %', p_fonte; end if;
  if p_loja ~ '^farmacia' or exists (select 1 from restaurants r where r.id::text = p_loja and coalesce(r.is_partner, false)) then
    raise exception 'loja parceira tem regra própria (regra 10): %', p_loja;
  end if;
  if p_itens is null or jsonb_typeof(p_itens) <> 'array' then raise exception 'p_itens tem de ser uma lista'; end if;
  select trim(both '"' from value::text)::numeric into v_mk from platform_settings where key = 'non_partner_markup_pct';
  if v_mk is null or v_mk < 0 or v_mk > 1 then raise exception 'margem dos não-parceiros ilegível'; end if;
  v_lidos := jsonb_array_length(p_itens);

  for v_r in
    select distinct on (p.id) p.id, p.name, p.price::numeric price, p.preco_balcao_real,
           (i->>'plataforma')::numeric plat, left(coalesce(i->>'nome', ''), 200) nome_fonte,
           public.preco_base_da_plataforma((i->>'plataforma')::numeric, v_mk) base
      from jsonb_array_elements(p_itens) i
      join products p on p.id = i->>'id' and p.restaurant_id::text = p_loja
     where coalesce(i->>'plataforma', '') ~ '^\d+(\.\d+)?$' and (i->>'plataforma')::numeric > 0
       -- Regra 6 (tamanho diferente nunca muda preço). Ficam de fora:
       -- peças ao quilo (melão ~2 kg…): o gatilho trg_products_zzz_peca_ao_quilo trata um preço novo como
       --   preço do QUILO e multiplica pelo peso, e a plataforma mostra o preço da peça;
       -- produtos ao peso (variable_weight: fruta, legumes, talho): na Bora é €/kg, na Glovo é a peça
       --   (ensaio 21/12: Pepino 1,59 €/kg na Bora, 0,64 € a peça na Glovo).
       and coalesce(p.peso_medio_kg, 0) <= 0 and not coalesce(p.variable_weight, false)
     order by p.id, (i->>'plataforma')::numeric desc
  loop
    v_lig := v_lig + 1;
    if v_r.price is null or v_r.price <= 0 or v_r.base is null then continue; end if;
    if v_r.base < v_r.price then v_abaixo := v_abaixo + 1; continue; end if;   -- nunca baixar
    if v_r.base = v_r.price then v_igual := v_igual + 1; continue; end if;
    v_pct := (v_r.base - v_r.price) / v_r.price;
    if v_pct > 0.5 then                                                        -- salto grande: por confirmar
      v_pc := v_pc + 1;
      if jsonb_array_length(v_ex_pc) < 10 then
        v_ex_pc := v_ex_pc || jsonb_build_object('id', v_r.id, 'nome', v_r.name, 'de', v_r.price, 'para', v_r.base, 'plataforma', v_r.plat);
      end if;
      if not p_ensaio and not exists (select 1 from catalog_price_updates u
                                       where u.product_id = v_r.id and u.status = 'pending' and u.new_base = v_r.base) then
        insert into catalog_price_updates (product_id, restaurant_id, old_base, new_base, confianca, linha_talao, status, fonte, corrida_id)
        values (v_r.id, p_loja, v_r.price, v_r.base, 1, v_r.nome_fonte, 'pending', p_fonte, p_corrida);
      end if;
      continue;
    end if;
    v_sobe := v_sobe + 1;
    v_soma := v_soma + v_pct;
    v_max := greatest(v_max, v_pct);
    if jsonb_array_length(v_ex) < 10 then
      v_ex := v_ex || jsonb_build_object('id', v_r.id, 'nome', v_r.name, 'de', v_r.price, 'para', v_r.base, 'plataforma', v_r.plat);
    end if;
    if not p_ensaio then
      insert into robo_precos_backup (corrida_id, loja, product_id, fonte, price_antes, balcao_antes, price_depois, plataforma)
      values (p_corrida, p_loja, v_r.id, p_fonte, v_r.price, v_r.preco_balcao_real, v_r.base, v_r.plat);
      -- o travão trg_products_zzzz_robo_nao_baixa guarda a prateleira do estafeta (preco_balcao_real)
      update products set price = v_r.base where id = v_r.id and price::numeric = v_r.price;
      if found then
        insert into catalog_price_updates (product_id, restaurant_id, old_base, new_base, confianca, linha_talao, status,
                                           decided_at, decided_by, fonte, corrida_id)
        values (v_r.id, p_loja, v_r.price, v_r.base, 1, v_r.nome_fonte, 'applied', now(), 'robo:' || p_fonte, p_fonte, p_corrida);
        v_ap := v_ap || jsonb_build_object('id', v_r.id, 'para', v_r.base);
      end if;
    end if;
  end loop;

  select count(distinct p.id) into v_peso from jsonb_array_elements(p_itens) i
    join products p on p.id = i->>'id' and p.restaurant_id::text = p_loja
   where coalesce(p.peso_medio_kg, 0) > 0 or coalesce(p.variable_weight, false);
  v_res := jsonb_build_object(
    'ensaio', p_ensaio, 'fonte', p_fonte, 'loja', p_loja, 'ao_peso_fora', v_peso,
    'lidos', v_lidos, 'ligados', v_lig, 'subiram', v_sobe, 'por_confirmar', v_pc,
    'mais_baratos_na_fonte', v_abaixo, 'iguais', v_igual,
    'media_subida_pct', case when v_sobe > 0 then round(v_soma / v_sobe * 100, 1) end,
    'max_subida_pct', case when v_sobe > 0 then round(v_max * 100, 1) end,
    'exemplos', v_ex, 'exemplos_por_confirmar', v_ex_pc, 'aplicados', v_ap);
  if p_corrida is not null then
    update robo_glovo_corridas
       set ensaio = p_ensaio, ligados = v_lig, subiram = v_sobe, por_confirmar = v_pc,
           media_subida = (v_res->>'media_subida_pct')::numeric, max_subida = (v_res->>'max_subida_pct')::numeric,
           mudou_preco = case when p_ensaio then 0 else jsonb_array_length(v_ap) end
     where id = p_corrida;
  end if;
  return v_res;
end $f$;
revoke all on function public.robo_precos_aplicar(text, text, jsonb, boolean, bigint) from public, anon, authenticated;
revoke all on function public.preco_base_da_plataforma(numeric, numeric) from public, anon;

-- Aprovar um "por confirmar" vindo da Glovo/Uber (Juiz 21/12): sobe o preço do cliente mas NÃO apaga a
-- prateleira do estafeta (o que se paga no balcão não muda por a Glovo ser mais cara: fica o preço antigo,
-- como faz o travão trg_products_zzzz_robo_nao_baixa nas subidas automáticas), e nos restaurantes regista o
-- preço como do robô, para ele não o tratar como "mudado à mão". Talão e extras: exatamente como antes.
create or replace function public.admin_approve_catalog_price_update(p_update_id uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
DECLARE v_u record; v_preco numeric;
BEGIN
  PERFORM public._admin_op_guard();
  SELECT * INTO v_u FROM catalog_price_updates WHERE id = p_update_id FOR UPDATE;
  IF v_u.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'error', 'not_found'); END IF;
  IF v_u.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'nao_esta_pendente', 'status', v_u.status);
  END IF;
  -- 09/11/2026 (pendencias C3): linha de EXTRA (opção do menu) nunca mexe no preço do produto.
  IF v_u.option_item_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'extra_corrige_se_nas_opcoes',
      'option_item_id', v_u.option_item_id, 'preco_balcao', v_u.new_base);
  END IF;
  SELECT price INTO v_preco FROM products WHERE id = v_u.product_id;
  IF coalesce(v_u.fonte, '') IN ('glovo', 'uber') THEN
    -- regra única: o robô nunca baixa; um "por confirmar" mais baixo que o preço de hoje já não serve
    IF v_preco IS NOT NULL AND v_u.new_base <= v_preco THEN
      UPDATE catalog_price_updates SET status='rejected', decided_at=now(), decided_by=auth.uid()::text
        WHERE id = p_update_id;
      RETURN jsonb_build_object('ok', false, 'error', 'ja_nao_sobe', 'preco_atual', v_preco);
    END IF;
    UPDATE products SET price = v_u.new_base,
                        preco_balcao_real = coalesce(preco_balcao_real, v_preco),
                        preco_balcao_real_em = case when preco_balcao_real is null then now() else preco_balcao_real_em end
     WHERE id = v_u.product_id AND price::numeric = v_preco;
    IF NOT FOUND THEN   -- o preço mudou entretanto: fica pendente, ninguém aprova às cegas
      RETURN jsonb_build_object('ok', false, 'error', 'preco_mudou_entretanto', 'preco_atual', v_preco);
    END IF;
    UPDATE robo_glovo_estado SET ultimo_preco_robo = v_u.new_base WHERE product_id = v_u.product_id;
    UPDATE catalog_price_updates SET status='approved', decided_at=now(), decided_by=auth.uid()::text
      WHERE id = p_update_id;
    PERFORM public.log_admin_action('catalog_price_approved', 'product', v_u.product_id,
      jsonb_build_object('de', v_preco, 'para', v_u.new_base, 'fonte', v_u.fonte, 'update_id', p_update_id));
    RETURN jsonb_build_object('ok', true, 'preco_novo', v_u.new_base, 'fonte', v_u.fonte);
  END IF;
  IF v_preco IS NOT NULL AND v_u.new_base < v_preco THEN
    -- 28/11/2026: mais barato → só o estafeta vê o valor novo; o cliente continua a pagar o mesmo
    UPDATE products SET preco_balcao_real = v_u.new_base, preco_balcao_real_em = now(),
                        preco_balcao_real_fonte = v_u.receipt_id
     WHERE id = v_u.product_id;
    UPDATE catalog_price_updates SET status='estafeta', decided_at=now(), decided_by=auth.uid()::text
      WHERE id = p_update_id;
    PERFORM public.log_admin_action('catalog_price_estafeta', 'product', v_u.product_id,
      jsonb_build_object('balcao_real', v_u.new_base, 'preco_cliente_base', v_preco, 'update_id', p_update_id));
    RETURN jsonb_build_object('ok', true, 'so_estafeta', true, 'balcao_real', v_u.new_base);
  END IF;
  UPDATE products SET price = v_u.new_base, preco_balcao_real = NULL, preco_balcao_real_em = now()
   WHERE id = v_u.product_id;
  UPDATE catalog_price_updates SET status='approved', decided_at=now(), decided_by=auth.uid()::text
    WHERE id = p_update_id;
  PERFORM public.log_admin_action('catalog_price_approved', 'product', v_u.product_id,
    jsonb_build_object('de', v_u.old_base, 'para', v_u.new_base, 'update_id', p_update_id));
  RETURN jsonb_build_object('ok', true, 'preco_novo', v_u.new_base);
END $function$;

-- ============ 5. Motor dos mercados no Glovo (Edge robo-mercados) ============
create or replace function public._robo_mercados_chamar(p_corpo jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path to 'public' as $f$
begin
  perform public._order_edit_http('robo-mercados', coalesce(p_corpo, '{}'::jsonb));
end $f$;

create or replace function public.robo_mercados_iniciar(p_loja text, p_origem text default 'agendado', p_por uuid default null)
returns bigint language plpgsql security definer set search_path to 'public' as $f$
declare v_id bigint; v_ensaio boolean;
begin
  select ensaio into v_ensaio from public.robo_mercados_config where loja = p_loja and ligado and fonte = 'glovo';
  if not found then return null; end if;
  if exists (select 1 from public.robo_glovo_corridas where loja = p_loja and estado = 'a_ler') then return null; end if;
  insert into public.robo_glovo_corridas (loja, origem, pedido_por, estado, ensaio)
  values (p_loja, p_origem, p_por, 'a_ler', v_ensaio) returning id into v_id;
  perform public._robo_mercados_chamar(jsonb_build_object('corrida_id', v_id));
  return v_id;
end $f$;

create or replace function public._cron_robo_mercados_agendado()
returns void language plpgsql security definer set search_path to 'public' as $f$
declare v record; v_agora timestamp := now() at time zone 'Europe/Lisbon';
begin
  for v in select loja from public.robo_mercados_config
            where ligado and fonte = 'glovo' and agenda_dia = extract(dow from v_agora)::int and agenda_hora = extract(hour from v_agora)::int loop
    perform public.robo_mercados_iniciar(v.loja, 'agendado', null);
  end loop;
end $f$;

create or replace function public._cron_robo_mercados_tick()
returns void language plpgsql security definer set search_path to 'public' as $f$
declare v_paradas int; v record;
begin
  if not exists (select 1 from public.robo_glovo_corridas where estado = 'a_ler') then return; end if;
  update public.robo_glovo_corridas
     set estado = 'erro', erro = 'parada há mais de 3 horas', terminada_em = now(), lock_ate = null
   where estado = 'a_ler' and iniciada_em < now() - interval '3 hours';
  get diagnostics v_paradas = row_count;
  if v_paradas > 0 then
    perform public._telegram_admin('⚠️ Robô de preços dos mercados: ' || v_paradas || ' leitura(s) parada(s) há mais de 3 horas. Ver no painel (Robôs de preços).');
  end if;
  for v in select id from public.robo_glovo_corridas
            where estado = 'a_ler' and (lock_ate is null or lock_ate < now()) order by id loop
    perform public._robo_mercados_chamar(jsonb_build_object('corrida_id', v.id));
  end loop;
end $f$;
revoke all on function public._robo_mercados_chamar(jsonb) from public, anon, authenticated;
revoke all on function public.robo_mercados_iniciar(text, text, uuid) from public, anon, authenticated;
revoke all on function public._cron_robo_mercados_agendado() from public, anon, authenticated;
revoke all on function public._cron_robo_mercados_tick() from public, anon, authenticated;

-- ============ 6. Intermarché: o Chrome do PC lê a página pública da Uber e entrega aqui ============
create or replace function public.robo_precos_receber_pc(p_loja text, p_itens jsonb, p_paginas_ok integer, p_paginas_falha integer, p_nota text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_cfg public.robo_mercados_config; v_id bigint; v_n int; v_res jsonb; v_conh int; v_txt text;
begin
  select * into v_cfg from public.robo_mercados_config where loja = p_loja and fonte = 'uber';
  if not found then raise exception 'loja sem leitura pela Uber: %', p_loja; end if;
  if not v_cfg.ligado then return jsonb_build_object('ok', false, 'erro', 'robô desligado no painel'); end if;
  v_n := case when jsonb_typeof(p_itens) = 'array' then jsonb_array_length(p_itens) else 0 end;
  insert into public.robo_glovo_corridas (loja, origem, estado, ensaio, lidos, pedidos_glovo, falhas)
  values (p_loja, 'pc-chrome', 'a_ler', v_cfg.ensaio, v_n, coalesce(p_paginas_ok, 0), coalesce(p_paginas_falha, 0)) returning id into v_id;
  if v_n = 0 or coalesce(p_paginas_ok, 0) = 0 then
    v_txt := case when v_n = 0 then 'leu zero produtos' else 'todas as páginas falharam' end || coalesce(' (' || left(p_nota, 200) || ')', '');
    update public.robo_glovo_corridas set estado = 'erro', erro = v_txt, terminada_em = now() where id = v_id;
    perform public._telegram_admin('⚠️ Robô de preços — ' || v_cfg.nome || ' (Uber): ' || v_txt || '. Nada foi mudado.');
    return jsonb_build_object('ok', false, 'corrida', v_id, 'erro', v_txt);
  end if;
  v_res := public.robo_precos_aplicar('uber', p_loja, p_itens, v_cfg.ensaio, v_id);
  if coalesce((v_res->>'ligados')::int, 0) = 0 then
    -- leu coisas mas nenhuma ligou a um produto nosso (ou nenhuma tinha preço): é erro, não leitura boa
    v_txt := 'li ' || v_n || ' produtos mas nenhum ligou a um produto da Bora' || coalesce(' (' || left(p_nota, 200) || ')', '');
    update public.robo_glovo_corridas set estado = 'erro', erro = v_txt, terminada_em = now() where id = v_id;
    perform public._telegram_admin('⚠️ Robô de preços — ' || v_cfg.nome || ' (Uber): ' || v_txt || '. Nada foi mudado.');
    return jsonb_build_object('ok', false, 'corrida', v_id, 'erro', v_txt);
  end if;
  select count(*) into v_conh from public.products where restaurant_id::text = p_loja and is_available;
  update public.robo_glovo_corridas
     set estado = case when v_cfg.ensaio then 'ensaio' else 'ok' end, terminada_em = now(), conhecidos = v_conh,
         cobertura = case when v_conh > 0 then round((v_res->>'ligados')::numeric / v_conh * 100, 1) end,
         exemplos = v_res - 'aplicados', erro = left(p_nota, 400)
   where id = v_id;
  perform public._telegram_admin(format('%s Robô de preços — %s (Uber%s): li %s, liguei %s, %s %s, por confirmar %s, mais baratos na Uber (não baixei) %s.',
    case when v_cfg.ensaio then '🧪' else '🛒' end, v_cfg.nome, case when v_cfg.ensaio then ', ENSAIO: nada gravado' else '' end,
    v_n, v_res->>'ligados', case when v_cfg.ensaio then 'subiriam' else 'subiram' end, v_res->>'subiram', v_res->>'por_confirmar', v_res->>'mais_baratos_na_fonte'));
  return v_res || jsonb_build_object('ok', true, 'corrida', v_id);
end $f$;
revoke all on function public.robo_precos_receber_pc(text, jsonb, integer, integer, text) from public, anon, authenticated;

-- ============ 7. Alarme: zero lido, tudo falhou ou 8 dias sem corrida boa = erro + Telegram (1 vez por dia) ============
create table if not exists public.robo_precos_saude (
  loja text primary key, motor text not null, estado text not null default 'ok', motivo text,
  ultima_boa timestamptz, desde timestamptz not null default now(), verificado_em timestamptz, avisado_em date);
alter table public.robo_precos_saude enable row level security;
revoke all on public.robo_precos_saude from public, anon, authenticated;

create or replace function public._robos_precos_lojas()
returns table(loja text, motor text, nome text, ligado boolean, ensaio boolean, fonte text)
language sql stable security definer set search_path to 'public' as $f$
  select l, 'farmacias', coalesce((select r.name from restaurants r where r.id::text = l), l), c.ligado, c.ensaio, 'glovo'
    from robo_glovo_config c, unnest(c.lojas) l where c.id = 1
  union all select r.loja, 'restaurantes', r.nome, r.ligado, r.ensaio, 'glovo' from robo_glovo_rest_config r
  union all select m.loja, 'mercados', m.nome, m.ligado, m.ensaio, m.fonte from robo_mercados_config m
$f$;
revoke all on function public._robos_precos_lojas() from public, anon, authenticated;

create or replace function public._cron_robos_precos_alarme(p_forcar boolean default false)
returns integer language plpgsql security definer set search_path to 'public' as $f$
declare v record; v_ult record; v_boa timestamptz; v_motivo text; v_linhas text := ''; v_n int := 0;
begin
  if not p_forcar and extract(hour from now() at time zone 'Europe/Lisbon')::int <> 10 then return -1; end if;
  for v in select * from public._robos_precos_lojas() where ligado loop
    insert into robo_precos_saude (loja, motor) values (v.loja, v.motor) on conflict (loja) do nothing;
    select max(coalesce(terminada_em, iniciada_em)) into v_boa from robo_glovo_corridas
     where loja = v.loja and estado in ('ok', 'parcial', 'ensaio') and coalesce(lidos, 0) > 0;
    select * into v_ult from robo_glovo_corridas
     where loja = v.loja and estado not in ('em_curso', 'a_correr', 'a_ler') order by id desc limit 1;
    v_motivo := case
      when v_ult.id is not null and v_ult.estado in ('erro', 'abortada') then 'última leitura: ' || coalesce(left(v_ult.erro, 160), v_ult.estado)
      when v_ult.id is not null and coalesce(v_ult.lidos, 0) = 0 then 'a última leitura leu zero produtos'
      when coalesce(v_boa, (select s.desde from robo_precos_saude s where s.loja = v.loja)) < now() - interval '8 days'
        then 'sem leitura boa há mais de 8 dias' end;
    update robo_precos_saude s set estado = case when v_motivo is null then 'ok' else 'erro' end, motivo = v_motivo,
           ultima_boa = v_boa, verificado_em = now()
     where s.loja = v.loja;
    if v_motivo is not null and exists (select 1 from robo_precos_saude s where s.loja = v.loja and (s.avisado_em is null or s.avisado_em < current_date)) then
      v_linhas := v_linhas || E'\n• ' || v.nome || ': ' || v_motivo;
      update robo_precos_saude s set avisado_em = current_date where s.loja = v.loja;
      v_n := v_n + 1;
    end if;
  end loop;
  if v_n > 0 then
    perform public._telegram_admin('⚠️ Robôs de preços com problema:' || v_linhas || E'\nVer no painel: Robôs de preços.');
  end if;
  return v_n;
end $f$;
revoke all on function public._cron_robos_precos_alarme(boolean) from public, anon, authenticated;

-- ============ 8. Painel (PT-BR): estado de todas as lojas, ligar, ensaio, atualizar agora ============
create or replace function public.admin_robos_precos_estado()
returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
begin
  if not public.is_admin() then raise exception 'Somente admin.' using errcode = '42501'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'loja', l.loja, 'nome', l.nome, 'motor', l.motor, 'fonte', l.fonte, 'ligado', l.ligado, 'ensaio', l.ensaio,
      'saude', (select jsonb_build_object('estado', s.estado, 'motivo', s.motivo, 'verificado_em', s.verificado_em)
                  from robo_precos_saude s where s.loja = l.loja),
      'ultima_boa', (select max(coalesce(c.terminada_em, c.iniciada_em)) from robo_glovo_corridas c
                      where c.loja = l.loja and c.estado in ('ok', 'parcial', 'ensaio') and coalesce(c.lidos, 0) > 0),
      'ultima', (select jsonb_build_object('id', c.id, 'estado', c.estado, 'origem', c.origem, 'ensaio', c.ensaio,
                         'iniciada_em', c.iniciada_em, 'terminada_em', c.terminada_em, 'lidos', c.lidos, 'conhecidos', c.conhecidos,
                         'ligados', c.ligados, 'subiram', coalesce(c.subiram, c.mudou_preco), 'por_confirmar', c.por_confirmar,
                         'media_subida', c.media_subida, 'max_subida', c.max_subida, 'erro', c.erro)
                   from robo_glovo_corridas c where c.loja = l.loja order by c.id desc limit 1))
      order by l.motor, l.nome)
    from public._robos_precos_lojas() l), '[]'::jsonb);
end $f$;

create or replace function public.admin_robos_precos_ligar(p_loja text, p_campo text, p_valor boolean)
returns void language plpgsql security definer set search_path to 'public' as $f$
declare v_motor text;
begin
  if not public.is_admin() then raise exception 'Somente admin.' using errcode = '42501'; end if;
  if p_campo not in ('ligado', 'ensaio') or p_valor is null then raise exception 'campo inválido' using errcode = '22023'; end if;
  select motor into v_motor from public._robos_precos_lojas() where loja = p_loja;
  if v_motor is null then raise exception 'Loja sem robô: %', p_loja using errcode = 'P0002'; end if;
  if v_motor = 'farmacias' then
    execute format('update robo_glovo_config set %I = $1, atualizado_em = now(), atualizado_por = auth.uid() where id = 1', p_campo) using p_valor;
  elsif v_motor = 'restaurantes' then
    execute format('update robo_glovo_rest_config set %I = $1, atualizado_em = now(), atualizado_por = auth.uid() where loja = $2', p_campo) using p_valor, p_loja;
  else
    execute format('update robo_mercados_config set %I = $1, atualizado_em = now(), atualizado_por = auth.uid() where loja = $2', p_campo) using p_valor, p_loja;
  end if;
  begin
    insert into public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
    values (auth.uid(), 'robos_precos_' || p_campo, 'robo', p_loja, jsonb_build_object(p_campo, p_valor, 'motor', v_motor));
  exception when others then raise notice 'admin_audit_log: %', sqlerrm;
  end;
end $f$;

create or replace function public.admin_robos_precos_agora(p_loja text)
returns bigint language plpgsql security definer set search_path to 'public' as $f$
declare v record;
begin
  if not public.is_admin() then raise exception 'Somente admin.' using errcode = '42501'; end if;
  select * into v from public._robos_precos_lojas() where loja = p_loja;
  if v.loja is null then raise exception 'Loja sem robô: %', p_loja using errcode = 'P0002'; end if;
  if not v.ligado then raise exception 'O robô desta loja está desligado. Ligue primeiro.' using errcode = 'P0001'; end if;
  if v.fonte = 'uber' then
    raise exception 'O Intermarché é lido pelo Chrome do PC (página pública da Uber), uma vez por semana.' using errcode = 'P0001';
  end if;
  if v.motor = 'farmacias' then return public.robo_glovo_iniciar('manual', auth.uid()); end if;
  if v.motor = 'restaurantes' then return public.robo_glovo_rest_iniciar(p_loja, 'manual', auth.uid()); end if;
  return public.robo_mercados_iniciar(p_loja, 'manual', auth.uid());
end $f$;
revoke all on function public.admin_robos_precos_estado() from public, anon;
revoke all on function public.admin_robos_precos_ligar(text, text, boolean) from public, anon;
revoke all on function public.admin_robos_precos_agora(text) from public, anon;
grant execute on function public.admin_robos_precos_estado() to authenticated;
grant execute on function public.admin_robos_precos_ligar(text, text, boolean) to authenticated;
grant execute on function public.admin_robos_precos_agora(text) to authenticated;

-- ============ 9. Relógios ============
select cron.schedule('robo-mercados-agendado', '30 8,9 * * *', 'select public._cron_robo_mercados_agendado();');
select cron.schedule('robo-mercados-tick', '* * * * *', 'select public._cron_robo_mercados_tick();');
select cron.schedule('robos-precos-alarme', '0 9,10 * * *', 'select public._cron_robos_precos_alarme();');

-- Desfazer (se for preciso): cron.unschedule dos 3 relógios; update robo_mercados_config set ligado = false;
-- delete from robo_glovo_rest_config where loja = 'burgerking-guarda'; update robo_glovo_rest_config set agenda_hora = 6
-- where loja = 'mcdonalds-guarda'; cron.alter_job(165, schedule := '30 5,6 * * 1'). Os preços subidos repõem-se de robo_precos_backup.
