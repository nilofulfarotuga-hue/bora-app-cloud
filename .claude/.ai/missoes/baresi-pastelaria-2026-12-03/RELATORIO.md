# Missão baresi-pastelaria — relatório (03/12/2026)

Claude Code no PC, Opus 5.5. Registo passo a passo no e2e_log, fluxo `baresi-pastelaria-2026-12-03`.

**Fiz isto.** Abri o Instagram da Baresi como visitante e guardei as fotos dela. Pus na loja do
Bora o logótipo, a capa (mesa de doces), a foto de topo (tarteletes), dez fotos na galeria e uma
foto verdadeira em cada um dos 11 produtos, com a data da publicação de onde veio; as 14 ligações
abrem (HTTP 200). Criei as duas contas de teste, baresiteste e baresicliente, com a senha 123456,
e as duas entram na lista de quem vê a loja. Provei na app web que o cliente de teste vê a loja
com as fotos, que a dona de teste vê Pedidos, Menu e Horário, e que quem não está na lista não
encontra a loja nem no início, nem nas Sobremesas, nem na pesquisa. A loja aparece no painel
admin. Fiz o site de oferta seguindo o manual inteiro: referências, sistema de desenho, prompt
longo, construção, segunda ronda e fiscal. Está publicado em https://baresi.boraguarda.com/,
escondido do Google, com um filme de 13 segundos feito só com as fotos dela, os bolos com as
descrições dela, a parte das festas, a história do espaço novo com a frase da fé, o "em breve"
do pastel, do café e da mesa, cinco comentários verdadeiros com nome e inicial, a galeria, as
duas portas iguais (app e site) e o Livro de Reclamações. A nota do fiscal passou de 76 para 92
em 100, sem defeitos graves, e o site ganha ao Instagram dela no teste dos 3 segundos. O vídeo
toca sozinho no telemóvel. Deixei o pacote pronto para a Claude.ai mandar à Shirley, com o texto,
as contas, os passos, as capturas e a lista do que falta pedir.

**Falta isto.** O pedido de teste em dinheiro não foi feito: enquanto a loja está "em breve", a
app não deixa finalizar, e para tirar o "em breve" o servidor exige NIF, IBAN e os outros dados
fiscais, que esta missão não deixa escrever. Não forcei por fora da app. Não há nenhum pedido na
loja e nada ficou a dever. A edição da loja como administrador não ficou provada com captura,
porque não tenho sessão de administrador neste navegador; a loja aparece na lista do painel.
O logótipo só existe a 150 por 150 (o maior que o Instagram mostra sem sessão). O unicórnio
"Maria Liz" ficou de fora porque é uma publicação antiga que não se vê sem sessão.

**Erros que encontrei.** Primeiro: na app web, logo depois de entrar com a conta, a loja
escondida mostra o menu vazio, e o painel da dona mostra "ainda não existem produtos"; só depois
de recarregar a página é que os produtos aparecem. Afeta todas as lojas escondidas, incluindo a
Rêgo. Não corrigi; no pacote mandei recarregar. Segundo: publicar um site de parceiro a partir da
pasta principal do bora-site leva junto a função do site principal (a página /baixar). Na Baresi
já publiquei sem ela; o programa da Rêgo tem o mesmo defeito. Terceiro, só para saber: enquanto eu
trabalhava, outra sessão mudou os nomes e as categorias dos produtos e a categoria da loja para
"festas"; as fotos ficaram intactas.

**Próximo passo.** A Claude.ai manda o pacote à Shirley e pede-lhe os preços de balcão, a lista
com o pastel e os tamanhos dos bolos, a morada e o horário, o número da loja e se é Baresi ou
Barese. Quando ela preencher os dados fiscais no painel, faz-se o pedido de teste em dinheiro.
