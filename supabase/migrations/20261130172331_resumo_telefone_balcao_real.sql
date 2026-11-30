-- Missão balcao-real-2026-11-28 (docs/missoes/balcao-real-2026-11-28-sql.md), aplicada pela Claude.ai por MCP a 30/11/2026.
-- B3 — encomenda_telefone_resumo (aviso "📞 LIGAR À LOJA": itens e TOTAL BALCÃO). Só texto.
-- Remendo por âncora: troca UMA linha na definição que está no ar; aborta sem mudar nada se a
-- linha não aparecer exatamente 1 vez.
do $remendo$
declare v_def text; v_anc text; v_rep text; v_n int;
begin
  v_def := pg_get_functiondef('public.encomenda_telefone_resumo(text)'::regprocedure);
  if position('balcaoReal' in v_def) > 0 then
    raise notice 'B3: encomenda_telefone_resumo já usa balcaoReal — nada a fazer';
    return;
  end if;
  v_anc := $a$      v_unit := ROUND((it->>'basePrice')::numeric + COALESCE(v_extra, 0), 2);$a$;
  v_rep := $b$      -- 28/11/2026 (balcao-real): balcaoReal = balcão lido no último talão (mais barato), carimbado
      -- pelo servidor só em lojas não-parceiras. Só texto do aviso: nada de dinheiro lê isto.
      v_unit := ROUND(COALESCE((it->>'balcaoReal')::numeric, (it->>'basePrice')::numeric) + COALESCE(v_extra, 0), 2);$b$;
  v_n := (length(v_def) - length(replace(v_def, v_anc, ''))) / length(v_anc);
  if v_n <> 1 then
    raise exception 'B3_ANCORA de encomenda_telefone_resumo aparece % vezes (esperado 1)', v_n;
  end if;
  execute replace(v_def, v_anc, v_rep);
end
$remendo$;
