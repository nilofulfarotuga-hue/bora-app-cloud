-- 31/12/2026 · Correção achada no ensaio: orders.extra_charge_settled_via só aceita nomes já existentes.
-- 'dinheiro_estafeta' → 'cash' e 'cartao_app' → 'cartao_diferenca'. Continua desligado (favor_compra_v2=false).
DO $$
DECLARE d text; r record;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('public._favor_compra_dinheiro_recebido(text,text)', '''dinheiro_estafeta''', '''cash'''),
    ('public.favor_diferenca_resultado(text,text,integer,boolean,text)', '''cartao_app''', '''cartao_diferenca''')) x(fn, de, para) LOOP
    d := pg_get_functiondef(r.fn::regprocedure);
    IF position(r.de IN d) = 0 THEN RAISE EXCEPTION 'texto % nao encontrado em %', r.de, r.fn; END IF;
    EXECUTE replace(d, r.de, r.para);
  END LOOP;
END $$;
