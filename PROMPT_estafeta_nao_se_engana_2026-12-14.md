# Missão estafeta-nao-se-engana — o estafeta vê o tamanho e a ordem certa de tudo o que compra (14/12/2026)

run_id: `estafeta-nao-se-engana-2026-12-14`   fluxo e2e_log: `estafeta-nao-se-engana-2026-12-14`   data: 14/12/2026
MOTOR: Opus 5.5. PORTA: Claude Code na nuvem (claude.ai/code), repo `nilofulfarotuga-hue/bora-app-cloud`. O Controlo Remoto do PC está fora do ar hoje, por isso esta missão corre na nuvem; as provas visuais são testes golden. Trabalha num ramo novo `ai/2026-12-14-estafeta-nao-se-engana` criado a partir de `autonomous-night-2026-04-29`. No fim, junta esse ramo a `autonomous-night-2026-04-29` e envia para o servidor com `git push origin autonomous-night-2026-04-29`.

Antes de planear, invoca o CEO-AI (`.claude/skills/ceo-ai/`). Segue também as skills `danilo-como-trabalhar`, `protocolo-missao-bora` e `pedido-de-gerente`, e lê `CLAUDE.md`, `PADRAO_BORA.md` e `business_rules.md`. Não perguntes nada ao Danilo: decide pela opção mais segura, escreve a decisão no e2e_log e segue. Regista um passo no e2e_log por bloco, com o estado e a prova.

## Autorização do Danilo (cita-a no relatório)
14/12/2026 18:24: "esses produtos tem que ter mais informação para estar feita e não se enganar. Eu me enganei. Essas coisas que tem gramas, quilo, tem que estar lá tipo 1 quilo bem grande. 200 gramas… tem que dar 200 gramas bem grande. Todas as informações possível passar por estafeta… uma cor vermelha, quando tem várias variedades… Pequeno, aí tem que estar lá com P bem grande, vermelho… Vê aí a melhor sugestão, como que as grandes empresas fazem para o estafeta não se enganar. Faça direito, faça com calma, mas faça tudo."
18:25: "E é tudo, é mercado, McDonald's, Burger King, KFC… no KFC a sequência vem errada que está na máquina… vem ao contrário, vem bagunçado para o estafeta. O estafeta fica perdido na hora de fazer a compra… Um exemplo de cada loja."
Regra dele de 04/12: o que ele pede para a app vale como aprovado e publicado nas 3 plataformas (Play Store, Apple e web), sem voltar a pedir.

## 0. Porque é que isto existe (o caso real)
No pedido `be861155-834d-4f25-9f9f-94549fb4b076` (Intermarché, 14/12) a cliente pediu "Pantene - Champô Nutri-Plex Anticaspa, 225ml" (3,87 € ao balcão). O estafeta levou o frasco de 500 ml: no talão aparece `PANT.CH A.CASP.500` a 8,59 €. Só aí foram 4,72 € de prejuízo, e o pedido acabou com cerca de 5 € de prejuízo. O tamanho estava no fim do nome, em letra pequena, e nada o fazia saltar à vista. No KFC, as opções do menu aparecem ao estafeta numa ordem diferente da do quiosque. Hoje `optionsForDriver` em `lib/widgets/driver_item_options.dart` mete primeiro os grupos pagos e só depois os grátis, por isso a lista sai baralhada.

Como fazem as grandes (Instacart, Shipt, Uber Eats): o estafeta lê o código de barras de cada produto e a app avisa se o tamanho ou a variedade não batem com o pedido; quando não há código, mostram a marca, a quantidade e o tamanho em destaque e pedem para confirmar. Nós ainda não temos códigos de barras no catálogo, por isso esta missão faz a parte visual e a confirmação, o alarme no talão e deixa o código de barras a aprender sozinho (bloco B5).

## 1. O que a Claude.ai já fez no servidor (14/12 ~18:40, migração `estafeta_tamanho_produto_2026_12_14`)
- `public.tamanho_do_produto(nome)` tira o tamanho do nome. Exemplos: "225 ml", "pack 3 · 15 ml", "6 x 33 cl", "1 kg", "1,5 L", "40 doses", "12 un", "PEQUENO", "MÉDIO", "GRANDE".
- `public.nome_base_produto(nome)` devolve o nome sem o tamanho. Tem índice `idx_products_loja_nome_base`, que serve para achar irmãos de tamanho diferente na mesma loja.
- RPC `public.estafeta_info_itens(p_order_id uuid)` devolve uma lista jsonb pela ordem dos itens, com: `product_id`, `nome`, `tamanho`, `foto` e `outros_tamanhos` (array com os tamanhos dos irmãos disponíveis na mesma loja). Só a podem chamar o estafeta do pedido (`driver_id`, `assigned_driver_id` ou `helper_driver_id`) ou um admin.
- KFC: em 7 produtos (14 grupos), a "Escolha a Bebida" passou para antes de "Escolhe o Complemento", porque no quiosque a bebida vem antes das asas (visto no pedido da Solaidy a 03/12). Há cópia em `bkp_option_groups_kfc_ordem_20261214`.
- Copia esta migração para `supabase/migrations/` (vai buscar o SQL com `pg_get_functiondef` e ao histórico de migrações) para o repo ficar igual ao servidor. Não a voltes a aplicar.

## 2. Blocos

**B1. Lista de compras do estafeta, para mercados e lojas** (`lib/screens/driver_map_screen.dart` na folha "Lista de compras", `lib/widgets/driver_linha_compra.dart`). Ao abrir a folha, chama uma vez `estafeta_info_itens`. Se a chamada falhar, usa uma cópia em Dart da mesma regra, `tamanhoDoNome()` em `lib/services/tamanho_produto.dart`, com teste unitário que usa os exemplos da secção 1 e dá o mesmo resultado que o SQL. Em cada linha:
- **Tamanho:** uma etiqueta grande com o tamanho (letra de 22–26, negrito, fundo amarelo-claro, borda escura), logo debaixo do nome. Quando for P, M ou G (PEQUENO, MÉDIO ou GRANDE), mostra a letra num círculo vermelho grande e a palavra ao lado.
- **Outros tamanhos:** quando `outros_tamanhos` não vier vazio, mostra uma faixa vermelha: "ATENÇÃO: nesta loja há outros tamanhos (500 ml, 1 L). Leva o de 225 ml."
- **Foto:** passa de 44 para cerca de 72 px e continua a ampliar quando se toca.
- **Quantidade:** fica grande à esquerda ("2×").
- **Confirmar o tamanho:** num produto com tamanho, ao marcá-lo como comprado aparece uma confirmação de um toque, "Pegaste o de 225 ml?", com os botões [Sim, é o de 225 ml] e [Não, voltar]. Não se aplica aos produtos ao peso (variable_weight), que continuam com o lápis.

Tudo isto só mexe no ecrã: não mexas em preços, no balcão real, no peso variável nem no fecho do talão.

**B2. Restaurantes e cadeias (KFC, McDonald's, Burger King, Goola, Jyosmi e outros) — a ordem do quiosque.**
- **Ordem dos grupos:** a lista de opções do estafeta passa a seguir a ordem dos grupos do catálogo (`product_option_groups.sort_order` dos produtos do pedido, lidos uma vez). Os grupos que não estiverem no catálogo vão para o fim. Mostra cada grupo como um passo numerado, a seguir o que se carrega no quiosque: "1. Sanduíche: …", "2. Acompanhamento: …", "3. Bebida: …".
- **Destaques:** o grupo do tamanho (nome com "Tamanho") vai sempre em primeiro, com a etiqueta grande P/M/G. As remoções ("Sem …") aparecem a vermelho. As respostas "Não, obrigado" ou "Não" aparecem em cinzento pequeno, para o estafeta saber que tem de carregar em "não" nesse ecrã.
- **Testes:** atualiza `optionsForDriver` e os seus testes (`test/driver_item_options_test.dart`). Cada grupo continua a aparecer uma só vez e, quando um grupo está nas duas listas, fica a versão com preço.
- **Auditoria:** verifica a ordem dos grupos de McDonald's ("Selecione o Tamanho" → acompanhamento → bebida → molhos/complementos), Burger King e KFC (sanduíche → ingredientes → acompanhamento → bebida → complemento → molho → "Ainda tem espaço?" → sobremesa → talheres). Onde estiver fora desta ordem, corrige só `sort_order` por migração, com cópia antes (`bkp_option_groups_<loja>_ordem_20261214`). Preços e opções não se tocam.

**B3. O robô do talão avisa logo quando o tamanho não bate** (`supabase/functions/ocr-receipt/index.ts`). Antes de publicar, compara com a versão no ar (`get_edge_function`), porque o repo pode estar atrás. Depois de ler o talão:
- **Comparação:** para cada item do pedido com `tamanho_do_produto` vindo do servidor, procura a linha do talão que lhe corresponde e compara os números do tamanho. Por exemplo, `PANT.CH A.CASP.500` contra 225 ml dá diferente. Usa o mesmo modelo que já lê o talão, passando-lhe os itens e os tamanhos do pedido.
- **Alarme:** devolve `alertas_tamanho: [{item, pedido, talao}]` e grava-o em `order_receipts_v2.receipt_parsed`. Na app do estafeta, logo a seguir à foto do talão e antes de finalizar, aparece um aviso vermelho: "O talão mostra 500 ml e o pedido era 225 ml. Volta à caixa e troca antes de sair." Tem dois botões: [Vou trocar] e [Fica assim].
- **Registo:** guarda a escolha. Se ficar assim, manda uma linha para o Telegram/admin.
- **Prova:** com o talão real do pedido `be861155` (lido de `order_receipts_v2`), o alarme tem de sair para o champô e não pode sair para o carapau, que é ao peso.

Não mexas em `finalizar_talao_nao_parceiro`, no acerto nem nos valores.

**B4. Painel admin (PT-BR).**
- **Produto:** na edição do produto aparece "Tamanho detectado" (só leitura, vindo de `tamanho_do_produto`) e a lista dos "outros tamanhos na loja".
- **Detalhe do pedido:** a etiqueta do tamanho aparece em cada item.
- **Página nova "Trocas de tamanho":** lista os `alertas_tamanho` dos talões com pedido, loja, estafeta, "pedido x talão", a escolha do estafeta e a diferença em euros.
- **Ordem do quiosque:** nos grupos de opções de um produto, setas ↑/↓ para mudar a ordem (`sort_order`). Antes de criar, vê se já existe; se existir, só confirma que funciona.

**B5. Código de barras que aprende sozinho (base para o futuro, desligado).**
- **Dados:** coluna nova `products.ean text`, adicionada por migração só com ADD COLUMN, e tabela `product_ean_vistos (product_id, ean, order_id, driver_id, created_at)`.
- **Leitura:** na confirmação do B1 entra um botão opcional "Ler código de barras". Usa um pacote Flutter mantido e que funcione em Android, iPhone e web, ou, se a web não suportar, esconde o botão na web. A leitura fica em `product_ean_vistos`.
- **Aprender:** quando o mesmo EAN é visto 2 vezes num produto em talões sem alerta, grava-se em `products.ean`.
- **Avisar:** se o EAN lido for de outro produto, aparece o aviso vermelho "Este não é o produto do pedido".
- **Interruptor:** tudo fica atrás de `estafeta_codigo_barras_ativo` em `platform_settings`, que começa a falso, e o painel admin mostra esse interruptor.

**B6. Um exemplo de cada loja.** Faz testes golden do ecrã de compras do estafeta com pedidos de exemplo de: Continente, Intermarché (o Pantene de 225 ml e o Carapau Médio, que tem o PEQUENO como irmão), Auchan, Pingo Doce, McDonald's (menu com tamanho), Burger King, KFC (Box Meal Coronel, pela ordem do quiosque), Goola, Jyosmi, Ovos Fulfaro e uma farmácia. Guarda as imagens em `docs/missoes/estafeta-nao-se-engana/` e escreve numa tabela o que falta em cada loja: produtos sem tamanho no nome em secções onde o tamanho importa, grupos fora de ordem e outros casos. Não corrijas o catálogo a eito: reporta.

**B7. Testes, Juiz e publicação.** Corre `flutter analyze` e `flutter test`, passa o Juiz/Refinador e publica nas 3 plataformas (Play Store, Apple e web) pelo CI. O versionCode é o CI que sobe; não lhe mexas à mão. Prova as três com a versão publicada.

## 3. Limites
- As apps ficam em PT-PT e o painel admin em PT-BR.
- Não mexer em preços, comissões, ganhos, carteira, tokens, Stripe, dispatch nem RLS de orders/wallets/ledger.
- Usa sempre os caminhos oficiais, nunca UPDATE direto em tabelas de pedidos ou dinheiro.
- Outro erro que encontres pelo caminho: regista-o no e2e_log e no relatório e não o corrijas calado.
- Testes de pagamento sempre em dinheiro e com contas de teste; nunca chamar um estafeta real.

## 4. Pronto quando (provas no e2e_log)
1. Há golden do Pantene com a etiqueta "225 ml" grande, do Carapau Médio com o "M" vermelho e a faixa "há outros tamanhos (PEQUENO)", e do KFC Box Meal com os passos numerados pela ordem do quiosque.
2. `tamanhoDoNome()` em Dart dá o mesmo resultado que o SQL em todos os exemplos.
3. O `ocr-receipt` publicado devolve `alertas_tamanho` para o champô do pedido `be861155` e não devolve para o carapau.
4. O painel admin tem "Trocas de tamanho", o tamanho detectado no produto, as setas de ordem e o interruptor do código de barras.
5. O código está junto a `autonomous-night-2026-04-29`, foi enviado para o servidor e foi publicado nas 3 plataformas, com o número da versão de cada uma.
6. O relatório final em PT-PT simples vai para o e2e_log (`passo='fecho'`) e para o Córtex (`cortex_escrever`, página `missao-estafeta-nao-se-engana-2026-12-14`).

Termina com /ctx doctor e /ctx stats.
