-- REVERTER — nota-90-2026-12-05 · Adendo 2 · Convite por link
--
-- NÃO é uma migração e NÃO está aplicado. Só o dono o corre, e só se decidir
-- voltar atrás depois de aplicar PROPOSTA_20261205_nota90_a2_convite_link.sql.
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO: repõe as duas funções tal como estavam em
-- produção a 05/12/2026 (cópia fiel de pg_get_functiondef), INCLUINDO o erro
-- conhecido: o prémio volta a ser 100 + 100 tokens (0,50 € + 0,50 €), sem teto
-- por pessoa, sem teto geral e sem as travas do telemóvel e do aparelho.
--
-- Para só PARAR de pagar não é preciso isto: no painel, "Teto por pessoa" a 0
-- (ver DINHEIRO.md, secção 5, passo 1).
--
-- O que este ficheiro faz: repõe fn_referral_reward_on_first_delivery e
-- client_register_with_referral. O gatilho trg_referral_reward não muda (a
-- PROPOSTA não lhe tocou). Não apaga dados nem tokens. As colunas premio_*, as
-- chaves únicas, as tabelas referral_antifraude / referral_aparelhos, as
-- definições novas e as funções convite_* ficam (nada antigo as usa); a lista
-- para as tirar está no fim, comentada.
-- Provado na base local: correr_prova.sh, secção "REVERTER" (depois de o
-- correr, uma entrega volta a pagar 100 + 100; aplicar outra vez a PROPOSTA
-- volta aos 1000 + 1000).

begin;

CREATE OR REPLACE FUNCTION public.fn_referral_reward_on_first_delivery()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_invite public.referral_invites;
  v_min_total INTEGER;
  v_total_cents INTEGER;
  v_referrer_tokens INTEGER;
  v_invited_tokens INTEGER;
BEGIN
  IF NEW.status <> 'delivered' OR OLD.status = 'delivered' THEN RETURN NEW; END IF;
  IF NEW.user_id IS NULL THEN RETURN NEW; END IF;

  SELECT * INTO v_invite FROM public.referral_invites
  WHERE invited_user_id = NEW.user_id AND status = 'signed_up' AND expires_at > now() LIMIT 1;
  IF v_invite.id IS NULL THEN RETURN NEW; END IF;

  -- Ler mínimo das settings (default €20)
  SELECT COALESCE((public.get_setting('referral_min_first_order_cents'))::int, 2000) INTO v_min_total;

  v_total_cents := COALESCE(
    ROUND(COALESCE(NEW.customer_total, NEW.final_total, NEW.total, 0)::numeric * 100), 0);
  IF v_total_cents < v_min_total THEN RETURN NEW; END IF;

  -- Ler recompensa em tokens das settings (€5 = 1000 tokens, default)
  SELECT COALESCE((public.get_setting('referral_referrer_reward_cents'))::int / 5, 1000) INTO v_referrer_tokens;
  SELECT COALESCE((public.get_setting('referral_invited_reward_cents'))::int / 5, 1000) INTO v_invited_tokens;

  PERFORM public.add_tokens(v_invite.referrer_user_id, 'client', v_referrer_tokens, 'referral-ref-' || v_invite.id::text);
  PERFORM public.add_tokens(NEW.user_id, 'client', v_invited_tokens, 'referral-inv-' || v_invite.id::text);

  UPDATE public.referral_invites
  SET status = 'first_order_done', first_order_at = now(), reward_paid_at = now()
  WHERE id = v_invite.id;

  UPDATE public.referral_codes
  SET invites_completed = invites_completed + 1,
      total_earned_cents = total_earned_cents + v_referrer_tokens * 5
  WHERE user_id = v_invite.referrer_user_id;

  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'fn_referral_reward failed: %', SQLERRM;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.client_register_with_referral(p_referral_code text)
 RETURNS referral_invites
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_user UUID := auth.uid();
  v_referrer_id UUID;
  v_invite public.referral_invites;
  v_expires_days INT;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'unauthorized' USING ERRCODE='42501'; END IF;
  IF p_referral_code IS NULL OR length(trim(p_referral_code)) = 0 THEN RAISE EXCEPTION 'code_required'; END IF;
  SELECT user_id INTO v_referrer_id FROM public.referral_codes WHERE code = trim(p_referral_code);
  IF v_referrer_id IS NULL THEN RAISE EXCEPTION 'invalid_referral_code'; END IF;
  IF v_referrer_id = v_user THEN RAISE EXCEPTION 'cannot_self_refer'; END IF;
  IF EXISTS (SELECT 1 FROM public.referral_invites
             WHERE invited_user_id = v_user AND status <> 'expired') THEN
    RAISE EXCEPTION 'already_referred';
  END IF;
  SELECT COALESCE((public.get_setting('referral_invite_expires_days'))::int, 30) INTO v_expires_days;
  INSERT INTO public.referral_invites
    (referrer_user_id, invited_user_id, status, signed_up_at, expires_at)
  VALUES (v_referrer_id, v_user, 'signed_up', now(), now() + (v_expires_days || ' days')::interval)
  RETURNING * INTO v_invite;
  UPDATE public.referral_codes SET invites_sent = invites_sent + 1
  WHERE user_id = v_referrer_id;
  RETURN v_invite;
END;
$function$;

-- os mesmos acessos que as duas funções têm hoje em produção
revoke all on function public.fn_referral_reward_on_first_delivery() from public, anon, authenticated;
revoke all on function public.client_register_with_referral(text) from public, anon;
grant execute on function public.client_register_with_referral(text) to authenticated, service_role;

commit;

-- ── OPCIONAL: tirar o resto (só depois de desligar "Convite por link" no painel
-- e de a app publicada já não chamar estas funções; a app aguenta a falta
-- delas e volta ao ecrã do código). Descomentar o que se quiser tirar.
-- (correr_prova.sh descomenta tudo o que está abaixo da linha seguinte e prova
-- que, sem nada disto, o programa antigo continua a registar e a pagar.)
-- INICIO_OPCIONAL
-- drop function if exists public.admin_convite_reavaliar(uuid);
-- drop function if exists public.admin_convite_aprovar(uuid, text);
-- drop function if exists public.admin_convite_retirar_premio(uuid, text);
-- drop function if exists public._convite_premio_contas(uuid);
-- drop function if exists public._convite_premio_linhas(uuid);
-- drop function if exists public._convite_mesmo_sitio(numeric, numeric, text, numeric, numeric, text, integer);
-- drop function if exists public.admin_convites_funil(integer);
-- drop function if exists public.convite_meu_estado(text);
-- drop function if exists public.convite_aplicar(text, text, text);
-- drop function if exists public.convite_abrir_link(text, text);
-- drop function if exists public.convite_regras();
-- drop function if exists public._convite_avaliar(uuid, text);
-- drop function if exists public._convite_marcar(uuid, text, text, text);
-- drop function if exists public._convite_registar_aparelho(uuid, text);
-- drop function if exists public._convite_valores();
-- drop function if exists public._convite_aparelho_hash(text);
-- drop function if exists public._convite_codigo_norm(text);
-- drop function if exists public._convite_hash(text);
-- drop function if exists public._convite_tel_norm(text);
-- drop function if exists public._convite_cfg_int(text);
-- drop table if exists public.referral_aparelhos;
-- drop table if exists public.referral_antifraude;
-- drop index if exists public.uq_referral_invites_invited_ativo;
-- drop index if exists public.uq_referral_invites_invited_pago;
-- drop index if exists public.idx_referral_invites_pagos;
-- alter table public.referral_invites
--   drop constraint if exists referral_invites_premio_estado_check,
--   drop column if exists premio_estado, drop column if exists premio_motivo,
--   drop column if exists premio_pedido_id, drop column if exists premio_tokens_referrer,
--   drop column if exists premio_tokens_invited, drop column if exists premio_avaliado_at,
--   drop column if exists premio_aprovado_at,
--   drop column if exists premio_retirado_at, drop column if exists premio_retirado_detalhe;
-- delete from public.platform_settings where key in ('feature_convite_link',
--   'referral_max_pagos_mes_por_pessoa', 'referral_teto_global_mes_cents',
--   'referral_teto_tokens_por_premio', 'referral_cliques_max_dia_por_codigo',
--   'referral_revisao_acima_de', 'referral_mesma_morada_metros');
