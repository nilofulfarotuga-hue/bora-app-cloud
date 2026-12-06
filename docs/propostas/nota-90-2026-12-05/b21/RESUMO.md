# B21 — Horários especiais e feriados (nota-90, 06/12/2026)

Ramo: `ai/2026-12-06-nota-90-b21` (sem pedido de revisão, como mandou a missão).

## O que faz

- **Parceiro** (app em PT-PT): em *Horários de funcionamento* aparece a secção
  **"Horários especiais e feriados"**. Marca um dia **fechado o dia todo** ou
  **com outro horário** (ex.: 31/12 das 10h00 às 16h00), com nome opcional
  ("Natal"). Mostra os 4 próximos feriados com um toque: nacionais, véspera de
  Natal, passagem de ano e **27/11, Dia da Cidade da Guarda**. Confirmei a data:
  é o feriado municipal da Guarda (Wikipédia, verbete "Guarda, Portugal").
  Cada dia fica guardado logo no servidor e apaga-se com o caixote.
- **Cliente**: na loja (restaurante e mercado) e no carrinho, junto ao
  agendamento, aparece uma caixa verde com o próximo dia especial dos 7
  seguintes: "Fechada sex 25/12 (Natal)" ou "Horário especial qui 31/12:
  10h00–16h00 (Passagem de ano)". No agendamento, o dia fechado já não tem
  janelas e o de horário diferente só tem janelas dentro dele.
- **Reaproveita o que existia**: os dias continuam em
  `business_hours.special_dates`, o mesmo sítio que `is_partner_open`,
  `_sched_windows_core`, `isOpenNow`, `fechadaParaCliente` e `janelasDoDia`
  já leem. Só se acrescentou a chave `nome` (o servidor não a usa nas contas).
  Os outros dias não mudam (há teste para isso).
- Com o interruptor **desligado**, tudo fica como antes: o parceiro vê a lista
  simples "Dias fechados (feriados, férias)" e o cliente não vê a caixa nova.

## Onde está no painel

Painel admin → **Parceiros → "Horários especiais e feriados"** (id
`parceiros_horarios_especiais`, `lib/screens/admin/admin_horarios_especiais_screen.dart`).
Lá dá para **ver** os dias de todas as lojas (30 dias, 60 dias ou 1 ano),
**ligar ou desligar** a função, **marcar** um dia para uma loja (usa o
`admin_set_partner_special_date`, que já existe), **apagar** e **exportar** em
CSV (copiado para a área de transferência). A chave também aparece em
*Configurações da plataforma → interruptores*.

## Interruptor

`platform_settings.feature_horarios_especiais`: nasce **DESLIGADO** na app
(`InterruptoresApp.horariosEspeciais`, recurso `false`) e na PROPOSTA (`false`).
Está em `kInterruptoresApp` e no teste de paridade
(`test/adendo4_habituais_avaliacao_funil_mapa_test.dart`).

## PROPOSTA (não aplicada)

`supabase/migrations/PROPOSTA_20261206_nota90_b21_horarios_especiais.sql`
- insere o interruptor (desligado, `on conflict do nothing`);
- `partner_dia_especial(loja, data, fechado, abre, fecha, nome, apagar)`:
  só o dono da loja ou o admin (`_parceiro_pode_loja`); recusa com o
  interruptor desligado (salvo admin), datas passadas ou a mais de 400 dias,
  horas inválidas e mais de 60 dias futuros; não duplica o mesmo dia; não toca
  na semana nem nos outros dias especiais;
- `admin_dias_especiais_lojas(p_dias)`: lista para o painel, só admin.
- Ambas fechadas a `anon` (`revoke ... from public, anon; grant ... to authenticated`).
  Sem tabelas novas. Não mexe em dinheiro, pedidos, despacho nem RLS.

## Prova

- SQL local (Postgres do contentor): `bash docs/propostas/nota-90-2026-12-05/b21/correr_prova.sh`
  → `saida_prova.txt`: 9 de 9 a passar, com uma **cópia fiel do
  `is_partner_open` de produção**. O 25/12 de teste dá `is_open=false` ao
  meio-dia e o 24/12 continua aberto. A PROPOSTA corre duas vezes sem erro.
- Flutter: `test/nota90_b21_horarios_especiais_test.dart` (15 testes: modelo,
  agendamento, serviço, aviso com o interruptor ligado e desligado, CSV do
  painel). O 25/12 de teste aparece **fechado** em `isOpenNow`,
  `fechadaParaClienteEm`, `statusLabel` e `janelasDoDia`. Mais 92 ficheiros de
  teste que tocam nos ficheiros mexidos, `l10n_*` incluídos: 1576 testes verdes.
- `flutter analyze` nos ficheiros mexidos: nenhum erro nem aviso novo.

## O que falta

1. Aplicar a PROPOSTA em produção. Até lá a app não grava: a RPC não existe,
   aparece "Não foi possível guardar" e o painel diz que a PROPOSTA falta.
   Por isso o interruptor nasce desligado.
2. Ligar `feature_horarios_especiais` no painel depois da PROPOSTA.
3. A lista simples antiga (`partner_dias_fechados`) apaga o `nome` dos dias
   fechados quando volta a gravar. Só acontece com o interruptor desligado,
   porque com ele ligado o ecrã usa a secção nova.
4. Pôr a mesma validação de horas dentro do `admin_set_partner_special_date`
   no servidor (função antiga de produção, não mexida aqui), como já faz a RPC
   nova `partner_dia_especial` (`horario_invalido`). Ver secção abaixo.

## Revisão (06/12/2026): horas do painel sem validação — REAL, corrigido

O revisor apontou que o diálogo "Marcar dia especial" do painel aceitava as
horas em texto livre e gravava tal e qual pelo `admin_set_partner_special_date`
(que não valida). Confirmado: em produção `_parse_hhmm_to_minutes('10h')` e
`('25:00')` dão NULL, e o `is_partner_open` devolve `is_open=true` com
`unparseable_hours`: a loja ficava ABERTA o dia inteiro e o agendamento desse
dia desaparecia.

Conserto em `lib/screens/admin/admin_horarios_especiais_screen.dart`:
- `normalizarHoraPainel` converte o que o admin escreve para `HH:MM`
  (`10h` → `10:00`, `16h00` → `16:00`, `9:30` → `09:30`) e devolve null para
  horas impossíveis (`25:00`, `10:60`, texto);
- `erroHorarioPainel` (PT-BR) usa a mesma regra da app do parceiro
  (`erroHorarioEspecial`): o "Salvar" mostra o erro e não fecha o diálogo;
  antes de gravar volta a verificar e só manda horas já normalizadas.
- Prova: teste novo "diálogo: só grava horas HH:MM que o servidor lê" em
  `test/nota90_b21_horarios_especiais_test.dart` (16 testes verdes, mais os
  `l10n_*`); `flutter analyze` dos dois ficheiros sem problemas.
- Juiz: contra `origin/autonomous-night-2026-04-29` direto acusa 2 testes
  "apagados" (`loja_contacto_estafeta_test.dart`, `lojas_sem_telefone_aviso_test.dart`):
  falso alarme, são testes que entraram na produção depois de este ramo nascer
  (commits 90520066/ea10978b/343ef57f). Contra o ponto de partida
  (`git merge-base` = 8ff20429) o chão está limpo (+21 casos de teste).

## Revisão (06/12/2026): notas menores — corrigidas

- **Nome do feriado traduzido**: com o aparelho em inglês, tocar em "Natal"
  gravava "Christmas" em `special_dates.nome` e o cliente PT via "(Christmas)".
  Agora `nomeDiaParaGravar` grava a chave PT quando o nome sugerido fica como
  veio; texto escrito à mão grava-se tal e qual. Teste novo.
- **Horário semanal com cópia antiga**: o "Guardar" da semana punha em memória
  os dias especiais de quando o ecrã abriu (apagava da loja em memória um dia
  acabado de marcar). `updateBusinessHours` passa a manter os dias especiais
  atuais da loja, como o servidor (`partner_guardar_horario`) já fazia.
- **PT-BR no painel**: "continuam a valer" → "continuam valendo".
- **PROPOSTA**: `partner_dia_especial` lê o `business_hours` com `for update`,
  para duas gravações ao mesmo tempo não se apagarem. As funções antigas
  (`admin_set_partner_special_date`, `partner_dias_fechados`) não foram mexidas.
