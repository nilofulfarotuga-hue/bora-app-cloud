# Missão viagem-varios-pedidos — 03/12/2026

MOTOR: Opus 5.5 (claude-opus-5-5)
PORTA: Claude Code no PC do Danilo (Controlo Remoto, ambiente "bora-app-cloud · Danilo"), pasta `C:\Users\danil\Desktop\projetosflutter\bora_app`, ramo novo `ai/2026-12-03-viagem-pedidos` a partir de `autonomous-night-2026-04-29`. Precisa do PC por causa do emulador.
e2e_log: fluxo `viagem-varios-pedidos-2026-12-03`, um passo por bloco (estado + prova).

Primeiro passo: grava este texto tal como está em `docs/prompts/PROMPT_viagem_varios_pedidos_2026-12-03.md` no ramo, e uma cópia em `C:\Users\danil\Desktop\Bora\prompts\`.

Regras de sempre: invoca primeiro o orquestrador CEO-AI em `.claude/skills/ceo-ai/` e segue `protocolo-missao-bora`. Lê `CLAUDE.md`, `business_rules.md` e o cabeçalho de `lib/services/fila_estafeta.dart` (regras do Danilo de 14/11). Esta missão é sobre a ORDEM das paragens e os ECRÃS do estafeta: não mudes quem recebe o pedido (dispatch_engine), nem preços, comissões, ganhos, tokens, Stripe ou RLS de orders/wallets/ledger. Se para alguma parte precisares de mexer numa zona protegida, para essa parte, escreve no e2e_log o que precisas e porquê, e segue com o resto. Se encontrares outro erro pelo caminho, regista-o no relatório final e no e2e_log, não o corrijas calado. Testes sempre com contas de teste e pagamento em dinheiro; nunca chamar um estafeta real. App em PT-PT; painel admin em PT-BR com termos técnicos explicados entre parênteses.

## Porque esta missão existe

Hoje (03/12) o Danilo fez 7 entregas como estafeta e o fluxo de vários pedidos ao mesmo tempo correu mal duas vezes:

1. **Dois pedidos da mesma loja parceira (Boom! Burger)**: `57d2cfdb` (Luís Martins, Rua da Cadeia, sem bebidas) e `9fafb5f7` (Bruna, Travessa do Rosmaninho, com bebidas). A app mostrou dois botões de recolher e dois de entregar ao mesmo tempo e ele não sabia qual era de quem. Teve de perguntar fora da app qual era o da Bruna. Pela mesma razão não quis finalizar o pedido na app, com medo de fechar o errado.
2. **Dois pedidos na mesma loja não-parceira (Fuku Sushi) + um no Continente, todos da mesma cliente (Isabel)**: `accc11c5` (T2 Sashimi), `2d9cfd27` (T4 Nigiri) e `e27e2581` (Continente). O talão do sashimi (OCR: "02 Sashimi TAKE AWAY 10,00 €") ficou gravado no pedido do nigiri. O pedido do sashimi passou a "a caminho" às 19:01:50 sem talão e sem `final_purchase_value`, com origem `admin_recolha_manual_sem_talao` e `actor_uid` nulo; essa origem não existe em nenhuma função da base nem no código da app (descobre quem a escreveu). Depois o servidor recusava entregar (trigger `trg_exige_talao_antes_de_entregar`) e a app mandava pedir o código de entrega, num pedido 100% a dinheiro. A Claude.ai fechou-o à mão por MCP.

O que existe hoje e é a causa: `FilaEstafeta.calcular` põe todos os pedidos da mesma loja como "ativos" juntos; o ecrã (`driver_map_screen.dart`) desenha ações por pedido sem uma paragem única e sem nome em cada botão (`PedidosAtivosSeletor`, `_StopList`, o ciclo de `_FinalizedBanner`, linha ~2249). Já existe `DriverCapacityService.maxBatchOrders = 3`, `fila_do_estafeta` no servidor (gémeo da fila da app) e a regra de 14/11 (pedido em curso nunca troca sozinho; Favor urgente logo a seguir; Favor normal no fim).

## O que os grandes fazem (pesquisa da Claude.ai, 03/12)

* **Glovo**: no resumo da entrega mostra qual a recolha a fazer primeiro; depois de marcar a primeira como recolhida passa à segunda loja; a app diz qual a entrega a fazer primeiro, e a primeira entrega fica sempre no caminho da segunda; se um pedido for cancelado chega um aviso a dizer qual, e o outro continua; no máximo 4 recolhas e 4 entregas.
* **DoorDash**: a app sugere a ordem das operações mas o estafeta é livre de escolher; um menu no topo mostra todos os pedidos do lote e deixa trocar entre eles; pedido novo a meio entra com o botão "Adicionar à rota".
* **Uber Eats**: até 3 pedidos no mesmo lote; na loja o estafeta confere o nome e o número do pedido; desliza "Tenho o pedido"; pedido aceite durante uma entrega vai para a fila e, ao acabar a atual, a app navega sozinha para a seguinte.

O Bora tem de fazer tudo isto e ainda o que eles não fazem: letra e cor por pedido em todos os ecrãs, um único botão com o nome do cliente, aviso se estiver longe da morada de quem vai marcar como entregue, e talão que confere se é mesmo daquele pedido.

## Bloco 0 — Reproduzir os dois casos de hoje (prova de partida)

* No emulador, com contas de teste, cria os dois cenários de cima (2 pedidos na mesma loja parceira de teste; 2 pedidos numa loja não-parceira de teste + 1 mercado). Tira print do ecrã do estafeta em cada passo.
* Confirma por código e por SELECT a causa de cada problema: os botões duplicados, como um talão pode ficar ligado ao pedido errado, quem escreveu `admin_recolha_manual_sem_talao`, e porque é que a app mostrou o ecrã do código num pedido a dinheiro.
* Grava tudo no e2e_log (passo B0).

## Bloco 1 — Viagem com paragens (servidor)

* Nova RPC `viagem_do_estafeta()` (estafeta autenticado) que devolve a lista ORDENADA de paragens: ordem, tipo (recolha, compra, entrega), pedidos da paragem, letra (A, B, C) e cor de cada pedido, nome do cliente, loja, morada, lat/lng, prazo prometido ao cliente, estado, resumo dos itens (ex.: "3 Duplo Smash + 3 bebidas") e o que cobrar em dinheiro. É gémea de `fila_do_estafeta`: mudar uma = mudar a outra, com testes nos dois lados. A app e o painel leem desta RPC; ninguém calcula a ordem no telemóvel.
* A letra e a cor de cada pedido ficam fixas durante toda a viagem (guardar no pedido ou numa tabela `viagem_paragens`). Cores bem diferentes entre si e legíveis.
* **Regra da ordem (a do Danilo):**
*   1. A recolha vem sempre antes da entrega do mesmo pedido. Pedidos da mesma loja = UMA paragem de recolha com vários pedidos.
*   2. Primeiro todas as recolhas, depois as entregas, salvo a guarda do ponto 5.
*   3. Se o pedido aceite primeiro já está atrasado (passou da hora prometida ao cliente mais a tolerância `viagem_atraso_tolerancia_min`, 5 por defeito), as entregas seguem a ordem de aceitação: primeiro o que tocou primeiro.
*   4. Se ninguém está atrasado, a ordem é a que dá menos tempo total pela ESTRADA (Directions/Distance Matrix da Google, tempos reais com trânsito, nunca linha reta). Guarda o tempo de cada paragem para a ETA.
*   5. Guarda (só para pedido novo aceite quando já leva comida): um pedido já recolhido nunca passa do prazo por causa de uma recolha nova; nesse caso entrega primeiro e depois vai à recolha (como o DoorDash). Fora disto, sempre recolhas primeiro.
*   6. Regras de 14/11 continuam: a paragem em curso nunca muda sozinha; Favor urgente logo a seguir à paragem atual; Favor normal no fim. Pedidos agendados respeitam a hora marcada.
*   7. No máximo 3 pedidos por viagem (`viagem_max_pedidos`, 3 por defeito).
* O estafeta pode escolher outra paragem: RPC `viagem_escolher_paragem(p_paragem)` grava a escolha (quem decidiu: sistema ou estafeta) e recalcula o resto à volta dela.
* Recalcular ao aceitar, recolher, entregar, cancelar, escolher paragem e quando o estafeta se desvia da rota (no máximo de 2 em 2 min, para não gastar chamadas à Google).
* Definições novas em `platform_settings` (não financeiras), editáveis no painel: tolerância de atraso, máximo de pedidos, distância do aviso de "longe da morada" (150 m por defeito).

## Bloco 2 — Ecrã do estafeta: uma paragem de cada vez

* No topo, uma barra "Paragem 2 de 5" com as letras coloridas dos pedidos. Tocar na barra abre a lista de todas as paragens por ordem: tipo, letra, cliente, loja, morada e hora prevista.
* **Uma coisa de cada vez, o mais didático possível (pedido do Danilo, 20:44):** depois de recolher o A — Bruna, o ecrã NÃO mostra "Entregar à Bruna"; vai direto para a próxima recolha. As entregas só aparecem quando todas as recolhas estão feitas. Nunca aparecem ações de outras paragens no ecrã da paragem atual, para o estafeta não ficar baralhado.
* Tocar numa paragem da lista pergunta "Ir primeiro aqui?". Se ele disser que sim, essa passa a ser a atual, a rota recalcula e o botão de ação passa a ser só desse pedido.
* Cartão grande da paragem atual: RECOLHER, COMPRAR ou ENTREGAR; letra e cor; nome do cliente em grande; loja; morada com botão Navegar; resumo dos itens; código curto do pedido (#9FAF); pagamento ("Já pago na app" ou "Cobrar 18,58 € em dinheiro").
* **Um só botão de ação, com o nome**: "Recolhi o A — Bruna", "Entreguei o A — Bruna". Nunca dois botões de entregar ou de recolher ao mesmo tempo. Tudo o que hoje se desenha por cada pedido ativo (banners, chat, ligar) passa a ser só do pedido da paragem atual.
* Recolha na mesma loja com 2 ou 3 pedidos: uma lista para conferir cada pedido ("A — Bruna: 3 Duplo Smash, Fanta Laranja, Coca-Cola Zero, Ice Tea Pêssego") com um visto por pedido, e a dica "escreve A no saco". O botão "Recolhi os 2" só fica ativo com os vistos todos.
* Entrega: se o estafeta estiver a mais de 150 m da morada desse cliente, aviso antes de confirmar: "Estás longe da morada da Bruna. É mesmo este pedido?". Código de entrega só quando o pedido o exige (parte paga online), e é o código DESSE pedido. Se o código falhar 2 vezes, botão "Entregar sem código" com foto da entrega (`ProvaDeEntrega`), que fica registado no painel. Pedido 100% a dinheiro nunca pede código.
* Navegação: rota pela estrada com todas as paragens desenhada no mapa, e botão para abrir a paragem atual no Google Maps/Waze.
* Pedido novo aceite a meio da viagem: entra na lista sem trocar a paragem atual, com aviso curto "Novo pedido C adicionado (paragem 4)".
* Pedido cancelado a meio: aviso "O pedido B (Luís) foi cancelado. O resto continua." e a lista recalcula.
* Ao acabar uma entrega, a app abre sozinha a paragem seguinte (sem ecrã vazio).

## Bloco 3 — Compra e talão com vários pedidos (mercado e restaurante não-parceiro)

* Vários pedidos na mesma loja não-parceira: o ecrã de compra tem separadores A, B, C. Na caixa: "Agora pagar o A" → talão do A (foto + valor) → "Agora pagar o B" → talão do B. É o pedido do Danilo de 16/11 (compra de vários pedidos no Continente, com troca entre pedidos na caixa e talão de cada um). O progresso continua guardado no servidor (compra guardada de 14/11).
* O ecrã do talão mostra sempre em cima a letra, o nome e os itens do pedido a que o talão vai ficar ligado, e o botão diz "Este talão é do A — Isabel (T4 Nigiri Misto)".
* O robô do talão compara as linhas lidas com os itens de todos os pedidos da viagem. Se o talão bater melhor com outro pedido, avisa antes de gravar: "Este talão parece do B (sashimi). Trocar?".
* Loja que não dá talão (regra de 25/10): o estafeta escreve quanto pagou. Nunca pode ficar um pedido "a caminho" sem `final_purchase_value` em `purchase_flow_version = 2`: a trava passa a valer na passagem a recolhido/a caminho, não só na entrega, e o caminho de recolha sem talão tem de gravar o valor. Fecha o buraco que deixou o `accc11c5` preso.
* Quando o servidor recusa uma ação, a app mostra o erro real em português ("Falta o talão do pedido A") e nunca cai no ecrã do código por engano.
* Só depois de todos os talões a app passa às entregas.

## Bloco 4 — Cliente, parceiro e painel admin

* Cliente: quando o estafeta tem paragens antes da dele, mostra "O estafeta tem mais 1 entrega antes da sua" e a hora prevista vinda da viagem.
* Parceiro (painel da loja): quando o mesmo estafeta leva 2 ou 3 pedidos da loja, mostra "O estafeta leva 2 pedidos: A — Bruna, B — Luís", com as mesmas letras, para a loja entregar o saco certo.
* Painel admin (PT-BR), ecrã novo "Viagens dos estafetas (pedidos agrupados)": por estafeta, as paragens por ordem com letra, cor, atraso e quem escolheu a ordem; botões para reordenar, marcar entregue sem código (pelo `admin_marcar_entregue_sem_codigo`) e corrigir o talão de um pedido para outro; definições novas editáveis. Ligado no menu do painel.

## Bloco 5 — Provar com 7 cenários

No emulador Android e na web, com contas de teste, Maestro e prints no e2e_log:

1. 2 pedidos na mesma loja parceira: 1 paragem de recolha com conferência, 2 entregas pela ordem mais curta, cada botão com o nome; depois de recolher não aparece logo "entregar" enquanto houver recolhas por fazer; entregar o errado longe da morada dá aviso.
2. 2 pedidos na mesma loja não-parceira + 1 mercado: cada talão fica no pedido certo; um talão trocado é apanhado.
3. 3 lojas diferentes: 3 recolhas e depois 3 entregas pela estrada; com o primeiro atrasado, as entregas seguem a ordem de aceitação.
4. O estafeta escolhe uma paragem à mão: só essa fica ativa e a rota recalcula.
5. Cancelar um pedido a meio da viagem: aviso certo e o resto continua.
6. Pedido aceite a meio ("adicionar à rota"): a paragem atual não muda.
7. Pedido 100% a dinheiro nunca pede código; pedido pago com MB Way pede o código desse pedido.

"Pronto" é: os 7 cenários passam no Android e na web, o build do iPhone no CI passa, `flutter analyze` com 0 erros, testes verdes, Juiz limpo, o painel mostra a viagem, e os números e prints estão no e2e_log.

## Bloco 6 — Publicar

* Junta o código ao ramo `autonomous-night-2026-04-29` e publica nas 3: Play Store, Apple e web. Verifica nas 3. O versionCode quem sobe é o CI, nunca à mão.
* Termina com o envio para o servidor: `git push origin autonomous-night-2026-04-29`.
* Relatório final curto em português simples: "fiz isto, falta isto", e a lista de outros erros encontrados.
