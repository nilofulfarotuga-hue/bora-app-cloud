# Loja semanal de terça — especificação e provas (13/12/2026)

Missão `loja-semanal-terca-2026-12-13` + adendo 1. Ramo `ai/2026-12-13-loja-semanal-terca`.

## Base de dados (supabase/migrations)
1. `20261213194244_loja_semanal_terca_1_base.sql` — APLICADA (Claude.ai). Tabelas e funções base.
2. `20261213210000_loja_semanal_terca_2_precos_pedido.sql` — por aplicar (Claude.ai). Preço
   (`pricing_calculate_loja` = backup + bloco final), `partner_store_share`, gatilhos do pedido.
3. `20261213220000_loja_semanal_terca_3_rota_avisos_painel.sql` — por aplicar. Rota, avisos, RPCs, crons.
4. `20261213230000_loja_semanal_terca_4_camisola_opcoes.sql` — por aplicar. Tamanho/Nome/Número.
5. `20261213233000_loja_semanal_terca_5_diario_levantar.sql` — por aplicar (md5 d9f43384…). Modo
   diário (ovos), levantar no estádio (sem taxa de entrega), número 0–99, opções do guarda-redes.
Backup das funções de dinheiro: `public.bkp_fn_loja_semanal_20261213`.

## Provas já feitas
- Testes Dart `test/entrega_semanal_test.dart` (13 verdes): 23,49 · 33,49 · 26,99 · 18,39; corte; erros.
- Servidor (parte 1 aplicada, só leitura, 13/12):
  - `_es_ganho_rota_cents`: 1=300, 2=400, 3=600, 4=800, 5=1000, 6=1200; mínimo para estafeta = 3
    (2 pedidos → Danilo).
  - Corte: `_es_datas` às 22:00 de domingo 13/12 → terça 15/12; às 00:30 de segunda 14/12 → 22/12.
- Camisola 3D local (Playwright): `camisola3d-local-frente.png`, `camisola3d-local-costas.png`
  (SILVA 10, M, 30,00 €); a página envia `{"tipo":"camisola3d_adicionar","tamanho":"M","nome":"SILVA","numero":10}`.

## Por provar (precisa das partes 2–4 aplicadas e de um navegador fora desta nuvem)
- Transação desfeita: `pricing_calculate_loja` e `create_order` em dinheiro de teste.
- Captura do checkout web com a conta do Danilo e da camisola 3D publicada.

## Adendo 2 (13/12/2026)
- Link da loja abre o mesmo ecrã da lista (`prepararNegocio`), com o diálogo "Carrinho activo".
- Modo escuro: preço do cartão de mercado, seletor de agendar, seletor semanal; pente fino nas lojas
  (ajudante) com golden claro/escuro em `test/golden/lojas_modo_escuro_test.dart`.
- Testes: `test/entrega_semanal_test.dart` (ovos 33,29 €; levantar GFC 20,99 €),
  `test/camisola_gfc_ficha_test.dart` (SILVA 7 = 30 €; guarda-redes XL nº 1 = 25 €).
- Corrigido pelo caminho: o talão da cozinha e a lista do estafeta/admin não mostravam o nome/número.
