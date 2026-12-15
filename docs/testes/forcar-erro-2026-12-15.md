# A forçar o erro em app.boraguarda.com — 15/12/2026, 08:18 às 08:55

Visitante sem conta, ecrã de telemóvel (412×915), gravações bloqueadas no navegador: não ficou nenhum pedido, reserva,
conta ou pagamento. Web publicada, sem mexer em nada. Capturas no PC: `C:\BoraLocal\_entregas\forcar-erro-2026-12-15\`.

## O que partiu
1. **Limpeza não anda para quem não tem conta (parte).** O preço fica a carregar para sempre e o botão Continuar diz "Sem
   orçamento, verifica a ligação". Causa: `cleaning_quote`, `cleaning_quote_at` e `cleaning_qualidade_definicoes_ler` só
   aceitam quem entrou (401 ao visitante). Folha 5.
2. **Reservar mesa deixa preencher tudo e só falha no fim (confunde).** Ao visitante diz "Não foi possível enviar o pedido.
   Tente de novo." Causa: a função recusa quem não tem conta, e o ecrã só traduz `convidado_sem_conta`, que não é o erro
   que vem. `lib/screens/client/reservation/free_reservation_screen.dart:169`. Folha 5.
3. **"Ver as avaliações" dá erro de rede ao visitante, sempre (confunde).** `avaliacoes_loja_cliente` está fechada a quem não
   tem conta (migração 20261205154249, de propósito), mas o botão aparece na mesma e o "Tentar outra vez" nunca resulta.
   Captura `01-loja-fechada/01-loja.png`.
4. **Gorjeta sem limite no ecrã (confunde).** Aceita 999999 € e mostra "Total a pagar 1000009,67 €". O servidor trava
   (máximo 50 €, `tip_max_cents` = 5000), por isso não se cobra; falta o limite e o aviso no carrinho. Folha 1.

## Pequenas coisas
5. Enviar encomenda: oferece "Usar esta morada: zzzqqq" e depois recusa-a. A morada de recolha vem com "Guarda, Portugal" e o
   que se escreve cola-se a seguir ("Guarda, Portugalzzzqqq"). Folha 4.
6. Reserva com tudo vazio: o primeiro aviso é o do telemóvel; devia ser a hora, que está mais acima (o último teste ganha).
7. O aviso do telemóvel errado, em Criar conta, aparece cortado ("(ex.: 9…"). Folha 2.
8. Azul-turquesa nos botões "Agendar" e "Jantar", que não é cor do Bora. Folhas 1 e 3.
9. O visitante também leva 401 em `destaques_ativos` (início) e em `texto_pede_maior_18` (favores): não se vê no ecrã, mas
   os destaques não carregam e o aviso de maiores de 18 não corre para quem ainda não entrou.
10. Reservas fala por "você" ("Escreva o seu número") e o resto da app por "tu".

## O que aguentou
- Loja fechada: "Entregar agora" fica cinzento, explica a hora de abertura e obriga a agendar.
- Telefone vazio e `12`, email inválido, criar conta sem aceitar os termos: travados com aviso.
- Favores e encomendas com morada vazia ou inventada: não avançam.
- Gorjeta negativa e com letras: o campo não aceita o sinal nem as letras.
- Voltar atrás e recarregar a meio: o carrinho continua lá (ao recarregar, pede primeiro para entrar ou ver sem conta).
- Mesma mesa duas vezes: o servidor recusa (`mesa_ocupada`, `ja_tem_reserva_neste_turno`) e o botão fecha-se enquanto envia
  (visto no código; não se criou reserva para o provar).

## O que não testei
- A partir do login: escolher o pagamento, voltar a meio do MB Way ou cartão, morada do checkout. Precisa de uma conta de teste.
- Barbearia: as duas da lista estão "Em breve", não há marcação para forçar.
- Android e iPhone: só a web.
