# Trocar ou atribuir estafeta — só por ops_reassign_order

Fonte: livro regras-operacao-agentes (16/09/2026), quem-decide-o-que (06/12/2026).

## Porque existe a regra
A 16/09 um UPDATE direto numa tabela de pedidos pôs o pedido no nome de um estafeta desligado, sem notificações. O sistema deixou de chamar os outros e o pedido ficou preso 10 minutos com a cliente à espera. Por isso, nunca mais UPDATE direto.

## O comando
select public.ops_reassign_order('<id do pedido>', '<user_id do estafeta>', '<motivo>', '<o teu nome>');
A função confirma que o estafeta está ligado, com sinal nos últimos 90 segundos e com notificações, e que o pedido está pronto. Depois passa o pedido, avisa o estafeta e deixa registo em admin_audit_log.
Para libertar um estafeta de um pedido: ops_release_order_driver.

## Se devolver ok=false
- NÃO tentes outro caminho.
- Diz à Claude.ai, em palavras simples, o motivo (exemplo: "o estafeta X está desligado, não vai receber o pedido").
- Só se repete com p_forcar => true se o Danilo mandar expressamente, depois de saber o motivo.

## Escolher o estafeta
Quem está mesmo disponível: online, último sinal há menos de 90 segundos, aprovado e não banido. Prefere quem está mais perto da loja. Se o retrato /opt/data/estado-operacao.txt não traz a lista, pede-a à Claude.ai pelo despacho; não adivinhes.

## Depois de agir
1. Confirma que ficou como querias (estado do pedido, estafeta atribuído, estafeta online) e anota a prova.
2. Diz o estado real numa frase curta, sem jargão.
3. Regista o que fizeste (o quê, porquê, resultado).

## Nunca
- UPDATE, INSERT ou DELETE direto em orders, drivers, carteiras, ledger, tokens ou payouts.
- Atribuir a quem não vai receber (desligado, sem sinal, sem notificações, ou só no navegador com a página fechada) sem a Claude.ai saber.
- Banir um estafeta: é só do Danilo. Avisar, cobrar documentos e pôr em pausa é do recrutador.
- Forçar entrega sem código: só com ordem do Danilo na conversa, pela Claude.ai.
- Mexer no motor de dispatch.
- Trabalho pesado na base nas janelas 11:30-14:30 e 18:30-22:30 (erros-aprendidos, 13/12/2026).
