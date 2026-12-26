---
name: voz-humana-bora
description: Usar sempre que um robô da Bora for falar (nota de voz, chamada de telefone ou WhatsApp, áudio novo). A voz é sempre a da Google aprovada pelo Danilo, nunca voz de robô.
---

# A voz humana da Bora

Ordem do Danilo (22/12/2026): todos os áudios da Bora saem com voz de gente. Ele aprovou esta às 13:08
("ficou top essa voz") e zangou-se às 14:05 porque a chamada do WhatsApp ainda saía com a voz antiga.

## A voz

- Google Gemini 3.8 Flash-Lite TTS (reserva: Gemini 3.8 Flash TTS), voz `pt-pt-assistant-1`: rapariga portuguesa,
  atendimento, calorosa. O estilo de fala está na constante `ESTILO`.
- Um sítio só: a Edge Function `whatsapp-voz` (`supabase/functions/whatsapp-voz/index.ts`). Trocar a voz = mudar `VOZ`
  lá, e muda em todo o lado. A chave da Google vive na Edge; nunca se copia para outro sítio.
- Para experimentar outra: `{"acao":"vozes","lingua":"pt-PT"}` dá a lista. Só o Danilo escolhe.

## O limite (medido a 22/12/2026)

É grátis, com limite: a Google dá 10 pedidos por dia e 3 por minuto a cada modelo. A Edge roda 4 modelos, até 40 pedidos por
dia para mensagens e chamadas juntas (o limite dos 2 antigos não foi medido, supõe-se igual). Cada frase nova de uma chamada é um pedido.

- 1.º os dois 3.8, com a voz aprovada; esgotados, os dois antigos (3.1 e 2.5), com a voz Kore: humana, mas não é a aprovada.
- Frases curtas e sem números (saudação, "deixe-me ver") ficam guardadas em `whatsapp-audios/frases-voz/` e não gastam outra vez.
- Só com os 4 esgotados sai a reserva de robô. Antes de testar, contar os pedidos: os testes gastam o dia dos clientes.
- Não pagar: o Danilo quer grátis. Plano pago só com o "sim" dele. Nunca várias contas ou projetos para fugir ao limite.

## Como usar

| Para quê | Pedido | O que volta |
|---|---|---|
| Nota de voz | `{"acao":"falar","texto":"..."}` | WAV em base64; converter para OGG/Opus 48 kHz mono 32k |
| Chamada | `{"acao":"fluxo","texto":"..."}` | PCM 16 bits mono 8 kHz em contínuo (1.º som em ~1,5 s) |
| Medir | `{"acao":"medir","texto":"..."}` | só os tempos |

Entrada: chave de servidor no cabeçalho `apikey`, ou a senha da central em `x-voz-token`.
Texto até 900 caracteres, sem marcações: a Google lê tudo à letra, por isso o estilo vai à parte.

Quem já a usa: `ferramentas/whatsapp-loja/cerebro/voz_wa.py` (notas de voz) e `voz/atendente/central/central.py`
(motor `bora`, telefone e chamadas do WhatsApp).

## Antes de dizer que está feito

1. Procurar TODOS os sítios por onde aquele robô fala, não só o que o Danilo ouviu (o erro de 22/12).
2. Confirmar no registo o motor que falou mesmo: `google:...` no atendimento-log, `bora` na central. Se aparecer
   `RESERVA`, `local`, `piper` ou `microsoft`, não está feito.
3. Só depois pedir-lhe que ligue ou ouça.

Quando a Google esgota, as chamadas saem com a Raquel da Microsoft (grátis, voz de gente). O Piper, que soa a robô, é o último recurso.
