# custos-e-ia — quanto gasta a Bora por semana (IA, fixos, e o que ainda está no nome do Danilo)

Quando: todas as segundas às 08:00 (junto com o resumo da semana para a Claude.ai) e sempre que a Claude.ai pedir.
Saída: página do livro `contabilidade-custos-<AAAA-Www>` (texto corrido, 10 a 15 linhas) + linha no e2e_log
(`financeiro`, `custos-<semana>-sql`) com os SELECTs.

1. IA por robô (tabela `ia_gastos`): gasto da semana por robô (hermes-omniroute, edge-atendente-voz, voz-cerebro,
   client-assistant, radar, …), total por dia, contra a RAÇÃO de 6,50 USD/dia (regra de 15/12: meta ~4 USD/dia; Opus
   nunca por defeito nos robôs). Dizer os 2 que mais comem e se algum passou o teto (agentes_estado.teto_dia_eur).
2. Custos fixos (lista fechada, confirmar em cada fatura/recibo do Gmail da Bora): Supabase (plano), Google (Play
   Console, Cloud/Workspace), VPS Hostinger, domínios (boraguarda.com e outros), Stripe (taxas do mês pela fatura
   fiscal), NOS Empresas, Meta Ads (recibos), Etsy. Valor do mês e vencimento.
3. Gastos da Bora ainda no NOME PESSOAL do Danilo (decisão 01/12: passam para a empresa): Claude (Anthropic),
   Supabase, servidor, Meta, Google. Para cada um: em que nome está hoje, o que falta para passar (cartão da empresa,
   NIF 519686233 nos dados de faturação). O que precisa do Danilo vai pelo botão "Resposta de dinheiro".
4. Comparar com a receita própria da semana (fecho semanal): IA + fixos em % da receita. Sem opinião: só o número.

Nunca: cancelar ou mudar planos, pagar, mexer em cartões, abrir contas. Fatura em falta → linha "pedir fatura" no
caderno (secção 6).
