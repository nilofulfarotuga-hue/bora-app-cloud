# B17 · Por decidir

## 1. Retoque da foto real do prato — NÃO feito

A missão pede "retoque da foto real (nunca trocar a foto)". Não ficou feito, de propósito:

- No repo não há nenhum serviço de retoque que só melhore a imagem sem a reinventar. Os caminhos que
  existem são de geração (modelos de imagem que redesenham o prato) e de recorte (`rembg`, usado no
  onboarding), e qualquer um deles pode mudar o aspeto do prato. Regra da casa: fotos reais intocáveis.
- Um retoque seguro tem de ser só correções "de câmara" (luz, contraste, balanço de brancos, endireitar,
  recortar ao centro), feito por código determinista (por exemplo `sharp`/`libvips` numa Edge Function,
  ou `image` em Dart no telemóvel), guardado como **ficheiro novo** ao lado do original, e o parceiro
  escolhe entre o original e o retocado. O original nunca se apaga.

Para decidir (Danilo):
- Fazer o retoque determinista acima (sem IA, sem custo por chamada)? Se sim, é um bloco à parte:
  coluna `products.photo_url_retocada` + escolha do parceiro + interruptor.
- Ou deixar as fotos como estão.

Nada do B17 lê ou escreve `products.photo_url` (a prova local confirma que a foto fica igual depois
de aprovar).

## 2. Classe do robô no porteiro do Claude

O robô novo `edge-descricao-menu` entra em `ia_robos_regra` com classe **pessoas** (o parceiro fala com
ele e o texto vai para o cliente). A regra do Danilo de 29/11/2026 diz que o crédito do Claude é só para
o que fala com pessoas (clientes, estafetas, **parceiros**), por isso ficou assim. As etiquetas antigas
(`edge-etiquetas-menu`) continuam como 'interno' (motores grátis). Se o Danilo preferir poupar, basta
mudar a classe para 'interno': aí o Claude não é chamado e a função responde "A IA não respondeu"
(não há reserva grátis neste robô, de propósito).
