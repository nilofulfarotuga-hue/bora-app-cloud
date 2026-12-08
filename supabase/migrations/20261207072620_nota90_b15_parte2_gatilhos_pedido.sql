-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b15_parte2_gatilhos_pedido.sql (texto igual ao de produção).
-- =============================================================================
-- PROPOSTA · nota-90 · B15 + adendo 3 · Tempos justos e garantia de pontualidade
-- VERSÃO SEM APAGAR NADA (06/12/2026, ordem da Claude.ai das 21:15) · PARTE 2 de 3: promessa gravada no pedido (gatilhos em orders)
--
-- ISTO MEXE EM PAGAMENTO/DINHEIRO (a garantia dá tokens ao cliente). NÃO APLICADA.
-- Autorização: Danilo, 05/12/2026 10:02 ("Eu autorizo fazer o que mexe com o dinheiro aí")
-- e adendo 3 das 10:27. Nasce tudo DESLIGADO.
--
-- ESTA PARTE
--   As funções dos 4 gatilhos (CREATE OR REPLACE) e os 4 gatilhos em orders, cada um
--   criado SÓ se ainda não existir (nenhum gatilho é apagado nem trocado). Nunca fazem
--   falhar um pedido (apanham o erro e registam-no).
--
-- PORQUÊ ESTA VERSÃO
--   A versão de 05/12 trocava os gatilhos (apagava e recriava). Esta não apaga nada:
--   as funções são CREATE OR REPLACE (todas novas), os gatilhos e as políticas só nascem
--   se ainda não existirem, e só se fecham permissões de funções e tabelas NOVAS (que no
--   Supabase nascem abertas). Idempotente: cada parte pode correr duas vezes.
--
-- ORDEM DE APLICAÇÃO (impressões digitais em
--   docs/propostas/nota-90-2026-12-05/b14-b15-*/PARTES.md)
--   1. PROPOSTA_20261206_nota90_b15_parte1_tabelas_promessa.sql
--   2. PROPOSTA_20261206_nota90_b15_parte2_gatilhos_pedido.sql
--   3. PROPOSTA_20261206_nota90_b15_parte3_garantia_painel_crons.sql
--   Depois: prova em rollback (b14-b15-*/PROVA_EM_ROLLBACK_b15.sql).
--
-- NÃO TOCA em: _create_order_core, quote_order_pricing, post_order_to_ledger,
-- apply_order_financial_split, dispatch, preços, taxas, comissões, ganhos, carteira,
-- finalizePurchase, stripe-webhook. Não escreve em orders, drivers, wallets,
-- ledger_entries. Em bora_tokens só entra pela função oficial add_tokens.
--
-- COMO SE REVERTE
--   Parar já: update public.platform_settings set value = 'false'::jsonb
--              where key in ('feature_garantia_pontualidade', 'feature_tempos_justos');
--   Desfazer o esquema: b14-b15-*/REVERTER_b15.sql (os tokens já dados anulam-se
--   um a um com a função oficial admin_revoke_token_grant).
-- =============================================================================

-- ── 6. A promessa gravada no pedido ──────────────────────────────────────────
-- Gatilhos em orders (não se toca em _create_order_core, quote_order_pricing nem no
-- stripe-webhook). Tudo dentro de blocos que apanham o erro e o registam: a criação do
-- pedido e a confirmação do pagamento nunca falham por causa da promessa.
--
-- QUANDO COMEÇA O RELÓGIO (revisão de dinheiro, 06/12/2026):
--   · dinheiro, ou pedido que já nasce pago/autorizado → no momento em que o pedido é criado;
--   · MB WAY ou cartão ainda por aprovar (payment_status 'pending'/'processing') → só quando o
--     pagamento fica confirmado (o stripe-webhook muda payment_status para 'paid'). A espera
--     do cliente a aprovar no telemóvel não conta contra a promessa.

-- O pedido está à espera que o cliente aprove o pagamento?
create or replace function public._promessa_espera_pagamento(o public.orders)
returns boolean
language sql stable security definer set search_path to 'public'
as $$
  select lower(coalesce(o.payment_method, 'cash')) not in ('cash', 'dinheiro')
     and lower(coalesce(o.payment_status, '')) in ('pending', 'processing', 'requires_action');
$$;

-- Calcula e grava a promessa do pedido com o relógio a começar AGORA. Uma vez por pedido.
create or replace function public._pedido_promessa_registar(o public.orders, p_origem text)
returns void
language plpgsql security definer set search_path to 'public'
as $$
declare
  p       jsonb;
  v_agora timestamptz := now();
  v_ate   timestamptz;
begin
  if not public._tj_bool('feature_tempos_justos') then return; end if;
  if not public._promessa_aplica(o) then return; end if;
  p := public._promessa_entrega_calcular(o.restaurant_id, o.dropoff_lat::double precision,
                                         o.dropoff_lng::double precision, v_agora, o.id);
  if p is null then return; end if;
  v_ate := v_agora + make_interval(mins => (p ->> 'ate_min')::integer);
  insert into public.pedido_promessas
    (order_id, restaurant_id, user_id, criado_em, de_min, ate_min, prometido_de, prometido_ate,
     prometido_ate_mostrado, prometido_ate_garantia, fonte, componentes, relogio_origem)
  values
    (o.id, o.restaurant_id, o.user_id, v_agora, (p ->> 'de_min')::integer, (p ->> 'ate_min')::integer,
     v_agora + make_interval(mins => (p ->> 'de_min')::integer), v_ate, v_ate, v_ate, p ->> 'fonte', p, p_origem)
  on conflict (order_id) do nothing;
end $$;

-- AFTER INSERT: grava já, a não ser que o pedido esteja à espera do pagamento.
create or replace function public._pedido_promessa_gravar()
returns trigger
language plpgsql security definer set search_path to 'public'
as $$
begin
  begin
    if public._promessa_espera_pagamento(new) then return null; end if;
    perform public._pedido_promessa_registar(new, 'criacao');
  exception when others then
    perform public._tj_erro('pedido_promessa_gravar', new.id, sqlerrm);
  end;
  return null;
end $$;

-- O gatilho só nasce se ainda não existir (aplicar duas vezes não muda nada).
do $trg$
begin
  if not exists (select 1 from pg_trigger
                  where tgname = 'zzzzz_pedido_promessa_gravar'
                    and tgrelid = 'public.orders'::regclass) then
    create trigger zzzzz_pedido_promessa_gravar
      after insert on public.orders
      for each row execute function public._pedido_promessa_gravar();
  end if;
end $trg$;

-- AFTER UPDATE do pagamento: o MB WAY / cartão ficou confirmado → a promessa nasce AGORA
-- (se o pedido ainda está vivo e ainda não tem promessa).
create or replace function public._pedido_promessa_pago()
returns trigger
language plpgsql security definer set search_path to 'public'
as $$
begin
  begin
    -- Só o pedido que estava À ESPERA do pagamento (MB WAY / cartão por aprovar). O dinheiro
    -- que passa a 'paid' na entrega, ou um pedido já com promessa, não mexe em nada.
    if not public._promessa_espera_pagamento(old) then return null; end if;
    if lower(coalesce(new.payment_status, '')) not in ('paid', 'authorized', 'succeeded') then return null; end if;
    if new.status::text in ('cancelled', 'canceled', 'rejected', 'delivered') then return null; end if;
    perform public._pedido_promessa_registar(new, 'pagamento');
  exception when others then
    perform public._tj_erro('pedido_promessa_pago', new.id, sqlerrm);
  end;
  return null;
end $$;

-- O gatilho só nasce se ainda não existir (aplicar duas vezes não muda nada).
do $trg$
begin
  if not exists (select 1 from pg_trigger
                  where tgname = 'zzzzz_pedido_promessa_pago'
                    and tgrelid = 'public.orders'::regclass) then
    create trigger zzzzz_pedido_promessa_pago
      after update of payment_status on public.orders
      for each row
      when (new.payment_status is distinct from old.payment_status)
      execute function public._pedido_promessa_pago();
  end if;
end $trg$;

-- "+ minutos" do parceiro. partner_mais_tempo e partner_set_ready_at mudam
-- orders.ready_at_promised; este gatilho apanha a mudança (não se mexe nessas funções).
-- Se a hora nova de ficar pronto, mais a estrada, passa do fim prometido:
--   · o fim MOSTRADO ao cliente anda para a hora nova (arredondado a 5 min, para cima);
--   · o fim que conta para a GARANTIA só anda até ao teto (padrão 15 min no total por pedido);
--   · o cliente é avisado UMA vez (sininho, push e página do pedido) — ver o gatilho
--     zzzzz_pedido_promessa_avisar, logo abaixo.
-- A promessa nunca encolhe: adiantar a hora de pronto não a mexe.
create or replace function public._pedido_promessa_adiar()
returns trigger
language plpgsql security definer set search_path to 'public'
as $$
declare
  pr        public.pedido_promessas%rowtype;
  v_chegada timestamptz;
  v_delta   integer;
  v_conta   integer;
  v_novo    timestamptz;
  v_marcada integer;
begin
  begin
    if new.ready_at_promised is null
       or new.status::text not in ('created', 'preparing', 'callingDriver') then
      return null;
    end if;
    select * into pr from public.pedido_promessas where order_id = new.id for update;
    if not found then return null; end if;
    v_chegada := new.ready_at_promised
                 + make_interval(secs => coalesce((pr.componentes ->> 'estrada_min')::numeric, 0) * 60);
    if v_chegada <= pr.prometido_ate_mostrado then return null; end if;
    v_delta := (ceil(extract(epoch from (v_chegada - pr.prometido_ate_mostrado)) / 300.0) * 5)::integer;
    v_conta := least(v_delta, greatest(public._tj_int('tempos_justos_adiamento_teto_min', 15, 0, 120)
                                       - pr.adiado_min_garantia, 0));
    v_novo := pr.prometido_ate_mostrado + make_interval(mins => v_delta);
    v_marcada := public._tj_int('tempos_justos_hora_marcada_min', 0, 0, 1440);
    update public.pedido_promessas
       set prometido_ate_mostrado = v_novo,
           prometido_ate_garantia = prometido_ate_garantia + make_interval(mins => v_conta),
           adiado_min_total = adiado_min_total + v_delta,
           adiado_min_garantia = adiado_min_garantia + v_conta,
           adiamentos = adiamentos + 1,
           adiado_em = now(),
           -- De fábrica (definição a 0) isto nunca liga: a loja não anula a garantia a adiar,
           -- por muito que adie. Só se o dono puser N minutos na definição é que um "pronto"
           -- marcado para mais de N minutos depois do fim prometido conta como hora marcada.
           hora_marcada_loja = hora_marcada_loja
                               or (v_marcada > 0
                                   and new.ready_at_promised > pr.prometido_ate + make_interval(mins => v_marcada))
     where order_id = new.id;
    -- O aviso ao cliente NÃO sai daqui: sai no fim da transação (gatilho diferido abaixo),
    -- para não repetir o aviso que a função da loja (partner_mais_tempo) manda logo a seguir.
  exception when others then
    perform public._tj_erro('pedido_promessa_adiar', new.id, sqlerrm);
  end;
  return null;
end $$;

-- O gatilho só nasce se ainda não existir (aplicar duas vezes não muda nada).
do $trg$
begin
  if not exists (select 1 from pg_trigger
                  where tgname = 'zzzzz_pedido_promessa_adiar'
                    and tgrelid = 'public.orders'::regclass) then
    create trigger zzzzz_pedido_promessa_adiar
      after update of ready_at_promised on public.orders
      for each row
      when (new.ready_at_promised is distinct from old.ready_at_promised)
      execute function public._pedido_promessa_adiar();
  end if;
end $trg$;

-- AVISO DUPLO (revisão de dinheiro, 06/12/2026): partner_mais_tempo muda a hora de pronto E
-- avisa o cliente ("O restaurante precisa de mais um pouco") na mesma transação, DEPOIS do
-- UPDATE. Um aviso a partir do gatilho de cima saía antes desse e o cliente recebia dois.
-- Por isso o aviso da promessa corre no FIM da transação (gatilho de restrição, diferido):
--   · a promessa mostrada não andou nesta transação → não avisa;
--   · a loja já avisou nesta transação ('pedido_hora_mudou') → não avisa (a página do pedido
--     mostra a hora nova de chegada);
--   · já avisámos nesta transação (vários UPDATE seguidos) → não avisa outra vez;
--   · senão (por exemplo partner_set_ready_at num restaurante, que não avisa) → UM aviso.
-- Nunca faz falhar a transação da loja: apanha qualquer erro e regista-o.
create or replace function public._pedido_promessa_avisar()
returns trigger
language plpgsql security definer set search_path to 'public'
as $$
declare
  pr public.pedido_promessas%rowtype;
begin
  begin
    select * into pr from public.pedido_promessas where order_id = new.id;
    if not found or pr.adiado_em is distinct from now() then return null; end if;
    if exists (select 1 from public.in_app_notifications n
                where n.related_id = new.id
                  and n.kind in ('pedido_hora_mudou', 'promessa_entrega_mudou')
                  and n.created_at >= now()) then
      return null;
    end if;
    perform public._pedido_avisar_cliente(new.id, 'promessa_entrega_mudou',
      'A loja precisa de mais um pouco de tempo',
      'O teu pedido deve chegar até às ' || to_char(pr.prometido_ate_mostrado at time zone 'Europe/Lisbon', 'HH24:MI')
      || '. Obrigado pela paciência.');
  exception when others then
    perform public._tj_erro('pedido_promessa_avisar', new.id, sqlerrm);
  end;
  return null;
end $$;

-- O gatilho só nasce se ainda não existir (aplicar duas vezes não muda nada).
do $trg$
begin
  if not exists (select 1 from pg_trigger
                  where tgname = 'zzzzz_pedido_promessa_avisar'
                    and tgrelid = 'public.orders'::regclass) then
    create constraint trigger zzzzz_pedido_promessa_avisar
      after update of ready_at_promised on public.orders
      deferrable initially deferred
      for each row
      when (new.ready_at_promised is distinct from old.ready_at_promised)
      execute function public._pedido_promessa_avisar();
  end if;
end $trg$;

-- O que a página do pedido lê: a promessa gravada e, se houve, a compensação.
create or replace function public.promessa_do_pedido(p_order_id text)
returns jsonb
language plpgsql stable security definer set search_path to 'public'
as $$
declare
  pr public.pedido_promessas%rowtype;
  g  record;
begin
  select * into pr from public.pedido_promessas where order_id = p_order_id;
  if not found then return null; end if;
  if not (coalesce(public.is_admin(), false) or (auth.uid() is not null and pr.user_id = auth.uid())) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  select tokens into g from public.garantia_pontualidade_pagamentos
   where order_id = p_order_id and estado = 'pago';
  return jsonb_build_object(
    'order_id', pr.order_id,
    'de_min', pr.de_min,
    'ate_min', pr.ate_min,
    'criado_em', pr.criado_em,
    'prometido_de', pr.prometido_de,
    'prometido_ate', pr.prometido_ate_mostrado,
    'adiado_min', pr.adiado_min_total,
    'compensado_tokens', coalesce(g.tokens, 0));
end $$;

-- Quem pode chamar o quê (só as funções NOVAS desta parte). No Supabase as funções novas
-- nascem abertas a "authenticated": fecha-se a todos e só depois se abre o que a app e o
-- painel chamam.
revoke all on function public._pedido_promessa_gravar() from public, anon, authenticated;
revoke all on function public._promessa_espera_pagamento(public.orders) from public, anon, authenticated;
revoke all on function public._pedido_promessa_registar(public.orders, text) from public, anon, authenticated;
revoke all on function public._pedido_promessa_pago() from public, anon, authenticated;
revoke all on function public._pedido_promessa_avisar() from public, anon, authenticated;
revoke all on function public._pedido_promessa_adiar() from public, anon, authenticated;
revoke all on function public.promessa_do_pedido(text) from public, anon, authenticated;
grant execute on function public.promessa_do_pedido(text) to authenticated, service_role;
