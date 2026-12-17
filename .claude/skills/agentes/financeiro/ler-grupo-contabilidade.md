# ler-grupo-contabilidade — "vai ao grupo do contabilista, ele mandou alguma coisa"

Quando corre: quando o Danilo o pede (pela Claude.ai) e, sozinha, todos os dias às 19:00 (relógio do Hermes,
agentes_estado.horario do financeiro).

O grupo: WhatsApp "Contabilidade Danilo da Silva, Unip., Lda" (Hugo Carvalho, DC Consultores). Está no WhatsApp
PESSOAL do Danilo (931), aberto no Chrome do perfil Bora (deviceId d9e862e0-a5ea-486f-b054-f333ef51b46a). Só se LÊ.
Nunca se escreve lá: quem escreve é a Claude.ai, quando o Danilo diz "manda".

Como se lê (por ordem; a primeira que funcionar):
1. Espelho na base: `whatsapp_messages` com porta 'pessoal-contabilidade' (quando a Claude.ai o espelhar) — SELECT pela
   porta das mensagens com created_at > última leitura registada no caderno.
2. Conector do Chrome da Claude.ai (só ela o tem): pedir-lhe pela caixa `hermes_perguntar` que leia o grupo desde a
   última data do caderno e cole o texto numa página do livro `contabilidade-grupo-<AAAA-MM-DD>`.
3. Sem nenhum dos dois: dizer isso ao Emerson ("não li o grupo: sem espelho e sem Chrome") — nunca inventar.

O que se faz com o que se leu:
- Cada pedido do Hugo vira uma linha em `contabilidade-caderno` secção 3 (PEDIDOS DO HUGO), com data e estado
  (por responder / respondido em … / feito).
- Cada decisão vira uma linha na secção 2 (DECISÕES), com data.
- Documento que ele mandou (anexo): nome, data e onde ficou (Drive "Contabilidade/<ano>-<mês>").
- Prazo que ele deu: além do caderno, linha no e2e_log fluxo `financeiro`, passo `prazo-hugo`, estado `info`.

Resposta (3 linhas, português de Portugal), para o Emerson passar à Claude.ai:
1. O que o Hugo pediu (ou "nada de novo desde <data>").
2. O que já se pode fazer sem o Danilo (ex.: juntar as faturas do mês, preparar a lista de NIFs).
3. O que precisa do Danilo (decisão, documento, pagamento) — vai pelo botão "Resposta de dinheiro", nunca em texto solto.

Nunca: responder ao Hugo, prometer datas, mandar documentos, falar de valores que não estejam no caderno com SELECT.
