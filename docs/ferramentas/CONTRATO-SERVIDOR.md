# Ferramentas Bora — contrato do servidor (v2, 08/12/2026)

Uma só Edge Function para a Professora v2 e o Tradutor v2:
`POST https://ojykpzwqrtusfeakzrna.supabase.co/functions/v1/ferramentas` (JSON, sem Authorization, CORS aberto).

## Entrada (conta Bora obrigatória)

A página cria UMA vez uma `entrada` = 64 caracteres hex aleatórios (crypto.getRandomValues, 32 bytes) e guarda-a em
`localStorage['bora-entrada']` (as duas apps têm origens diferentes: cada uma tem a sua). O servidor só guarda o sha256.
Sem conta válida, todas as ações devolvem `{ok:false, motivo:'sem_conta'}` → mostrar o ecrã "Entrar com o Bora".

Formas de entrar:
1. **Vindo do Bora App** (zero escrita): o link chega com `?b=<32 hex>`. A página chama
   `{action:'entrar_bilhete', bilhete, entrada}` e tira o `b` do endereço (history.replaceState). Bilhete de uso único, 5 min.
2. **Código de 6 números** que o Bora App mostra em Ferramentas → "Entrar noutro aparelho" (10 min):
   `{action:'entrar_codigo', codigo:'123456', entrada}`. Teclado numérico grande, 6 caixas.
3. **Email e senha da conta Bora**: a página usa supabase-js (CDN jsdelivr `@supabase/supabase-js@2.45.4`) com
   URL `https://ojykpzwqrtusfeakzrna.supabase.co` e a chave PÚBLICA `sb_publishable_ylfhSuS2D_JoKmtFY-x6-A_DlOgHhVP` (é pública, pode ir na página), faz `signInWithPassword`, manda `{action:'entrar_senha', jwt: session.access_token, entrada}`
   e logo a seguir `signOut()` (a página não guarda a sessão do Supabase).
4. Sem conta: botão "Criar conta no Bora" → `https://boraguarda.com/app` (página de descarregar o Bora).

Respostas de entrada e `{action:'estado', entrada}` devolvem o ESTADO:
```json
{ "ok": true, "nome": "Ana", "bloqueado": false,
  "professora":        { "ligada": true,  "segundos_hoje": 120, "limite_segundos": 600 },
  "tradutor_premium":  { "ligado": true,  "segundos_hoje": 0,   "limite_segundos": 600 },
  "tradutor_poupanca": { "ligado": true,  "pedidos_hoje": 3, "limite_pedidos": 0 },      // 0 = ilimitado
  "tokens": { "saldo": 240, "usaveis": 120 },                                            // usa só metade do saldo
  "pagar_tokens": { "ligado": false, "tokens_por_minuto": 5, "opcoes": [10, 30] },       // +10 min = 50, +30 min = 150
  "pacote": { "ligado": false, "minutos": 60, "preco_cents": 199 },                       // 1,99 € por MB Way
  "convite": { "ligado": true, "minutos": 20, "codigo": "BORA-ANA-1A2B", "link": "https://boraguarda.com/c/BORA-ANA-1A2B" },
  "bonus": { "minutos": 20, "ferramenta": "professora" } | null                           // aparece uma vez, quando entra o bónus do convite
}
```
`{action:'sair', entrada}` revoga a entrada.

## Gemini Live (Professora e tradutor premium)

`{action:'token', entrada, ferramenta:'professora'|'tradutor_premium'}` →
`{ok:true, token, sessao, modelo, sessao_segundos, restante_segundos, segundos_hoje, limite_segundos}`
ou `{ok:false, motivo}` com motivo em: `limite_dia` (acabaram os minutos de hoje → ecrã das 3 saídas),
`limite_total` (Bora atingiu o teto do dia → "volta amanhã"), `limite_sessoes`, `desligado`, `bloqueado`, `sem_conta`.

O token é de uso único, só abre o `modelo` devolvido e em áudio (fieldMask). Abrir:
`wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained?access_token=<token>`
e no `setup` mandar `model: <modelo>` igual ao devolvido (o resto da configuração — instrução, voz, transcrições,
ferramentas — é da página). Religar = pedir novo token (cada ligação conta no mínimo 60 s).

Pulso a cada 30 s enquanto a ligação está aberta: `{action:'pulso', entrada, sessao, segundos}` (segundos desde o último pulso) →
`{ok, restante_segundos, segundos_hoje, limite_segundos, desligado}`. Com `restante_segundos <= 0`: a página deixa a
professora acabar a frase, fecha a ligação e mostra o ecrã das 3 saídas. Nunca cortar a meio de uma frase.

## Modo poupança do tradutor (grátis e ilimitado)

Reconhecimento de voz e voz do telemóvel (Web Speech API). Só a tradução vai ao servidor:
`{action:'traduzir', entrada, texto, de:'pt-PT'|'auto'|<BCP47>, para:<BCP47>}` → `{ok:true, traducao, de_detectado}`.
Texto até 1000 caracteres.

## Progresso (aparelho + servidor)

`{action:'progresso_ler', entrada, ferramenta:'professora'|'tradutor'}` → `{ok, dados, atualizado_em}`
`{action:'progresso_guardar', entrada, ferramenta, dados}` (objeto JSON, < 500 KB). Guardar também em localStorage;
o mais recente ganha (`dados.atualizado_em` em ms).

## Quando acabam os minutos — 3 saídas, por esta ordem, ditas em voz (speechSynthesis) e com ícones grandes

a) **Indica um amigo** → partilhar `convite.link` (navigator.share; senão copiar). Texto: "Quando o teu amigo
   entrar pelo teu convite e fizer a primeira aula ou tradução, ganham os dois mais 20 minutos hoje."
b) **Usar os meus tokens** (só se `pagar_tokens.ligado`): botões "+10 minutos — 50 tokens" e "+30 minutos — 150 tokens".
   `{action:'pagar_tokens', entrada, ferramenta, minutos:10|30}` → `{ok:true, minutos, tokens_gastos, estado}` ou
   `{ok:false, motivo:'desligado'|'saldo'|'metade'}` ("só podes usar metade dos teus tokens de cada vez").
   Botão desligado não aparece (nunca botão morto).
c) **Comprar 1 hora — 1,99 €** (só se `pacote.ligado`; estas duas ações vão para `.../functions/v1/ferramentas-pacote`): pede o número MB WAY (teclado numérico) →
   `{action:'pacote_mbway', entrada, ferramenta, telefone}` → `{ok, payment_intent_id}`; "Abre a app MB WAY e aceita";
   depois `{action:'pacote_confirmar', entrada, payment_intent_id}` a cada 3 s até 3 min →
   `{ok:true, minutos:60}` | `{ok:false, motivo:'pendente'}` | `{ok:false, motivo:'falhou'}`.
E uma linha: "Faz um pedido no Bora e ganha tokens para mais aulas" → link `https://app.boraguarda.com`.
