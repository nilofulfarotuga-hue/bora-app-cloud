-- PROPOSTA (missão predio-bora-2026-12-23, bloco 1, VERSÃO 2 depois da mudança do Danilo de 23/12 16:13). Quem aplica é a
-- Claude.ai, fora das janelas 11:30-14:30 e 18:30-22:30 (Lisboa). Depois de aplicada, o ficheiro passa a ter o número do MCP.
--
-- UM SÓ REGISTO DE QUEM TRABALHA: agentes_estado ganha andar, chefe, nome_visivel (nome de 2 ou 3 palavras que diz o que
-- faz), fonte_sinal (corridas, e2e_log, ia_gastos, maquina, cron, radar, nenhuma), sinal_chave, horario, nota_sinal e fase.
-- São os 79 lugares em 11 andares da cena 3D da Claude.ai (lugares-79.json): agentes do Hermes, Claude.ai, Claude Code,
-- robôs automáticos do relógio (cron.job), robôs da app (Edge), fábricas, máquinas, RH. Gerado por gerar_lugares.py.
-- Nada se apaga; os arquivados ficam em 'saiu'. Só acrescenta (etapa 1 da skill database-migrations).
-- Desfazer: drop view if exists public.predio_lugares; alter table public.agentes_estado drop column if exists andar,
--   drop column if exists chefe, drop column if exists nome_visivel, drop column if exists fonte_sinal, drop column if exists
--   sinal_chave, drop column if exists fase, drop column if exists nota_sinal;  (horario já existia)
--   delete from public.agentes_estado where ligado = false and fonte_sinal <> 'corridas' and ultima_corrida is null; -- só os novos

set local lock_timeout = '2s';
set local statement_timeout = '20s';

alter table public.agentes_estado
  add column if not exists andar        smallint,
  add column if not exists chefe        text,
  add column if not exists nome_visivel text,
  add column if not exists fonte_sinal  text not null default 'corridas',
  add column if not exists sinal_chave  text,
  add column if not exists nota_sinal   text,
  add column if not exists fase         text not null default 'contratado';

-- computador só aceitava 'vps'/'pc'; a Claude.ai corre na nuvem e os robôs nas Edge Functions / no relógio da base.
alter table public.agentes_estado drop constraint if exists agentes_estado_computador_check;
alter table public.agentes_estado add constraint agentes_estado_computador_check
  check (computador is null or computador in ('vps', 'pc', 'nuvem', 'edge'));
alter table public.agentes_estado drop constraint if exists agentes_estado_fonte_sinal_chk;
alter table public.agentes_estado add constraint agentes_estado_fonte_sinal_chk
  check (fonte_sinal in ('corridas', 'e2e_log', 'ia_gastos', 'maquina', 'cron', 'radar', 'nenhuma'));
alter table public.agentes_estado drop constraint if exists agentes_estado_fase_chk;
alter table public.agentes_estado add constraint agentes_estado_fase_chk
  check (fase in ('vaga', 'entrevista', 'estagio', 'contratado', 'suspenso', 'saiu'));
alter table public.agentes_estado drop constraint if exists agentes_estado_andar_chk;
alter table public.agentes_estado add constraint agentes_estado_andar_chk check (andar is null or andar between 0 and 10);

comment on column public.agentes_estado.andar is 'Andar do prédio (10 Direção … 0 Casa das máquinas). Página predio-bora-2026-12-23 / lugares-79.json.';
comment on column public.agentes_estado.chefe is 'A quem reporta (o primeiro de cada andar é o chefe do andar; a direção reporta ao danilo/claude-ai).';
comment on column public.agentes_estado.nome_visivel is 'Nome de 2 ou 3 palavras que diz o que faz (ex.: Vigia dos Pedidos).';
comment on column public.agentes_estado.fonte_sinal is 'De onde vem o sinal de vida: corridas (agentes_corridas/despacho), e2e_log (fluxo), ia_gastos (robo), maquina (maquinas), cron (cron.job_run_details), radar (radar_videos), nenhuma (trabalha fora / vaga / candidato).';
comment on column public.agentes_estado.sinal_chave is 'Chave na fonte: regex do fluxo no e2e_log, prefixo do jobname no cron, nome do robo no ia_gastos, nome em maquinas.';
comment on column public.agentes_estado.nota_sinal is 'Texto a mostrar quando não há sinal (ex.: Trabalha fora, na Meta; Vaga aberta; Candidato, à espera da prova).';
comment on column public.agentes_estado.fase is 'RH: vaga, entrevista, estagio, contratado, suspenso, saiu. Nunca se apaga uma linha.';

-- 1. Os lugares que ainda não existem (ligado=false nos que não são agentes do Hermes: o despachante nunca os acorda).
insert into public.agentes_estado (agente, ligado, papel, departamento, computador, teto_dia_eur, arquivado, fonte_sinal, sinal_chave, fase, nome_visivel, horario, nota_sinal, andar, chefe)
values
  ('claude-ai', false, 'Claude.ai: decide o que não é dinheiro', 'direção', 'nuvem', 0, false, 'e2e_log', '^(assistente-danilo|ronda-2h|livro-comum|perguntas-hermes)$', 'contratado', 'Diretora Geral', null, null, 10, 'danilo'),
  ('emerson', true, 'Emerson: reparte o trabalho pelos outros', 'direção', 'vps', 0, false, 'corridas', null, 'contratado', 'Chefe das Tarefas', null, null, 10, 'claude-ai'),
  ('dipsy', false, 'Dipsy: entra quando a Claude.ai fica sem limite', 'direção', 'pc', 0, false, 'e2e_log', 'dipsy', 'contratado', 'Substituto da Diretora', null, null, 10, 'claude-ai'),
  ('assistente-danilo', false, 'Bom dia, ronda e fecho do dia', 'direção', 'nuvem', 0, false, 'e2e_log', '^assistente-danilo$', 'contratado', 'Assistente do Danilo', null, null, 10, 'claude-ai'),
  ('porteiro-telegram', false, 'Entrega as mensagens no teu Telegram', 'direção', 'vps', 0, false, 'e2e_log', '^porteiro-telegram$', 'contratado', 'Porteiro do Telegram', null, null, 10, 'claude-ai'),
  ('livro-comum', false, 'Mantém o livro comum igual para todos', 'direção', 'vps', 0, false, 'e2e_log', '^livro-comum$', 'contratado', 'Guardião do Livro', null, null, 10, 'claude-ai'),
  ('ronda-2h', false, 'Vê de 2 em 2 horas o que ficou a meio', 'direção', 'nuvem', 0, false, 'e2e_log', '^ronda-2h$', 'contratado', 'Ronda das Missões', null, null, 10, 'claude-ai'),
  ('melhoria-semanal', false, 'Ao domingo corrige o que falhou', 'direção', 'nuvem', 0, false, 'e2e_log', '^melhoria-semanal$', 'contratado', 'Melhoria da Semana', 'Trabalha ao domingo', null, 10, 'claude-ai'),
  ('fiscal', true, 'Refaz a prova de cada trabalho', 'auditoria', 'vps', 0, false, 'corridas', null, 'contratado', 'Fiscal das Provas', null, null, 9, 'claude-ai'),
  ('seguranca', true, 'Permissões e segredos', 'auditoria', 'vps', 0, false, 'corridas', null, 'contratado', 'Guarda dos Acessos', null, null, 9, 'fiscal'),
  ('cron-saude-chaves', false, 'Testa as chaves de hora a hora', 'auditoria', 'edge', 0, false, 'cron', 'saude_chaves_verificar', 'contratado', 'Guarda das Chaves', null, null, 9, 'fiscal'),
  ('juiz-diario', false, 'Lê as conversas do dia e dá nota', 'auditoria', 'vps', 0, false, 'e2e_log', '^juiz-diario$', 'contratado', 'Juiz das Conversas', null, null, 9, 'fiscal'),
  ('cron-vigia-dinheiro', false, 'Procura contas que não batem', 'auditoria', 'edge', 0, false, 'cron', 'vigia-dinheiro-diario', 'contratado', 'Vigia do Dinheiro', null, null, 9, 'fiscal'),
  ('financeiro', true, 'Contabilista, fecho do mês e faturas', 'financeiro', 'vps', 0, false, 'corridas', null, 'contratado', 'Chefe das Contas', null, null, 8, 'claude-ai'),
  ('cobrador', true, 'Fecho semanal e cobranças', 'financeiro', 'vps', 0, false, 'corridas', null, 'contratado', 'Cobrador da Semana', null, null, 8, 'financeiro'),
  ('crescimento', true, 'Pedidos, clientes e metas', 'financeiro', 'vps', 0, false, 'corridas', null, 'contratado', 'Contador dos Números', null, null, 8, 'financeiro'),
  ('burocracia', true, 'Apoios e papelada oficial', 'financeiro', 'vps', 0, false, 'corridas', null, 'contratado', 'Papéis e Prazos', null, null, 8, 'financeiro'),
  ('cron-talao-reler', false, 'Lê a foto do talão do estafeta', 'financeiro', 'edge', 0, false, 'cron', 'talao-reler-falhados', 'contratado', 'Leitor de Talões', null, null, 8, 'financeiro'),
  ('cron-payments-reconciler', false, 'Compara a Stripe com os pedidos', 'financeiro', 'edge', 0, false, 'cron', 'payments-reconciler-daily', 'contratado', 'Conferente de Pagamentos', null, null, 8, 'financeiro'),
  ('cron-robos-precos', false, 'Avisa quando um preço parece errado', 'financeiro', 'edge', 0, false, 'cron', 'robos-precos-alarme', 'contratado', 'Vigia dos Preços', null, null, 8, 'financeiro'),
  ('claude-code', false, 'Claude Code: missões de código', 'tecnologia', 'pc', 0, false, 'e2e_log', '-\d\d-\d\d$', 'contratado', 'Programador Chefe', null, null, 7, 'claude-ai'),
  ('engenheiro', true, 'Erros e consertos pequenos', 'tecnologia', 'vps', 0, false, 'corridas', null, 'contratado', 'Mecânico da App', null, null, 7, 'claude-code'),
  ('lancamentos', true, 'Play Store, Apple e web', 'tecnologia', 'pc', 0, false, 'corridas', null, 'contratado', 'Publicador de Apps', null, null, 7, 'claude-code'),
  ('zelador', true, 'Memória, cópias e atualizações', 'tecnologia', 'vps', 0, false, 'corridas', null, 'contratado', 'Zelador do Servidor', null, null, 7, 'claude-code'),
  ('cron-vigia-servidor', false, 'Mede o servidor de 5 em 5 minutos', 'tecnologia', 'edge', 0, false, 'cron', 'vigia-servidor', 'contratado', 'Vigia do Servidor', null, null, 7, 'claude-code'),
  ('faxineiro-vps', false, 'Limpa o disco do servidor', 'tecnologia', 'vps', 0, false, 'e2e_log', '^faxineiro-vps$', 'contratado', 'Faxineiro do Disco', null, null, 7, 'claude-code'),
  ('guardiao-ram', false, 'Não deixa o teu PC travar', 'tecnologia', 'pc', 0, false, 'e2e_log', '^guardiao-ram$', 'contratado', 'Guarda da Memória', null, null, 7, 'claude-code'),
  ('cron-robot-b', false, 'Procura melhorias na app de hora a hora', 'tecnologia', 'edge', 0, false, 'cron', 'robot-b-hourly', 'contratado', 'Caçador de Melhorias', null, null, 7, 'claude-code'),
  ('muse', false, 'Muse: por enquanto só vídeos', 'marketing', 'nuvem', 0, false, 'nenhuma', null, 'contratado', 'Chefe do Marketing', null, 'Trabalha fora, na Meta. Não regista aqui', 6, 'claude-ai'),
  ('redes', true, 'Dono do calendário das redes', 'marketing', 'vps', 0, false, 'corridas', null, 'contratado', 'Agenda das Redes', null, null, 6, 'muse'),
  ('designer', true, 'Artes e impressos', 'marketing', 'pc', 0, false, 'corridas', null, 'contratado', 'Artista dos Cartazes', null, null, 6, 'muse'),
  ('fabrica-videos', false, 'Monta e publica os vídeos das personagens', 'marketing', 'vps', 0, false, 'e2e_log', '^fabrica-videos$', 'contratado', 'Produtor de Vídeos', null, null, 6, 'muse'),
  ('comunidade-24h', false, 'Ronda dos comentários das personagens', 'marketing', 'vps', 0, false, 'e2e_log', '^comunidade-24h$', 'contratado', 'Vigia dos Comentários', null, null, 6, 'muse'),
  ('redes-grupos-auto', false, 'Publica nos grupos do Facebook', 'marketing', 'vps', 0, false, 'e2e_log', '^redes-grupos-auto$', 'contratado', 'Divulgador dos Grupos', null, null, 6, 'muse'),
  ('sons-do-ceus', false, 'Canal Sons do Céus', 'marketing', 'vps', 0, false, 'e2e_log', '^sons-do-ceus-diario$', 'contratado', 'Músico dos Salmos', null, null, 6, 'muse'),
  ('cron-receita-do-dia', false, 'Manda a receita aos clientes', 'marketing', 'edge', 0, false, 'cron', 'receita-do-dia-avisos', 'contratado', 'Receita do Dia', null, null, 6, 'muse'),
  ('cron-carrinhos-abandonados', false, 'Lembra quem deixou o carrinho a meio', 'marketing', 'edge', 0, false, 'cron', 'carrinhos-abandonados-15min', 'contratado', 'Recuperador de Carrinhos', null, null, 6, 'muse'),
  ('gestor-parceiros', true, 'Cuida de cada loja parceira', 'lojas', 'vps', 0, false, 'corridas', null, 'contratado', 'Gestor das Lojas', null, null, 5, 'claude-ai'),
  ('vendedor', true, 'Procura lojas novas. Parado por ordem do Danilo', 'lojas', 'vps', 0, false, 'corridas', null, 'contratado', 'Caçador de Lojas', null, null, 5, 'gestor-parceiros'),
  ('mercados', true, 'Faltas, fotos e produtos', 'lojas', 'vps', 0, false, 'corridas', null, 'contratado', 'Catálogo dos Mercados', null, null, 5, 'gestor-parceiros'),
  ('loja-online', true, 'Produtos e fornecedores', 'lojas', 'vps', 0, false, 'corridas', null, 'contratado', 'Loja da Internet', null, null, 5, 'gestor-parceiros'),
  ('cron-robo-mercados', false, 'Atualiza os produtos dos mercados', 'lojas', 'edge', 0, false, 'cron', 'robo-mercados-tick', 'contratado', 'Robô dos Mercados', null, null, 5, 'gestor-parceiros'),
  ('cron-robo-a3', false, 'Atualiza a papelaria A3 às 7h', 'lojas', 'edge', 0, false, 'cron', 'robo-a3-catalogo-0700', 'contratado', 'Catálogo da A3', null, null, 5, 'gestor-parceiros'),
  ('cron-robo-farmacias', false, 'Atualiza as farmácias duas vezes por dia', 'lojas', 'edge', 0, false, 'cron', 'robo-glovo-farmacias', 'contratado', 'Catálogo das Farmácias', null, null, 5, 'gestor-parceiros'),
  ('cron-robo-restaurantes', false, 'Compara os menus à segunda-feira', 'lojas', 'edge', 0, false, 'cron', 'robo-glovo-restaurantes', 'contratado', 'Menus dos Restaurantes', 'Trabalha à segunda-feira', null, 5, 'gestor-parceiros'),
  ('cron-vendas-whatsapp', false, 'Trata das compras pelo WhatsApp', 'lojas', 'edge', 0, false, 'cron', 'vendas-whatsapp-ronda', 'contratado', 'Vendas no WhatsApp', null, null, 5, 'gestor-parceiros'),
  ('torre', true, 'Olha os pedidos e as corridas', 'entregas', 'vps', 0, false, 'corridas', null, 'contratado', 'Vigia dos Pedidos', null, null, 4, 'claude-ai'),
  ('apoio-estafeta', true, 'Ajuda por áudio quem está na rua', 'entregas', 'vps', 0, false, 'corridas', null, 'contratado', 'Ajuda dos Estafetas', null, null, 4, 'torre'),
  ('gestor-servicos', true, 'Limpeza, lavagem, marcações e reservas', 'entregas', 'vps', 0, false, 'corridas', null, 'contratado', 'Gestor dos Serviços', null, null, 4, 'torre'),
  ('recrutador', true, 'Candidatos e lista de espera', 'entregas', 'vps', 0, false, 'corridas', null, 'contratado', 'Recrutador de Estafetas', null, null, 4, 'torre'),
  ('edge-documentos', false, 'Lê os documentos dos candidatos', 'entregas', 'edge', 0, false, 'ia_gastos', 'edge-documentos', 'contratado', 'Leitor de Documentos', null, null, 4, 'torre'),
  ('cron-partner-auto-dispatch', false, 'Procura estafeta para cada pedido', 'entregas', 'edge', 0, false, 'cron', 'partner-auto-dispatch', 'contratado', 'Chamador de Estafetas', null, null, 4, 'torre'),
  ('cron-parceiro-reaviso', false, 'Volta a tocar se a loja não aceita', 'entregas', 'edge', 0, false, 'cron', 'parceiro-reaviso', 'contratado', 'Avisador das Lojas', null, null, 4, 'torre'),
  ('cron-entrega-semanal-rotas', false, 'Junta as entregas marcadas', 'entregas', 'edge', 0, false, 'cron', 'entrega-semanal-rotas', 'contratado', 'Rotas da Semana', null, null, 4, 'torre'),
  ('cron-reservas-lembrete-2h', false, 'Avisa 2 horas antes da mesa', 'entregas', 'edge', 0, false, 'cron', 'reservas_pro_reminders_2h', 'contratado', 'Lembrete das Reservas', null, null, 4, 'torre'),
  ('cron-limpezas-lembrete-2h', false, 'Avisa 2 horas antes da limpeza', 'entregas', 'edge', 0, false, 'cron', 'cleaning-reminders-2h', 'contratado', 'Lembrete das Limpezas', null, null, 4, 'torre'),
  ('atendimento', true, 'WhatsApp, emails e comentários', 'apoio', 'vps', 0, false, 'corridas', null, 'contratado', 'Chefe do Atendimento', null, null, 3, 'claude-ai'),
  ('edge-atendente-voz', false, 'Atende as chamadas', 'apoio', 'edge', 0, false, 'ia_gastos', 'edge-atendente-voz', 'contratado', 'Voz do Telefone', null, null, 3, 'atendimento'),
  ('edge-amigo', false, 'Conversa com o cliente na app', 'apoio', 'edge', 0, false, 'ia_gastos', 'edge-amigo', 'contratado', 'Amigo da App', null, null, 3, 'atendimento'),
  ('edge-suporte', false, 'Ajuda dentro da app', 'apoio', 'edge', 0, false, 'ia_gastos', 'edge-suporte', 'contratado', 'Suporte da App', null, null, 3, 'atendimento'),
  ('cron-redes-bora', false, 'Messenger e Instagram', 'apoio', 'edge', 0, false, 'cron', 'redes-bora', 'contratado', 'Mensagens do Facebook', null, null, 3, 'atendimento'),
  ('edge-assistente', false, 'Ajuda o cliente a escolher', 'apoio', 'edge', 0, false, 'ia_gastos', 'edge-assistente', 'contratado', 'Ajudante de Compras', null, null, 3, 'atendimento'),
  ('whatsapp-sempre-ligado', false, 'Não deixa o WhatsApp cair', 'apoio', 'pc', 0, false, 'e2e_log', '^whatsapp-sempre-ligado$', 'contratado', 'Guardião do WhatsApp', null, null, 3, 'atendimento'),
  ('cron-wa-consultas-prazo', false, 'Passa a conversa quando o robô não chega', 'apoio', 'edge', 0, false, 'cron', 'wa-consultas-agente-prazo', 'contratado', 'Chamador da Equipa', null, null, 3, 'atendimento'),
  ('radar', false, 'Assiste a vídeos e tira ideias', 'laboratório', 'vps', 0, false, 'radar', null, 'contratado', 'Olheiro de Vídeos', null, null, 2, 'claude-ai'),
  ('batedor', true, 'Novidades de IA ao domingo', 'laboratório', 'vps', 0, false, 'corridas', null, 'contratado', 'Caçador de Novidades', 'Trabalha ao domingo', null, 2, 'radar'),
  ('arquiteto-sites', true, 'Faz e vigia os sites', 'laboratório', 'vps', 0, false, 'corridas', null, 'contratado', 'Construtor de Sites', null, null, 2, 'radar'),
  ('vendedor-servicos', true, 'Parado por ordem do Danilo', 'laboratório', 'vps', 0, false, 'corridas', null, 'contratado', 'Vendedor de Sites', null, null, 2, 'radar'),
  ('gestor-em-dia', true, 'Cuida da app Em Dia', 'laboratório', 'vps', 0, false, 'corridas', null, 'contratado', 'Dono do Em Dia', null, null, 2, 'radar'),
  ('estudio', true, 'Liga o Bora Studio', 'laboratório', 'pc', 0, false, 'corridas', null, 'contratado', 'Estúdio de Cinema', null, null, 2, 'radar'),
  ('caca-clientes', false, 'Procura quem precisa de site', 'laboratório', 'vps', 0, false, 'e2e_log', '^caca-clientes$', 'contratado', 'Caçador de Clientes', null, null, 2, 'radar'),
  ('gfc-manutencao', false, 'Mantém o site do Guarda FC', 'laboratório', 'nuvem', 0, false, 'e2e_log', '^gfc-manutencao$', 'contratado', 'Site do Clube', null, null, 2, 'radar'),
  ('trader', false, 'Silenciado por ordem do Danilo', 'laboratório', 'vps', 0, false, 'corridas', null, 'suspenso', 'Robô da Bolsa', null, null, 2, 'radar'),
  ('contratador', false, 'Vai testar e recomendar agentes', 'rh', 'vps', 0, false, 'nenhuma', null, 'vaga', 'Chefe da Contratação', null, 'Vaga aberta', 1, 'claude-ai'),
  ('flutter-reviewer', false, 'Candidato: revê o código da app', 'rh', 'pc', 0, false, 'nenhuma', null, 'entrevista', 'Revisor da App', null, 'Candidato, à espera da prova', 1, 'contratador'),
  ('database-reviewer', false, 'Candidato: revê mudanças na base de dados', 'rh', 'pc', 0, false, 'nenhuma', null, 'entrevista', 'Revisor da Base', null, 'Candidato, à espera da prova', 1, 'contratador'),
  ('silent-failure-hunter', false, 'Candidato: acha erros escondidos', 'rh', 'pc', 0, false, 'nenhuma', null, 'entrevista', 'Caçador de Falhas', null, 'Candidato, à espera da prova', 1, 'contratador'),
  ('pc', false, 'Sinal de 5 em 5 minutos', 'casa', 'pc', 0, false, 'maquina', 'pc', 'contratado', 'PC do Danilo', null, null, 0, 'claude-ai'),
  ('vps', false, 'Ligado 24 horas', 'casa', 'vps', 0, false, 'maquina', 'vps', 'contratado', 'Servidor da Bora', null, null, 0, 'pc')
on conflict (agente) do nothing;

-- 2. Andar, chefe, nome e fonte de TODOS os 79 (também os que já existiam).
update public.agentes_estado as a
   set andar = v.andar, chefe = v.chefe, nome_visivel = v.nome, fonte_sinal = v.fonte, sinal_chave = v.chave,
       horario = coalesce(v.horario, a.horario), nota_sinal = v.nota,
       fase = case when a.arquivado then 'saiu' when a.fase <> 'contratado' and a.fase <> v.fase then a.fase else v.fase end
  from (values
  ('claude-ai', 10, 'danilo', 'Diretora Geral', 'Claude.ai: decide o que não é dinheiro', 'e2e_log', '^(assistente-danilo|ronda-2h|livro-comum|perguntas-hermes)$', null, null, 'contratado'),
  ('emerson', 10, 'claude-ai', 'Chefe das Tarefas', 'Emerson: reparte o trabalho pelos outros', 'corridas', null, null, null, 'contratado'),
  ('dipsy', 10, 'claude-ai', 'Substituto da Diretora', 'Dipsy: entra quando a Claude.ai fica sem limite', 'e2e_log', 'dipsy', null, null, 'contratado'),
  ('assistente-danilo', 10, 'claude-ai', 'Assistente do Danilo', 'Bom dia, ronda e fecho do dia', 'e2e_log', '^assistente-danilo$', null, null, 'contratado'),
  ('porteiro-telegram', 10, 'claude-ai', 'Porteiro do Telegram', 'Entrega as mensagens no teu Telegram', 'e2e_log', '^porteiro-telegram$', null, null, 'contratado'),
  ('livro-comum', 10, 'claude-ai', 'Guardião do Livro', 'Mantém o livro comum igual para todos', 'e2e_log', '^livro-comum$', null, null, 'contratado'),
  ('ronda-2h', 10, 'claude-ai', 'Ronda das Missões', 'Vê de 2 em 2 horas o que ficou a meio', 'e2e_log', '^ronda-2h$', null, null, 'contratado'),
  ('melhoria-semanal', 10, 'claude-ai', 'Melhoria da Semana', 'Ao domingo corrige o que falhou', 'e2e_log', '^melhoria-semanal$', 'Trabalha ao domingo', null, 'contratado'),
  ('fiscal', 9, 'claude-ai', 'Fiscal das Provas', 'Refaz a prova de cada trabalho', 'corridas', null, null, null, 'contratado'),
  ('seguranca', 9, 'fiscal', 'Guarda dos Acessos', 'Permissões e segredos', 'corridas', null, null, null, 'contratado'),
  ('cron-saude-chaves', 9, 'fiscal', 'Guarda das Chaves', 'Testa as chaves de hora a hora', 'cron', 'saude_chaves_verificar', null, null, 'contratado'),
  ('juiz-diario', 9, 'fiscal', 'Juiz das Conversas', 'Lê as conversas do dia e dá nota', 'e2e_log', '^juiz-diario$', null, null, 'contratado'),
  ('cron-vigia-dinheiro', 9, 'fiscal', 'Vigia do Dinheiro', 'Procura contas que não batem', 'cron', 'vigia-dinheiro-diario', null, null, 'contratado'),
  ('financeiro', 8, 'claude-ai', 'Chefe das Contas', 'Contabilista, fecho do mês e faturas', 'corridas', null, null, null, 'contratado'),
  ('cobrador', 8, 'financeiro', 'Cobrador da Semana', 'Fecho semanal e cobranças', 'corridas', null, null, null, 'contratado'),
  ('crescimento', 8, 'financeiro', 'Contador dos Números', 'Pedidos, clientes e metas', 'corridas', null, null, null, 'contratado'),
  ('burocracia', 8, 'financeiro', 'Papéis e Prazos', 'Apoios e papelada oficial', 'corridas', null, null, null, 'contratado'),
  ('cron-talao-reler', 8, 'financeiro', 'Leitor de Talões', 'Lê a foto do talão do estafeta', 'cron', 'talao-reler-falhados', null, null, 'contratado'),
  ('cron-payments-reconciler', 8, 'financeiro', 'Conferente de Pagamentos', 'Compara a Stripe com os pedidos', 'cron', 'payments-reconciler-daily', null, null, 'contratado'),
  ('cron-robos-precos', 8, 'financeiro', 'Vigia dos Preços', 'Avisa quando um preço parece errado', 'cron', 'robos-precos-alarme', null, null, 'contratado'),
  ('claude-code', 7, 'claude-ai', 'Programador Chefe', 'Claude Code: missões de código', 'e2e_log', '-\d\d-\d\d$', null, null, 'contratado'),
  ('engenheiro', 7, 'claude-code', 'Mecânico da App', 'Erros e consertos pequenos', 'corridas', null, null, null, 'contratado'),
  ('lancamentos', 7, 'claude-code', 'Publicador de Apps', 'Play Store, Apple e web', 'corridas', null, null, null, 'contratado'),
  ('zelador', 7, 'claude-code', 'Zelador do Servidor', 'Memória, cópias e atualizações', 'corridas', null, null, null, 'contratado'),
  ('cron-vigia-servidor', 7, 'claude-code', 'Vigia do Servidor', 'Mede o servidor de 5 em 5 minutos', 'cron', 'vigia-servidor', null, null, 'contratado'),
  ('faxineiro-vps', 7, 'claude-code', 'Faxineiro do Disco', 'Limpa o disco do servidor', 'e2e_log', '^faxineiro-vps$', null, null, 'contratado'),
  ('guardiao-ram', 7, 'claude-code', 'Guarda da Memória', 'Não deixa o teu PC travar', 'e2e_log', '^guardiao-ram$', null, null, 'contratado'),
  ('cron-robot-b', 7, 'claude-code', 'Caçador de Melhorias', 'Procura melhorias na app de hora a hora', 'cron', 'robot-b-hourly', null, null, 'contratado'),
  ('muse', 6, 'claude-ai', 'Chefe do Marketing', 'Muse: por enquanto só vídeos', 'nenhuma', null, null, 'Trabalha fora, na Meta. Não regista aqui', 'contratado'),
  ('redes', 6, 'muse', 'Agenda das Redes', 'Dono do calendário das redes', 'corridas', null, null, null, 'contratado'),
  ('designer', 6, 'muse', 'Artista dos Cartazes', 'Artes e impressos', 'corridas', null, null, null, 'contratado'),
  ('fabrica-videos', 6, 'muse', 'Produtor de Vídeos', 'Monta e publica os vídeos das personagens', 'e2e_log', '^fabrica-videos$', null, null, 'contratado'),
  ('comunidade-24h', 6, 'muse', 'Vigia dos Comentários', 'Ronda dos comentários das personagens', 'e2e_log', '^comunidade-24h$', null, null, 'contratado'),
  ('redes-grupos-auto', 6, 'muse', 'Divulgador dos Grupos', 'Publica nos grupos do Facebook', 'e2e_log', '^redes-grupos-auto$', null, null, 'contratado'),
  ('sons-do-ceus', 6, 'muse', 'Músico dos Salmos', 'Canal Sons do Céus', 'e2e_log', '^sons-do-ceus-diario$', null, null, 'contratado'),
  ('cron-receita-do-dia', 6, 'muse', 'Receita do Dia', 'Manda a receita aos clientes', 'cron', 'receita-do-dia-avisos', null, null, 'contratado'),
  ('cron-carrinhos-abandonados', 6, 'muse', 'Recuperador de Carrinhos', 'Lembra quem deixou o carrinho a meio', 'cron', 'carrinhos-abandonados-15min', null, null, 'contratado'),
  ('gestor-parceiros', 5, 'claude-ai', 'Gestor das Lojas', 'Cuida de cada loja parceira', 'corridas', null, null, null, 'contratado'),
  ('vendedor', 5, 'gestor-parceiros', 'Caçador de Lojas', 'Procura lojas novas. Parado por ordem do Danilo', 'corridas', null, null, null, 'contratado'),
  ('mercados', 5, 'gestor-parceiros', 'Catálogo dos Mercados', 'Faltas, fotos e produtos', 'corridas', null, null, null, 'contratado'),
  ('loja-online', 5, 'gestor-parceiros', 'Loja da Internet', 'Produtos e fornecedores', 'corridas', null, null, null, 'contratado'),
  ('cron-robo-mercados', 5, 'gestor-parceiros', 'Robô dos Mercados', 'Atualiza os produtos dos mercados', 'cron', 'robo-mercados-tick', null, null, 'contratado'),
  ('cron-robo-a3', 5, 'gestor-parceiros', 'Catálogo da A3', 'Atualiza a papelaria A3 às 7h', 'cron', 'robo-a3-catalogo-0700', null, null, 'contratado'),
  ('cron-robo-farmacias', 5, 'gestor-parceiros', 'Catálogo das Farmácias', 'Atualiza as farmácias duas vezes por dia', 'cron', 'robo-glovo-farmacias', null, null, 'contratado'),
  ('cron-robo-restaurantes', 5, 'gestor-parceiros', 'Menus dos Restaurantes', 'Compara os menus à segunda-feira', 'cron', 'robo-glovo-restaurantes', 'Trabalha à segunda-feira', null, 'contratado'),
  ('cron-vendas-whatsapp', 5, 'gestor-parceiros', 'Vendas no WhatsApp', 'Trata das compras pelo WhatsApp', 'cron', 'vendas-whatsapp-ronda', null, null, 'contratado'),
  ('torre', 4, 'claude-ai', 'Vigia dos Pedidos', 'Olha os pedidos e as corridas', 'corridas', null, null, null, 'contratado'),
  ('apoio-estafeta', 4, 'torre', 'Ajuda dos Estafetas', 'Ajuda por áudio quem está na rua', 'corridas', null, null, null, 'contratado'),
  ('gestor-servicos', 4, 'torre', 'Gestor dos Serviços', 'Limpeza, lavagem, marcações e reservas', 'corridas', null, null, null, 'contratado'),
  ('recrutador', 4, 'torre', 'Recrutador de Estafetas', 'Candidatos e lista de espera', 'corridas', null, null, null, 'contratado'),
  ('edge-documentos', 4, 'torre', 'Leitor de Documentos', 'Lê os documentos dos candidatos', 'ia_gastos', 'edge-documentos', null, null, 'contratado'),
  ('cron-partner-auto-dispatch', 4, 'torre', 'Chamador de Estafetas', 'Procura estafeta para cada pedido', 'cron', 'partner-auto-dispatch', null, null, 'contratado'),
  ('cron-parceiro-reaviso', 4, 'torre', 'Avisador das Lojas', 'Volta a tocar se a loja não aceita', 'cron', 'parceiro-reaviso', null, null, 'contratado'),
  ('cron-entrega-semanal-rotas', 4, 'torre', 'Rotas da Semana', 'Junta as entregas marcadas', 'cron', 'entrega-semanal-rotas', null, null, 'contratado'),
  ('cron-reservas-lembrete-2h', 4, 'torre', 'Lembrete das Reservas', 'Avisa 2 horas antes da mesa', 'cron', 'reservas_pro_reminders_2h', null, null, 'contratado'),
  ('cron-limpezas-lembrete-2h', 4, 'torre', 'Lembrete das Limpezas', 'Avisa 2 horas antes da limpeza', 'cron', 'cleaning-reminders-2h', null, null, 'contratado'),
  ('atendimento', 3, 'claude-ai', 'Chefe do Atendimento', 'WhatsApp, emails e comentários', 'corridas', null, null, null, 'contratado'),
  ('edge-atendente-voz', 3, 'atendimento', 'Voz do Telefone', 'Atende as chamadas', 'ia_gastos', 'edge-atendente-voz', null, null, 'contratado'),
  ('edge-amigo', 3, 'atendimento', 'Amigo da App', 'Conversa com o cliente na app', 'ia_gastos', 'edge-amigo', null, null, 'contratado'),
  ('edge-suporte', 3, 'atendimento', 'Suporte da App', 'Ajuda dentro da app', 'ia_gastos', 'edge-suporte', null, null, 'contratado'),
  ('cron-redes-bora', 3, 'atendimento', 'Mensagens do Facebook', 'Messenger e Instagram', 'cron', 'redes-bora', null, null, 'contratado'),
  ('edge-assistente', 3, 'atendimento', 'Ajudante de Compras', 'Ajuda o cliente a escolher', 'ia_gastos', 'edge-assistente', null, null, 'contratado'),
  ('whatsapp-sempre-ligado', 3, 'atendimento', 'Guardião do WhatsApp', 'Não deixa o WhatsApp cair', 'e2e_log', '^whatsapp-sempre-ligado$', null, null, 'contratado'),
  ('cron-wa-consultas-prazo', 3, 'atendimento', 'Chamador da Equipa', 'Passa a conversa quando o robô não chega', 'cron', 'wa-consultas-agente-prazo', null, null, 'contratado'),
  ('radar', 2, 'claude-ai', 'Olheiro de Vídeos', 'Assiste a vídeos e tira ideias', 'radar', null, null, null, 'contratado'),
  ('batedor', 2, 'radar', 'Caçador de Novidades', 'Novidades de IA ao domingo', 'corridas', null, 'Trabalha ao domingo', null, 'contratado'),
  ('arquiteto-sites', 2, 'radar', 'Construtor de Sites', 'Faz e vigia os sites', 'corridas', null, null, null, 'contratado'),
  ('vendedor-servicos', 2, 'radar', 'Vendedor de Sites', 'Parado por ordem do Danilo', 'corridas', null, null, null, 'contratado'),
  ('gestor-em-dia', 2, 'radar', 'Dono do Em Dia', 'Cuida da app Em Dia', 'corridas', null, null, null, 'contratado'),
  ('estudio', 2, 'radar', 'Estúdio de Cinema', 'Liga o Bora Studio', 'corridas', null, null, null, 'contratado'),
  ('caca-clientes', 2, 'radar', 'Caçador de Clientes', 'Procura quem precisa de site', 'e2e_log', '^caca-clientes$', null, null, 'contratado'),
  ('gfc-manutencao', 2, 'radar', 'Site do Clube', 'Mantém o site do Guarda FC', 'e2e_log', '^gfc-manutencao$', null, null, 'contratado'),
  ('trader', 2, 'radar', 'Robô da Bolsa', 'Silenciado por ordem do Danilo', 'corridas', null, null, null, 'suspenso'),
  ('contratador', 1, 'claude-ai', 'Chefe da Contratação', 'Vai testar e recomendar agentes', 'nenhuma', null, null, 'Vaga aberta', 'vaga'),
  ('flutter-reviewer', 1, 'contratador', 'Revisor da App', 'Candidato: revê o código da app', 'nenhuma', null, null, 'Candidato, à espera da prova', 'entrevista'),
  ('database-reviewer', 1, 'contratador', 'Revisor da Base', 'Candidato: revê mudanças na base de dados', 'nenhuma', null, null, 'Candidato, à espera da prova', 'entrevista'),
  ('silent-failure-hunter', 1, 'contratador', 'Caçador de Falhas', 'Candidato: acha erros escondidos', 'nenhuma', null, null, 'Candidato, à espera da prova', 'entrevista'),
  ('pc', 0, 'claude-ai', 'PC do Danilo', 'Sinal de 5 em 5 minutos', 'maquina', 'pc', null, null, 'contratado'),
  ('vps', 0, 'pc', 'Servidor da Bora', 'Ligado 24 horas', 'maquina', 'vps', null, null, 'contratado')
  ) as v(agente, andar, chefe, nome, papel, fonte, chave, horario, nota, fase)
 where a.agente = v.agente;

-- Arquivados e qualquer outro fora da lista: saiu, no andar do antigo departamento, debaixo do substituto (nunca se apaga).
update public.agentes_estado set fase = 'saiu' where arquivado and fase <> 'saiu';
update public.agentes_estado set andar = case departamento
    when 'direcao' then 10 when 'administracao' then 8 when 'operacao' then 4 when 'crescimento' then 6
    when 'marketing' then 6 when 'negocios' then 2 else 2 end
  where andar is null;
update public.agentes_estado set chefe = coalesce(chefe, split_part(substituto, ' ', 1), 'claude-ai') where chefe is null and andar < 10;
update public.agentes_estado set nome_visivel = coalesce(nome_visivel, initcap(replace(agente, '-', ' '))) where nome_visivel is null;

-- 3. A vista do prédio: um lugar por agente, sem repetidos (agente é chave primária).
create or replace view public.predio_lugares
with (security_invoker = true) as
select a.agente, coalesce(a.nome_visivel, a.agente) as nome, a.andar,
       case a.andar when 10 then 'Direção' when 9 then 'Auditoria e segurança' when 8 then 'Financeiro'
                    when 7 then 'Tecnologia' when 6 then 'Marketing' when 5 then 'Lojas e vendas'
                    when 4 then 'Entregas e serviços' when 3 then 'Apoio ao cliente'
                    when 2 then 'Laboratório e outros negócios' when 1 then 'RH e estágio' else 'Casa das máquinas' end as andar_nome,
       a.chefe, a.fonte_sinal, coalesce(a.sinal_chave, a.agente) as sinal_chave, a.horario, a.nota_sinal, a.fase, a.ligado, a.arquivado,
       a.papel, a.computador, a.substituto, a.teto_dia_eur, a.ultima_corrida
from public.agentes_estado a;
comment on view public.predio_lugares is 'Prédio da Bora: um lugar por agente (79 na cena + os que saíram), com andar, chefe, nome e fonte do sinal. Lê pelas RLS de agentes_estado (só admin).';
grant select on public.predio_lugares to authenticated;

-- PRONTO QUANDO:
--   select andar, count(*) filter (where fase <> 'saiu') as lugares, count(*) filter (where chefe is null) as sem_chefe
--     from public.predio_lugares group by andar order by andar desc;   -- 11 andares, 79 lugares fora os saídos, sem_chefe = 0
