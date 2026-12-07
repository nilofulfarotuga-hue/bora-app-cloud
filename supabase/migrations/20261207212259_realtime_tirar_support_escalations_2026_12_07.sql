-- APLICADA EM PRODUCAO a 07/12/2026 (versao 20261207212259). Nenhum ecra/funcao ouve support_escalations ao vivo
-- (o painel usa a RPC admin_support_escalations_list). products e driver_locations ficam: sao ouvidas, ja com filtro.
alter publication supabase_realtime drop table public.support_escalations;
