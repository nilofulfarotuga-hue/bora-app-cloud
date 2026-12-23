import 'package:flutter/foundation.dart';

import 'definicoes_publicas.dart';

/// Interruptores do painel admin que ligam e desligam funções novas das apps
/// (adendo 4 e paridade, 29/10/2026). Todos vivem em `platform_settings` e
/// nenhum mexe em valores cobrados ou pagos.
///
/// A leitura passa por [lerDefinicoesPublicas] (tabela com sessão, `get_setting`
/// sem sessão). Se a leitura falhar, vale o valor de recurso de cada chave:
/// as funções simples ficam ligadas, as que dependem de IA ficam desligadas.
///
/// Cache de 2 minutos: o admin liga ou desliga e a app apanha logo a seguir.
class InterruptoresApp {
  InterruptoresApp._();
  static final InterruptoresApp instance = InterruptoresApp._();

  // Paridade pequena (chaves da página paridade-mundo).
  static const talheres = 'ask_cutlery';
  static const troco = 'ask_cash_change';
  static const detalhesMorada = 'ask_address_details';
  static const juntarMais = 'cart_add_more_strip';

  // Adendo 4.
  static const barraPedidoAtivo = 'feature_barra_pedido_ativo';
  static const fotoEntregaCliente = 'feature_foto_entrega_cliente';
  static const esgotadoAviso = 'feature_esgotado_aviso_cliente';
  static const esgotadoMinutos = 'feature_esgotado_minutos';
  static const habituaisHome = 'feature_habituais_home';
  static const avaliacaoComFoto = 'feature_avaliacao_com_foto';
  static const etiquetasMenu = 'feature_etiquetas_menu';
  static const etiquetasMenuIa = 'feature_etiquetas_menu_ia';
  static const resumoAvaliacoesIa = 'feature_resumo_avaliacoes_ia';
  static const funilPratos = 'feature_funil_pratos';
  static const ofertaGanhoVisivel = 'feature_oferta_ganho_visivel';
  static const mapaProcuraEstafeta = 'feature_mapa_procura_estafeta';

  // C6 (29/10/2026): modo ocupado do parceiro (+10 / +20 / +30 min). Nasce
  // DESLIGADO: sem resposta do servidor a app comporta-se como se não existisse.
  static const modoOcupadoParceiro = 'partner_busy_mode_enabled';

  // 17/11/2026: "Quando chamamos o estafeta?" nas lojas que não são de comida
  // (até 14 dias). Nasce LIGADO (pedido do Danilo); desligado, essas lojas
  // voltam aos minutos dos restaurantes.
  static const quandoChamarParceiro = 'parceiro_quando_chamar_ligado';

  // nota-90 B3 (05/12/2026): o registo de um fecho da app leva também o
  // rasto (onde rebentou ou ficou presa). Nasce LIGADO; desligado, a linha do
  // fecho segue como antes, sem rasto.
  static const rastoSaidaApp = 'saida_app_guardar_rasto';
  // nota-90 B4 (05/12/2026): pedir a avaliação da loja de apps a quem deu
  // 5 estrelas a um pedido entregue, no máximo uma vez a cada N dias.
  static const pedirAvaliacaoLoja = 'feature_pedir_avaliacao_loja';
  static const pedirAvaliacaoLojaDias = 'pedir_avaliacao_loja_dias';
  // 05/12/2026 (nota-90, B7): botão "Ordenar" nas listas de lojas do cliente
  // (mais perto, mais rápido, mais barato, melhor nota, mais pedidos). Nasce
  // LIGADO; desligado, as listas voltam à ordem de antes.
  static const ordenarLojas = 'feature_ordenar_lojas';
  // nota-90 · B6 (05/12/2026): página de avaliações da loja para o cliente
  // (ler as dos outros, denunciar, polegar por prato, "Mais gostado"). Sem
  // resposta do servidor fica DESLIGADA: as funções dela só existem depois da
  // migração do bloco.
  static const avaliacoesCliente = 'feature_avaliacoes_cliente';
  // 05/12/2026 (nota-90 B12): Perfil → Notificações, com a escolha por
  // categoria. Nasce DESLIGADO na app: sem resposta do servidor fica o botão
  // único "Novidades e promoções" de sempre.
  static const preferenciasNotificacoes = 'feature_preferencias_notificacoes';
  // 05/12/2026 (nota-90 B11): pedido em curso no ecrã bloqueado do Android
  // (aviso fixo e silencioso com barra de progresso e hora prevista). Nasce
  // DESLIGADO na app: sem resposta do servidor não aparece aviso nenhum.
  static const pedidoEcraBloqueado = 'feature_pedido_ecra_bloqueado';
  // 05/12/2026 (nota-90 B13): pedido em grupo (um link, cada pessoa junta os
  // seus pratos, quem abriu paga). Nasce DESLIGADO na app: as funções dele só
  // existem depois da migração do bloco.
  static const pedidoGrupo = 'feature_pedido_grupo';
  // nota-90 B0.1 (05/12/2026): sistema visual v2 (superfícies quentes, cantos
  // e sombras numa só escala, categorias a respirar). Nasce DESLIGADO: sem
  // resposta do servidor a app fica com o desenho de sempre.
  static const visualV2 = 'feature_visual_v2';
  // nota-90 B0.1 (05/12/2026): Perfil → Aparência (Automático / Claro /
  // Escuro). Nasce DESLIGADO e só vale com o visual v2 ligado: o escuro só
  // existe no desenho novo.
  static const modoEscuro = 'feature_modo_escuro';
  // nota-90 B0.1 (06/12/2026): Perfil → Tamanho da letra (Normal / Grande /
  // Muito grande). Nasce DESLIGADO: sem resposta do servidor a letra fica a
  // do telemóvel, como sempre.
  static const letraGrande = 'feature_letra_grande';
  // nota-90 A2 (05/12/2026): convite por link (link pessoal, botões de
  // partilha, convite aplicado sozinho ao criar conta). Nasce DESLIGADO: sem
  // resposta do servidor o ecrã "Convidar amigos" fica como era.
  static const conviteLink = 'feature_convite_link';
  // 05/12/2026 (nota-90 B15): TEMPOS JUSTOS — a promessa de entrega passa a
  // vir do servidor, em intervalo ("35–45 min · até às 13:10"), igual em todos
  // os ecrãs. Nasce DESLIGADO: sem resposta do servidor cada ecrã mostra o
  // tempo que mostrava antes.
  static const temposJustos = 'feature_tempos_justos';
  // 05/12/2026 (nota-90 B15, DINHEIRO): GARANTIA DE PONTUALIDADE — pedido
  // entregue mais de 15 min depois do fim prometido dá tokens ao cliente. Quem
  // paga é o servidor; na app o interruptor só liga a frase da garantia.
  // Nasce DESLIGADO.
  static const garantiaPontualidade = 'feature_garantia_pontualidade';
  // 05/12/2026 (nota-90 B14): "Enviar como presente" no checkout e o
  // cartão-presente Bora. Nascem DESLIGADOS na app e no servidor: as funções
  // deles só existem depois da migração do bloco.
  static const enviarPresente = 'feature_enviar_presente';
  static const presenteApagarDias = 'presente_apagar_dias';
  static const cartaoPresente = 'feature_cartao_presente';
  // 05/12/2026 (nota-90 B9): secção "Descobrir" na página inicial do cliente
  // (coleções de lojas que mudam sozinhas e listas prontas de mercado). Nasce
  // DESLIGADO na app: as funções e tabelas dela só existem depois da migração
  // do bloco; sem resposta do servidor a secção não aparece.
  static const descobrir = 'feature_descobrir';
  // 05/12/2026 (nota-90 B10): página inicial viva (muda com a hora, o tempo
  // na Guarda e os eventos; "Para ti"; saudação pela hora). Nasce DESLIGADA
  // na app: sem resposta do servidor a página fica exatamente como era. As
  // três partes desligam-se em separado no painel; sem resposta ficam
  // ligadas, porque só contam com a página viva ligada.
  static const inicioVivo = 'feature_inicio_vivo';
  static const inicioVivoTempo = 'inicio_vivo_tempo';
  static const inicioVivoEventos = 'inicio_vivo_eventos';
  static const inicioVivoParaTi = 'inicio_vivo_para_ti';
  // nota-90 b1 (06/12/2026): Apple Pay na folha do cartão (só iPhone). Nasce
  // DESLIGADO: sem resposta do servidor o botão não aparece. Não mexe em
  // nenhum valor cobrado; o pagamento é o mesmo PaymentIntent do cartão.
  static const applePay = 'feature_apple_pay';
  // nota-90 B24 (06/12/2026): a app do estafeta em inglês (linha "Idioma da
  // app" no separador Conta e escolha gravada na conta). Nasce DESLIGADO:
  // sem resposta do servidor a linha não aparece.
  static const estafetaIngles = 'feature_estafeta_ingles';
  // nota-90 B25 (06/12/2026): "A caminho de casa" na app do estafeta (marca o
  // destino e recebe primeiro os pedidos nesse sentido). Mexe no despacho, por
  // isso nasce DESLIGADO: sem resposta do servidor o atalho não aparece, e o
  // servidor também recusa e ignora o destino enquanto estiver desligado.
  static const caminhoCasa = 'feature_caminho_casa';
  // nota-90 B26 (06/12/2026): "Pedidos à espera" na app do estafeta (lista dos
  // pedidos perto à procura de estafeta e botão "Fico com este"). Mexe no
  // despacho, por isso nasce DESLIGADO: sem resposta do servidor o atalho não
  // aparece, e o servidor também recusa enquanto estiver desligado.
  static const pedidosAEspera = 'feature_pedidos_a_espera';
  // nota-90 B27 (06/12/2026): "Agendar e melhores horas" na app do estafeta
  // ("vou estar online amanhã das 12 às 15" e o gráfico das melhores horas e
  // zonas). Nasce DESLIGADO: as funções dele só existem depois da migração do
  // bloco; sem resposta do servidor o atalho não aparece.
  static const agendaEstafeta = 'feature_agenda_estafeta';
  // nota-90 B28 (06/12/2026): ajuda por IA para estafetas (perguntas por
  // texto ou voz, com as regras do Bora e o pedido em curso; passa a uma
  // pessoa). Nasce DESLIGADA: sem resposta do servidor o botão não aparece, e
  // a Edge Function ajuda-estafeta também recusa enquanto estiver desligada.
  static const ajudaIaEstafeta = 'feature_ajuda_ia_estafeta';
  // nota-90 B29 (06/12/2026): Porta certa — o estafeta guarda o pino exato e
  // uma foto da entrada para a próxima entrega na mesma morada (só estafetas
  // veem). Nasce DESLIGADO: as funções dele só existem depois da migração do
  // bloco; sem resposta do servidor o cartão não aparece.
  static const portaCerta = 'feature_porta_certa';
  // nota-90 B30 (06/12/2026, DINHEIRO): "Levantar já" — o estafeta levanta o
  // saldo já ganho quando quiser (mínimo 10 €, sem taxa, uma vez por dia).
  // Nasce DESLIGADO: sem resposta do servidor o cartão não aparece, e o
  // servidor recusa os pedidos com o interruptor desligado.
  static const levantarJa = 'feature_levantar_ja';
  // nota-90 B31 (06/12/2026): metas da semana do estafeta (15 entregas = 5 €,
  // 30 = mais 7 €, teto semanal para todos). MEXE EM DINHEIRO (o bónus entra no
  // acerto semanal), por isso nasce DESLIGADO: sem resposta do servidor a barra
  // não aparece, e o servidor dá 0 € de bónus enquanto estiver desligado.
  static const metasSemana = 'feature_metas_semana';
  // nota-90 B32 (06/12/2026): Bora+ (assinatura com entrega grátis a partir
  // de 15 €). MEXE EM DINHEIRO, por isso nasce DESLIGADO: sem resposta do
  // servidor a entrada no Perfil não aparece, e o servidor não dá desconto
  // nenhum enquanto estiver desligado.
  static const boraMais = 'feature_bora_mais';
  // nota-90 B33 (06/12/2026): "Lista mais barata da Guarda" — o cliente
  // escreve ou fotografa a lista e o Bora compara os supermercados (uma loja
  // ou duas na mesma volta, +1,50 € por loja a mais: DINHEIRO). Nasce
  // DESLIGADO: sem resposta do servidor a entrada não aparece, e o servidor
  // recusa as comparações com o interruptor desligado.
  static const listaMaisBarata = 'feature_lista_mais_barata';
  // nota-90 B34 (06/12/2026): "Qualquer prato da Guarda" — o Amigo Bora
  // encontra na cidade o restaurante de um prato que nenhuma loja do Bora tem
  // e abre um Favor já preenchido. Nasce DESLIGADO: sem resposta do servidor a
  // app não diz ao Amigo que sabe abrir este pedido (fica o Favor normal).
  static const pratoDaCidade = 'feature_prato_da_cidade';
  // nota-90 B35 (06/12/2026): entrega de vizinhos (2 pedidos da mesma loja,
  // menos de 400 m pela estrada, 10 min: cada um paga metade da taxa de
  // entrega). MEXE EM DINHEIRO (devolução à carteira), por isso nasce
  // DESLIGADO: sem resposta do servidor o aviso não aparece, e o servidor não
  // forma pares enquanto estiver desligado.
  static const entregaVizinhos = 'feature_entrega_vizinhos';
  // nota-90 B37 (06/12/2026): Casa no automático — Perfil → calendário da
  // casa (limpezas dos planos, cabaz semanal com confirmação na véspera,
  // lembretes da farmácia) e resumo ao domingo. Nasce DESLIGADO: as funções
  // dele só existem depois da migração do bloco.
  static const planoCasa = 'feature_plano_casa';
  // nota-90 B38 (06/12/2026): pedido por TELEFONE pago por link (quem liga ou
  // um familiar). Nasce DESLIGADO. A app não o usa: quem o lê é a atendente de
  // voz (voz-cerebro) e a base; fica aqui para o painel o listar com os outros.
  static const pedidoTelefone = 'feature_pedido_telefone';
  // 16/12/2026 (vendas-whatsapp): o robô do WhatsApp da loja vende pela
  // conversa (lojas, carrinho, conta, dinheiro ou link de pagamento). Nasce
  // DESLIGADO: só os números de vendas_whatsapp_numeros_teste compram.
  static const vendasWhatsapp = 'vendas_whatsapp_ligado';
  // nota-90 B16 (06/12/2026): página "Saúde da loja" na app do parceiro
  // (números, comparação com o período anterior, 3 conselhos, CSV/PDF). Nasce
  // DESLIGADA: a função dela só existe depois da migração do bloco.
  static const saudeLoja = 'feature_saude_loja';
  // nota-90 B17 (06/12/2026): IA de menu — a IA sugere a descrição e as
  // etiquetas de um prato e o parceiro aprova antes de o cliente ver. Nasce
  // DESLIGADO: as funções dela só existem depois da migração do bloco.
  static const menuIaDescricoes = 'feature_menu_ia_descricoes';
  // nota-90 B19 (06/12/2026): talão de cozinha do parceiro (pré-visualizar,
  // imprimir pelo navegador/sistema, ficheiro ESC/POS e "imprimir sozinho ao
  // aceitar"). Nasce DESLIGADO: sem resposta do servidor nada aparece.
  static const talaoCozinha = 'feature_talao_cozinha';
  // nota-90 B20 (06/12/2026): equipa da loja (o dono convida funcionários
  // com permissões) e "trocar de loja" no topo. Nasce DESLIGADO: as funções
  // dela só existem depois da migração do bloco.
  static const equipaLojas = 'feature_equipa_lojas';
  // nota-90 B21 (06/12/2026): horários especiais e feriados — o parceiro marca
  // dias fechados ou com horário diferente (com nome: "Natal") e o cliente vê
  // o aviso na loja e no agendamento. Nasce DESLIGADO: sem resposta do
  // servidor a app fica como era (os dias fechados de sempre continuam).
  static const horariosEspeciais = 'feature_horarios_especiais';
  // nota-90 B22 (06/12/2026): "Depois da entrega" na app do parceiro.
  // Agradecer ao cliente de um pedido entregue e cupões da loja (pagos pela
  // loja, descontados no acerto semanal). Nascem DESLIGADOS: as funções deles
  // só existem depois da migração do bloco.
  static const agradecerCliente = 'feature_agradecer_cliente';
  static const cupoesLoja = 'feature_cupoes_loja';
  // nota-90 B23 (06/12/2026): assistente do parceiro (perguntas sobre os
  // números da própria loja, Claude Haiku). Nasce DESLIGADO: sem resposta do
  // servidor o cartão não aparece na app do parceiro.
  static const assistenteParceiroIa = 'feature_assistente_parceiro_ia';
  // nota-90 B18 (06/12/2026): DESTAQUE BORA — o parceiro compra destaque no
  // topo da categoria, na faixa da página inicial ou no topo da pesquisa, e o
  // cliente vê-o com a etiqueta "Patrocinado". Nasce DESLIGADO: sem resposta
  // do servidor não aparece nem se pede. A cobrança no acerto é outra chave,
  // só do servidor (`destaque_cobrar_no_acerto`, dinheiro).
  static const destaqueBora = 'feature_destaque_bora';
  // nota-90 B41 (06/12/2026): painel admin com o menu por tarefas (Hoje,
  // Pedidos, Pessoas, Lojas, Dinheiro, Marketing, Robôs, Definições) e o ecrã
  // "Hoje". Nasce DESLIGADO: sem resposta do servidor o menu fica o de sempre.
  static const menuTarefasAdmin = 'feature_admin_menu_tarefas';
  // vigias-painel-2026-12-23 (B3): PAINEL DE EMPRESA GRANDE — 6 áreas fixas
  // (Hoje, Pedidos, Pessoas e Lojas, Dinheiro, Robôs, Definições), no máximo 8
  // entradas por área, o resto em "Ver tudo" e na pesquisa; Hoje com o que
  // precisa do Danilo, pedidos ao vivo, casos e gráficos. Nasce DESLIGADO: sem
  // resposta do servidor o painel fica o de sempre. Nenhuma entrada se perde.
  static const painelNovoAdmin = 'feature_admin_painel_novo';
  // nota-90 B36 (06/12/2026, DINHEIRO): MOEDA DA GUARDA — os tokens também ao
  // balcão das lojas parceiras que aderirem (o cliente mostra o código que
  // muda, a loja regista a compra). As contas são do servidor; na app o
  // interruptor só mostra as entradas. Nasce DESLIGADO.
  static const moedaGuarda = 'feature_moeda_guarda';
  // 07/12/2026 (fecho-tudo, bloco A): CARA NOVA da app do cliente (Início,
  // Loja, Carrinho, Acompanhar o pedido) — desenho aprovado pelo Danilo a
  // 07/12. Só muda o aspeto (cores, letra, cartões), nunca o caminho do
  // pedido, e só vale por cima do visual v2. Nasce DESLIGADO: sem resposta do
  // servidor os ecrãs ficam como estão.
  static const caraNovaCliente = 'feature_cara_nova_cliente';
  // 14/12/2026 (estafeta-nao-se-engana, B5): botão "Ler código de barras" na
  // lista de compras do estafeta. Nasce DESLIGADO; não mexe em nenhum valor.
  static const codigoBarrasEstafeta = 'estafeta_codigo_barras_ativo';
  // 15/12/2026 (partilha-no-inicio): "Partilha o teu link e ganha" no topo do
  // Início da cara nova, no lugar da faixa "Chega a horas ou ganhas 1 €".
  // Só muda o que se mostra; o convite e a garantia continuam no servidor.
  // Recurso LIGADO (pedido do Danilo); desligado no painel volta a faixa da
  // garantia e o convite fica só na linha pequena mais abaixo.
  static const conviteNoTopo = 'feature_convite_no_topo';
  // 15/12/2026 (estafeta-sem-total): o estafeta vê quanto o cliente pagou?
  // Padrão Uber Eats/Glovo: NÃO — vê o que ganha, e dinheiro só quando tem de
  // o receber à porta ou pagar na loja. Nasce DESLIGADO: sem resposta do
  // servidor fica escondido. Só apresentação; nenhuma conta muda.
  static const estafetaVeTotalCliente = 'estafeta_ve_total_cliente';
  // Os números da garantia de pontualidade (B15) que a faixa "Chega a horas
  // ou ganhas 1 €" da cara nova mostra. Só se LEEM: quem paga é o servidor.
  static const garantiaTokens = 'garantia_pontualidade_tokens';
  static const garantiaAtrasoMin = 'garantia_pontualidade_atraso_min';

  /// Valor de recurso quando o servidor não responde.
  static const Map<String, Object> _recurso = <String, Object>{
    talheres: true,
    troco: true,
    detalhesMorada: true,
    juntarMais: true,
    barraPedidoAtivo: true,
    fotoEntregaCliente: true,
    esgotadoAviso: true,
    esgotadoMinutos: 10,
    habituaisHome: true,
    avaliacaoComFoto: true,
    etiquetasMenu: true,
    etiquetasMenuIa: false,
    resumoAvaliacoesIa: false,
    funilPratos: true,
    ofertaGanhoVisivel: true,
    mapaProcuraEstafeta: true,
    modoOcupadoParceiro: false,
    quandoChamarParceiro: true,
    rastoSaidaApp: true,
    pedirAvaliacaoLoja: true,
    pedirAvaliacaoLojaDias: 90,
    ordenarLojas: true,
    avaliacoesCliente: false,
    preferenciasNotificacoes: false,
    pedidoEcraBloqueado: false,
    pedidoGrupo: false,
    visualV2: false,
    modoEscuro: false,
    letraGrande: false,
    conviteLink: false,
    temposJustos: false,
    garantiaPontualidade: false,
    enviarPresente: false,
    presenteApagarDias: 7,
    cartaoPresente: false,
    descobrir: false,
    inicioVivo: false,
    inicioVivoTempo: true,
    inicioVivoEventos: true,
    inicioVivoParaTi: true,
    applePay: false,
    estafetaIngles: false,
    caminhoCasa: false,
    pedidosAEspera: false,
    agendaEstafeta: false,
    ajudaIaEstafeta: false,
    portaCerta: false,
    levantarJa: false,
    metasSemana: false,
    boraMais: false,
    listaMaisBarata: false,
    pratoDaCidade: false,
    entregaVizinhos: false,
    planoCasa: false,
    pedidoTelefone: false,
    saudeLoja: false,
    menuIaDescricoes: false,
    talaoCozinha: false,
    equipaLojas: false,
    horariosEspeciais: false,
    agradecerCliente: false,
    cupoesLoja: false,
    assistenteParceiroIa: false,
    destaqueBora: false,
    menuTarefasAdmin: false,
    painelNovoAdmin: false,
    moedaGuarda: false,
    caraNovaCliente: false,
    codigoBarrasEstafeta: false,
    conviteNoTopo: true,
    estafetaVeTotalCliente: false,
    garantiaTokens: 200,
    garantiaAtrasoMin: 15,
  };

  final Map<String, Object?> _cache = <String, Object?>{};
  DateTime? _lidoEm;
  Future<void>? _aLer;

  /// Só para testes: fixa valores sem ir ao servidor.
  @visibleForTesting
  void definirParaTeste(Map<String, Object?> valores) {
    _cache
      ..clear()
      ..addAll(valores);
    _lidoEm = DateTime.now();
    _aLer = null;
  }

  @visibleForTesting
  void esquecer() {
    _cache.clear();
    _lidoEm = null;
    _aLer = null;
  }

  bool get _fresco =>
      _lidoEm != null && DateTime.now().difference(_lidoEm!).inMinutes < 2;

  Future<void> _garantir() {
    if (_fresco) return Future<void>.value();
    return _aLer ??= _ler().whenComplete(() => _aLer = null);
  }

  Future<void> _ler() async {
    try {
      final lido = await lerDefinicoesPublicas(_recurso.keys.toList());
      _cache
        ..clear()
        ..addAll(lido);
      // Só conta como lido se veio alguma coisa: mapa vazio = sem rede, volta
      // a tentar na próxima.
      if (lido.isNotEmpty) _lidoEm = DateTime.now();
    } catch (e) {
      debugPrint('[InterruptoresApp] leitura falhou: $e');
    }
  }

  static bool _comoBool(Object? v, bool recurso) {
    if (v is bool) return v;
    if (v is String) {
      final s = v.replaceAll('"', '').trim().toLowerCase();
      if (s == 'true') return true;
      if (s == 'false') return false;
    }
    return recurso;
  }

  static int _comoInt(Object? v, int recurso) {
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.replaceAll('"', '').trim()) ?? recurso;
    return recurso;
  }

  /// A função [chave] está ligada? Nunca lança.
  Future<bool> ligado(String chave) async {
    await _garantir();
    final recurso = (_recurso[chave] as bool?) ?? true;
    return _comoBool(_cache[chave], recurso);
  }

  /// Como [ligado], mas distingue "não deu para ler" de "desligado": devolve
  /// `null` quando o servidor não respondeu (sem rede) ou não trouxe esta
  /// chave, em vez do valor de recurso. Serve a quem GRAVA o valor no
  /// aparelho e não pode trocar o que lá está por um recurso (nota-90 B0.1,
  /// 06/12/2026). Nunca lança.
  Future<bool?> lidoDoServidor(String chave) async {
    await _garantir();
    if (!_cache.containsKey(chave)) return null;
    final v = _cache[chave];
    final comoFalse = _comoBool(v, false);
    final comoTrue = _comoBool(v, true);
    // Valor que não se percebe como booleano conta como não lido.
    return comoFalse == comoTrue ? comoFalse : null;
  }

  /// O último valor conhecido de [chave], sem esperar pelo servidor: o que
  /// está em memória (mesmo que já velho) ou, sem nada lido, o valor de
  /// recurso. Serve para o PRIMEIRO desenho de um ecrã não piscar; quem o usa
  /// chama depois [ligado] para confirmar (nota-90 B7, 05/12/2026).
  bool ligadoAgora(String chave) {
    final recurso = (_recurso[chave] as bool?) ?? true;
    return _comoBool(_cache[chave], recurso);
  }

  /// Valor inteiro de [chave] (minutos, por exemplo). Nunca lança.
  Future<int> inteiro(String chave) async {
    await _garantir();
    final recurso = (_recurso[chave] as int?) ?? 0;
    return _comoInt(_cache[chave], recurso);
  }
}
