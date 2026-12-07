# Atendente de voz da Bora — central na VPS

Missão `atendente-voz-2026-11-25` (blocos B1, B2, B8). Quem liga para o telefone da Bora é atendido
por um assistente virtual em pt-PT. O cérebro (Claude Opus 5.5) e as ferramentas vivem nas Edge
Functions `voz-cerebro` e `voz-ferramentas` (já publicadas). Esta pasta é só a parte do som.

```
telemóvel da Bora 937 501 673 --(**21*)--> número Zadarma --SIP--> Asterisk (VPS)
   --AudioSocket 127.0.0.1:9092--> central.py: Groq Whisper -> voz-cerebro -> edge-tts pt-PT
   --> voz-ferramentas: chamada, falas, áudio (bucket privado 90 dias), resumo, push ao admin
```

Porquê não Pipecat: não tem transporte AudioSocket nativo e a VPS tem 1 CPU e ~330 MB livres;
`central.py` faz a mesma cascata sem modelos locais (testado em texto pelo `simular_texto.mjs`;
o som ainda não foi testado numa chamada real).

## Instalar (root no anfitrião da VPS — o robô dentro do contentor não chega ao Docker)

Ligação da Zadarma por **SIP URI** (26/11/2026): o número manda as chamadas para
`<número>@<IP da VPS>`; não há registo nem senha SIP guardada na VPS. O Asterisk só aceita os
servidores da Zadarma (`identify` com sip, sipurifr, sipde e sipuriny.zadarma.com).

1. `curl -fsSL https://raw.githubusercontent.com/nilofulfarotuga-hue/bora-app-cloud/ai/2026-11-26-voz-central-sipuri/voz/atendente/instalar.sh -o /root/instalar-voz.sh && bash /root/instalar-voz.sh preparar`
   — descarrega para `/opt/voz`, gera a senha da central e copia a chave Groq de ficheiro para
   ficheiro (nada aparece no ecrã), cria o som de recurso, abre a firewall (se o ufw estiver ativo)
   e mostra a IMPRESSÃO da senha em duas metades.
2. Gravar a impressão na base (MCP Supabase): `insert into voz_ferramentas_tokens (hash, nome) values ('<impressão>', 'vps-atendente-voz');`
3. `bash /root/instalar-voz.sh ligar` — testa a senha (`ping` ao voz-ferramentas), arranca os dois
   contentores e põe a vigia de 5 em 5 min no crontab do root.
4. `bash /root/instalar-voz.sh estado` a qualquer momento.

## Zadarma (B1)

- Conta em nome da Bora (e-mail suporte@boraguarda.com; o código chega à tabela `agentes_email`),
  morada Rua do Torreão 14, 6300-610 Guarda, NIPC 519686233. Número nacional (Guarda/centro se houver).
- Pagamento (~4 USD/mês): é do Danilo, com a página aberta à frente dele.
- Número: +351 308 812 860 (pedido 26/11/2026, em verificação até 2 dias úteis).
- No painel da Zadarma: número → "Servidor externo (SIP URI)" = `351308812860@187.124.1.156`;
  "se não atender" → correio de voz com envio do áudio para suporte@boraguarda.com.

## Ligar o 937 501 673 (B8, só depois das chamadas de teste aprovadas)

No telemóvel da Bora: `**21*<número Zadarma sem espaços e com 00351>#` e chamar.
Para desligar o desvio: `##21#` (ou `##002#` para todos os desvios).

## Chamadas de SAÍDA (07/12/2026, missão hermes-vps-e-voz-saida)

A Bora também liga: loja parceira com pedido por aceitar há 5 min, restaurante com reserva sem resposta
há 15 min, entregadores um a um quando falta entregador há 5 min (cron `voz-saida-regras` no banco), o
Hermes (`voz_ligar` pela hermes-porta, op `rpc`) e o painel (botão "Ligar").

```
voz_ligar(p_numero, p_motivo, p_pedido_id…) --fila voz_chamadas_saida--> central (vigia de 15 em 15 s,
  Edge voz-ferramentas op saida_proxima) --AMI 127.0.0.1:5038 Originate--> PJSIP/<número>@zadarma-saida
  --atende--> dialplan saida-bora --AudioSocket--> central: "Olá, fala a assistente virtual da Bora.
  A chamada é gravada. <motivo>" -> mesma conversa (voz-cerebro) -> chamadas_voz direcao='saida'
```

Limites (dentro da `voz_ligar`): só lojas/restaurantes parceiros, entregadores aprovados e os números da
Bora em `voz_saida_numeros_bora`; nunca o número pessoal do Danilo; 1 chamada por número a cada 10 min;
08:00–23:30 de Lisboa. Interruptores no painel: `voz_saida_ativa`, `voz_saida_regras_ativas`.

**Ligar a linha de saída** (precisa da conta SIP da Zadarma: my.zadarma.com → Definições SIP; o CallerID
do SIP tem de ser o número 351308812860): criar `segredos/zadarma` (pasta 700, ficheiro 600, fora do git)
com `ZADARMA_SIP_USER=...` e `ZADARMA_SIP_SENHA=...`, depois `docker compose up -d --force-recreate asterisk`.
O `arrancar.sh` junta o `pjsip-saida.conf` e deixa a marca `/var/voz/.saida-ligada`; sem ela a central só
atende (o log diz "linha de saída da Zadarma por configurar").

Prova sem telefone (canal Local, faz de pessoa com `asterisk/sons/pessoa-teste.wav`): pôr uma linha de
teste na fila em estado `a_ligar` e, na central,
`central.ami_originate('Local/pessoa@saida-teste', {'SAIDA_ID': '<id>', 'SAIDA_NUM': '351937501673'})`.

## Voz principal: Google Cloud Text-to-Speech (07/12/2026, autorização do Danilo 06:16, teto 10 €/mês)

Ordem da voz: **Cloud TTS** (pt-PT feminina, Chirp3-HD > Neural2 > Wavenet, escolhida uma vez e fixa) →
Gemini TTS (se tiver crédito; com 402 fica 30 min de lado) → **voz local Piper** (grátis, na VPS) →
Microsoft (último recurso). A 1.ª frase de cada chamada fixa o motor dessa chamada (a mesma voz do princípio
ao fim); a cache guarda cada frase por motor.

Voz local (07/12/2026): Piper 1.3 com `pt_PT-tugao-medium` (dados CC0; é a única voz de Portugal do Piper e é
masculina) passada a registo feminino no ffmpeg (`VOZ_LOCAL_FILTRO`: tom ×1,4 e timbre ×1,18). O modelo vive em
`vozes/` na VPS (fora do git; descarregar de huggingface.co/rhasspy/piper-voices, pt/pt_PT/tugão/medium) e
monta-se em `/vozes`. ~1 s por frase curta; a central passou a 450 MB de memória. Medido 07/12: 1.ª voz da
chamada de saída 857 ms e saudação de entrada 1,3 s depois de a chamada chegar à central.

Para ligar: no projeto Google `boraapp-d2bea` ativar a API Cloud Text-to-Speech, alerta de orçamento de
10 €/mês (50/90/100 % para o e-mail da Bora), conta de serviço só para o TTS e uma chave JSON. A chave vai SÓ
para `segredos-central/google-tts.json` na VPS (pasta 711; ficheiro `chown 65534:65534` e `chmod 400`, porque
a central corre como `nobody`). Não é preciso reiniciar: a central vê o ficheiro na frase seguinte. No log
aparece `voz Cloud TTS fixada: pt-PT-…`. Outra voz: `VOZ_CLOUD_TTS_VOZ=<nome>` no ambiente.

## Provas

- Texto (sem telefone): `node voz/atendente/simular_texto.mjs <ficheiro-com-a-senha> saida.json` — 10 casos.
- Painel: admin → "Chamadas (atendente de voz)" (marcar "Mostrar testes").
- Gasto: `select * from ia_gastos where robo='edge-atendente-voz' order by quando desc;`
