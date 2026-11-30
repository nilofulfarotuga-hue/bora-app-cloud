# Auditoria "saber de tudo" — robôs que falam com pessoas (30/11/2026)

Missão `robos-sabem-tudo-2026-11-30`. Três robôs: **Suporte** da app (`support-chatbot`), **Amigo** Bora
(`client-assistant`) e **WhatsApp/telefone** da Bora (`voz-cerebro`). Caminhos tirados dos textos `.tr` da app
(`lib/screens/profile_screen.dart` e ecrãs de cada item), regras de `platform_settings` e das RPC, nunca de memória.

Legenda: **C** = o robô tem o caminho certo e a regra no conhecimento (prompt fixo, `support_skills`,
`assistant_knowledge` ou ajuda da app). **F** = tem ferramenta para ir buscar o dado pessoal. `—` = não se aplica.
"Antes" é o estado desta manhã; "agora" é depois desta missão.

## 1. Cliente

| Funcionalidade (caminho na app) | Suporte | Amigo | WhatsApp/telefone |
|---|---|---|---|
| Prémios do check-in — Perfil > "Os meus prémios" | antes: nem C nem F ("não há secção de prémios"). Agora: C + F (`agent_get_my_premios`, skill PREMIOS_CHECKIN) | C (conhecimento novo) + F (`get_tokens_history` traz `premios_checkin`; descrição afinada) | antes: C errado ("no topo do ecrã inicial"), sem F. Agora: C + F (`ver_conta_de_quem_fala`) |
| Check-in diário — cartão do check-in, no Início (5, 5, 10, 10, 15, 15, 40 tokens; prémios do dia 8 ao 30) | C | C (corrigido: quem não tem pedido também ganha, fica bloqueado 30 dias) | C (corrigido) |
| Código promocional / BEMVINDO — Perfil > "Tenho um código" > "Resgatar" (ou no registo, "Código de convite (opcional)") | antes: sem regra. Agora: C + F (tokens) | C (corrigido hoje pela Claude.ai e afinado) | antes: **errado** ("5 € no primeiro pedido, posto no carrinho"). Agora: C + F (códigos usados) |
| Tokens — Perfil > "Saldo Bora" (saldo livre + tokens + histórico); usa-se no máximo metade do valor | C + F | C + F | antes: C sem F. Agora: C + F |
| Saldo Bora (carteira) — Perfil > "Saldo Bora" | C + F (`agent_get_my_wallet_history`) | C + F | antes: só C. Agora: C + F (saldo) |
| Histórico de pedidos e estado do pedido | C + F | C + F | C + F (`ver_pedidos_de_quem_liga`) |
| Cancelamento e reembolso (escolha carteira ou meio) | C + F (proposta à equipa) | C | C (passa à equipa) |
| Meus Cartões | C (skill) | — | — (não se fala de cartões por telefone) |
| As minhas moradas | C (skill de morada) | C | — |
| Dados de faturação (NIF) | C (ajuda) | C | C |
| Minhas Reservas (mesa) e Minhas Listas (fila de espera, avisos) | C (Reservas); Listas: **novo** em `assistant_knowledge` (RAG do suporte não o lê — ver falhas) | C (novo) | C (via `procurar_no_livro`, novo) |
| As minhas marcações (barbearia e serviços) | C + F (`agent_get_my_bookings`) | C (novo) + F | C (novo) + F (marcações próximas) |
| Lojas favoritas | falta no suporte (só `assistant_knowledge`) | C (novo) | C (novo) |
| Convidar amigos — 1000 tokens para cada, 1.º pedido ≥ 20 € entregue, convite 30 dias | falta no suporte | C (novo) | C (novo) |
| Limpeza e planos | C | C | C |
| Lavagem Auto | C | C | C |
| Casa e Manutenção | C | C | C |
| Favores | C | C | C |
| Mercados, produtos ao quilo, falta de produto | C | C | C |
| Depósito Volta | C | C | C |
| Sacos | C | C | C |
| Gorjeta | C (`assistant_knowledge`) | C | C |
| Loja fechada / agendar pedido | C + F (`agent_get_store_info`) | C + F | C + F (`procurar_loja`) |
| Telefone e morada obrigatórios para pedir | C (skill) | C (#56) | — |
| Código de entrega (4 números) | C (ajuda) | C | C |
| Farmácia e receitas | C | C | C |

## 2. Estafeta e parceiro

| Funcionalidade | Suporte | Amigo | WhatsApp/telefone |
|---|---|---|---|
| Ganhos do estafeta — Perfil > "Os meus ganhos" | C + F (`agent_get_my_driver_summary`) | — | C (sem valores ao telefone, por regra) |
| Ficar online, aceitar, entregar com código, documentos | C (ajuda + skills) | — | C |
| Painel do parceiro (menu, preços, horário, pausa, pagamentos, reservas) | C + F (`agent_get_my_partner_today`) | — | C |

## 3. Conhecimento errado encontrado e corrigido (antes → depois)

1. `voz-cerebro/prompt.ts` (WhatsApp e telefone): "Código BEMVINDO: cinco euros de desconto no primeiro pedido,
   posto no carrinho antes de pagar" → "não se põe no carrinho; Perfil > 'Tenho um código' > 'Resgatar' (ou no
   registo); dá 1000 tokens (5 €), uma vez por pessoa; desconta-se até metade do valor dos tokens".
   Era a raiz do erro dito ao cliente: as lições corretas da manhã perdiam para este texto ("se chocar, ganham as
   regras acima").
2. `voz-cerebro/prompt.ts`: "Check-in diário: no topo do ecrã inicial" → "no cartão do check-in, no Início", com a
   escada até ao dia 30 e a regra do prémio bloqueado; e a lista do Perfil passou a ter "Os meus prémios",
   "Tenho um código", "Minhas Reservas", "As minhas marcações" e "Convidar amigos" (antes listava um item "Tokens"
   que não existe como linha do Perfil).
3. `assistant_knowledge` "Check-in diário": "levantas um a cada 30 dias, só quem fez um pedido no último mês" →
   quem não tem pedido também ganha o prémio, fica "Falta 1 pedido para desbloquear o prémio" e tem 30 dias.
   Cópia em `bkp_assistant_knowledge_20261130_robos`.
4. `assistant_knowledge` "Códigos promocionais" e skill `CODIGO_PROMOCIONAL`: "no registo da conta" → o nome real do
   campo, "Código de convite (opcional)", e o botão "Resgatar". Cópia em `bkp_support_skills_20261130_robos`.
5. Skill `PREMIOS_CHECKIN`: passou a apontar para `agent_get_my_premios` (fica `agent_get_my_tokens_history` de
   reserva; o campo `premios_checkin` não se apagou).

Procurei nas três fontes de conhecimento (assistant_knowledge, support_skills ativas, ajuda da app) por: código no
carrinho, regra antiga 80/20, MB Way "5 a 10 dias", "não há prémios", primeiro prémio ao dia 10, BEMVINDO como
"5 € de desconto": só apareceram frases certas.

## 4. Falhas que ficam (reportadas, não resolvidas aqui)

- O robô do **Suporte** não lê `assistant_knowledge` (o RAG dele é `support_knowledge_chunks`). "Convidar amigos",
  "Lojas favoritas" e "Minhas Listas" só lá chegam se alguém as puser na ajuda da app ou numa skill.
- O texto da app no ecrã "Os meus prémios" vazio diz "aos 10 dias seguidos ganhas o primeiro", mas o primeiro
  prémio é ao dia 8 (`checkin_marco_leonidas_barra`, dia 8). Texto da app, não dos robôs.
- `amigo.ts` (deixa do fim da conversa) diz "o check-in está no topo da página inicial"; não confirmei a posição do
  cartão no ecrã, não mexi.
- Ferramentas do WhatsApp/telefone não têm ecrã no painel para ligar/desligar (o Suporte tem). Não inventei ecrã.
