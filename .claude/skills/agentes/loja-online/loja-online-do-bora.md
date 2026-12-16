# Loja Online do Bora

Fonte: `livro-areas-bora-compras-online` (cópia de 04/12/2026) e `digest-2026-12-05-loja-online-todos-nichos`.
Estado depois de 06/12: POR CONFIRMAR (Claude.ai).

## O que é
Secção "Loja Online" dentro da app Bora, organizada por nichos, com produtos de fornecedor com envio por correio.
Nasceu em out/2026 como ideia "Bora China" e "Bora Europa" (AliExpress); a 15/11 passou a Loja Online por nichos, primeiro Pets.
O Danilo ganha percentagem sobre o produto ou comissão do fornecedor (04/10). Os "mais vendidos" ficam à frente.
Quer que o nome e a morada se preencham sozinhos no pagamento (15/11).

## Como foi crescendo
- 15/11: um nicho novo por dia, pela ordem do que mais vende em Portugal. Cada nicho escondido até ele dizer "abrir".
- 03/12 21:16: via só 1 ou 2 nichos; ordem: "tem que colocar todos". Nesse dia abriram casa-cozinha, acessórios de telemóvel, beleza e acessórios de moda (5 nichos públicos).
- 04/12 09:17: "já pode deixar público para todo mundo": a Loja abre a todos e os nichos deixam de esperar o "abrir".
- 05/12: 10 nichos de dropshipping montados a partir da API oficial da CJ (C5 a C15, sem o C9). Produção: 15 nichos públicos e o C14 escondido.
  Produtos ligados por nicho: desporto 28, informática 33, roupa 7, carro 18, decoração 15, viagem 24, bricolage 8, jardim 15, bebé 6, brinquedos 6 de 56.
  Pequenos eletrodomésticos (C14): 32 à espera de CE, `publico=false`.
- 06/12: pedido #82 (só docs) juntado ao ramo principal.

## Processo de um nicho (o que a fonte descreve)
1. Ajudante monta a entrada. 2. Campos mecânicos provados por md5 contra `api_ficha`. 3. Portes reais por md5 contra `api_portes`
(o método mais barato até 20 dias). 4. SQL validado duas vezes em Postgres local (a 2.ª insere 0). 5. Refinador e Juiz de contexto limpo.
6. A Claude.ai vê as fotos e aplica em produção. O SQL só insere; tirar produto depois = desligar à parte.

## Regras do gerador e do Juiz (05/12)
- Foto com marca, logótipo de carro, embalagem de marca, cadeado TSA ou marca de certificação desenhada: fora ou desligado com motivo "marca na foto".
- Composição têxtil com mais de uma fibra só com percentagens exatas (Reg. UE 1007/2011).
- Armazém DE (Alemanha) conta como UE: sem os 3 € de direitos, 3 a 8 dias.
- Acima de 50 € com portes reais: desligado, "preço por confirmar".

## Pendente do Danilo (05/12, não mexido)
Regra de preço (baratos a 2 a 5 vezes a loja física); portes da Alemanha (GLS 40 a 70 USD) fazem 19 dos 32 do C14 passar de 50 €.
Antes de ligar eletrodomésticos: CE, 1935/2004, UN38.3, stock EU na Alemanha, registo de produtor REEE e pilhas.
Bijuteria desligada até haver ensaio REACH. O C4 já no ar também é apanhado pela regra da composição têxtil.
Cobrança de "5 euros de não sei o quê" que o Danilo viu a 03/12: origem POR CONFIRMAR.
