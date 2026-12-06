-- B14 (versão sem apagar nada, 06/12/2026) · PROVA EM ROLLBACK
-- Para correr em produção DEPOIS de aplicar as 4 partes. Não deixa nada escrito:
-- acaba SEMPRE em exceção, que desfaz tudo (é isso que se quer). Esperado no fim da
-- mensagem de erro: "RESULT TUDO CERTO".
-- Precisa de três contas reais: trocar os três uuid (comprador, quem resgata e
-- um admin do painel). Cobre compra, resgate, carteira (pela wallet_credit_gift_card)
-- e as REVERSÕES (devolução pedida no painel, devolução feita direto na Stripe,
-- contestação depois do resgate).
do $prova$
declare
  v_comprador uuid := '00000000-0000-0000-0000-000000000000';  -- <- trocar
  v_recebe    uuid := '00000000-0000-0000-0000-000000000000';  -- <- trocar
  v_admin     uuid := '00000000-0000-0000-0000-000000000000';  -- <- trocar (conta admin)
  v_antes     integer;
  v_depois    integer;
  v_c         jsonb;
  v_r1        jsonb;
  v_r2        jsonb;
  v_exp       jsonb;
  v_errado    jsonb;
  v_bloq      jsonb;
  v_linhas    integer;
  v_d         jsonb;   -- devolução pedida no painel
  v_d_pedir   jsonb;
  v_d_resg    jsonb;
  v_d_fechar  jsonb;
  v_d_depois  jsonb;
  v_s         jsonb;   -- devolvido direto na Stripe
  v_s_ronda   jsonb;
  v_s_resg    jsonb;
  v_s_destrav jsonb;
  v_s_estado  text;
  v_k_ronda   jsonb;   -- contestação depois de resgatado
  v_fim       integer;
  v_linhas_fim integer;
begin
  update public.platform_settings set value = 'true'::jsonb where key = 'feature_cartao_presente';
  select coalesce((select free_balance_cents from public.client_wallets where user_id = v_recebe), 0) into v_antes;

  -- 1) cartão de 5 € criado e marcado pago (como a Edge faz depois de ler a Stripe)
  v_c := public.cartao_presente_criar(v_comprador, 500, 'card', 'Prova', 'prova em rollback');
  perform public.cartao_presente_ligar_pagamento((v_c->>'id')::uuid, 'pi_prova_rollback_b14', 'empresa');
  perform public.cartao_presente_marcar_pago((v_c->>'id')::uuid, 'pi_prova_rollback_b14', 500);

  -- 2) quem recebe resgata: +500 uma vez; a segunda vez é recusada
  perform set_config('request.jwt.claim.sub', v_recebe::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_recebe, 'role', 'authenticated')::text, true);
  v_r1 := public.cartao_presente_resgatar(v_c->>'codigo');
  v_r2 := public.cartao_presente_resgatar(v_c->>'codigo');
  select coalesce((select free_balance_cents from public.client_wallets where user_id = v_recebe), 0) into v_depois;
  select count(*) into v_linhas from public.wallet_transactions
   where idempotency_key = 'gift_card:' || (v_c->>'id');

  -- 3) cartão expirado é recusado
  v_exp := public.cartao_presente_criar(v_comprador, 500, 'card', null, null);
  perform public.cartao_presente_ligar_pagamento((v_exp->>'id')::uuid, 'pi_prova_rollback_b14_exp', 'empresa');
  perform public.cartao_presente_marcar_pago((v_exp->>'id')::uuid, 'pi_prova_rollback_b14_exp', 500);
  update public.cartoes_presente set expira_em = now() - interval '1 day' where id = (v_exp->>'id')::uuid;
  v_exp := public.cartao_presente_resgatar(v_exp->>'codigo');

  -- 4) código errado até bloquear
  for i in 1..public._b14_cfg_int('cartao_presente_tentativas_hora', 5) loop
    v_errado := public.cartao_presente_resgatar('AAAAAAAAAAAAAAAAAAAA');
  end loop;
  v_bloq := public.cartao_presente_resgatar('AAAAAAAAAAAAAAAAAAAA');
  delete from public.cartao_presente_tentativas where user_id = v_recebe;  -- (só dentro da prova: deixa voltar a tentar)

  -- 5) REVERSÃO pelo painel: pedir devolução → ninguém resgata → fechar com re_… → reembolsado
  v_d := public.cartao_presente_criar(v_comprador, 500, 'card', null, null);
  perform public.cartao_presente_ligar_pagamento((v_d->>'id')::uuid, 'pi_prova_rollback_b14_dev', 'empresa');
  perform public.cartao_presente_marcar_pago((v_d->>'id')::uuid, 'pi_prova_rollback_b14_dev', 500);
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  v_d_pedir := public.admin_cartao_presente_pedir_reembolso((v_d->>'id')::uuid, 'prova em rollback');
  perform set_config('request.jwt.claim.sub', v_recebe::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_recebe, 'role', 'authenticated')::text, true);
  v_d_resg := public.cartao_presente_resgatar(v_d->>'codigo');
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  v_d_fechar := public.admin_cartao_presente_fechar_reembolso((v_d->>'id')::uuid, 're_provarollbackb14');
  perform set_config('request.jwt.claim.sub', v_recebe::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_recebe, 'role', 'authenticated')::text, true);
  v_d_depois := public.cartao_presente_resgatar(v_d->>'codigo');

  -- 6) DEVOLVIDO DIRETO NA STRIPE (sem painel): a ronda trava o cartão; resgatar e destravar são recusados
  v_s := public.cartao_presente_criar(v_comprador, 500, 'card', null, null);
  perform public.cartao_presente_ligar_pagamento((v_s->>'id')::uuid, 'pi_prova_rollback_b14_stripe', 'empresa');
  perform public.cartao_presente_marcar_pago((v_s->>'id')::uuid, 'pi_prova_rollback_b14_stripe', 500);
  v_s_ronda := public.cartao_presente_stripe_devolvido((v_s->>'id')::uuid, 'pi_prova_rollback_b14_stripe', 500, 'reembolso');
  v_s_resg := public.cartao_presente_resgatar(v_s->>'codigo');
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  v_s_destrav := public.admin_cartao_presente_cancelar_reembolso((v_s->>'id')::uuid);
  select estado into v_s_estado from public.cartoes_presente where id = (v_s->>'id')::uuid;

  -- 7) CONTESTAÇÃO depois de resgatado (o cartão do passo 1): só aviso; a carteira não mexe
  v_k_ronda := public.cartao_presente_stripe_devolvido((v_c->>'id')::uuid, 'pi_prova_rollback_b14', 500, 'contestacao');
  select coalesce((select free_balance_cents from public.client_wallets where user_id = v_recebe), 0) into v_fim;
  select count(*) into v_linhas_fim from public.wallet_transactions
   where idempotency_key = 'gift_card:' || (v_c->>'id');

  raise exception 'RESULT % | resgate1=% | resgate2=% | saldo antes=% depois=% (esperado +500) | linhas na carteira=% (esperado 1) | expirado=% | errado=% | depois de N erros=% | painel: pedir=% resgate=% fechar=% depois=% | stripe: ronda=% resgate=% destravar=% estado=% | contestacao=% saldo fim=% linhas fim=%',
    case when (v_r1->>'ok')::boolean and v_depois - v_antes = 500 and v_linhas = 1
              and v_r2->>'erro' = 'ja_resgatado' and v_exp->>'erro' = 'expirado'
              and v_errado->>'erro' = 'codigo_invalido' and v_bloq->>'erro' = 'bloqueado'
              and (v_d_pedir->>'ok')::boolean and v_d_resg->>'erro' = 'em_revisao'
              and (v_d_fechar->>'ok')::boolean and v_d_depois->>'erro' = 'reembolsado'
              and v_s_ronda->>'acao' = 'travado' and v_s_resg->>'erro' = 'em_revisao'
              and v_s_destrav->>'erro' = 'devolvido_na_stripe' and v_s_estado = 'pago'
              and v_k_ronda->>'acao' = 'ja_resgatado' and v_fim = v_depois and v_linhas_fim = 1
         then 'TUDO CERTO' else 'FALHOU' end,
    v_r1, v_r2, v_antes, v_depois, v_linhas, v_exp, v_errado, v_bloq,
    v_d_pedir, v_d_resg, v_d_fechar, v_d_depois, v_s_ronda, v_s_resg, v_s_destrav, v_s_estado,
    v_k_ronda, v_fim, v_linhas_fim;
end
$prova$;
