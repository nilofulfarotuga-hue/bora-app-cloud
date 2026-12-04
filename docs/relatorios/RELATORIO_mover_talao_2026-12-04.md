# Mover talão para o pedido certo — 04/12/2026

Missão `mover-talao-2026-12-04`. "Autorizo" do Danilo a 04/12 às 06:34 (botão como a Glovo faz).
Porquê: no Fuku Sushi (03/12) o estafeta gravou o talão do sashimi no pedido do nigiri.

## Fiz

- **Servidor** (`supabase/migrations/20261204070000_mover_talao.sql`, também na página do livro
  `sql-mover-talao-2026-12-04`; o Claude.ai aplica). A tabela `talao_movimentos` guarda o
  histórico (quem, quando, porquê, contas antes e depois). Funções:
  `estafeta_talao_destinos` / `estafeta_mover_talao` para a app, e `admin_talao_destinos` /
  `admin_mover_talao` (com motivo obrigatório e auditoria) / `admin_talao_movimentos` para o painel.
  O talão passa para o destino, e o destino fecha com a função de sempre,
  `finalizar_talao_nao_parceiro`. A origem fica sem talão e só se entrega depois de tirar a foto
  do talão certo. Não há regra de dinheiro nova.
- **Prova** numa transação desfeita (`supabase/tests/mover_talao_prova_rollback.sql`):
  - Fuku: reembolsos finais 9,90 + 11,65 = os dois talões verdadeiros; o que o cliente paga não muda.
  - Clientes diferentes a cartão: 2,50 € na carteira do cliente certo.
  - Painel: motivo obrigatório e linha de auditoria.
  - Recusas: entregue, destino já com talão, outro estafeta e sem sessão.
  - md5 das funções iguais ao ficheiro.
- **App do estafeta (PT-PT)**:
  - Na viagem com 2 ou mais compras aparece "Este talão é do outro pedido", com os pedidos
    pela letra e o nome (A — Isabel, B — Luís) e o que o robô leu marcado.
  - Depois aparece o aviso "Falta o talão do A", com o botão para tirar a foto certa
    (`lib/widgets/talao_trocado.dart`, `lib/services/talao_mover_service.dart`).
- **Painel (PT-BR)**: em Viagens dos estafetas há "Mover talão":
  - em cada alerta de talão trocado;
  - por viagem;
  - por ID do pedido.

  Tem também o histórico "Talões movidos".
- **Testes**: `test/talao_mover_test.dart`, com 13 casos (Fuku e clientes diferentes).

## Erros encontrados pelo caminho

- O pedido #85 (ramo de base) tinha 2 testes vermelhos no CI: `viagem_estafeta_test.dart` C5 e C6
  davam `RangeError`, porque o ajudante do teste cortava o id a 4 letras e o id `a-1` tem 3.
  Corrigi só o ajudante; nenhuma verificação mudou.
- `ViagemService.talaoPareceDeOutro` existe, mas ninguém o chama.

## Para o Danilo decidir

1. Trocar dois talões entre si (o A tem o do B e o B tem o do A) é recusado, porque o destino já
   tem talão. Hoje isso resolve-se no painel, com a correção de talão.
2. Se o depósito Volta já foi acertado pelo talão na origem, o pedido é recusado: falta a regra
   para o desfazer.
3. O painel move em nome do estafeta do pedido, porque o fecho exige que seja ele. O admin fica
   gravado no histórico e na auditoria.
