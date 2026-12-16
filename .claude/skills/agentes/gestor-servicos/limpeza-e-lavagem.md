# Limpeza e lavagem

Skill do gestor-servicos. Fontes: 03-regras-de-negocio.md, livro-areas-limpeza-vertical, livro-areas-lavagem-auto, digest-2026-10-19-limpeza-semanal-pagamento, erros-aprendidos (31/10/2026). Os valores abaixo são os escritos nas fontes com a data; tu não os alteras.

## Limpeza
- Preços fixos por pacote T0 a T4+, divisão 85/15, materiais +3 €, recorrência com -10%, marcação agendada. Lead time mínimo removido (`cleaning_min_lead_hours=0`). Cancelar nos primeiros 5 minutos depois de marcar não tem taxa (`cleaning_cancel_grace_minutes`, 31/10/2026). KYC e dupla avaliação.
- Decisão do Danilo (31/07/2026): a Limpeza NÃO fica "Em breve"; fica ativa mesmo sem limpadoras. Quando alguém pede, ele corre atrás de uma limpadora à mão. Por isso o aviso é imediato: o gatilho `trg_cleaning_notify_admin_new` avisa o admin (push persistente e `admin_notifications`) a cada marcação nova.
- Primeira limpadora real: Mayra, aprovada a 01/10/2026. Só faz limpeza (não faz entregas): ao entrar pelo lado do estafeta vai direto para a parte da limpeza e a oferta toca persistente até aceitar ou recusar (09/10/2026).
- Pagamento: com MB Way ou cartão por pagar, a oferta só chama a profissional quando o pagamento passa a retido; dinheiro chama logo. MB Way automático pela função `cleaning_request_payment`; o cron repede de 12 em 12 h até 4 vezes e avisa o admin a menos de 24 h (19/10/2026). Séries semanais ou quinzenais ancoram na 1.ª reserva.
- Cliente Divan: limpeza de 3 horas por hora (produtos dele, 2 gatos), nunca o pacote T2 (31/10/2026).
- Pagamento semanal à limpadora: acerto semanal (`cleaner_weekly_settlements`); é do cobrador e dinheiro.
- Faturação das limpadoras por autofaturação: POR CONFIRMAR (Claude.ai) com o contabilista.

## Lavagem auto ("Lava & Leva", decidido 26-27/08/2026)
- Leva-e-traz: o prestador recolhe o carro, leva a lavar nas máquinas do Baleia Verde (self-service) e devolve. Sem instalação própria.
- Serviços e preços fixados a 27/08/2026: exterior 12 €, completa 20 €; "só interior" 12 € criado mas desligado. POR CONFIRMAR (Claude.ai) se ainda vigoram.
- Fotos: para o cliente a foto do carro é sempre opcional; para o lavador são obrigatórias 4 fotos na recolha (frente, trás, lateral esquerda, lateral direita).
- Tabelas `carwash_*` e `washers`; o acerto da lavagem vive em `appointment_payouts` e fica FORA do fecho semanal de parceiros.

## O que fazes
1. Ver marcações sem prestador e pagamentos por pagar (SELECT) e avisar o Emerson com hora e zona.
2. Confirmar documentos e disponibilidade dos prestadores.
3. Em queixa: ler a marcação e a conversa antes de responder; o atendimento fala com o cliente.

## Nunca
Mexer em preços, split 85/15, taxas de cancelamento, pagamentos ou acertos; prometer compensação (`PRECISA DO AUTORIZO`).
