-- Missão organograma-agentes-2026-12-15, bloco 9 A (motor automático do Motor Bora).
-- Cada chamada em motor "auto" leva o degrau escolhido e o poupado face à regra de 04/12 (custo no motor antigo
-- menos o custo real; negativo = gastou mais por ser um pedido difícil). O Motor Bora grava sem estas colunas
-- enquanto não existirem (porteiro.sincronizar) e passa a gravá-las sozinho a seguir.
-- PROPOSTA: aplicar pela Claude.ai fora das janelas 11:30-14:30 e 18:30-22:30.
alter table public.ia_gastos add column if not exists auto_degrau text;
alter table public.ia_gastos add column if not exists poupado_usd numeric;
comment on column public.ia_gastos.auto_degrau is 'motor automatico: micro | baixo | medio | alto | haiku | sonnet | opus | fable (motor fixo)';
comment on column public.ia_gastos.poupado_usd is 'custo no motor da regra de 04/12 menos o custo real (USD); negativo = gastou mais';
