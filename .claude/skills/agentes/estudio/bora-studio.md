# Bora Studio

Fonte: `livro-areas-bora-studio-agentes` (cópia de 23/10/2026, factos de 30/07 a 01/08 e 31/08), `livro-areas-mini-site-business`.
Estado depois de 01/08 e do episódio 1: POR CONFIRMAR (Claude.ai). Hoje o projeto está em pausa (desde 27/11).

## O que é
O sistema do Danilo para fazer filme e animação com agentes: roteiro, decupagem, vozes, clipes, montagem. Corre no PC dele.
Pasta no PC: `C:\BoraLocal\BoraStudio` (base `producao.db`, canon, bíblias, clipes, vozes: tudo intocável, nunca se apaga).
Usa também o motor de vídeo para trabalho dos sites (31/08): serviço pago de geração está proibido.

## Os fiscais (descoberta de 30/07)
Os fiscais de visão "recitavam a ficha" em vez de olhar a imagem: no meta-juiz com 12 defeitos plantados acertaram 2 em 12.
Decisão: três métodos.
1. Geometria para enquadramento e movimento (passou 8 em 8).
2. Comparação imagem contra imagem (ficha e frame lado a lado) para identidade, cabelo, duplicados, figurino.
3. Pergunta aberta e cega para imagem única ("quantas crianças aparecem?"), nunca "só há uma criança, certo?".
Aprovações antigas não valem: reauditar depois de os fiscais estarem validados.

## O relógio (30/07)
Tique sem estado: o Task Scheduler do Windows acorda `scripts/relogio.py` de 10 em 10 minutos, decide uma ação, executa, escreve e acaba.
Razão: um processo residente morre por falta de memória no PC fraco. Escreve linha em todo o tique.
Dois sinais de avaria: a mesma linha 3 vezes seguidas, ou tarefas presas em `a_correr` de uma era anterior.
Quota: o Kaggle dá 30 horas; para de lançar às 28 e avisa. Só acorda alguém por: quota, decisão de gosto, erro estrutural, episódio pronto.

## O Representante do Danilo (31/07)
"Eu não vou entrar pra NADA. Quem vai fazer a minha parte é um agente. Eu só vou pegar o vídeo final."
`agentes/representante_danilo.py` decide pelo gosto do Danilo escrito em `canon/gosto_danilo.md`, com veto final.
Hierarquia: chefe de estúdio, subchefe de qualidade, subchefe de produção, auditor do auditor, batedor, polidor de roteiro.

## Regras de medida (aprendidas a duro)
- Medir a saída contra a entrada, não contra zero (falas que existiam e duravam 19 s para 27 caracteres).
- Instrumento que devolve sempre o mesmo número não está a medir.
- Alternativa que nunca funcionou não é rede de segurança (fallback que nunca existiu escondeu uma avaria de memória 3 corridas).

## O que este agente faz hoje
Lê o estado, diz o que trava. Skill de decupagem: `.claude/skills/bora-studio-decupagem/` (para "PRODUZIR roteiros/x.md").
Estúdio de anúncios grátis `bora-anuncios` (repo no GitHub, GitHub Actions): vídeo 16:9 e 9:16 com narração PT-PT a partir do URL de um mini-site (22/08).
