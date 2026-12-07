-- PROPOSTA · nota-90 B36 · MOEDA DA GUARDA · parte 2 de 2 (as duas linhas no acerto semanal)
-- 06/12/2026 · Claude Code · missão nota-90-2026-12-05 · aplicar DEPOIS da parte 1.
--
-- ISTO MEXE EM PAGAMENTO/DINHEIRO (acerto semanal do parceiro). Autorização do Danilo:
-- 05/12/2026 10:02. NÃO APLICADA.
--
-- O que faz:
--   * partner_weekly_settlements: 2 colunas NOVAS (add column if not exists, padrão 0):
--       moeda_tokens_ganhos_total  (negativo: a loja paga ao Bora os tokens que o cliente ganhou)
--       moeda_tokens_usados_total  (positivo: o Bora devolve à loja o desconto pago com tokens)
--   * _moeda_totais_semana e _moeda_ligar_acerto (novas, só o servidor as chama).
--   * compute_partner_weekly_settlement: CREATE OR REPLACE com a MESMA assinatura. O corpo é o
--     de produção lido a 06/12/2026 (md5 do corpo c75aae3e25447d8577574cc9a964745f) com 4
--     acrescentos marcados "nota-90 B36": 2 variáveis, a soma das 2 linhas ao saldo, as 2
--     colunas no insert/update e a ligação das compras ao acerto. Nada sai, nada muda de sítio.
--   * GUARDA (primeira coisa da parte): se o corpo em produção já não for o de 06/12 (outra
--     sessão mexeu entretanto), a parte pára com erro ANTES de mexer em qualquer coisa. Aí refaz-se esta parte
--     a partir do corpo novo (o gerador está em docs/propostas/nota-90-2026-12-05/b36/).
--
-- Sem compras ao balcão (interruptor feature_moeda_guarda desligado), as 2 linhas valem 0 e o
-- acerto dá exatamente o mesmo de hoje (provado em rollback: correr_prova.sh).
-- Nada se apaga; sem REVOKE em coisa que já exista. Idempotente.
-- Desfazer: REVERTER_b36.sql (volta a pôr o corpo de 06/12, byte a byte).

-- GUARDA: só troca a função se o corpo for o de 06/12 (ou já for o desta parte, md5 b026ae6f65b24c2f6077df1032c97a58: 2.ª corrida).
do $guarda$
declare v_md5 text;
begin
  select md5(p.prosrc) into v_md5 from pg_proc p
   where p.oid = 'public.compute_partner_weekly_settlement(text,timestamptz,boolean)'::regprocedure;
  if v_md5 is distinct from 'c75aae3e25447d8577574cc9a964745f' and v_md5 is distinct from 'b026ae6f65b24c2f6077df1032c97a58' then
    raise exception 'B36 parte 2 PARADA: o acerto semanal do parceiro mudou desde 06/12 (md5 %). Refazer a parte 2 a partir do corpo de hoje; nada foi aplicado.', v_md5;
  end if;
end $guarda$;

alter table public.partner_weekly_settlements
  add column if not exists moeda_tokens_ganhos_total numeric not null default 0,
  add column if not exists moeda_tokens_usados_total numeric not null default 0;

-- As duas linhas de uma semana (compras registadas, pela hora da compra).
create or replace function public._moeda_totais_semana(p_partner_id text, p_week_start timestamptz, p_week_end timestamptz)
returns table(ganhos numeric, usados numeric)
language sql stable security definer set search_path to 'public' as $$
  select -round(coalesce(sum(m.custo_tokens_ganhos_eur), 0), 2),
          round(coalesce(sum(m.desconto_cents), 0) / 100.0, 2)
    from public.moeda_movimentos m
   where m.restaurant_id = p_partner_id
     and m.estado = 'registado'
     and m.criado_em >= p_week_start
     and m.criado_em <= p_week_end
$$;

create or replace function public._moeda_ligar_acerto(p_partner_id text, p_week_start timestamptz, p_week_end timestamptz, p_settlement_id uuid)
returns void language sql security definer set search_path to 'public' as $$
  update public.moeda_movimentos m set settlement_id = p_settlement_id
   where m.restaurant_id = p_partner_id
     and m.criado_em >= p_week_start
     and m.criado_em <= p_week_end
     and m.settlement_id is distinct from p_settlement_id
$$;

revoke all on function public._moeda_totais_semana(text, timestamptz, timestamptz) from public, anon, authenticated;
revoke all on function public._moeda_ligar_acerto(text, timestamptz, timestamptz, uuid) from public, anon, authenticated;


