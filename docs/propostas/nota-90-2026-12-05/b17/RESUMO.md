# B17 · IA de menu — resumo

## O que faz

No ecrã de editar um prato (app do parceiro, só restaurantes), aparece o cartão **"Descrição com IA"**.
O parceiro toca em "Sugerir descrição com IA": o Claude Haiku escreve uma descrição curta e propõe as
etiquetas (vegetariano, picante, sem glúten — as mesmas do `feature_etiquetas_menu`). A sugestão fica
**por aprovar**: o cliente não a vê. O parceiro corrige o texto e as etiquetas e carrega em "Aprovar"
(só aí `products.description` e `products.diet_tags` mudam, com origem 'parceiro') ou "Deitar fora"
(o prato fica como estava). A foto do prato nunca é mexida.

## Onde está

- App do parceiro: `lib/widgets/descricao_ia_cartao.dart`, posto em `lib/screens/add_product_screen.dart`
  por cima do editor das etiquetas. Modelo `lib/models/sugestao_menu_ia.dart`; serviço
  `lib/services/menu_ia_service.dart`.
- Edge Function: `supabase/functions/descricao-menu-ia/index.ts` (só Claude Haiku pelo `claudePrimeiro`,
  robô `edge-descricao-menu`, porteiro `ia_claude_pode`, cada chamada em `ia_gastos`; sem motores grátis).
- Painel admin: **Parceiros > IA de menu** (`lib/screens/admin/admin_menu_ia_screen.dart`, entrada
  `parceiros_menu_ia` no `admin_menu_registry.dart`): ver as sugestões por estado, ligar/desligar,
  ração diária por loja, aprovar/descartar uma sugestão pendente, exportar CSV. O interruptor também está em Configurações da plataforma
  (`kInterruptoresApp`).

## Interruptor

`feature_menu_ia_descricoes` — DESLIGADO na app (`InterruptoresApp.menuIaDescricoes`, recurso `false`)
e na PROPOSTA. Ração: `menu_ia_racao_diaria` = 20 chamadas ao Claude por loja e por dia (hora de Lisboa),
gastas ANTES de chamar (`menu_ia_reservar`, tabela `menu_ia_pedidos`): uma resposta falhada também conta.

## PROPOSTA (não aplicada)

`supabase/migrations/PROPOSTA_20261206_nota90_b17_menu_ia.sql`: tabela `menu_ia_sugestoes` (RLS ligada,
só o dono da loja e o admin leem; ninguém escreve direto), funções `_menu_ia_dono`, `menu_ia_pode_pedir`,
`menu_ia_guardar_sugestao` (só service_role), `menu_ia_aprovar`, `menu_ia_rejeitar` (todas fechadas a
anon), interruptor e ração, robô no porteiro. Não mexe em dinheiro. Ordem para pôr no ar: aplicar a
PROPOSTA → publicar a Edge Function `descricao-menu-ia` → ligar o interruptor no painel.

## Prova

`bash docs/propostas/nota-90-2026-12-05/b17/correr_prova.sh` (Postgres 16 local, base lida de produção
por SELECT) → `saida_prova.txt`: TUDO A PASSAR. Inclui o "Pronto": a sugerida é invisível ao cliente e
ao anon (passo 4) e a descrição aprovada fica visível ao cliente, com a foto igual (passo 7). Também:
outro dono não vê nem aprova, ração trava, nada aberto a anon, PROPOSTA idempotente.

Flutter: `test/nota90_b17_menu_ia_test.dart` (modelo, serviço, cartão do parceiro, ecrã do admin) verde;
teste de paridade `test/adendo4_habituais_avaliacao_funil_mapa_test.dart` com a chave nova.

## O que falta

- Retoque da foto: em `POR-DECIDIR.md` (não há serviço de retoque seguro; a foto nunca se troca).
- Aplicar a PROPOSTA e publicar a Edge Function (orquestrador).
- A Edge Function não foi corrida contra o Claude de verdade (precisa da PROPOSTA aplicada).
