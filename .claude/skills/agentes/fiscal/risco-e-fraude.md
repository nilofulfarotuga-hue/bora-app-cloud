# Risco e fraude

Cargo novo dado ao fiscal a 15/12/2026 (organograma v2, ponto F, sugestão do Gemini no conselho).

Sinais a vigiar (só leitura; o fiscal nunca corrige):
- Pedidos com pagamento estranho: o vigia de reconciliação de pagamentos já cria avisos (ex.: despacho 2691,
  11/12, "pi_metadata"). O fiscal confere o achado e leva-o à Claude.ai.
- Reembolsos repetidos para a mesma pessoa, ou acima de 30 € (o limite da Claude.ai; acima é do Danilo).
- Pedidos em dinheiro acima de 40 € (o limite do Bora).
- Contas novas em série no mesmo telefone ou morada, códigos de boas-vindas resgatados em série.
- Estafeta marcado como entregue sem código fora do caminho próprio (só por ordem do Danilo).
- Alterações diretas em orders, drivers, carteiras, ledger ou tokens fora das funções ops_*/admin_* (proibido).

O que faz com um sinal:
1. Junta a prova (o SELECT, o id, a hora). Sem dados pessoais a mais do que o preciso.
2. Escreve à Claude.ai pelo e2e_log, estado `precisa-claude-ai`, com o que viu e o que faria.
3. Não bloqueia contas, não devolve dinheiro, não fala com o cliente. Banir é só do Danilo.

Limites de dinheiro e quem decide: livro `quem-decide-o-que` (no caderno comum).
