-- Aplicada em produção a 2026-12-04; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- 04/12/2026, autorizado pelo Danilo ("Autorizo", 10:47). Regra: teste nunca toca no parceiro real.
-- O robô de testes da Google entra com a conta e2e_client_a e faz reservas no Jyosmi.
-- O push já estava bloqueado (_reservas_pro_notify_partner_push), mas o painel do parceiro
-- recebe o INSERT por Realtime e toca o som. Aqui o parceiro real deixa de VER reservas
-- feitas por contas de teste (lista, contador e som em tempo real). Parceiro de teste continua a ver.
-- Antes: USING (restaurant_id IN (SELECT restaurants.id FROM restaurants WHERE restaurants.user_ = auth.uid()))
ALTER POLICY reservations_partner_read_own ON public.reservations
  USING (
    restaurant_id IN (SELECT restaurants.id FROM public.restaurants WHERE restaurants.user_ = (SELECT auth.uid()))
    AND (
      NOT public.ia_conta_de_teste(client_user_id)
      OR (SELECT public.ia_conta_de_teste(auth.uid()))
    )
  );
