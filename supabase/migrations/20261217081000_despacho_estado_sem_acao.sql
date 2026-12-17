-- Missão equipa-reforco-2026-12-17, bloco 1d — estado "sem-acao" no despacho.
-- Eventos do vigia que afinal eram falso alarme ou já estavam tratados (despachos 2769 e 2772) ficavam
-- marcados como "falhou" e contavam como falha do Emerson. Passam a ter estado próprio.
--
-- POR APLICAR pela Claude.ai (o conector do Claude Code pára a pedir confirmação em DROP CONSTRAINT).
-- Fora das horas dos pedidos (11:30-14:30 e 18:30-22:30 Lisboa). Não mexe em dinheiro nem em pedidos.
-- Até entrar, o emerson.py grava "feita" com o resultado a começar por "[sem-acao]" (fallback) e regista o facto.

ALTER TABLE public.despacho DROP CONSTRAINT IF EXISTS despacho_estado_check;
ALTER TABLE public.despacho ADD CONSTRAINT despacho_estado_check
  CHECK (estado = ANY (ARRAY['aberta'::text, 'executando'::text, 'feita'::text, 'falhou'::text,
                             'a-espera-do-danilo'::text, 'a-espera-do-pc'::text, 'cancelada'::text,
                             'a-auditar'::text, 'sem-acao'::text]));

COMMENT ON COLUMN public.despacho.estado IS
  'aberta, executando, feita, falhou, a-espera-do-danilo, a-espera-do-pc, cancelada, a-auditar, sem-acao (evento que era falso alarme ou já estava tratado; não é falha). equipa-reforco-2026-12-17.';

-- Prova depois de aplicar:
-- select pg_get_constraintdef(oid) from pg_constraint where conname = 'despacho_estado_check';
