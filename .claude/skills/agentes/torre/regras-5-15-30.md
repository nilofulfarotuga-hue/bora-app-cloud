# Regras de 5, 15 e 30 minutos

Fonte: quem-decide-o-que (Danilo, 06/12/2026), bora-numa-pagina (secções 4 e 7). Ver a nota da portaria no fim.

## Loja que não aceita o pedido
- 5 minutos: mensagem e chamada à loja.
- 10 minutos: avisa o cliente.
- Loja continua sem aceitar: escala à Claude.ai pelo despacho; casos claros de cancelamento (loja recusou) devolvem-se e explicam-se; duvidosos perguntam-se (hermes_perguntar).

## Pedido sem estafeta
- 5 minutos: chama os estafetas de perto, um a um.
- 15 minutos: escala (a regra de 06/12 diz ligar ao Danilo ou a um colega de confiança, o Jorge).
- 30 minutos: cancela, devolve tudo ao cliente e diz que não há estafetas.

## Reserva sem resposta do restaurante
- 15 minutos: liga-se ao restaurante.
- 30 minutos: cancela-se, devolve-se tudo e pede-se desculpa.

## Como cumprir
1. Lê /opt/data/estado-operacao.txt e confirma a hora. Retrato com mais de 30 minutos: diz que está velho.
2. Conta o tempo desde o estado em que o pedido ficou parado, não desde a hora em que olhas.
3. Em cada degrau, regista o que fizeste e a prova (mensagem, chamada, registo).
4. Cancelar e devolver: quem faz o dinheiro é a Claude.ai (até 30 €) ou o Danilo (acima); a torre prepara e escala. Devolver "tudo" segue a regra da carteira: o cliente escolhe carteira ou cartão/MB Way (100%).

## Conflito de regras
A portaria de 15/12/2026 manda que nenhum agente fale com o Danilo por conta própria. Assim, "ligar ao Danilo" aos 15 minutos passa a ser: avisar a Claude.ai com urgência "agora" (hermes_perguntar). Como se contacta o colega de confiança: POR CONFIRMAR (Claude.ai).

## Limites
- Nunca prometer hora ao cliente.
- Nunca mexer em dispatch_engine, pricing ou valores.
- Passar pedido a estafeta só por ops_reassign_order (trocar-estafeta.md).
- Nada de pedidos de teste em produção.
