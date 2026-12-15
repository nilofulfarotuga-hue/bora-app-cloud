# O produto Em Dia

Fonte: `livro-areas-em-dia-app` (cópia de 15/11/2026) e `-parte2`, `digest-2026-09-21-em-dia-vender`,
`em-dia-play-classificacao-conteudo`. O que se passou depois de 15/11: POR CONFIRMAR (Claude.ai).

## O que é
App do Danilo, separada do Bora: assistente do trabalhador independente (recibos verdes, Segurança Social, IVA, IRS),
organizador do dinheiro que entra e sai, e o carro. Desde 17/09 cobre três perfis: recibos verdes, contrato e empresário.
Clone melhorado de MEI Fácil e Drivvo; concorrente direto em Portugal: o Artur (5 € por mês). Nome final: "Em Dia" (05/09).

## Decisões fechadas (05/09)
- Pro 3,49 € por mês ou 29,90 € por ano. Família/Frota 5,99 € por mês ou 49,90 € por ano.
- Assinatura dentro da app (Play Billing). Só Play Store por agora; iPhone ficou pela web (depois saiu na App Store, ver abaixo).
- Trial: primeiro mês com tudo aberto; a partir do 2.º mês limita (só o básico grátis).
- Mexer nestes preços é dinheiro: só com "autorizo" do Danilo.

## Estado conhecido (datas de cada fonte)
- 21/09: app na loja grátis, planos pagos desligados por interruptor (decisão D76) até haver produtos na Play. `regras_legais.planos_a_venda = 'nao'`.
- 21/09: Play com faixa interna (versionCode 39), sem produção, sem perfil de pagamentos, 0 subscrições. Falta o Danilo aceitar o contrato de pagamentos da Google.
- 29/09: publicada na App Store (iPhone). Link: https://apps.apple.com/pt/app/em-dia-recibos-e-impostos/id6814807320
- 01/10: ninguém de fora usa a app (só o Danilo e a Letícia). Utilizadores hoje: POR CONFIRMAR.
- 05/10: aviso no Telegram sempre que alguém cria conta (feito e provado nesse dia).
- Fecho de mês automático (cron dia 1) e pasta do contabilista no ar desde 21/09. Papéis públicos em `emdia.boraguarda.com`.
- Pendente de marca: logo, capturas com moldura, vídeo (precisavam do Gemini no Chrome).

## Armadilhas que já custaram tempo
- Revisor da loja: só cria conta quem está em `emails_convidados`; o revisor não entra. Antes de submeter: `registo_aberto = 'sim'` e conta de revisor que entre sem email.
- Questionário IARC da Play: "compras digitais = NAO" só é verdade enquanto as assinaturas estão desligadas. Quando abrirem: mudar para SIM, reenviar a classificação e rever a Segurança dos dados.
- Apple (22/09): site a dizer que o iPhone é só browser, planos anunciados que não estão à venda, privacidade a falar só da Google Play. Se foram corrigidos: POR CONFIRMAR.
- Finanças não têm API pública; banco por PSD2 exige licença; pagar contas dentro da app exige licença.
- Domínio: usa subdomínios de `boraguarda.com` (`emdia.`, `app.emdia.`, `admin.emdia.`); email `emdia@boraguarda.com`.

## Divulgação
Grupos de Facebook com o perfil do Danilo (autorização de 04/10, aceita o risco para o Em Dia): ver SKILL.md. Registo no `e2e_log`, fluxo `em-dia-grupos-fb`.
Vó Celeste (15/11): vídeos e página final com o link do Em Dia, só em Portugal, "app da mesma equipa" visível.
