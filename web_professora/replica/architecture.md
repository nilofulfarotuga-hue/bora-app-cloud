# Professora Bora v1 — arquitetura (skill replica-architect, 08/12/2026)

## Pilha (o mais simples que aguenta)
- Página única (HTML + JS sem framework), PWA instalável: `web_professora/site/` (index.html, manifest.webmanifest,
  sw.js, ícones, _headers). Publicada no Cloudflare Pages, projeto `bora-professor` → https://bora-professor.pages.dev.
  Porquê: é o v0 que já funcionava; zero build; abre em qualquer telemóvel.
- Voz: Gemini Live (`models/gemini-4-live`, voz Kore) ligado DIRETO do navegador por WebSocket (áudio 16 kHz a entrar,
  24 kHz a sair), com token de uso único.
- Servidor: Edge Function `professora-live` (Supabase ojykpzwqrtusfeakzrna, verify_jwt=false, a página não tem conta).
  Não mexe na `tradutor-live` (o tradutor continua a usá-la).
- Dados: tabelas `professora_*` (migração 20261208210000_professora_bora.sql). RLS ligado e SEM políticas: só a Edge
  (service_role) e as RPC do painel (is_admin) tocam nelas.
- Painel: `lib/screens/admin/admin_professora_screen.dart` (PT-BR), no menu "Professora Bora (línguas)".

## Identidade sem escrever
- O navegador gera um código aleatório (128 bits) e guarda-o; o servidor só guarda sha256('professora:'+código).
- Mudar de telemóvel: número de telefone + código de 4 números no teclado grande (só sha256 guardados; 5 tentativas
  erradas por hora por número/IP).

## Progresso que não se perde
- Fica no aparelho (localStorage `prof-bora-v2`, migra o `prof-bora-v1` do v0) E no servidor (`professora_guardar`,
  1,5 s depois de cada mudança + sendBeacon ao fechar). Ao abrir, ganha o mais recente (`atualizado`).
- Revisão espaçada: cada frase {t, s, e, c (caixa 0-7), p (próxima revisão)}; intervalos 0,1,2,4,7,15,30,60 dias.

## Mãos livres e rede a cair
- Ecrã sempre aceso (Wake Lock, pedido outra vez ao voltar à página).
- Religa sozinha: cada ligação nova pede um token novo e usa o `sessionResumption` handle; se o Gemini mandar
  `goAway`, religa já. Se não houver handle, a instrução leva as últimas 12 falas e a professora continua dali.
- `offline`/`online` do navegador: mostra "Sem internet" e religa quando a rede volta.
- Se a página fechar a meio, as últimas falas ficam guardadas 2 h e a aula seguinte continua de onde parou.

## Controlo de custos (o PIN deixou de existir na v1)
- `professora_pedir_sessao` (SQL, com trinco por aluno): ligado? bloqueado? minutos de hoje do aparelho < limite
  (30)? teto global do dia (600 min) não atingido? ligações de hoje < 25? Só então a Edge pede o token.
- Token: uses=1, expira com o tempo que resta (máx. 30 min por ligação) + 1 min; trancado ao modelo da professora em
  áudio (provado: pedir outro modelo em texto com o mesmo token devolve o modelo da professora em áudio).
- Pulso a cada 30 s conta os segundos (nunca mais do que o tempo real passado); cada ligação conta no mínimo 60 s
  (quem não manda pulsos não fica de graça). Ao faltar ~1 min a professora faz o resumo, guarda e despede-se.
- Aparelhos novos: máx. 20 por IP por dia.
- Tudo muda no painel (admin_professora_definir, auditado em log_admin_action).

## Rotas (Edge professora-live, POST JSON com `aparelho`)
| ação | faz | quem |
|---|---|---|
| entrar | cria/abre o aluno, devolve perfil, progresso e minutos de hoje | página |
| token | verifica tetos, abre sessão, devolve token Gemini de uso único | página |
| pulso | soma segundos da sessão, devolve o que resta | página |
| guardar | guarda perfil + progresso (≤ 400 KB) | página |
| telefone_ligar / telefone_entrar | liga o progresso a telefone+código / traz para este aparelho | página |
| selftest | igual ao token mas o servidor fala com o Gemini e devolve o registo (conta no tempo) | testes |

RPC do painel: admin_professora_resumo, admin_professora_alunos, admin_professora_definir, admin_professora_bloquear.

## Partes que mordem
- iPhone: com o microfone ligado o Safari manda o som para o auscultador; a página manda a saída por um `<audio>`
  (MediaStreamDestination) + `audioSession = play-and-record`. Não provado num iPhone real nesta missão.
- Eco: o microfone não envia enquanto a professora fala (sem eco, mas a pessoa não a interrompe com a voz; os botões
  interrompem).
- O tempo do token conta desde que é criado; a ligação Live mais longa que o token não foi medida.
