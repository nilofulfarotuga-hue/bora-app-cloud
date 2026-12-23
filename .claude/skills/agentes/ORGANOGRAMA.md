# Organograma dos agentes do Bora (15/12/2026)

Missão `organograma-agentes-2026-12-15`. Fonte: páginas do livro `organograma-agentes-2026-12-15` (v2),
`portaria-danilo`, `quem-decide-o-que`, `regras-do-danilo`, `bora-numa-pagina`; tabela `agentes_estado`
(teto e substituto). Este ficheiro é a tabela que todas as pastas `agentes/<agente>/` seguem.

## Quem manda

0. **Danilo** — dono. Dinheiro, preços, comissões, ganhos, Stripe, banir, mensagens no nome dele.
1. **Claude.ai** — diretora-geral e porta única (o Danilo só fala com ela). Decide o que não é dinheiro,
   escreve missões, aprova, responde às perguntas do Hermes, recebe o Fiscal.
2. **Emerson / Hermes** (VPS 24 h) — diretor de operações. Só reparte e cobra; não executa.
3. **Claude Code** (PC + nuvem) — diretor técnico. Todo o código passa por aqui (orquestrador CEO-AI).
4. **Muse** (Meta) — chefe do marketing: Instagram, Facebook, anúncios Meta, WhatsApp da Bora.
5. **Fiscal** — auditor independente; responde à Claude.ai, nunca ao Emerson.

## Regra de motor (bloco 3)

Haiku 5.5 por defeito. Sonnet 5.5 só para conversar com pessoas em casos difíceis (reclamação, dinheiro,
pessoa zangada), negociar, escrever para vender ou diagnosticar. Opus 5.5 nos robôs nunca por defeito: só por
escalada com motivo registado, teto global de 0,50 USD/dia. Fable nunca na API. Crédito a zero: só a classe
"pessoas" do atendimento passa ao Gemini Flash grátis; os outros param e esperam.

## Tabela

Teto em EUR/dia (`agentes_estado.teto_dia_eur`). Soma dos ativos = 4,00 €, dos quais 1,00 € do atendimento;
a ração total é 6,50 USD/dia com 50% reservado aos robôs que falam com pessoas (`ia_racao`).

| Agente | Cargo | Chefe | Motor | Teto | Substituto |
|---|---|---|---|---|---|
| emerson | diretor de operações (reparte e cobra) | Claude.ai | Haiku; Sonnet só na conversa com Danilo/Claude.ai | 0,40 | despacho por tabela |
| atendimento | chefe do atendimento, dono da experiência do cliente | Emerson | Haiku → Sonnet em reclamação/dinheiro/zanga | 1,00 | torre (Haiku; crédito a zero → Gemini grátis) |
| torre | pedidos e estafetas a tempo, chefe da cidade Guarda | Emerson | Haiku | 0,30 | atendimento |
| apoio-estafeta | apoio aos estafetas na rua (tipo Jhow do iFood) | Emerson | Haiku → Sonnet com estafeta zangado ou dinheiro | 0,20 | torre |
| recrutador | candidatos, documentos, fila de espera, pausas | Emerson | Haiku | 0,10 | gestor-servicos |
| gestor-parceiros | ciclo de vida das lojas e mentor de restaurantes (tipo Cris do iFood) | Emerson | Haiku → Sonnet a negociar | 0,20 | atendimento |
| mercados | catálogo não-parceiro, talão, peso variável | Emerson | Haiku | 0,10 | gestor-parceiros |
| gestor-servicos | limpeza, lavagem, reservas, Casa & Manutenção, TVDE | Emerson | Haiku | 0,10 | recrutador |
| vendedor | prospeção de parceiros (regra 09/12) | Emerson | Haiku → Sonnet a escrever para vender | 0,10 | vendedor-servicos |
| cobrador | FINANCEIRO: fecho semanal, custos, contabilista | Claude.ai | Haiku (contas em SQL; o modelo só resume) | 0,15 | crescimento |
| burocracia | apoios, papelada e prazos oficiais | cobrador | Haiku | 0,05 | cobrador |
| crescimento | números do negócio e metas dos 30 dias | Claude.ai | Haiku | 0,10 | cobrador |
| fiscal | AUDITOR independente + risco/fraude | Claude.ai | Haiku | 0,20 | seguranca |
| seguranca | segredos, acessos, RGPD | Claude Code | Haiku | 0,10 | zelador |
| zelador | disco, memória, processos e cópias da VPS | Claude Code | Haiku | 0,05 | seguranca |
| engenheiro | consertar e testar (app, painel, CI) | Claude Code | Haiku → Sonnet a diagnosticar | 0,20 | opencode-go (só consertos pequenos; publicar espera) |
| lancamentos | publicar nas 3 (Play, Apple, web) | Claude Code | Haiku | 0,05 | engenheiro |
| redes | calendário das redes (braço do Muse) | Muse | Haiku | 0,10 | designer |
| designer | arte das redes, sites e impressos (braço do Muse) | Muse | Haiku | 0,10 | redes |
| vendedor-servicos | vende sites, presença digital e assessoria | Claude.ai | Haiku → Sonnet a negociar/vender | 0,10 | vendedor |
| arquiteto-sites | constrói e vigia os sites publicados | Claude.ai | Haiku → Sonnet a escrever para vender | 0,10 | engenheiro |
| gestor-em-dia | dono do produto da app Em Dia | Claude.ai | Haiku | 0,05 | vendedor-servicos |
| loja-online | Loja Online do Bora e Mimo Patudo | Claude.ai | Haiku | 0,05 | vendedor-servicos |
| estudio | liga o Bora Studio ao organograma (PC) | Claude.ai | Haiku | 0,05 | designer |
| batedor | radar de IA (domingos 10 h) | Claude.ai | Haiku | 0,05 | crescimento |
| contratador | RH: vaga com motivo medido, entrevista de 20 provas, skills, estágio em sombra, recomenda (a Claude.ai aprova) — vaga por preencher (23/12/2026, predio-bora) | Claude.ai | Haiku (contas em SQL) | 0,05 | Claude.ai |

Arquivados (sem pasta nova): agenda, assinaturas, critico, escriba, gestor-clientes, qualidade. Trader desligado.

## Substitutos (bloco 5)

Um agente que passa o teto ou falha 3 vezes seguidas: a tarefa vai ao substituto (o `emerson.py` faz isto
sozinho desde 15/12), que lê a pasta do substituído e só faz o que está autorizado; senão suspende e escala.
Nunca improvisa em dinheiro, pedidos ou dados pessoais.

## Onde vive

- Repo: `.claude/skills/agentes/<agente>/SKILL.md` + ficheiros de referência (uma skill por ficheiro).
- VPS: `/opt/data/skills-agentes/<agente>/` (mesmo texto) e a alma `/opt/data/profiles/<agente>/SOUL.md`
  aponta para lá e para `/opt/data/CADERNO-COMUM.md`.

Prédio (23/12/2026, missão predio-bora): andar, chefe de andar, fonte do sinal e fase (vaga/entrevista/estagio/contratado/suspenso/saiu) vivem em `agentes_estado` (migração b1) e no painel `/admin/predio`; a lista dos andares está na página `predio-bora-2026-12-23` do livro e em `lib/models/predio_bora_model.dart`.
