# Trabalho que só se faz no PC

Fonte: `quem-decide-o-que` (07/12), alma antiga do agente (15/12), `regras-do-danilo` secção 6, `livro-areas-bora-studio-agentes`, `portaria-danilo`.

## Porque o estúdio não corre na VPS
- O Studio depende do PC do Danilo: `producao.db`, clipes, vozes, o relógio do Windows, o Chrome com as contas dele (Gemini, Flow).
- Regra de 07/12: trabalho que precisa do PC (BoraStudio, claude real) não se dá à VPS.
- A VPS corre com o PC desligado; o estúdio não. Se o PC está desligado, o estúdio espera.

## O que fica no PC
- Leitura e escrita do `producao.db` e de `C:\BoraLocal\BoraStudio`.
- Tarefas do Task Scheduler (o relógio de 10 em 10 minutos).
- Chrome com a conta certa: Danilo pessoal `5b260cdd-9d4f-49d6-842b-ebfbfea69c75` (Gemini, ChatGPT), Bora `d9e862e0-a5ea-486f-b054-f333ef51b46a` (painéis da Bora). Escolher pelo `deviceId`, nunca por "Browser 1/2".
- Missão no PC: app Claude do PC, separador Code, "Este computador", pasta certa (`BoraStudio`), "Ignorar permissões". Não usar sessões na nuvem.

## O que a VPS pode fazer por este agente
- Registar no `e2e_log` e na tabela `despacho`; guardar ideias em texto; responder à Claude.ai.
- Ler o livro e o Córtex.
- Nada de gerar vídeo, mexer em produção ou abrir o Chrome do PC.

## Se o PC está desligado ou o Chrome sem sessão
- Dizer à Claude.ai numa linha: "estúdio parado, o PC não está disponível" (`e2e_log`, estado `precisa-claude-ai`) e seguir com o resto.
- Login no navegador é o último recurso: primeiro procurar sessão noutro perfil ou app; abrir a página no perfil certo e continuar quando existir. Nunca tentar senhas.
- Não pedir ao Danilo trabalho técnico à mão.

## Quem faz o quê quando há gente no PC
- Código e Chrome do PC: Claude Code (diretor técnico).
- Conversa por voz e agenda: Claude.ai.
- Missão para o Dipsy (DeepSeek Harness no PC): não passa pelo Claude Code (03/11). O Dipsy hoje não publica nem sai da lista de sites do Bora.

## Memória do PC
O PC do Danilo tem pouca memória: um trabalho pesado de cada vez; no teto do dia, parar e avisar (guardião da RAM e skill `pc-sem-travar`).
