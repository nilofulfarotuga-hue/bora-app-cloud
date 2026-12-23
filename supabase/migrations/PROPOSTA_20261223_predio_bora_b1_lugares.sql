-- PROPOSTA (missão predio-bora-2026-12-23, bloco 1). Quem aplica é a Claude.ai, fora das janelas 11:30-14:30 e
-- 18:30-22:30 (Lisboa). Depois de aplicada, o ficheiro passa a ter o número de versão que o MCP der.
--
-- UM SÓ REGISTO DE QUEM TRABALHA. Hoje a Claude.ai, o Claude Code, os robôs das Edge e as máquinas só aparecem no
-- e2e_log, no ia_gastos ou em maquinas; os agentes do Hermes estão em agentes_estado. Esta migração dá a
-- agentes_estado o que falta para ser o registo único do prédio: andar, chefe, nome visível, de onde vem o sinal de
-- vida e a fase (vaga → entrevista → estágio → contratado → suspenso → saiu). Preenche os 11 andares da página
-- predio-bora-2026-12-23 do livro e acrescenta os lugares que faltavam. Nada se apaga; os arquivados ficam em 'saiu'.
--
-- Só acrescenta (etapa 1 da skill database-migrations): colunas novas com default, sem mexer nas que a app lê.
-- Desfazer: drop view if exists public.predio_lugares;
--           alter table public.agentes_estado drop column if exists andar, drop column if exists chefe,
--             drop column if exists nome_visivel, drop column if exists fonte_sinal, drop column if exists sinal_chave,
--             drop column if exists fase;
--           delete from public.agentes_estado where agente in (<os 24 lugares novos listados abaixo>);  -- só se nunca correram

set local lock_timeout = '2s';
set local statement_timeout = '20s';

-- 1. Colunas novas (todas com default: as linhas antigas continuam válidas; a app antiga ignora-as).
alter table public.agentes_estado
  add column if not exists andar        smallint,
  add column if not exists chefe        text,
  add column if not exists nome_visivel text,
  add column if not exists fonte_sinal  text not null default 'corridas',
  add column if not exists sinal_chave  text,
  add column if not exists fase         text not null default 'contratado';

-- computador só aceitava 'vps'/'pc'; a Claude.ai corre na nuvem e os robôs nas Edge Functions.
alter table public.agentes_estado drop constraint if exists agentes_estado_computador_check;
alter table public.agentes_estado add constraint agentes_estado_computador_check
  check (computador is null or computador in ('vps', 'pc', 'nuvem', 'edge'));
alter table public.agentes_estado drop constraint if exists agentes_estado_fonte_sinal_chk;
alter table public.agentes_estado add constraint agentes_estado_fonte_sinal_chk
  check (fonte_sinal in ('corridas', 'e2e_log', 'ia_gastos', 'maquina'));
alter table public.agentes_estado drop constraint if exists agentes_estado_fase_chk;
alter table public.agentes_estado add constraint agentes_estado_fase_chk
  check (fase in ('vaga', 'entrevista', 'estagio', 'contratado', 'suspenso', 'saiu'));
alter table public.agentes_estado drop constraint if exists agentes_estado_andar_chk;
alter table public.agentes_estado add constraint agentes_estado_andar_chk check (andar is null or andar between 0 and 10);

comment on column public.agentes_estado.andar is 'Andar do prédio (10 Direção … 0 Casa das máquinas). Página predio-bora-2026-12-23.';
comment on column public.agentes_estado.chefe is 'Agente a quem reporta (o primeiro de cada andar é o chefe do andar).';
comment on column public.agentes_estado.fonte_sinal is 'De onde vem o sinal de vida: corridas (agentes_corridas/despacho), e2e_log (por fluxo), ia_gastos (por robo), maquina (maquinas.ultima_vez).';
comment on column public.agentes_estado.sinal_chave is 'Chave na fonte: prefixo do fluxo no e2e_log, nome do robo no ia_gastos, nome em maquinas. Nulo = o próprio nome do agente.';
comment on column public.agentes_estado.fase is 'RH: vaga, entrevista, estagio, contratado, suspenso, saiu. Nunca se apaga uma linha; quem sai fica em saiu.';

-- 2. Lugares que ainda não existiam (Claude.ai, Claude Code, Dipsy já existe, robôs das Edge, fábricas, máquinas, RH).
--    ligado=false nos que não são agentes do Hermes: o despachante nunca os acorda (esta_ligado=false), só se lê o sinal.
insert into public.agentes_estado (agente, ligado, papel, departamento, computador, teto_dia_eur, arquivado, fonte_sinal, sinal_chave, fase, nome_visivel)
values
  ('claude-ai',          false, 'Diretora-geral: decide o que não é dinheiro, escreve missões, aprova, responde ao Hermes', 'direcao',   'nuvem', 0,    false, 'e2e_log',   'ronda-2h|assistente-danilo|versao-minima-diaria|livro-comum|melhoria-semanal', 'contratado', 'Claude.ai'),
  ('claude-code',        false, 'Diretor técnico: todo o código, Chrome, emulador, publicar nas 3',                         'tecnologia','pc',    0,    false, 'e2e_log',   'pecas-ecc|predio-bora|trocar-chaves|site-|loja-|mileu|whatsapp-|voz-|ovos-|organograma|economia-api', 'contratado', 'Claude Code'),
  ('ronda-saude-chaves', false, 'Ronda que confere as chaves do servidor (cron + Edge)',                                    'seguranca', 'edge',  0,    false, 'e2e_log',   'saude-chaves', 'contratado', 'Ronda saúde-chaves'),
  ('fabrica-videos',     false, 'Fábrica de vídeos (VPS)',                                                                 'marketing', 'vps',   0,    false, 'e2e_log',   'fabrica-videos', 'contratado', 'Fábrica de vídeos'),
  ('comunidade-24h',     false, 'Vigia da comunidade 24 h (grupos e comentários)',                                          'marketing', 'vps',   0,    false, 'e2e_log',   'comunidade-24h', 'contratado', 'Comunidade 24h'),
  ('redes-grupos-auto',  false, 'Publicação automática nos grupos do distrito da Guarda',                                   'marketing', 'vps',   0,    false, 'e2e_log',   'redes-grupos-auto', 'contratado', 'Grupos automáticos'),
  ('edge-documentos',    false, 'Robô dos documentos dos estafetas (Edge Function)',                                       'operacao',  'edge',  0,    false, 'ia_gastos', 'edge-documentos', 'contratado', 'Robô documentos'),
  ('edge-atendente-voz', false, 'Atendente de voz do telefone da Bora (Edge Function)',                                     'operacao',  'edge',  0,    false, 'ia_gastos', 'edge-atendente-voz', 'contratado', 'Atendente de voz'),
  ('edge-amigo',         false, 'Amigo Bora, assistente de compras do cliente (Edge Function)',                             'operacao',  'edge',  0,    false, 'ia_gastos', 'edge-amigo', 'contratado', 'Amigo Bora'),
  ('edge-suporte',       false, 'Robô de suporte no chat da app (Edge Function)',                                           'operacao',  'edge',  0,    false, 'ia_gastos', 'edge-suporte', 'contratado', 'Robô suporte'),
  ('redes-bora',         false, 'Publicações da Bora nas redes (caminho oficial)',                                          'operacao',  'vps',   0,    false, 'e2e_log',   'redes-bora', 'contratado', 'Redes da Bora'),
  ('radar',              false, 'Radar de vídeos e ideias (recolha e histórico)',                                           'negocios',  'vps',   0,    false, 'e2e_log',   'radar', 'contratado', 'Radar de vídeos'),
  ('pc',                 false, 'Lenovo do Danilo (16 GB): Claude Code, emulador, Dipsy',                                   'maquinas',  'pc',    0,    false, 'maquina',   'pc', 'contratado', 'PC'),
  ('vps',                false, 'Hostinger srv1786862: Hermes, rotinas, WhatsApp',                                           'maquinas',  'vps',   0,    false, 'maquina',   'vps', 'contratado', 'VPS'),
  ('contratador',        false, 'RH: abre vagas com motivo medido, entrevista com 20 provas, dá skills, estágio em sombra, recomenda; a Claude.ai aprova', 'rh', 'vps', 0.05, false, 'corridas', null, 'vaga', 'Contratador (RH)'),
  ('flutter-reviewer',   false, 'Candidato: revisor só de leitura do código Flutter (lib/)',                                'rh',        'pc',    0,    false, 'e2e_log',   'flutter-reviewer', 'entrevista', 'flutter-reviewer (candidato)'),
  ('database-reviewer',  false, 'Candidato: revisor só de leitura de SQL, RLS e funções',                                  'rh',        'pc',    0,    false, 'e2e_log',   'database-reviewer', 'entrevista', 'database-reviewer (candidato)'),
  ('silent-failure-hunter', false, 'Candidato: caça erros calados em Dart, Edge, PowerShell e SQL',                        'rh',        'pc',    0,    false, 'e2e_log',   'silent-failure', 'entrevista', 'silent-failure-hunter (candidato)')
on conflict (agente) do nothing;

-- 3. Andares e chefes (página predio-bora-2026-12-23; o primeiro de cada andar é o chefe do andar).
update public.agentes_estado as a set andar = v.andar, chefe = v.chefe,
       nome_visivel = coalesce(a.nome_visivel, v.nome), fonte_sinal = coalesce(v.fonte, a.fonte_sinal)
from (values
  -- 10 Direção
  ('claude-ai',          10, 'danilo',       'Claude.ai',            null),
  ('emerson',            10, 'claude-ai',    'Emerson (Hermes)',     'corridas'),
  ('dipsy',              10, 'claude-ai',    'Dipsy',                'corridas'),
  -- 9 Auditoria e segurança
  ('fiscal',              9, 'claude-ai',    'Fiscal',               'corridas'),
  ('seguranca',           9, 'fiscal',       'Segurança',            'corridas'),
  ('ronda-saude-chaves',  9, 'seguranca',    'Ronda saúde-chaves',   null),
  -- 8 Financeiro
  ('financeiro',          8, 'claude-ai',    'Financeiro',           'corridas'),
  ('cobrador',            8, 'financeiro',   'Cobrador',             'corridas'),
  ('crescimento',         8, 'financeiro',   'Crescimento',          'corridas'),
  ('burocracia',          8, 'financeiro',   'Burocracia',           'corridas'),
  -- 7 Tecnologia
  ('claude-code',         7, 'claude-ai',    'Claude Code',          null),
  ('engenheiro',          7, 'claude-code',  'Engenheiro',           'corridas'),
  ('lancamentos',         7, 'claude-code',  'Lançamentos',          'corridas'),
  ('zelador',             7, 'claude-code',  'Zelador',              'corridas'),
  -- 6 Marketing
  ('muse',                6, 'claude-ai',    'Muse',                 'corridas'),
  ('redes',               6, 'muse',         'Redes',                'corridas'),
  ('designer',            6, 'muse',         'Designer',             'corridas'),
  ('fabrica-videos',      6, 'muse',         'Fábrica de vídeos',    null),
  ('comunidade-24h',      6, 'muse',         'Comunidade 24h',       null),
  ('redes-grupos-auto',   6, 'muse',         'Grupos automáticos',   null),
  -- 5 Lojas e vendas
  ('gestor-parceiros',    5, 'emerson',      'Gestor de parceiros',  'corridas'),
  ('vendedor',            5, 'gestor-parceiros', 'Vendedor',         'corridas'),
  ('mercados',            5, 'gestor-parceiros', 'Mercados',         'corridas'),
  ('loja-online',         5, 'gestor-parceiros', 'Loja online',      'corridas'),
  -- 4 Entregas e serviços
  ('torre',               4, 'emerson',      'Torre',                'corridas'),
  ('apoio-estafeta',      4, 'torre',        'Apoio ao estafeta',    'corridas'),
  ('gestor-servicos',     4, 'torre',        'Gestor de serviços',   'corridas'),
  ('recrutador',          4, 'torre',        'Recrutador',           'corridas'),
  ('edge-documentos',     4, 'torre',        'Robô documentos',      null),
  -- 3 Apoio ao cliente
  ('atendimento',         3, 'emerson',      'Atendimento',          'corridas'),
  ('edge-atendente-voz',  3, 'atendimento',  'Atendente de voz',     null),
  ('edge-amigo',          3, 'atendimento',  'Amigo Bora',           null),
  ('edge-suporte',        3, 'atendimento',  'Robô suporte',         null),
  ('redes-bora',          3, 'atendimento',  'Redes da Bora',        null),
  -- 2 Laboratório e outros negócios
  ('radar',               2, 'claude-ai',    'Radar de vídeos',      null),
  ('batedor',             2, 'radar',        'Batedor',              'corridas'),
  ('arquiteto-sites',     2, 'radar',        'Arquiteto de sites',   'corridas'),
  ('vendedor-servicos',   2, 'radar',        'Vendedor de serviços', 'corridas'),
  ('gestor-em-dia',       2, 'radar',        'Gestor Em Dia',        'corridas'),
  ('estudio',             2, 'radar',        'Estúdio',              'corridas'),
  ('trader',              2, 'radar',        'Trader',               'corridas'),
  -- 1 RH e estágio
  ('contratador',         1, 'claude-ai',    'Contratador (RH)',     null),
  ('flutter-reviewer',    1, 'contratador',  'flutter-reviewer',     null),
  ('database-reviewer',   1, 'contratador',  'database-reviewer',    null),
  ('silent-failure-hunter', 1, 'contratador', 'silent-failure-hunter', null),
  -- 0 Casa das máquinas
  ('pc',                  0, 'claude-code',  'PC',                   null),
  ('vps',                 0, 'emerson',      'VPS',                  null)
) as v(agente, andar, chefe, nome, fonte)
where a.agente = v.agente;

-- Arquivados (agenda, critico, escriba, assinaturas, gestor-clientes, qualidade) e qualquer um sem andar: saiu,
-- no andar do antigo departamento, para não desaparecerem do registo.
update public.agentes_estado set fase = 'saiu' where arquivado and fase = 'contratado';
update public.agentes_estado set andar = case departamento
    when 'direcao' then 10 when 'administracao' then 8 when 'operacao' then 4 when 'crescimento' then 6
    when 'marketing' then 6 when 'negocios' then 2 else 2 end
  where andar is null;
update public.agentes_estado set fase = 'suspenso' where agente = 'trader' and not ligado and fase = 'contratado';
-- Quem saiu fica debaixo do seu substituto (ou da Claude.ai), para nenhum lugar ficar sem chefe.
update public.agentes_estado set chefe = coalesce(chefe, split_part(substituto, ' ', 1), 'claude-ai') where chefe is null and andar < 10;

-- 4. A vista do prédio: todos os lugares, sem repetidos (agente é chave primária), com andar, chefe e fonte.
create or replace view public.predio_lugares
with (security_invoker = true) as
select a.agente, coalesce(a.nome_visivel, a.agente) as nome, a.andar,
       case a.andar when 10 then 'Direção' when 9 then 'Auditoria e segurança' when 8 then 'Financeiro'
                    when 7 then 'Tecnologia' when 6 then 'Marketing' when 5 then 'Lojas e vendas'
                    when 4 then 'Entregas e serviços' when 3 then 'Apoio ao cliente'
                    when 2 then 'Laboratório e outros negócios' when 1 then 'RH e estágio' else 'Casa das máquinas' end as andar_nome,
       a.chefe, a.fonte_sinal, coalesce(a.sinal_chave, a.agente) as sinal_chave, a.fase, a.ligado, a.arquivado,
       a.papel, a.computador, a.substituto, a.teto_dia_eur, a.ultima_corrida
from public.agentes_estado a;
comment on view public.predio_lugares is 'Prédio da Bora (predio-bora-2026-12-23): um lugar por agente, com andar, chefe e fonte do sinal. Lê pelas RLS de agentes_estado (só admin).';
grant select on public.predio_lugares to authenticated;

-- PRONTO QUANDO (conferir depois de aplicar):
--   select andar, count(*) filter (where fase <> 'saiu') as lugares, count(*) filter (where fase = 'saiu') as sairam,
--          count(*) filter (where chefe is null and andar < 10) as sem_chefe
--     from public.predio_lugares group by andar order by andar desc;
--   -- 11 andares (10..0), sem_chefe = 0 em todos abaixo da direção; agente é chave primária, logo sem repetidos.
