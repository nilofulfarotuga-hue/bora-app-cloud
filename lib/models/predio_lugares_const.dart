// Gerado por gerar_lugares.py (missão predio-bora-2026-12-23, mudança do Danilo 23/12 16:13) a partir de
// .claude/.ai/missoes/predio-bora-2026-12-23/lugares-79.json — a mesma lista da cena 3D da Claude.ai.
// 79 lugares em 11 andares, com nome de 2 ou 3 palavras. É o espelho da migração b1; mudar lá e aqui ao mesmo tempo.
// Serve o modo de reserva do painel (quando a RPC admin_predio_estado ainda não existe) e os nomes.

class LugarConst {
  const LugarConst(this.agente, this.idCena, this.nome, this.papel, this.andar, this.chefe, this.fonte, this.chave, this.horario, this.nota, this.fase, this.computador);
  final String agente, idCena, nome, papel, chefe, fonte, fase;
  final int andar;
  final String? chave, horario, nota, computador;
}

/// Os 79 lugares do prédio (ordem = ordem na cena; o primeiro de cada andar é o chefe do andar).
const List<LugarConst> kLugares79 = [
  LugarConst('claude-ai', 'claude-ai', 'Diretora Geral', 'Claude.ai: decide o que não é dinheiro', 10, 'danilo', 'e2e_log', '^(assistente-danilo|ronda-2h|livro-comum|perguntas-hermes)\$', null, null, 'contratado', 'nuvem'),
  LugarConst('emerson', 'emerson', 'Chefe das Tarefas', 'Emerson: reparte o trabalho pelos outros', 10, 'claude-ai', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('dipsy', 'dipsy', 'Substituto da Diretora', 'Dipsy: entra quando a Claude.ai fica sem limite', 10, 'claude-ai', 'e2e_log', 'dipsy', null, null, 'contratado', 'pc'),
  LugarConst('assistente-danilo', 'assist', 'Assistente do Danilo', 'Bom dia, ronda e fecho do dia', 10, 'claude-ai', 'e2e_log', '^assistente-danilo\$', null, null, 'contratado', 'nuvem'),
  LugarConst('porteiro-telegram', 'porteiro', 'Porteiro do Telegram', 'Entrega as mensagens no teu Telegram', 10, 'claude-ai', 'e2e_log', '^porteiro-telegram\$', null, null, 'contratado', 'vps'),
  LugarConst('livro-comum', 'livro', 'Guardião do Livro', 'Mantém o livro comum igual para todos', 10, 'claude-ai', 'e2e_log', '^livro-comum\$', null, null, 'contratado', 'vps'),
  LugarConst('ronda-2h', 'sessoes', 'Ronda das Missões', 'Vê de 2 em 2 horas o que ficou a meio', 10, 'claude-ai', 'e2e_log', '^ronda-2h\$', null, null, 'contratado', 'nuvem'),
  LugarConst('melhoria-semanal', 'melhoria', 'Melhoria da Semana', 'Ao domingo corrige o que falhou', 10, 'claude-ai', 'e2e_log', '^melhoria-semanal\$', 'Trabalha ao domingo', null, 'contratado', 'nuvem'),
  LugarConst('fiscal', 'fiscal', 'Fiscal das Provas', 'Refaz a prova de cada trabalho', 9, 'claude-ai', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('seguranca', 'seguranca', 'Guarda dos Acessos', 'Permissões e segredos', 9, 'fiscal', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('cron-saude-chaves', 'chaves', 'Guarda das Chaves', 'Testa as chaves de hora a hora', 9, 'fiscal', 'cron', 'saude_chaves_verificar', null, null, 'contratado', 'edge'),
  LugarConst('juiz-diario', 'juiz', 'Juiz das Conversas', 'Lê as conversas do dia e dá nota', 9, 'fiscal', 'e2e_log', '^juiz-diario\$', null, null, 'contratado', 'vps'),
  LugarConst('cron-vigia-dinheiro', 'vdin', 'Vigia do Dinheiro', 'Procura contas que não batem', 9, 'fiscal', 'cron', 'vigia-dinheiro-diario', null, null, 'contratado', 'edge'),
  LugarConst('financeiro', 'financeiro', 'Chefe das Contas', 'Contabilista, fecho do mês e faturas', 8, 'claude-ai', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('cobrador', 'cobrador', 'Cobrador da Semana', 'Fecho semanal e cobranças', 8, 'financeiro', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('crescimento', 'crescimento', 'Contador dos Números', 'Pedidos, clientes e metas', 8, 'financeiro', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('burocracia', 'burocracia', 'Papéis e Prazos', 'Apoios e papelada oficial', 8, 'financeiro', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('cron-talao-reler', 'talao', 'Leitor de Talões', 'Lê a foto do talão do estafeta', 8, 'financeiro', 'cron', 'talao-reler-falhados', null, null, 'contratado', 'edge'),
  LugarConst('cron-payments-reconciler', 'conf', 'Conferente de Pagamentos', 'Compara a Stripe com os pedidos', 8, 'financeiro', 'cron', 'payments-reconciler-daily', null, null, 'contratado', 'edge'),
  LugarConst('cron-robos-precos', 'precos', 'Vigia dos Preços', 'Avisa quando um preço parece errado', 8, 'financeiro', 'cron', 'robos-precos-alarme', null, null, 'contratado', 'edge'),
  LugarConst('claude-code', 'claude-code', 'Programador Chefe', 'Claude Code: missões de código', 7, 'claude-ai', 'e2e_log', '-\\d\\d-\\d\\d\$', null, null, 'contratado', 'pc'),
  LugarConst('engenheiro', 'engenheiro', 'Mecânico da App', 'Erros e consertos pequenos', 7, 'claude-code', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('lancamentos', 'lancamentos', 'Publicador de Apps', 'Play Store, Apple e web', 7, 'claude-code', 'corridas', null, null, null, 'contratado', 'pc'),
  LugarConst('zelador', 'zelador', 'Zelador do Servidor', 'Memória, cópias e atualizações', 7, 'claude-code', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('cron-vigia-servidor', 'vserv', 'Vigia do Servidor', 'Mede o servidor de 5 em 5 minutos', 7, 'claude-code', 'cron', 'vigia-servidor', null, null, 'contratado', 'edge'),
  LugarConst('faxineiro-vps', 'fax', 'Faxineiro do Disco', 'Limpa o disco do servidor', 7, 'claude-code', 'e2e_log', '^faxineiro-vps\$', null, null, 'contratado', 'vps'),
  LugarConst('guardiao-ram', 'ram', 'Guarda da Memória', 'Não deixa o teu PC travar', 7, 'claude-code', 'e2e_log', '^guardiao-ram\$', null, null, 'contratado', 'pc'),
  LugarConst('cron-robot-b', 'robb', 'Caçador de Melhorias', 'Procura melhorias na app de hora a hora', 7, 'claude-code', 'cron', 'robot-b-hourly', null, null, 'contratado', 'edge'),
  LugarConst('muse', 'muse', 'Chefe do Marketing', 'Muse: por enquanto só vídeos', 6, 'claude-ai', 'nenhuma', null, null, 'Trabalha fora, na Meta. Não regista aqui', 'contratado', 'nuvem'),
  LugarConst('redes', 'redes', 'Agenda das Redes', 'Dono do calendário das redes', 6, 'muse', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('designer', 'designer', 'Artista dos Cartazes', 'Artes e impressos', 6, 'muse', 'corridas', null, null, null, 'contratado', 'pc'),
  LugarConst('fabrica-videos', 'fab', 'Produtor de Vídeos', 'Monta e publica os vídeos das personagens', 6, 'muse', 'e2e_log', '^fabrica-videos\$', null, null, 'contratado', 'vps'),
  LugarConst('comunidade-24h', 'com', 'Vigia dos Comentários', 'Ronda dos comentários das personagens', 6, 'muse', 'e2e_log', '^comunidade-24h\$', null, null, 'contratado', 'vps'),
  LugarConst('redes-grupos-auto', 'gru', 'Divulgador dos Grupos', 'Publica nos grupos do Facebook', 6, 'muse', 'e2e_log', '^redes-grupos-auto\$', null, null, 'contratado', 'vps'),
  LugarConst('sons-do-ceus', 'sons', 'Músico dos Salmos', 'Canal Sons do Céus', 6, 'muse', 'e2e_log', '^sons-do-ceus-diario\$', null, null, 'contratado', 'vps'),
  LugarConst('cron-receita-do-dia', 'rec', 'Receita do Dia', 'Manda a receita aos clientes', 6, 'muse', 'cron', 'receita-do-dia-avisos', null, null, 'contratado', 'edge'),
  LugarConst('cron-carrinhos-abandonados', 'carr', 'Recuperador de Carrinhos', 'Lembra quem deixou o carrinho a meio', 6, 'muse', 'cron', 'carrinhos-abandonados-15min', null, null, 'contratado', 'edge'),
  LugarConst('gestor-parceiros', 'gestor-parceiros', 'Gestor das Lojas', 'Cuida de cada loja parceira', 5, 'claude-ai', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('vendedor', 'vendedor', 'Caçador de Lojas', 'Procura lojas novas. Parado por ordem do Danilo', 5, 'gestor-parceiros', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('mercados', 'mercados', 'Catálogo dos Mercados', 'Faltas, fotos e produtos', 5, 'gestor-parceiros', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('loja-online', 'loja-online', 'Loja da Internet', 'Produtos e fornecedores', 5, 'gestor-parceiros', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('cron-robo-mercados', 'rmer', 'Robô dos Mercados', 'Atualiza os produtos dos mercados', 5, 'gestor-parceiros', 'cron', 'robo-mercados-tick', null, null, 'contratado', 'edge'),
  LugarConst('cron-robo-a3', 'ra3', 'Catálogo da A3', 'Atualiza a papelaria A3 às 7h', 5, 'gestor-parceiros', 'cron', 'robo-a3-catalogo-0700', null, null, 'contratado', 'edge'),
  LugarConst('cron-robo-farmacias', 'rfar', 'Catálogo das Farmácias', 'Atualiza as farmácias duas vezes por dia', 5, 'gestor-parceiros', 'cron', 'robo-glovo-farmacias', null, null, 'contratado', 'edge'),
  LugarConst('cron-robo-restaurantes', 'rglo', 'Menus dos Restaurantes', 'Compara os menus à segunda-feira', 5, 'gestor-parceiros', 'cron', 'robo-glovo-restaurantes', 'Trabalha à segunda-feira', null, 'contratado', 'edge'),
  LugarConst('cron-vendas-whatsapp', 'vwa', 'Vendas no WhatsApp', 'Trata das compras pelo WhatsApp', 5, 'gestor-parceiros', 'cron', 'vendas-whatsapp-ronda', null, null, 'contratado', 'edge'),
  LugarConst('torre', 'torre', 'Vigia dos Pedidos', 'Olha os pedidos e as corridas', 4, 'claude-ai', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('apoio-estafeta', 'apoio-estafeta', 'Ajuda dos Estafetas', 'Ajuda por áudio quem está na rua', 4, 'torre', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('gestor-servicos', 'gestor-servicos', 'Gestor dos Serviços', 'Limpeza, lavagem, marcações e reservas', 4, 'torre', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('recrutador', 'recrutador', 'Recrutador de Estafetas', 'Candidatos e lista de espera', 4, 'torre', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('edge-documentos', 'docs', 'Leitor de Documentos', 'Lê os documentos dos candidatos', 4, 'torre', 'ia_gastos', 'edge-documentos', null, null, 'contratado', 'edge'),
  LugarConst('cron-partner-auto-dispatch', 'cham', 'Chamador de Estafetas', 'Procura estafeta para cada pedido', 4, 'torre', 'cron', 'partner-auto-dispatch', null, null, 'contratado', 'edge'),
  LugarConst('cron-parceiro-reaviso', 'avl', 'Avisador das Lojas', 'Volta a tocar se a loja não aceita', 4, 'torre', 'cron', 'parceiro-reaviso', null, null, 'contratado', 'edge'),
  LugarConst('cron-entrega-semanal-rotas', 'rot', 'Rotas da Semana', 'Junta as entregas marcadas', 4, 'torre', 'cron', 'entrega-semanal-rotas', null, null, 'contratado', 'edge'),
  LugarConst('cron-reservas-lembrete-2h', 'lres', 'Lembrete das Reservas', 'Avisa 2 horas antes da mesa', 4, 'torre', 'cron', 'reservas_pro_reminders_2h', null, null, 'contratado', 'edge'),
  LugarConst('cron-limpezas-lembrete-2h', 'llim', 'Lembrete das Limpezas', 'Avisa 2 horas antes da limpeza', 4, 'torre', 'cron', 'cleaning-reminders-2h', null, null, 'contratado', 'edge'),
  LugarConst('atendimento', 'atendimento', 'Chefe do Atendimento', 'WhatsApp, emails e comentários', 3, 'claude-ai', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('edge-atendente-voz', 'voz', 'Voz do Telefone', 'Atende as chamadas', 3, 'atendimento', 'ia_gastos', 'edge-atendente-voz', null, null, 'contratado', 'edge'),
  LugarConst('edge-amigo', 'amigo', 'Amigo da App', 'Conversa com o cliente na app', 3, 'atendimento', 'ia_gastos', 'edge-amigo', null, null, 'contratado', 'edge'),
  LugarConst('edge-suporte', 'suporte', 'Suporte da App', 'Ajuda dentro da app', 3, 'atendimento', 'ia_gastos', 'edge-suporte', null, null, 'contratado', 'edge'),
  LugarConst('cron-redes-bora', 'face', 'Mensagens do Facebook', 'Messenger e Instagram', 3, 'atendimento', 'cron', 'redes-bora', null, null, 'contratado', 'edge'),
  LugarConst('edge-assistente', 'ass', 'Ajudante de Compras', 'Ajuda o cliente a escolher', 3, 'atendimento', 'ia_gastos', 'edge-assistente', null, null, 'contratado', 'edge'),
  LugarConst('whatsapp-sempre-ligado', 'gwa', 'Guardião do WhatsApp', 'Não deixa o WhatsApp cair', 3, 'atendimento', 'e2e_log', '^whatsapp-sempre-ligado\$', null, null, 'contratado', 'pc'),
  LugarConst('cron-wa-consultas-prazo', 'pas', 'Chamador da Equipa', 'Passa a conversa quando o robô não chega', 3, 'atendimento', 'cron', 'wa-consultas-agente-prazo', null, null, 'contratado', 'edge'),
  LugarConst('radar', 'radar', 'Olheiro de Vídeos', 'Assiste a vídeos e tira ideias', 2, 'claude-ai', 'radar', null, null, null, 'contratado', 'vps'),
  LugarConst('batedor', 'batedor', 'Caçador de Novidades', 'Novidades de IA ao domingo', 2, 'radar', 'corridas', null, 'Trabalha ao domingo', null, 'contratado', 'vps'),
  LugarConst('arquiteto-sites', 'arquiteto-sites', 'Construtor de Sites', 'Faz e vigia os sites', 2, 'radar', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('vendedor-servicos', 'vendedor-servicos', 'Vendedor de Sites', 'Parado por ordem do Danilo', 2, 'radar', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('gestor-em-dia', 'gestor-em-dia', 'Dono do Em Dia', 'Cuida da app Em Dia', 2, 'radar', 'corridas', null, null, null, 'contratado', 'vps'),
  LugarConst('estudio', 'estudio', 'Estúdio de Cinema', 'Liga o Bora Studio', 2, 'radar', 'corridas', null, null, null, 'contratado', 'pc'),
  LugarConst('caca-clientes', 'caca', 'Caçador de Clientes', 'Procura quem precisa de site', 2, 'radar', 'e2e_log', '^caca-clientes\$', null, null, 'contratado', 'vps'),
  LugarConst('gfc-manutencao', 'gfc', 'Site do Clube', 'Mantém o site do Guarda FC', 2, 'radar', 'e2e_log', '^gfc-manutencao\$', null, null, 'contratado', 'nuvem'),
  LugarConst('trader', 'trader', 'Robô da Bolsa', 'Silenciado por ordem do Danilo', 2, 'radar', 'corridas', null, null, null, 'suspenso', 'vps'),
  LugarConst('contratador', 'contratador', 'Chefe da Contratação', 'Vai testar e recomendar agentes', 1, 'claude-ai', 'nenhuma', null, null, 'Vaga aberta', 'vaga', 'vps'),
  LugarConst('flutter-reviewer', 'c1', 'Revisor da App', 'Candidato: revê o código da app', 1, 'contratador', 'nenhuma', null, null, 'Candidato, à espera da prova', 'entrevista', 'pc'),
  LugarConst('database-reviewer', 'c2', 'Revisor da Base', 'Candidato: revê mudanças na base de dados', 1, 'contratador', 'nenhuma', null, null, 'Candidato, à espera da prova', 'entrevista', 'pc'),
  LugarConst('silent-failure-hunter', 'c3', 'Caçador de Falhas', 'Candidato: acha erros escondidos', 1, 'contratador', 'nenhuma', null, null, 'Candidato, à espera da prova', 'entrevista', 'pc'),
  LugarConst('pc', 'pc', 'PC do Danilo', 'Sinal de 5 em 5 minutos', 0, 'claude-ai', 'maquina', 'pc', null, null, 'contratado', 'pc'),
  LugarConst('vps', 'vps', 'Servidor da Bora', 'Ligado 24 horas', 0, 'pc', 'maquina', 'vps', null, null, 'contratado', 'vps'),
];

LugarConst? lugarConst(String agente) {
  for (final l in kLugares79) {
    if (l.agente == agente) return l;
  }
  return null;
}
