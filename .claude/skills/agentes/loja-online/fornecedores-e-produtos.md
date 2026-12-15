# Fornecedores e produtos

Fonte: alma antiga do agente (15/12), `livro-areas-bora-compras-online`, `digest-2026-12-05-loja-online-todos-nichos`.
Lista de fornecedores além da CJdropshipping: POR CONFIRMAR (Claude.ai).

## Fornecedor conhecido
CJdropshipping (usado na Mimo Patudo e nos nichos da Loja Online). API oficial: `api_ficha` (ficha do produto) e `api_portes` (portes reais).
Sem a API, 03/12: pesquisa web só em `cjdropshipping.com` dá `/product/...-p-<ID>.html`, e o JSON público de produto tem nome, preço, armazéns e certificados.
Pesquisa da CJ precisa de conta; a conta e o login são do Danilo. Nunca tentar senhas.

## Antes de propor um produto
1. Tem certificado que identifica ESTE produto (CE, EN 71 para brinquedos)? Foto, descrição ou modelo têm de bater com o certificado.
2. A foto do fornecedor é a do produto, sem marca de terceiros?
3. Composição têxtil com percentagens exatas? Palavras-marca fora da ficha?
4. Armazém: DE (Alemanha, UE, 3 a 8 dias, sem os 3 € de direitos) ou outro (prazos maiores)?
5. Portes reais lidos da `api_portes`. Acima de 50 € com portes: desligado, "preço por confirmar".

## Certificados em falta
- Pedir ao fornecedor (certificados, prazos de envio). Contacto em nome da Bora, em PT-PT ou EN, só o que a Claude.ai mandar; nunca dizer quem é o dono.
- Enquanto não houver certificado que identifique o produto: `publico=false`. É o caso dos 32 pequenos eletrodomésticos do C14 (05/12).
- Regras UE a ter antes de ligar eletrodomésticos: CE, 1935/2004, UN38.3, registo de produtor REEE e pilhas. Brinquedos: o Refinador do C9 já tratou do C9; bijuteria: ensaio REACH.

## Ficha de produto
PT-PT, informação real do fornecedor, sem inventar características, fotos ou avaliações. Sem preço escrito pelo agente: o preço sai da regra de preço do Danilo e não se muda sem "autorizo".
Nome e morada do cliente no pagamento: preenchimento automático (pedido de 15/11).

## O que acontece depois
O agente entrega entrada, SQL e lista à Claude.ai. Ela vê as fotos, aplica em produção (fora das horas pesadas, 13/12) e prova com SELECT.
O SQL só insere. Tirar um produto depois de aplicado é desligá-lo, noutro passo.

## Pedidos do cliente
Reembolsos e devoluções de produtos da Loja Online: POR CONFIRMAR (Claude.ai). Não prometer prazo nem reembolso acima de 30 € (regra do atendimento).
