-- PROPOSTA-pagamentos.sql — missão ferramentas-bora-2026-12-08 (zona de dinheiro).
-- AUTORIZO do Danilo, 08/12/2026 22:23 (resposta "Sim"): "1 minuto extra = 5 tokens (+10 min = 50 tokens,
-- +30 min = 150 tokens) e pacote de 60 minutos = 1,99 €". Liga-se (pagar_tokens_on / pacote_on em
-- ferramentas_definicoes) só depois dos testes destes dois caminhos estarem verdes. Outros valores: travados.
-- Está aqui e não em supabase/migrations porque a bora-tranca recusa migrações de dinheiro no PC.
--
-- 1) Pagar minutos com moedas Bora: usa a função que já existe (consume_tokens), com o mesmo interruptor
--    interno que a TVDE usa (bora.internal_token_consume), e respeita token_balance_max_use_pct (o cliente só
--    usa METADE do saldo: para gastar 50 precisa de ter pelo menos 100). Idempotente pelo p_pedido.
-- 2) Creditar o pacote: chamado pela Edge Function `ferramentas` só depois de confirmar na Stripe que o
--    pagamento (MB Way ou cartão, como o plano TVDE) está "succeeded", é desta pessoa e é do tipo
--    ferramentas_pacote. Idempotente pela referência do pagamento.

create or replace function public.ferramentas_pagar_moedas(p_entrada text, p_ferr text, p_minutos integer, p_pedido text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_user uuid := public._ferr_user(p_entrada); v_por_min integer; v_custo integer; v_saldo integer; v_pct numeric;
        v_ok boolean; v_ja public.ferramentas_extras;
begin
  if v_user is null then return jsonb_build_object('ok', false, 'motivo', 'sem_conta'); end if;
  if public._ferr_num('pagar_tokens_on', 0) = 0 then return jsonb_build_object('ok', false, 'motivo', 'desligado'); end if;
  if p_ferr not in ('professora', 'tradutor_premium') or p_minutos not in (10, 30) then
    return jsonb_build_object('ok', false, 'motivo', 'formato');
  end if;
  if coalesce(length(p_pedido), 0) not between 8 and 80 then return jsonb_build_object('ok', false, 'motivo', 'formato'); end if;
  if exists (select 1 from public.ferramentas_bloqueios where user_id = v_user and ativo) then
    return jsonb_build_object('ok', false, 'motivo', 'bloqueado');
  end if;
  perform pg_advisory_xact_lock(hashtext('ferramentas:' || v_user::text));
  -- repetição do mesmo pedido (duplo toque, rede): devolve o que já foi feito, não cobra outra vez
  select * into v_ja from public.ferramentas_extras where origem = 'moedas' and user_id = v_user and referencia = p_pedido;
  if v_ja.id is not null then
    return jsonb_build_object('ok', true, 'repetido', true, 'minutos', v_ja.segundos / 60, 'tokens_gastos', v_ja.custo,
                              'estado', public._ferr_estado(v_user));
  end if;
  -- preço autorizado: 5 moedas por minuto; nada mais vale
  v_por_min := public._ferr_num('tokens_por_minuto', 5)::integer;
  if v_por_min <> 5 then return jsonb_build_object('ok', false, 'motivo', 'preco_nao_autorizado'); end if;
  v_custo := p_minutos * v_por_min;
  v_saldo := coalesce(public.get_user_tokens(v_user), 0);
  select coalesce((select (value #>> '{}')::numeric from public.platform_settings where key = 'token_balance_max_use_pct'), 50) into v_pct;
  if v_saldo < v_custo then
    return jsonb_build_object('ok', false, 'motivo', 'saldo', 'saldo', v_saldo, 'custo', v_custo);
  end if;
  if v_custo > floor(v_saldo * v_pct / 100) then
    return jsonb_build_object('ok', false, 'motivo', 'metade', 'saldo', v_saldo, 'custo', v_custo,
                              'usaveis', floor(v_saldo * v_pct / 100)::integer);
  end if;
  perform set_config('bora.internal_token_consume', 'on', true);
  begin
    v_ok := public.consume_tokens(v_user, v_custo);
  exception when others then
    perform set_config('bora.internal_token_consume', 'off', true);
    raise;
  end;
  perform set_config('bora.internal_token_consume', 'off', true);
  if not coalesce(v_ok, false) then return jsonb_build_object('ok', false, 'motivo', 'saldo'); end if;
  insert into public.ferramentas_extras (user_id, ferramenta, segundos, origem, referencia, custo)
  values (v_user, p_ferr, p_minutos * 60, 'moedas', p_pedido, v_custo);
  return jsonb_build_object('ok', true, 'minutos', p_minutos, 'tokens_gastos', v_custo, 'estado', public._ferr_estado(v_user));
end $$;

create or replace function public.ferramentas_creditar_pacote(p_user uuid, p_ferr text, p_ref text, p_pago_cents integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_preco integer; v_min integer; v_ja public.ferramentas_extras;
begin
  if p_user is null or p_ferr not in ('professora', 'tradutor_premium') or coalesce(length(p_ref), 0) < 8 then
    return jsonb_build_object('ok', false, 'motivo', 'formato');
  end if;
  select * into v_ja from public.ferramentas_extras where origem = 'pacote' and user_id = p_user and referencia = p_ref;
  if v_ja.id is not null then return jsonb_build_object('ok', true, 'repetido', true, 'minutos', v_ja.segundos / 60); end if;
  if public._ferr_num('pacote_on', 0) = 0 then return jsonb_build_object('ok', false, 'motivo', 'desligado'); end if;
  v_preco := public._ferr_num('pacote_preco_cents', 199)::integer;
  v_min := public._ferr_num('pacote_minutos', 60)::integer;
  if v_preco <> 199 or v_min <> 60 then return jsonb_build_object('ok', false, 'motivo', 'preco_nao_autorizado'); end if;
  if coalesce(p_pago_cents, 0) < v_preco then return jsonb_build_object('ok', false, 'motivo', 'valor'); end if;
  insert into public.ferramentas_extras (user_id, ferramenta, segundos, origem, referencia, custo)
  values (p_user, p_ferr, v_min * 60, 'pacote', p_ref, p_pago_cents);
  return jsonb_build_object('ok', true, 'minutos', v_min);
end $$;

-- quem é a pessoa desta entrada (a Edge Function precisa do id para criar o pagamento na Stripe)
create or replace function public.ferramentas_quem(p_entrada text)
returns uuid language sql stable security definer set search_path = public as $$
  select public._ferr_user(p_entrada);
$$;

revoke all on function public.ferramentas_pagar_moedas(text, text, integer, text) from public, anon, authenticated;
revoke all on function public.ferramentas_creditar_pacote(uuid, text, text, integer) from public, anon, authenticated;
revoke all on function public.ferramentas_quem(text) from public, anon, authenticated;
grant execute on function public.ferramentas_pagar_moedas(text, text, integer, text) to service_role;
grant execute on function public.ferramentas_creditar_pacote(uuid, text, text, integer) to service_role;
grant execute on function public.ferramentas_quem(text) to service_role;
