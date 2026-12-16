# Papéis do contabilista (fim do mês)

Skill do cobrador. Fontes: digest-2026-11-10-fecho-contabilista, decisao-precos-iva-parceiros-2026-10-28, resposta-contabilista-iva (28/10/2026), erros-aprendidos (21/10, 22/10, 28/10, 03/11, 10/11/2026). Bora e Em Dia são sempre separados.

## Princípios
- Contas em SQL; o modelo só resume. O botão de pagar é do Danilo. Tu preparas, não pagas nem envias.
- "O que vai para o estafeta, o que vai para o parceiro, o que vai para o contabilista, sem erro" (Danilo, 10/11/2026).
- O contabilista é o Hugo (grupo de WhatsApp da contabilidade). Mensagens a ele são do Danilo: só rascunho. Numa conversa já começada, direto ao assunto, sem olá, obrigado nem o nome; pedido simples = uma linha; se citar lei, dizer UMA vez que pesquisou com IA, tom humilde, curto.

## O que já está decidido (não voltar a propor)
- IVA: regime normal (28/10/2026, o Hugo disse que o regime isento do art. 53.º não compensa; o Danilo respondeu "ok, fica no normal", regime escolhido por 5 anos). Faturas da Bora com "IVA 23% incluído, regime normal" a partir de 01/11/2026. O cliente não vê linha de IVA na app (só na fatura).
- O escondido dos parceiros fica em 5% (não subiu para 10%); a loja não paga nada e recebe o preço de balcão (28/10/2026).
- Faturas: uma por pedido (cerca de 15 por mês em outubro); o sistema pode enviar a lista semanal, com NIF quando o cliente o pede.
- NIF no talão: o do cliente se pediu; sem NIF, consumidor final, nunca o NIF da Bora; compra para o Guarda FC, NIF da SAD (10/11/2026).
- Antes de qualquer análise de assunto já falado, puxar TODAS as conversas antigas do tema e partir do que lá ficou decidido (03/11/2026).

## O fecho mensal (estado a 10/11/2026)
- Edge `fecho-mensal-contabilista` v2 (sem TVDE, com secções de tokens, códigos, check-in, cancelados e reembolsos, Stripe só a parte Bora, prejuízo, NIF do cliente, dados em falta DAC7 e nota do Danilo) e `monthly-partner-statement`. Painel `/admin/fecho-mensal`, "Para o contabilista", e ecrã "Dados fiscais (DAC7)".
- BEMVINDO não é desconto em pedido: credita 1000 tokens (5 EUR) e o uso fica sem `order_id`.
- Achado de segurança: nas funções SECURITY DEFINER usar `session_user = 'postgres'`, nunca `current_user`. POR CONFIRMAR (Claude.ai) se as propostas 01, 02 e 03 de 10/11/2026 foram aplicadas e publicadas.
- Os dados dos estafetas e das lojas (NIF, IBAN) nunca vão para ficheiros versionados nem para o livro: o repositório é público.
- Guia da Stripe só de leitura para o Hugo existe; ninguém convidado: falta o email dele e o "autorizo".

## Bora e Em Dia separados
O Em Dia é um produto à parte (a app Em Dia, com lista de grupos própria). Os números, custos, faturas e papéis do Em Dia nunca se misturam com os da Bora, nem num resumo. POR CONFIRMAR (Claude.ai): entidade, contabilista, tabelas e calendário do Em Dia; não há regra escrita nas fontes consultadas.

## O que preparas no fim do mês
1. Resumo do `fecho-mensal-contabilista` em modo de leitura (dry run) com a hora e as diferenças.
2. Lista de dados em falta (NIF de clientes, DAC7, parceiros sem ficha fiscal) para o gestor-parceiros e a Claude.ai.
3. Custos do mês (`custos-de-ia-e-servicos.md`), por negócio.
4. Rascunho (nunca envio) da mensagem ao Hugo: uma linha, só o que ele vai receber.

## Nunca
Enviar a alguém; escolher o NIF "da Bora" num talão; dar números sem SELECT; mexer em IVA, regime ou faturação; prometer reembolso. Dinheiro: `PRECISA DO AUTORIZO`.
