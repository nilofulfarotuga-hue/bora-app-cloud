# Baresi Pastelaria — pacote pronto para a Claude.ai mandar (03/12/2026)

Quem envia é a Claude.ai, à Shirley. O Claude Code não mandou nada a ninguém.

## O que mandar (texto curto, PT-PT)

Olá, Shirley! A loja da Baresi já está montada na Bora, com as fotos dos seus bolos, e só está
visível para si enquanto não disser que está tudo bem.

Para ver como cliente:
1. Abra https://app.boraguarda.com (ou a app Bora no telemóvel) e toque em "Sou Cliente".
2. Em baixo, "Perfil" › "Entrar ou criar conta": baresicliente@bora.app, palavra-passe 123456.
3. Depois de entrar, recarregue a página (ou feche e volte a abrir a app). Na página inicial
   aparece "Baresi Pastelaria · Em breve"; toque para ver os bolos, doces e salgados.

Para ver como pastelaria (o seu painel):
1. Abra https://app.boraguarda.com e toque em "Sou Parceiro".
2. Entre com baresiteste@bora.app, palavra-passe 123456, e recarregue a página.
3. Na barra de baixo: "Pedidos" (encomendas e o botão para pausar a loja), "Menu" (produtos,
   fotos e preços) e "Loja" › "Horários de funcionamento".

Os preços que lá estão são provisórios, só para ver a loja. Quando nos mandar os seus preços de
balcão, trocamos tudo.

Também fizemos um site de oferta para a Baresi, com o filme dos seus bolos e os comentários das
suas clientes: https://baresi.boraguarda.com/ (ainda escondido do Google, só para ver).

## Capturas (conferidas: abrem, PNG, Storage público `restaurant-assets`)
- App, página inicial com a Baresi: https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/restaurant-assets/baresi-pastelaria-guarda/pacote_app_inicio-1796336846058.png
- App, loja da Baresi (topo): https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/restaurant-assets/baresi-pastelaria-guarda/pacote_app_loja-1796336846952.png
- App, loja da Baresi (doces e salgados): https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/restaurant-assets/baresi-pastelaria-guarda/pacote_app_loja_produtos-1796336847762.png
- App, painel da pastelaria (Menu): https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/restaurant-assets/baresi-pastelaria-guarda/pacote_app_painel-1796336848428.png
- Site, telemóvel: https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/restaurant-assets/baresi-pastelaria-guarda/pacote_site_telemovel-1796336849052.png
- Site, computador: https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/restaurant-assets/baresi-pastelaria-guarda/pacote_site_computador-1796336850119.png

O site já está publicado (não é preciso publicar antes de mandar o link).

## O que falta pedir à Shirley
1. Os preços de balcão de cada produto (hoje são provisórios).
2. A lista do que vai vender: o pastel brasileiro e os tamanhos dos bolos (fatia, inteiro, por
   pessoas), e o que é só por encomenda.
3. A morada da loja e o horário (a loja está com "morada a confirmar", ponto no centro da Guarda
   e horário de exemplo 09:00–22:00 todos os dias).
4. O número da loja (para o WhatsApp e para o botão de contacto no site).
5. Confirmar o nome: "Baresi" (como no logótipo) ou "Barese" (como escreve nas legendas). O site
   e a loja usam "Baresi".
6. Os dados fiscais para abrir a loja (nome legal, NIF, IBAN, data de nascimento e a
   autocertificação) — preenche-os ela no painel; sem isso o servidor não deixa tirar o "em breve".

## Notas para a Claude.ai (não vão à Shirley)
- Contas de teste: as duas com senha 123456, criadas como as da Rêgo. A baresiteste é a dona da
  loja (`restaurants.user_id` e `email`); troca-se pelo email dela no painel admin quando aprovar.
- **Pedido de teste em dinheiro NÃO foi feito.** Com `coming_soon = true` a app não deixa
  finalizar ("Esta loja ainda está a ser preparada"). Desligar o "em breve" é recusado pelo
  servidor (`fn_conformidade_abrir_loja_parceira`: faltam nome legal, NIF, IBAN, data de
  nascimento e autocertificação) e a missão proíbe escrever dados fiscais. Não forcei por fora
  da app. 0 pedidos na loja, nada a dever. A Rêgo deu para testar porque tinha `coming_soon = false`.
- **Erro da app encontrado:** na web, logo depois de entrar, a loja escondida mostra "Menu
  indisponível" (e o painel do parceiro mostra "Ainda não existem produtos"); só aparece depois
  de recarregar. Por isso o texto acima manda recarregar. Também afeta a Rêgo e as outras lojas
  escondidas. Está no e2e_log (`2c-erro-menu-vazio-apos-login`) — não corrigi.
- O contrato do parceiro NÃO foi aceite em nome dela: no navegador de prova o pedido de termos
  respondia "nada pendente". SELECT: 0 aceitações, `dsa_self_certified_at` nulo. Quando ela
  entrar, vai ver o contrato e aceita ela.
- Durante a missão a loja foi editada também por outra sessão (às 21:52 os produtos passaram a
  "Fatia de Bolo de …", categorias "Bolos à fatia (na hora)", "Para festa (encomenda)" e a loja
  passou para a categoria "festas"). As fotos ficaram intactas.
- Fotos: só do Instagram dela, abertas como visitante. Sem sessão o Instagram só mostra as 12
  publicações mais recentes (12/11 a 03/12): o unicórnio "Maria Liz" e o naked cake antigo não
  se viam; para o casamento usei o naked cake com rosas de 17/11. Logótipo só a 150×150 (o maior
  que o Instagram mostra sem sessão) — pedir-lhe o ficheiro do logótipo em grande.
- Comentários no site: Maria N., Ana G., Jennyffer S., Denise K. e Kalita R. — nomes lidos no
  perfil público de cada uma, palavras tal e qual (só se tiraram os emojis).
- "Em breve no espaço" (pastel brasileiro, café, mesa para comer na hora) vem do que o Danilo
  contou; está marcado "em breve" no site.
