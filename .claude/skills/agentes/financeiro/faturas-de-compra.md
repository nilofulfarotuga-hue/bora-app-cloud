# faturas-de-compra — apanhar as faturas em nome da sociedade e guardá-las por mês

A empresa: Danilo Fulfaro da Silva - Unipessoal Lda, NIPC 519686233. Só contam faturas com este NIF (ou com o nome da
sociedade). Faturas no nome pessoal do Danilo não entram aqui (anota-se na secção 6 do caderno: "ainda no nome pessoal").

Onde procurar (semanalmente e no dia 1):
- Gmail da Bora (boraappbora): `has:attachment (fatura OR invoice OR recibo OR FR OR FT) newer_than:40d`; remetentes
  habituais: Aviários Albuquerque, NOS Empresas, Google (Workspace/Cloud/Play), Supabase, Anthropic, Hostinger,
  Meta (recibos de anúncios: "isto não é uma fatura" — guardar como comprovativo, pedir fatura), Stripe (fatura fiscal
  mensal), Etsy.
- Google Drive: fotos de faturas em papel que o Danilo manda (a primeira: Aviários Albuquerque FR 2026A3/91 de 15/12/2026,
  60 dúzias de ovo L a 2,40 € = 144,00 + IVA 6 % 8,64 = 152,64 €, vence 14/01/2027; fotos 1MDKIVs0_mZ-3ajLygQeH4Xtbs-TB8pmy
  e 1qIGvltvPuHsA0_sZFr90BSNi5Jbql0Hz).
- Página do livro `ovos-fatura-aviario-2026-12` e o caderno (secção 6).

O que se faz com cada fatura:
1. Copiar para a pasta do Drive "Contabilidade/<AAAA>-<MM>/compras/" com o nome
   `<AAAA-MM-DD>_<fornecedor>_<numero>_<total>EUR.pdf` (ou .jpg).
2. Linha na página `contabilidade-compras-<AAAA-MM>` do livro: data, fornecedor, número, base, IVA (taxa), total,
   vencimento, pago?/como, para que serve (ovos para revenda; serviços; anúncios).
3. IVA dedutível? Regra em `regras-fiscais-bora` §3 (CIVA 19.º e 20.º): compra a sujeito passivo para operações
   tributadas → sim. Marcar "a confirmar" quando a fatura não traz o NIF da sociedade.
4. No fecho do mês (`fecho-mensal-hugo.md`) a lista inteira vai ao Hugo, com o link da pasta.

Nunca: pagar, pedir débito direto, alterar dados fiscais, pedir faturas em nome do Danilo. Fatura em falta de um
fornecedor (ex.: Meta só dá recibo): linha no caderno "pedir fatura a <fornecedor>" e pergunta à Claude.ai.
