# Relatório — missão fecho-tudo-2026-12-07

Porta: Claude Code na nuvem, modo automático. Registo passo a passo no `e2e_log` (fluxo e run_id `fecho-tudo-2026-12-07`).
Ramo de integração: `ai/2026-12-07-fecho-tudo`. O bloco H (passos do PC) ficou com a sessão do Claude Code no PC, por ordem do Danilo às 21:19.

## O que se fez

A (cara nova do cliente): o desenho aprovado foi levado para os ecrãs Início, Loja, Carrinho e Acompanhar, com tema claro e escuro e títulos em Space Grotesk. Tudo fica atrás do interruptor `feature_cara_nova_cliente`, criado desligado e com botão no painel. As categorias continuam iguais às da v2. Há um só laranja por ecrã. O "+" continua a abrir a ficha quando o produto tem opções, e os tokens continuam no máximo a metade. A faixa "Chega a horas" e o "Pedir em grupo" só aparecem com os interruptores deles. Foram 34 testes novos e fotos de cada ecrã (e2e_log 25382, 25383, 25443 a 25447).

B (acerto da compra de mercado): o servidor já tinha as 4 migrações de 07/12 e as Edge Functions iguais. O patch do PC (página `patch-acerto-compra-mercado-2026-12-07`) foi trazido aos pedaços, com o md5 de cada pedaço, do gz e do patch conferidos, e aplicado no ramo. Assim entram o quadro do acerto para o cliente (detalhe e acompanhamento do pedido) e a secção no painel. O ficheiro `20261207130000_acerto_compra_mercado.sql` não entrou: repetia as migrações que já estão no servidor e trazia uma versão mais velha da conta. Por ter nome mais recente, uma aplicação futura do repo ia pôr a conta velha por cima da nova (e2e_log 25441).

C (segurança, fase 1): as lojas passam a ler só colunas escritas, e o privado sai por funções guardadas. `order_driver_reimbursement` fechada à API. Os e-mails de admin saíram do notify-driver (v56). A fase 2 (fechar as colunas na base) está pronta em `PROPOSTA_20261207_seguranca_lojas_fase2_fechar_colunas.sql`, mas só se aplica quando a app nova estiver nas lojas e a versão mínima subir (e2e_log 25390, 25399, 25431, 25432).

D (dinheiro): extratos com o valor do reembolso (D1). Alerta de preço do catálogo conferido e aplicado (D2). B14/B15 já estavam iguais (D3). D1b, com o autorizo do Danilo de 07/12: os dois botões "pagar talão" do painel pagam o valor do reembolso e não o talão inteiro. md5 antes c149f3a9/13a2fd12, depois 863c467e/ad9021d0, e não havia nenhum talão real pendente (e2e_log 25392 a 25396, 25426, 25430).

E (estafeta e parceiro): um aparelho só tem um dono de push token. A chamada ao parceiro vai para os aparelhos da equipa da loja (notify-partner). A causa das ofertas recusadas 3 a 8 s depois de tocar foi encontrada e corrigida (e2e_log 25380, 25398, 25427).

F (leve): as secções da loja repetem a 1 s, 2 s e 4 s e mostram "Tentar de novo". O realtime ficou limpo (e2e_log 25368, 25369).

G (repo = servidor): há agora um ficheiro de migração para cada migração aplicada em produção desde 03/12, e o código das Edge Functions veio do servidor.

## Publicação

O pedido de revisão 133 (https://github.com/nilofulfarotuga-hue/bora-app-cloud/pull/133) foi juntado ao ramo autonomous-night-2026-04-29 no commit 68c85366, depois de todos os testes ficarem verdes. Web: o deploy no Cloudflare Pages correu bem (corrida 47941396467). Android: o AAB subiu para o Closed Testing (alpha) e o autoteste dos 3 perfis no emulador passou (corrida 47941396489). iPhone: a parte A (compilar e correr no simulador, com a varredura de ecrãs) e a parte B (IPA assinado enviado ao App Store Connect) correram bem (corrida 47941396631). O versionCode foi subido pelo CI, sem mexer à mão. Uma tentativa de cancelar uma corrida velha do iPhone, para libertar a fila, foi negada pelo modo automático; ficou registada em docs/TRANCAS.md e esperou-se a fila.

## Ligado

feature_cara_nova_cliente ficou ligado a 08/12/2026 às 00:59 UTC. O SELECT feito depois mostra value=true (e2e_log 25623). Só aparece nas versões que já têm o código novo; as versões antigas ignoram o interruptor. Continuam desligados, como manda a missão: a segurança fase 2 (espera a app nova e a versão mínima), a chamada ao estafeta aos 30 min, o cartão de fidelidade, o robô de WhatsApp da loja e o alerta crítico do iPhone.

## Fica só para o Danilo

- Cartão.
- Senha SIP da Zadarma.
- Código de login da Apple Developer.

Nenhum destes foi escrito em lado nenhum.

## Achados (reportados, não corrigidos)

1. Ficam no repo 9 ficheiros de migração com versão que não existe em produção, já superados pelas versões reais (e2e_log 25425).
2. Ainda há e-mails de admin fixos em `notify-client:40`, em `dispatch-engine:309` (zona protegida) e dentro de `is_admin()` (e2e_log 25433).
3. `products.preco_balcao_real*` continua público (fora do pedido).
4. A loja `leonidas-guarda` não tem dono gravado.
5. O chat id do Telegram do Danilo está no código da `resposta-dinheiro` (e em mais de 20 ficheiros).
6. O aviso de oferta do estafeta fecha cedo porque o relógio do telemóvel está ~54 s adiantado. É dedução: precisa de prova no PC ou no telemóvel.
7. E1 não foi reproduzido: foi o único pedido do estafeta por entregar, e precisa do PC (e2e_log 25428).
8. O código de entrega (`OrderModel.deliveryCode`) lê o id do pedido como hexadecimal. Um pedido antigo com id de texto que não seja hexadecimal faria o ecrã de acompanhar dar erro, também na v2. Não mexi, porque é a zona que a sessão do PC está a consertar.
9. Segurança fase 2: espera pela app nova nas lojas e pela subida de `app_min_supported_version_code`.
