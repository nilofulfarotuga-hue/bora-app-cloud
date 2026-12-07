-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b35_parte2_encaixe_despacho.sql (igual ao de produção ignorando comentários e espaços).
-- =============================================================================
-- PROPOSTA nota-90 B35 · Entrega de vizinhos · PARTE 2 (encaixe no DESPACHO)
-- 06/12/2026 · MEXE NO DESPACHO: precisa da Claude.ai/Danilo. Não aplicada.
-- Depende da PARTE 1 (vizinhos_pares, _vizinhos_config, _vizinhos_ligado).
--
-- "O mesmo estafeta leva os dois; só junta quando os dois estão prontos à mesma hora."
--
-- Não muda NENHUMA função de despacho que já existe (dispatch_fase_entrega,
-- dispatch_candidatos_entrega, _preassign_to_offer, driver_accept_offer ficam iguais).
-- Usa o caminho que já existe para "este pedido vai primeiro a este estafeta":
-- orders.preassigned_driver_id + o gatilho trg_zy_preassign_to_offer (BEFORE UPDATE OF
-- status quando passa a callingDriver), que faz a oferta primeiro a esse estafeta e, se ele
-- estiver desligado, sem sinal ou sem notificações, larga e o despacho normal segue.
--
-- Este gatilho NOVO (trg_zx_vizinhos_mesmo_estafeta) corre ANTES do trg_zy (os gatilhos
-- BEFORE correm por ordem alfabética do nome) e, quando um pedido de um par fica pronto
-- (passa a callingDriver), põe preassigned_driver_id = o estafeta que já aceitou o outro
-- pedido do par, SE:
--   · o interruptor feature_entrega_vizinhos está ligado;
--   · o par está 'proposto';
--   · o outro pedido está aceite e ainda na loja (driverAccepted, assigned_driver_id dado);
--   · o outro ficou pronto (dispatch_calling_since) há no máximo prontos_diferenca_min (5);
--   · o pedido ainda não tinha estafeta reservado (nunca passa por cima de outra reserva).
-- Se o estafeta recusar ou deixar passar o tempo, o despacho normal segue e o par fecha
-- como 'separados' (não se devolve nada a A; ver DINHEIRO.md).
-- Corre também quando é o servidor a mudar o estado (o guarda a00_ só vê o que o
-- cliente/loja mudou, e corre antes deste).
-- O que o estafeta ganha não muda: cada pedido mantém o seu driver_earnings.
--
-- Reverter (NÃO faz parte da proposta): desligar o interruptor feature_entrega_vizinhos;
-- com ele desligado este gatilho sai na primeira linha.
-- =============================================================================

create or replace function public._vizinhos_mesmo_estafeta()
returns trigger
language plpgsql security definer
set search_path to 'public'
as $$
declare
  p public.vizinhos_pares%rowtype;
  o public.orders%rowtype;
  v_min int;
begin
  if not public._vizinhos_ligado() then return new; end if;
  if new.preassigned_driver_id is not null or new.assigned_driver_id is not null then return new; end if;
  select * into p from public.vizinhos_pares
   where (pedido_a = new.id or pedido_b = new.id) and estado = 'proposto';
  if not found then return new; end if;
  select * into o from public.orders
   where id = case when p.pedido_a = new.id then p.pedido_b else p.pedido_a end;
  if not found or o.status <> 'driverAccepted' or o.assigned_driver_id is null then return new; end if;
  v_min := coalesce((public._vizinhos_config()->>'prontos_diferenca_min')::int, 5);
  if coalesce(o.dispatch_calling_since, o.driver_assigned_at) is null
     or coalesce(o.dispatch_calling_since, o.driver_assigned_at) < now() - make_interval(mins => v_min) then
    return new;
  end if;
  new.preassigned_driver_id := o.assigned_driver_id;
  new.preassigned_at := now();
  new.preassigned_by := 'entrega_vizinhos';
  update public.vizinhos_pares set estafeta_user_id = o.assigned_driver_id, estafeta_sugerido_em = now()
   where id = p.id;
  raise log '[vizinhos] pedido % oferecido primeiro a % (par %)', new.id, o.assigned_driver_id, p.id;
  return new;
exception when others then
  -- Nunca trava o despacho por causa dos vizinhos.
  raise log '[vizinhos] mesmo estafeta falhou em %: %', new.id, sqlerrm;
  return new;
end;
$$;

revoke all on function public._vizinhos_mesmo_estafeta() from public, anon, authenticated;

do $$
begin
  if not exists (select 1 from pg_trigger where tgrelid = 'public.orders'::regclass
                  and tgname = 'trg_zx_vizinhos_mesmo_estafeta' and not tgisinternal) then
    create trigger trg_zx_vizinhos_mesmo_estafeta before update of status on public.orders
      for each row when (new.status = 'callingDriver' and old.status is distinct from 'callingDriver')
      execute function public._vizinhos_mesmo_estafeta();
  end if;
end $$;
