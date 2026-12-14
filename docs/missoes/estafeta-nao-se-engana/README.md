# Missão estafeta-nao-se-engana (14/12/2026) — provas e o que falta por loja

Pedido do Danilo (14/12/2026 18:24 e 18:25): o estafeta tem de ver o tamanho do produto em grande
("225 ml", "1 quilo", P/M/G a vermelho) e as escolhas dos menus pela ordem do quiosque, "um
exemplo de cada loja". Caso real: pedido `be861155` (Intermarché), pediu Pantene 225 ml, veio o
de 500 ml (4,72 € a mais).

## Fotos (ecrã médio 390×844, feitas por `test/golden/estafeta_nao_se_engana_test.dart`)

- `estafeta_compras_intermarche.png` — Pantene com "225 ml" na etiqueta amarela; Carapau com "M"
  no círculo vermelho + "MÉDIO" e a faixa vermelha "ATENÇÃO: nesta loja há outros tamanhos
  (PEQUENO). Leva o MÉDIO."
- `estafeta_compras_kfc.png` — Box Meal Coronel com os passos 1 a 9 pela ordem do quiosque,
  mesmo quando o checkout gravou noutra ordem.
- `estafeta_compras_mcdonalds.png` — McMenu com "MÉDIO" em grande, tamanho primeiro, "Sem
  ketchup" a vermelho e "Não, obrigado" pequeno e cinzento.
- `estafeta_compras_burgerking.png`, `_continente`, `_auchan`, `_pingodoce`, `_goola`, `_jyosmi`,
  `_ovos`, `_farmacia` — um exemplo de cada loja.
- `estafeta_confirmar_tamanho.png` — "Pegaste o de 225 ml?" antes de marcar comprado.
- `estafeta_aviso_talao.png` — depois da foto do talão: "O talão mostra 500 ml e o pedido era
  225 ml. Volta à caixa e troca antes de sair."

## O que falta por loja (só reportado; o catálogo não foi mexido)

Amostra de 150 produtos disponíveis por loja (lida a 14/12/2026 ~19:20, sem leituras pesadas).
"Sem tamanho" = o nome não diz o tamanho, logo a etiqueta grande não aparece nesse produto.

| Loja | Sem tamanho na amostra | Porquê / exemplo | Sugestão |
|---|---|---|---|
| Pingo Doce | 1 de 150 | quase todos com peso no nome | nada |
| Intermarché | 15 de 150 | frescos sem peso (Tomate Kumato, Dourada) — normal | nada |
| Auchan | 53 de 150 | frescos "… Kg" sem número (preço ao quilo); 1 nome estragado "pt_Dairy / Chilled / Eggs_Ready Meals" | corrigir esse nome |
| Continente | 102 de 150 | nomes sem a embalagem ("Bolachas Maria Cuétara", "Sardinha em Tomate Picante Ramirez") | voltar a ler o tamanho do site (campo emb.) |
| Farmácias (Sé, Rêgo, Teixeira) | 40–61 de 100–150 | "600 mg x 20 comp", "8,75 mg x 16 pst": a regra não conhece `mg`, `comp`, `pst` | acrescentar mg/comp/pst à regra (SQL e Dart juntos) — dose e caixa de 20 vs 60 importam |
| Ovos Fulfaro | 0 de 2 | mostra "GRANDE" mas não "30 ovos"/"60 ovos" (a regra não conhece "ovos") | acrescentar "ovos" como unidade |
| Jyosmi Sushi | 51 de 81 | pratos (normal) e bebidas sem cl ("Somersby") | pôr 33 cl nas bebidas |
| Goola Açaí | 2 de 2 | o tamanho do bowl vem nas opções, não no nome | nada (as opções já aparecem) |
| McDonald's / Burger King / KFC | — | o tamanho vem no grupo "Selecione o Tamanho"/menu; a ordem do quiosque está na migração `20261214230000` | 18 combos com mais de um prato ficaram de fora da reordenação (6 por loja) — ordenar à mão no painel (setas ↑/↓) |

Outros achados:

- No `be861155` o carapau também veio diferente (pedido MÉDIO, talão "CARAPAU PEQ. KG"), mas é
  ao peso e a missão manda não alarmar produtos ao peso; a faixa "outros tamanhos" na lista de
  compras já avisa.
- O Pantene de 500 ml não está no catálogo do Intermarché, por isso a faixa "outros tamanhos"
  não aparece no de 225 ml; o alarme do talão apanha-o.
- "Carapau Pequeno (ao peso)" tem nome base "carapau ao peso", diferente de "carapau": irmãos com
  "(ao peso)" no nome podem não aparecer na faixa.
