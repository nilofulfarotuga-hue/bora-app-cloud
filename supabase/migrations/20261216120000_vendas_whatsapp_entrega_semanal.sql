-- 2026-12-16 — missão vendas-whatsapp, parte 2 (prova a) de 11:46: o pedido dos Ovos Fulfaro pela
-- conversa foi recusado com ENTREGA_SEMANAL_SEM_ESCOLHA).
-- As lojas de entrega semanal (loja_entrega_semanal: ovos) exigem que o cliente escolha o dia e a janela
-- ANTES do pedido (client_preparar_entrega_semanal, que lê auth.uid()). Pela conversa não há sessão: esta
-- função faz a MESMA chamada em nome da conta, só durante a chamada (igual à _b38_cotacao_oficial).
-- Só a Edge vendas-whatsapp (service_role). Nada de preços, taxas ou regras novas.

create or replace function public.vendas_wa_preparar_entrega_semanal(p_user uuid, p_restaurant_id text, p_modo text,
                                                                     p_data date default null, p_janela text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_claims text := current_setting('request.jwt.claims', true);
  v_sub    text := current_setting('request.jwt.claim.sub', true);
  v_res    jsonb;
begin
  if p_user is null or not exists (select 1 from public.users where id = p_user) then
    return jsonb_build_object('ok', false, 'error', 'sem_conta');
  end if;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', p_user::text, true);
  v_res := public.client_preparar_entrega_semanal(p_restaurant_id, p_modo, p_data, p_janela);
  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
  return v_res;
end;
$$;
revoke all on function public.vendas_wa_preparar_entrega_semanal(uuid, text, text, date, text) from public, anon, authenticated;
grant execute on function public.vendas_wa_preparar_entrega_semanal(uuid, text, text, date, text) to service_role;
