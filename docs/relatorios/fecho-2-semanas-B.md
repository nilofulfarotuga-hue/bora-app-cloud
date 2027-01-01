# Fecho 2 semanas, etapa B: três falhas de operação (01/01/2027)

Só leitura e ensaios desfeitos. Nada foi aplicado no servidor nem publicado. Quem aplica é a Claude.ai.

**B-1, agendado do Mileu (de7f254f): não houve avaria.**
Causa do alarme: a antecedência da chamada passou de 15 para 5 minutos a 27/12/2026 às 12:32, a pedido do Danilo (`dispatch_antecedencia_pronto_agendado_minutos`). Pronto às 19:05 menos 5 dá 19:00, e o pedido foi chamado às 19:00:03 pelo próprio `partner_auto_dispatch_ready_orders`. A ronda das 18:57 fez a conta com 15.
Prova real: 27/12 pronto 12:45, chamado 12:30 (ainda 15); 28/12 pronto 12:30, chamado 12:25 (já 5).
Ensaio desfeito, pedidos de teste do Mileu a dinheiro, todos os gatilhos ligados: com 5, chama o que está pronto daqui a 3 min e espera pelo de 8; com 15, chama até ao de 13 e espera pelo de 18; zero erros.
A mudança "recebe no fecho" não teve culpa: entrou às 19:17, depois da chamada.
Ficheiro (opcional): `PROPOSTA_20270101_agendado_hora_da_chamada.sql`, função só de leitura que diz a hora certa, para as rondas não darem falso alarme. Não mexe no despacho.

**B-2, MB Way para telefone fixo: confirmado e corrigido em ficheiro.**
Causa: `weekly_closeout_compile` usa `restaurants.phone` quando `mbway_phone` está vazio, e a Edge escreve "MB Way" à frente.
Ficheiros: `PROPOSTA_20270101_fecho_semanal_iban_em_vez_de_fixo.sql` e a Edge `weekly-closeout-digest` v10 (`index.ts`, `logica.ts`).
Regra: telemóvel MB Way da ficha; senão IBAN; senão "sem MB Way: ver a ficha". Um fixo nunca sai. O Jyosmi, que só tem telemóvel de contacto e IBAN, passa a sair com o IBAN.
Prova: `como_pagar_test.ts` falhava em 3 de 4 com o texto antigo e passa nos 4 (10 de 10 com os que já havia). `fecho_iban_em_vez_de_fixo_prova.mjs` corre a migração em base local: sai o IBAN e os valores ficam iguais. No servidor só se leu: os trechos a trocar existem uma só vez na função no ar.
O ensaio desfeito no servidor foi recusado pela trava do projeto (leu "on commit drop" como apagar tabela). Não se contornou.
Ordem: primeiro o SQL, depois a Edge (comparar antes com a que está no ar, não foi comparada). Próximo fecho: segunda 04/01 às 00:20.

**B-3, lavagem presa: a tarefa já existe desde 25/12.**
Causa: `carwash-auto-confirm` corre de 30 em 30 min, mas só conta entregas a partir de 25/12 14:30, de propósito. A 6418e64b é de 24/12 e é a única presa.
Ensaio desfeito: 25 h fecha; 5 h recebe o lembrete e espera; a de 24/12 fica presa.
Ficheiro: `PROPOSTA_20270101_lavagem_presa_de_24_12.sql` fecha só essa. Numa cópia: completed, 20,00/17,00/3,00 iguais, 60 e 40 tokens uma só vez, mesmo correndo duas vezes. Entra no acerto da semana em que for aplicada.

**Outros erros vistos, não mexidos**
1. Ao fechar sozinha, o aviso ao lavador diz "O cliente confirmou", o que não é verdade (`_carwash_complete`).
2. O painel "Acertos da semana" não mostra o IBAN; com a proposta, o botão do Mileu dirá "não tem MB Way registado".
3. A última migração da `weekly_closeout_compile` (28/12, `fecho_semanal_casa_e_iban_da_empresa`) está no servidor e falta no repo.
4. O comentário e o valor de reserva do despacho e do `partner_mark_ready` ainda dizem 15 minutos.
