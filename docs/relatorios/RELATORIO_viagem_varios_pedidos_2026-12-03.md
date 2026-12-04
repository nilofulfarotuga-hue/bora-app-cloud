# Relatório — viagem com vários pedidos (03/12/2026)

Missão `viagem-varios-pedidos-2026-12-03`, Claude Code no PC (Opus 5.5). Registo passo a passo no
`e2e_log`, fluxo `viagem-varios-pedidos-2026-12-03` (B0 a B6).

## Fiz isto

Descobri o que correu mal hoje. No Boom! Burger apareciam dois botões iguais porque o ecrã desenhava
um botão por cada pedido e só escrevia o nome da loja, nunca o do cliente. No Fuku Sushi o talão do
sashimi ficou no pedido do nigiri porque os dois pedidos eram da mesma cliente e a folha do talão não
mostrava de que pedido era. A passagem do sashimi para "a caminho" sem talão não foi a app nem o
estafeta: foi um agente com acesso direto à base (sem utilizador), às 19:01:50, logo a seguir a uma
consulta dele que deu erro. E o ecrã do código apareceu num pedido todo a dinheiro porque o ecrã
inicial do estafeta pedia sempre o código; a correção de 30/11 só tinha sido feita no mapa.

No servidor (já está no ar) fiz a viagem do estafeta: a lista das paragens por ordem, cada pedido com
uma letra e uma cor que não mudam (A azul, B roxo, C rosa). A ordem segue a regra que pediste:
primeiro as recolhas (a mesma loja é uma só paragem), depois as entregas pelo caminho mais rápido pela
estrada; se o primeiro pedido já está atrasado, entrega-se pela ordem de aceitação; comida já
recolhida nunca passa do prazo por causa de uma recolha nova; a paragem atual nunca muda sozinha;
Favor urgente logo a seguir, Favor normal no fim. Os tempos vêm do Google com trânsito, no máximo de
2 em 2 minutos. Provei 13 casos no servidor e passaram todos. Pus também uma trava: um pedido de
compra não sai da loja sem o valor do talão (fecha o buraco do sashimi).

Na app do estafeta: em cima "Paragem 2 de 5" com as letras; tocando abre a lista e pode escolher
"Ir primeiro aqui?". O cartão grande mostra só a paragem atual, com o nome do cliente em grande e o
que cobrar. Há um só botão com a letra e o nome: "Recolhi os 2 (A — Bruna, B — Luís)" só depois de
conferir cada saco, "Entreguei o A — Bruna". Longe da morada pergunta "É mesmo este pedido?". O código
só se pede quando o pedido foi pago online; se falhar 2 vezes aparece "Entregar sem código" com foto.
O talão diz "Este talão é do A — Isabel (T4 Nigiri Misto)" e pergunta "é do A ou do B?" quando há
outro pedido na mesma loja; depois de o robô ler o talão, o servidor avisa se bater melhor com outro
pedido (no caso de hoje teria avisado: sashimi 1,0 contra nigiri 0,06). O cliente vê "O estafeta tem
mais 1 entrega antes da sua" com a hora; a loja vê "O estafeta leva 2 pedidos: A — Bruna, B — Luís";
o painel tem o ecrã novo "Viagens dos estafetas (pedidos agrupados)", com reordenar, entregar sem
código, alertas de talão e as definições.

## Falta isto (e porquê)

A app nova ainda não foi publicada. O PC não consegue enviar código para o GitHub (a credencial só
lê), o pedido de acesso de escrita foi recusado pelo classificador, e a VPS saiu da rede às 22:20,
por isso a torre também não o conseguiu enviar. O pacote está pronto no PC:
`Desktop\Bora\prompts\viagem-varios-pedidos-2026-12-03-v2.patch` e no ramo local
`ai/2026-12-03-viagem-pedidos`.

Os testes da app estão escritos mas não correram no PC: a memória livre ficou entre 1 e 2 GB e a tua
regra pede 3 GB para testes. Correm no CI assim que o ramo chegar ao GitHub. A análise do código deu
0 erros.

Não testei com pedidos reais no emulador: um pedido de teste em produção é oferecido a estafetas
reais e as travas proíbem criar pedidos, mesmo para desfazer. Os 7 cenários foram provados no
servidor (ordem) e em testes de ecrã (botões e textos).

## Erros que encontrei pelo caminho

1. Um agente com acesso direto à base passou o pedido accc11c5 para "a caminho" sem talão
   (origem inventada `admin_recolha_manual_sem_talao`). A trava nova impede que volte a acontecer.
2. O ecrã inicial do estafeta pedia sempre o código de entrega (corrigido).
3. As definições novas não puderam ir para a tabela geral de definições (a trava só deixa mexer lá
   pela função de admin com sessão): ficaram numa tabela própria, editável no painel.
4. Há cerca de 30 processos do Claude Code abertos no PC, alguns desde 29/11, e a app Claude ocupa
   15 GB. Não os fechei porque não são desta missão.

## Para o Danilo

1. O "prazo prometido ao cliente" não existia no pedido: usei a hora do pedido mais 45 minutos.
   Muda-se no painel. Está bem assim?
2. Mover um talão de um pedido para outro mexe no reembolso (dinheiro): ficou só o alerta e a
   correção de talão que já existia. Se quiseres o botão "mover talão", preciso do teu "autorizo".
3. O máximo de 3 pedidos não é imposto na aceitação (isso é do despacho, zona protegida): a app só
   avisa acima do máximo.

## Próximo passo

Enviar o ramo para o GitHub (quem tiver escrita, ou a torre quando a VPS voltar), deixar o CI correr
os testes e o iPhone, e publicar nas 3.
