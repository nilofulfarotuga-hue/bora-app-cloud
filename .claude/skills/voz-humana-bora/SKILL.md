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

A chave atual está no plano grátis da Google: 10 pedidos por dia por modelo, 20 ao todo, para mensagens e chamadas juntas.
Cada frase de uma chamada é um pedido e o arranque da central gasta uns 10. Esgotado, sai a voz de reserva (de robô).
Sem plano pago não chega para clientes. Ligar o pagamento é decisão do Danilo; de preferência num projeto só para a voz,
porque ligar a faturação ao projeto atual acaba com o grátis dos outros robôs. Antes de testar, contar os pedidos.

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

As vozes antigas (Piper, Microsoft) ficam só para não haver silêncio se a Google falhar.
