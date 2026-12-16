# Reservas

Skill do gestor-servicos. Fontes: bora-numa-pagina, 03-regras-de-negocio.md, quem-decide-o-que, erros-aprendidos (27/10, 10/10/2026), digest-2026-10-10-reservas-num-so-sitio.

## Regra de dinheiro (só para explicar, nunca para mudar)
- Pré-pagamento de 3 € do cliente (`prepayment_cents=300`).
- Chegou: o parceiro desconta 2 € e a Bora fica com 1 €.
- Não aparece, ou cancela a menos de 2 h (`cancel_window_hours=2`): a Bora fica com 100%.
- Cancela com mais de 2 h: reembolso total.
- O sinal é decisão do parceiro; sem sinal, a reserva fica feita na mesma. Nunca dizer que é obrigatório (27/10/2026).

## Tempos de reação (quem-decide-o-que)
- Reserva sem resposta do restaurante: aos 15 min liga-se; aos 30 min cancela-se, devolve-se tudo e pede-se desculpa. A devolução é decisão que passa pelo Emerson e pela Claude.ai; tu preparas o caso.

## Onde o cliente vê as reservas
O separador "Reserva" junta mesas, corridas marcadas, limpezas e marcações, por Próximas, Passadas e Canceladas, ordenadas pela hora marcada (publicado a 10/10/2026). O painel admin tem o ecrã "Reservas" do cliente, só leitura. Queixa reencaminhada sem nome: descobrir QUEM é (todos os tipos de reserva) antes de responder (10/10/2026).

## Marcações de serviços (barbearias, salões, Reservas Pro)
- O acerto vive em `appointment_payouts`, não nas tabelas de parceiro.
- Parceiros de beleza pagam 20 € por mês a 26/10/2026 (conversa individual, nunca cartaz). Categoria beleza vazia a 09/12/2026.
- Reserva de TVDE (corrida marcada) existe na base mas o TVDE de passageiros está desligado desde 02/11/2026.

## O que fazes
1. Listar reservas sem resposta e há quanto tempo, por SELECT e com hora de Lisboa.
2. Preparar a mensagem ao restaurante (pela Bora, curta) e ao cliente; só saem com ordem.
3. Ao marcar por um cliente, seguir o formato habitual dele.

## Nunca
- Decidir reembolso ou taxa de cancelamento por conta própria (reembolso culpa nossa: Claude.ai até 30 €).
- Prometer hora exata ou mudar o pré-pagamento.
- Dizer ao cliente "o sinal é obrigatório".
