# Decisões tomadas sem perguntar ao Danilo (modo noite)

Cada linha: data, missão, o que se decidiu, porquê. Decisões de dinheiro só com o "autorizo" dele (citado).

## 08/12/2026 — missão ferramentas-bora-2026-12-08 (Claude Code no PC)

- **AUTORIZO do Danilo, 08/12/2026 22:23** (resposta "Sim" à pergunta "Autoriza ligar os dois pagamentos quando a
  missão terminar: 5 tokens por minuto extra e 1,99 € pela hora?"). Valores autorizados, só estes: 1 minuto extra =
  5 tokens (+10 min = 50 tokens, +30 min = 150 tokens) e pacote de 60 minutos = 1,99 €. Ligar
  `pagar_tokens_on` e `pacote_on` só com os testes desses caminhos verdes; o pacote usa o caminho de pagamento que já
  existe (o mesmo do plano TVDE), sem mexer na conta Stripe, e testa-se só em modo de teste. Outros valores: travados
  (o servidor recusa qualquer outro preço e o painel não os deixa mudar).
- **Adendo do Danilo (22:20)**: pagamento com tokens; minutos grátis por conta e por dia: Professora 10, Tradutor voz
  natural (Gemini Live) 10, modo poupança ilimitado e grátis; quando acabam, 3 saídas por esta ordem: indicar um amigo
  (+20 min para os dois nesse dia, quando o amigo faz a 1.ª aula ou tradução; reaproveita o convite que já existe e os
  limites dele), usar tokens, comprar 1 hora; mais a linha "Faz um pedido no Bora e ganha tokens para mais aulas".
  Objetivo: chamar clientes, preços ao custo.
- **Conta Bora sem escrever**: aberto pelo Bora App, o link leva um bilhete de uso único (5 min) e a página entra
  sozinha. Fora da app: código de 6 números que o Bora App mostra em "Entrar noutro aparelho" (10 min), ou email e
  senha. Porquê: o Bora não tem entrada por SMS (as contas são email+senha) e SMS custa dinheiro; o código faz o papel
  da "entrada por telefone" sem escrever quase nada. A página guarda só uma chave aleatória (no servidor fica o sha256).
- **Definições numa tabela própria (`ferramentas_definicoes`) em vez de `platform_settings`**: o adendo pedia
  `platform_settings`, mas as travas não deixam criar chaves novas lá (só `admin_update_setting`, que exige sessão
  admin e só muda chaves que já existem). A tabela própria é o caminho que a memória manda (como `voz_definicoes`);
  o painel "Ferramentas" edita-as da mesma maneira e fica auditado. Os nomes pedidos ficaram: `pagar_tokens_on`,
  `pacote_on`.
- **Minutos comprados não caducam à meia-noite** (os grátis e os do convite sim): seria injusto pagar 1,99 € e perder
  o que sobrou no dia seguinte. Cada ligação ao Gemini conta no mínimo 60 s (como na v1).
- **"Metade dos tokens"**: `token_balance_max_use_pct` (50 %) aplica-se ao gastar tokens em minutos, como em qualquer
  gasto do cliente: para +10 min (50 tokens) a pessoa precisa de ter pelo menos 100.
- **Bónus do convite** vai para a ferramenta que o amigo usou primeiro (modo poupança conta como Tradutor voz natural),
  para os dois, nesse dia. Fica fora se o convite não contou no antifraude, se os dois partilham aparelho ou rede, ou
  se quem convida já chegou a `referral_max_pagos_mes_por_pessoa` bónus no mês. Um bónus por amigo, para sempre.
- **Modo poupança "ilimitado"**: por pessoa não há limite (0 = ilimitado); fica só um teto global de segurança de
  50 000 traduções por dia (todas as pessoas juntas) contra ataques. Custo medido: ~130 tokens do modelo por frase
  (gemini-3.5-flash-lite; o 2.5-flash-lite já não existe para contas novas).
- **Microfone dentro do Bora App**: a Professora e o Tradutor abrem num separador do navegador dentro da app (Chrome
  Custom Tab no Android, SFSafariViewController no iPhone), que deixam a página pedir o microfone; a WebView não. O Em
  Dia abre fora (é outra app).
- **Pacote numa função à parte (`ferramentas-pacote`)**, copiada do padrão do `tvde-plan-payment` (PaymentIntent
  isolado, chave de idempotência, ativa só depois de a Stripe dizer "succeeded", da mesma pessoa e do mesmo tipo).
  Não toca no webhook. Na web só MB Way (não precisa de formulário de cartão); cartão fica para o Bora App.
- **Desbloquear não apaga**: `ferramentas_bloqueios.ativo=false` (a trava recusa DELETE em produção).
- **Admin**: a página "Professora Bora (línguas)" foi substituída no menu por "Ferramentas (Professora, Tradutor,
  Em Dia)"; a página antiga abre-se lá dentro, num botão (alunos anónimos da v1).
