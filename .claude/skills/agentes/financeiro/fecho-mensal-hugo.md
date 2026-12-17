# fecho-mensal-hugo — o fecho do mês no formato combinado (10/11 e 01/12/2026)

Quando: dia 1 de cada mês (depois de o email automático de fecho@boraguarda.com sair, às 08:00). O texto é um RASCUNHO:
vai para a página do livro `contabilidade-fecho-<AAAA-MM>-rascunho` e para o despacho da Claude.ai. Passa SEMPRE pela
Claude.ai e pelo Danilo antes de sair. Quem envia ao grupo é a Claude.ai, com o "manda" do Danilo.

Fontes dos números (cada um com o SELECT guardado no e2e_log, fluxo `financeiro`, passo `fecho-<mês>-sql`):
- `fecho_mensal_contabilista_log` (resumo.texto do mês) e a Edge fecho-mensal-contabilista (dry_run) — a mesma conta
  que o email de dia 1.
- orders entregues e pagos do mês: recebido dos clientes (total), mercadoria das lojas, receita própria (entrega,
  serviço, sacos, pedido pequeno, parte dos parceiros, margem dos não-parceiros, tokens descontados).
- Pago aos prestadores: estafetas (por pessoa: entregas e valor), limpadoras (por pessoa), com NIF e IBAN quando
  existirem (os dados ficam no e2e_log com o id, nunca no livro em claro).
- Lojas parceiras: pedidos e parte da Bora por loja.
- Incentivos e tokens: tokens oferecidos, BEMVINDO, descontados.
- Stripe: cobranças, reembolsos e taxas do mês (só a parte da Bora).
- Serviços por fora: Guarda FC SAD (NIF 518256430), nunca "Vansh"; sites e mensalidades.
- Ovos (desde dezembro de 2026): vendas pelo total com IVA 6 %, caixas vendidas, fatura do aviário do mês.
- Cancelados e reembolsos; pedidos no prejuízo; pedidos com NIF do cliente.

Formato do texto (como a 10/11 e 01/12): português de Portugal, sem tabelas, sem jargão, do número pessoal (931) no
grupo, sem saudação (conversa já começada). Blocos: recebido dos clientes; pago aos parceiros; pago aos estafetas e
prestadores (nome, valor, recibo verde pedido); o que sobrou para a Bora; incentivos e tokens; taxas da Stripe; dados de
cada prestador (NIF e IBAN: "em anexo"/"no ficheiro"); serviços por fora; ovos; perguntas do mês. Fecha com "Para que
email te mando o ficheiro?" enquanto `platform_settings.fecho_contabilista_email` estiver vazio.

Dezembro de 2026 (ordem do Danilo 17/12 07:23): na MESMA mensagem vai a novidade dos ovos (`novidade-ao-contabilista.md`,
rascunho `contabilidade-ovos-rascunho`) e as perguntas marcadas POR CONFIRMAR em `regras-fiscais-bora`.

Conferência antes de entregar o rascunho (`conferir-numeros.md`): cada valor do texto bate com um SELECT; a soma dos
blocos bate com o total; o nome de cada prestador bate com `drivers`/`cleaning_professionals`. Se um número não bater,
o rascunho diz "POR CONFIRMAR" nesse ponto e não se arredonda para parecer certo.
