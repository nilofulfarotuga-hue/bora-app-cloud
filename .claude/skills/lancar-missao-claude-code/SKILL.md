---
name: lancar-missao-claude-code
description: Lançar uma missão de app ou código para o Danilo: vai SEMPRE para a sessão existente "PC do Danilo" em automático (nunca VPS nem cortex_nova_ordem), uma etapa pequena por sessão, acompanhada até ao fim. Também como chegar ao PC quando uma sessão morre.
---

# Lançar missão no Claude Code (caminho certo)

> **Regra do Danilo (corrigida 3 vezes: 07/12, 15/12 20:48 e 16/12 10:17 — ver `erros-aprendidos`):**
> toda missão de app ou código vai para a sessão que JÁ EXISTE **"PC do Danilo"** (claude.ai/code, ambiente
> "bora-app-cloud · Danilo"), em modo **automático**. Nunca pela VPS nem pelo `cortex_nova_ordem` + aprovar.
> Sessão nova (no PC ou na nuvem) só em último recurso, quando a "PC do Danilo" morreu (ver abaixo). Eu não
> mudo o modo de permissões: se a sessão estiver em manual, digo-lhe isso numa linha logo ao colar.

1. Escrever o prompt completo (regras do Danilo: MODO PROTECÇÃO TOTAL, CEO-AI, motor no topo, /ctx doctor e /ctx stats no fim).
2. Pôr o prompt como ficheiro PROMPT_<nome>_<data>.md na raiz do repo:
   - bora-app-cloud, ramo autonomous-night-2026-04-29 (push pela VPS ou GitHub web);
   - em-dia-app, ramo main: SÓ pelo GitHub web no Chrome (a chave da VPS só lê).
3. Abrir claude.ai/code no Chrome e entrar na sessão existente "PC do Danilo" (Controlo Remoto). A nuvem
   (Default) só se a sessão do PC morreu e uma nova por Controlo Remoto também não arranca.
4. Escrever na caixa com type uma frase curta: "Lê PROMPT_<nome>.md na raiz e executa bloco a bloco". Colar texto grande por JS é bloqueado.
5. O Enter é bloqueado: pôr o separador à frente e dizer ao Danilo só "carrega Enter".
6. Vigiar pelo e2e_log (run_id da missão) e aplicar por MCP o que vier bloqueado.
7. NUNCA mandar missão grande pelo cortex_nova_ordem (loop).

## Tamanho da sessão (corrigido 2 vezes na mesma semana: 25/12 12:32 e 26/12 12:07)

> As missões avaliar-gorjeta-servicos (25/12) e robo-whatsapp-prova-de-vida (26/12, 7 blocos) pararam com a memória
> cheia minutos depois de arrancar. A linha "limite de leitura" no prompt não chegou.

- **Uma sessão = UMA etapa pequena.** Missão com mais de uma etapa vira várias sessões, uma depois da outra.
- O prompt já leva os caminhos dos ficheiros e os factos que eu apurei por MCP; a sessão não os vai procurar.
- Nada de mandar invocar várias skills nem ler ficheiros inteiros (`business_rules.md`, `PADRAO_BORA.md`,
  `livro-indice`, `erros-aprendidos`): ler só por pesquisa (Grep) e em pedaços (offset/limit).
- Progresso no `e2e_log` (fluxo = run_id) ao fim de cada passo.
- Memória cheia = sessão NOVA a partir do último passo gravado; nunca continuar na mesma.

## Acompanhar até ao fim (corrigido 27/12 17:01)

> A taxa acima de 7 km, autorizada a 24/12, ficou 3 dias parada numa sessão do PC bloqueada pela tranca e um pedido de
> 11 km saiu com o preço antigo. Na mesma semana, 4 missões do PC acabaram em push 403 com o trabalho só em remendo.

- Quem lança a missão vigia o `e2e_log` dela. Estado `bloqueado`, `precisa-claude-ai`, push 403 ou sessão morta:
  pego eu nela **no mesmo dia** (aplico por MCP, junto o remendo, ou abro a etapa seguinte noutra sessão).
- Regra de preço ou de dinheiro autorizada pelo Danilo só se dá por feita quando a conta do servidor a prova num
  pedido real ou num ensaio (SELECT com o valor novo). Antes disso não sai da lista.

## Chegar ao PC do Danilo

> Escrito 2026-09-28 por ordem do Danilo: "grava esse caminho para não falar mais que o
> computador está desligado". Cicatriz do mesmo dia: a sessão "PC do Danilo" morreu com
> "OAuth session expired", o controlo de computador mostrava ecrã preto e o e2e_log ficou
> com "PC bloqueado/monitor desligado" (fluxo jai-mes2-28-09, passo pc-sessao, id 2565).
> O PC estava ligado (14 GB, 1,3 GB livres, Chrome com 22 processos): uma sessão nova por
> Controlo Remoto entrou à primeira e fez os blocos B a E da missão.

- **O PC do Danilo está quase sempre LIGADO.** Presume-se ligado até prova em contrário
  (uma sessão nova que não arranca, não uma sessão velha que morreu).
- **Ecrã preto no controlo de computador = filtro que esconde janelas não autorizadas.**
  NÃO é PC bloqueado nem desligado. **Nunca dizer ao Danilo "desbloqueia o Windows"** nem
  "liga o computador".
- **Sessão "PC do Danilo" que diz "não é possível conectar ao seu computador", "OAuth
  session expired" ou "janela de contexto cheia": essa SESSÃO morreu, o PC está vivo.**
  Não se insiste nela nem se espera por ela — abre-se sessão nova:
  1. claude.ai/code no Chrome, **perfil pessoal** (nilofulfarotuga, deviceId
     `5b260cdd-9d4f-49d6-842b-ebfbfea69c75`);
  2. **Novo** → botão do ambiente → **"Controlo Remoto"** → **"bora-app-cloud · Danilo"**;
  3. colar o prompt → **Enter**.
- **Publicar site ou tocar em segredos exige "autorizo publicar" escrito pelo Danilo nessa
  conversa.** Cita-se a frase e a hora no topo do prompt (ex.: 28/09/2026 18:51, "eu autorizo
  publicar no site do Jai. E fazer tudo o que tem que fazer"). Sem a frase, prepara-se tudo
  e não se publica.
- **O que a sessão por Controlo Remoto tem e não tem** (medido 28/09/2026): tem o disco do
  PC, PowerShell/Bash, Python com Playwright + Chrome headless, SSH à VPS
  (`ssh -i ~/.ssh/id_ed25519_vps root@srv1786862.hstgr.cloud`), wrangler, MCP Supabase e
  os conectores claude.ai. **Não tem a extensão do Chrome** (sem select_browser/navigate):
  tudo o que exige site com sessão iniciada (Search Console, Bing Webmaster, Google Ads,
  Meta, Apple) fica para a Claude.ai com a extensão, e regista-se no e2e_log como
  `bloqueado` com esta razão, sem parar o resto da missão.

> Quando uma missão traz AUTORIZO do Danilo com a ordem de tirar as travas (como a M10 de 08/11), o caminho é:
> uma sessão `claude --safe-mode` corre o script de desligar (ver `docs/TRANCAS.md`, secção de 08/11), e a
> missão corre numa sessão aberta DEPOIS disso, em "Ignorar permissões", com a lista PROIBIDO do prompt e do
> `CLAUDE.md` como regra de leitura obrigatória. No fim da missão, `RESTAURAR-M10.ps1` volta a ligar tudo.
