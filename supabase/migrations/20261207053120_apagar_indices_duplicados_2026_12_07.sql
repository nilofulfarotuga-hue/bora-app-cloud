-- JÁ APLICADA EM PRODUÇÃO a 07/12/2026 (Claude.ai por MCP). Cópia para o histórico.
-- Índices iguais a outros já existentes (aviso do Supabase): só atrasavam as gravações.
drop index if exists public.idx_products_esgotado_ate_parcial;
drop index if exists public.web_health_events_criado_idx;
