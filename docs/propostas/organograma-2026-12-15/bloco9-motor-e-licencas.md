# Bloco 9 — motor automático, troca de motor por voz, Dipsy igual aos outros, caixa de licenças

Missão `organograma-agentes-2026-12-15`, pedido da Claude.ai às 16:00. Estado a 15/12 ~16:55:

- **Feito nesta sessão:** B (CEO-AI escolhe o `model` de cada subagente; tabela em `.claude/skills/ceo-ai/SKILL.md`
  §2.4 e no `CLAUDE.md` §4) e a página `portaria-danilo` (substitutos da Claude.ai = Muse, Hermes, Dipsy).
- **Por fazer (este documento é o desenho):** A, C, D, E. Motivos: A mexe nos combos do OmniRoute e nos robôs que
  falam com clientes (atendimento nunca pode parar: precisa de janela e prova com tráfego real); C e E precisam de
  tabela nova e de botões no Telegram (migração = Claude.ai, regra de 14/12); D precisa de uma chave paga da
  Anthropic com teto (dinheiro = "autorizo" do Danilo).

## A) Motor automático do lado da API (Hermes, robôs, Dipsy)

Ideia copiada (não instalar) de alexei-led/claude-router, jdogresorg/claude-model-router e do complexity_router do
LiteLLM: um classificador barato antes de cada pedido.

1. `classificar(pedido) -> micro | baixo | medio | alto` em Haiku 5.5, `max_tokens` 5, cache do prompt fixo.
   Regras duras antes do modelo (sem gastar): texto < 200 caracteres e sem palavras de dinheiro/reclamação = micro;
   palavras de reclamação, dinheiro, zanga = medio no mínimo (a mesma lista de `voz-cerebro/motor.ts`).
2. Mapa: micro = Haiku 5.5 esforço baixo; baixo = Haiku 5.5 esforço alto; medio = Sonnet 5.5; alto = Opus 5.5
   (teto global 0,50 USD/dia, motivo gravado). Fable 5.2 só com `[MOTOR: fable - motivo]` escrito pela Claude.ai.
3. Falhou (erro, recusa, resposta vazia): sobe UM degrau e nunca repete o mesmo motor no mesmo pedido.
4. Onde encaixa: no porteiro do OmniRoute (`/porteiro`, já decide por `ia_robos_regra` e `ia_claude_pode`) como um
   combo novo `auto`; os perfis que hoje usam `ronda`/`agentes` passam a `auto` um de cada vez, começando pelos
   internos (classe `interno`), e só depois a classe `pessoas`.
5. Medir: `ia_gastos.perfil = 'auto:<degrau>'` e uma coluna (ou o campo `erro`) com o degrau pedido; poupança =
   custo real vs custo se tivesse ido ao motor fixo de antes. Prova pedida: 10 pedidos reais com custo antes/depois.

## C) Trocar o motor por voz / comando

- Valor único: `ia_motor_escolhido` (tabela própria, não `platform_settings`, porque a trava trata essa tabela como
  dinheiro): `alvo` (hermes, dipsy, muse, robos), `motor` (auto, haiku, sonnet, opus, fable), `quem`, `quando`.
- Telegram do Emerson e do Dipsy: comando `/motor <opus|sonnet|haiku|fable|auto>` grava a linha e responde
  "Motor do Hermes: sonnet (até mudares)". Só o chat do Danilo é aceite.
- Muse: ferramenta `motor_mudar(alvo, motor)` no cortex-mcp (mesmo escopo "fora"), que grava a mesma tabela.
- Crédito a zero: o porteiro já sabe (`ia_racao`); Dipsy volta ao motor da DeepSeek, Hermes passa só o atendimento
  ao Gemini Flash grátis; uma mensagem no Telegram "Resposta de dinheiro".

## D) Dipsy igual aos outros

- Chave de API própria do Dipsy com teto diário (pedido do Danilo de 01/11): é dinheiro → espera "autorizo".
- Córtex: o cortex-mcp já reconhece um cliente OAuth com nome `dipsy`/`deepseek` como `dipsy` e dá-lhe o escopo
  "fora" (despacho, skills, leitura sem páginas privadas). Falta o Dipsy registar-se como conector MCP remoto.
- "Output token limit reached… manda continue": continuação automática no `dsh` (reenviar "continua" até 3 vezes
  quando a última resposta acaba nesse aviso). Mexe no plugin `dsh-bora` do PC.

## E) Caixa única de licenças

Tabela `licencas` (proposta de migração em `licencas.sql` ao lado) + botões Permitir/Negar no Telegram do Danilo
(o mesmo bot do botão "Resposta de dinheiro", mas outro tipo). Quem pede: muse, hermes, dipsy, claude-ai. Registo
imutável de quem pediu, o quê, quando, a resposta e quando. Dinheiro, preços e comissões continuam só no botão de
dinheiro. Prova pedida: um pedido que chega ao Telegram e volta com a resposta gravada.
