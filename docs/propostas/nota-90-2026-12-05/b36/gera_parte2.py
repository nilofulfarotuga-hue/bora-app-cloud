# B36 · gera a PROPOSTA parte 2 e o REVERTER a partir do corpo de produção (01_compute_producao.sql),
# trocando só os pedaços marcados (cada um tem de aparecer exatamente 1 vez).
# Uso: python3 docs/propostas/nota-90-2026-12-05/b36/gera_parte2.py <raiz do repo>
import sys
raiz = sys.argv[1]
orig = open(raiz + '/docs/propostas/nota-90-2026-12-05/b36/01_compute_producao.sql').read()

def troca(s, velho, novo):
    assert s.count(velho) == 1, velho
    return s.replace(velho, novo)

f = orig
f = troca(f, "  v_destaque numeric := 0;  -- 06/12/2026 nota-90 B18: Destaque Bora que a loja paga (negativo)\n",
          "  v_destaque numeric := 0;  -- 06/12/2026 nota-90 B18: Destaque Bora que a loja paga (negativo)\n"
          "  v_moeda_ganhos numeric := 0; -- 06/12/2026 nota-90 B36: tokens ganhos ao balcão, a loja paga (negativo)\n"
          "  v_moeda_usados numeric := 0; -- 06/12/2026 nota-90 B36: tokens usados ao balcão, o Bora devolve à loja (positivo)\n")
f = troca(f, "  v_net := ROUND(v_net + v_destaque, 2);\n",
          "  v_net := ROUND(v_net + v_destaque, 2);\n"
          "  -- 06/12/2026 nota-90 B36 Moeda da Guarda (duas linhas próprias). 0 sem compras ao balcão.\n"
          "  SELECT t.ganhos, t.usados INTO v_moeda_ganhos, v_moeda_usados\n"
          "    FROM public._moeda_totais_semana(p_partner_id, v_bounds.week_start, v_bounds.week_end) t;\n"
          "  v_net := ROUND(v_net + v_moeda_ganhos + v_moeda_usados, 2);\n")
f = troca(f, "embalagem_total, cartao_fidelidade_total, cupoes_loja_total\n    ) VALUES (",
          "embalagem_total, cartao_fidelidade_total, cupoes_loja_total,\n      moeda_tokens_ganhos_total, moeda_tokens_usados_total\n    ) VALUES (")
f = troca(f, "v_embalagem, v_fidelidade, v_cupoes_loja\n    )\n",
          "v_embalagem, v_fidelidade, v_cupoes_loja,\n      v_moeda_ganhos, v_moeda_usados\n    )\n")
f = troca(f, "      destaque_bora_total     = EXCLUDED.destaque_bora_total,\n",
          "      destaque_bora_total     = EXCLUDED.destaque_bora_total,\n"
          "      moeda_tokens_ganhos_total = EXCLUDED.moeda_tokens_ganhos_total,\n"
          "      moeda_tokens_usados_total = EXCLUDED.moeda_tokens_usados_total,\n")
f = troca(f, "      PERFORM public._destaque_ligar_acerto(p_partner_id, v_bounds.week_start, v_bounds.week_end, v_id);\n",
          "      PERFORM public._destaque_ligar_acerto(p_partner_id, v_bounds.week_start, v_bounds.week_end, v_id);\n"
          "      -- 06/12/2026 nota-90 B36: as compras ao balcão desta semana ficam ligadas a este acerto.\n"
          "      PERFORM public._moeda_ligar_acerto(p_partner_id, v_bounds.week_start, v_bounds.week_end, v_id);\n")
f = troca(f, "    'destaque_bora_total', v_destaque,\n",
          "    'destaque_bora_total', v_destaque,\n"
          "    'moeda_tokens_ganhos_total', v_moeda_ganhos,\n"
          "    'moeda_tokens_usados_total', v_moeda_usados,\n")

cab = open(raiz + '/docs/propostas/nota-90-2026-12-05/b36/parte2_cabecalho.sql').read()
fim = open(raiz + '/docs/propostas/nota-90-2026-12-05/b36/parte2_fim.sql').read()
saida = raiz + '/supabase/migrations/PROPOSTA_20261206_nota90_b36_parte2_acerto.sql'
open(saida, 'w').write(cab + f + fim)
print('ok', saida)

# REVERTER: recusa + corpo de produção de 06/12 (igual) + tirar o que é *moeda*.
rc = open(raiz + '/docs/propostas/nota-90-2026-12-05/b36/reverter_cabecalho.sql').read()
rf = open(raiz + '/docs/propostas/nota-90-2026-12-05/b36/reverter_fim.sql').read()
rev = raiz + '/docs/propostas/nota-90-2026-12-05/b36/REVERTER_b36.sql'
open(rev, 'w').write(rc + '-- 2. O acerto semanal do parceiro como estava a 06/12/2026.\n' + orig + rf)
print('ok', rev)
