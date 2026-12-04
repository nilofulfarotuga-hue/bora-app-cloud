-- 04/12/2026 — Pedido do Danilo (via Claude.ai), ponto 4: Loja Online, nicho Bricolage.
-- Preço Bora = custo do fornecedor x multiplicador:
--   custo até 5 €          -> 1,5x
--   custo de 5 € a 15 €    -> 1,7x
--   custo acima de 15 €    -> 2x
-- Nunca abaixo de custo + 1,50 €. Arredonda ao cêntimo.
-- Só o nicho bricolage. Os outros nichos ficam como estão (2x). Não mexe em comissões.

-- Cópia de segurança dos preços atuais da bricolage antes de mudar
CREATE TABLE IF NOT EXISTS public.bkp_loja_online_produtos_bricolage_20261204 AS
SELECT p.id, p.custo_fornecedor_cents, p.preco_bora_cents, now() AS copiado_em
  FROM public.loja_online_produtos p
  JOIN public.loja_online_nichos n ON n.id = p.nicho_id
 WHERE n.slug = 'bricolage';
ALTER TABLE public.bkp_loja_online_produtos_bricolage_20261204 ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public._loja_online_preco_bricolage(p_custo_cents integer)
RETURNS integer
LANGUAGE sql
IMMUTABLE
SET search_path TO 'public'
AS $function$
  SELECT CASE WHEN p_custo_cents IS NULL OR p_custo_cents <= 0 THEN NULL ELSE
    greatest(
      round(p_custo_cents * CASE WHEN p_custo_cents <= 500 THEN 1.5
                                 WHEN p_custo_cents <= 1500 THEN 1.7
                                 ELSE 2.0 END)::int,
      p_custo_cents + 150)
  END
$function$;

REVOKE ALL ON FUNCTION public._loja_online_preco_bricolage(integer) FROM PUBLIC, anon;

-- Produto de bricolage novo, ou com custo/nicho mudado: preço segue a regra
CREATE OR REPLACE FUNCTION public._trg_loja_online_preco_bricolage()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_preco integer;
BEGIN
  IF EXISTS (SELECT 1 FROM public.loja_online_nichos n WHERE n.id = NEW.nicho_id AND n.slug = 'bricolage') THEN
    v_preco := public._loja_online_preco_bricolage(NEW.custo_fornecedor_cents);
    IF v_preco IS NOT NULL THEN
      NEW.preco_bora_cents := v_preco;
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public._trg_loja_online_preco_bricolage() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_loja_online_preco_bricolage ON public.loja_online_produtos;
CREATE TRIGGER trg_loja_online_preco_bricolage
  BEFORE INSERT OR UPDATE OF custo_fornecedor_cents, nicho_id ON public.loja_online_produtos
  FOR EACH ROW EXECUTE FUNCTION public._trg_loja_online_preco_bricolage();

-- Aplica aos produtos de bricolage que já existem
UPDATE public.loja_online_produtos p
   SET preco_bora_cents = public._loja_online_preco_bricolage(p.custo_fornecedor_cents),
       atualizado_em = now()
  FROM public.loja_online_nichos n
 WHERE n.id = p.nicho_id AND n.slug = 'bricolage'
   AND p.custo_fornecedor_cents > 0
   AND p.preco_bora_cents IS DISTINCT FROM public._loja_online_preco_bricolage(p.custo_fornecedor_cents);
