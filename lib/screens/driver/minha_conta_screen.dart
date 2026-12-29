import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../config/app_colors.dart';
import '../../config/bora_tema.dart';
import '../../services/driver_foto_upload.dart';
import '../../services/estafeta_documentos_service.dart';
import '../../services/minha_conta.dart';
import '../../services/minha_conta_service.dart';
import '../../services/recibo_verde_service.dart';
import '../../utils/safe_image_picker.dart';
import '../../widgets/driver_fiscal_card.dart';
import '../../widgets/recibo_verde_secao.dart';
import '../connect/connect_payments_screen.dart';
import '../shared/comprovativo_atividade_screen.dart';
import '../../widgets/regras_atividade_cartao.dart';
import '../../l10n/tr.dart';

/// "A MINHA CONTA" — o estafeta (e o motorista) vê tudo o que a conta precisa,
/// num semáforo: vermelho falta, amarelo em análise, verde em ordem. Cada
/// vermelho tem o botão para tratar ali mesmo; o servidor devolve o estado
/// novo e a linha fica verde sem reabrir a app.
///
/// Pedido do Danilo a 08/11/2026 (caso do Vasco: aprovado, faltavam coisas
/// e não tinha onde as mandar). Os cartões do NIF e do recibo verde vivem aqui
/// e já não aparecem quando toca uma oferta. PT-PT, "tu".
class MinhaContaScreen extends StatefulWidget {
  const MinhaContaScreen({super.key, this.carregar, this.focar});

  /// Só para testes: troca o servidor.
  final Future<EstadoMinhaConta?> Function()? carregar;

  /// Chave do item a pôr em destaque (vem da folha do Online ou da barra).
  final String? focar;

  @override
  State<MinhaContaScreen> createState() => _MinhaContaScreenState();
}

class _MinhaContaScreenState extends State<MinhaContaScreen> {
  EstadoMinhaConta? _estado;
  bool _carregando = true;
  String? _aTratar; // chave em curso (bloqueia o toque duplo)

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final e =
        await (widget.carregar?.call() ?? MinhaContaService.carregar());
    if (!mounted) return;
    setState(() {
      _estado = e;
      _carregando = false;
    });
  }

  void _msg(String texto, {bool ok = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(texto),
      backgroundColor: ok ? context.tema.sucesso : null,
      duration: Duration(seconds: ok ? 3 : 6),
    ));
  }

  /// Corre uma ação, mostra o resultado e volta a ler o servidor.
  Future<void> _tratar(ItemConta item, Future<bool> Function() acao) async {
    if (_aTratar != null) return;
    setState(() => _aTratar = item.chave);
    try {
      final gravou = await acao();
      if (gravou) {
        _msg('{0}: recebido. Obrigado!'.trArgs([item.rotulo]), ok: true);
        MinhaContaService.versao.value++;
        await _carregar();
      }
    } on MinhaContaException catch (e) {
      _msg(e.mensagem);
    } on FotoEnvioException catch (e) {
      _msg(e.mensagem);
    } on EstafetaDocumentoException catch (e) {
      _msg(e.mensagem);
    } catch (_) {
      _msg('Não foi possível gravar. Verifica a ligação e tenta outra vez.'.tr);
    } finally {
      if (mounted) setState(() => _aTratar = null);
    }
  }

  // ── Ações ────────────────────────────────────────────────────────────────

  Future<ImageSource?> _escolherOrigem() {
    return showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.camera_alt, color: context.tema.marcaTexto),
              title: Text('Tirar foto'.tr),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading:
                  Icon(Icons.photo_library, color: context.tema.marcaTexto),
              title: Text('Escolher da galeria'.tr),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _enviarFoto(ItemConta item) async {
    final origem = await _escolherOrigem();
    if (origem == null || !mounted) return false;
    final XFile? ficheiro;
    try {
      ficheiro = await SafeImagePicker.pickImage(
          source: origem, maxWidth: 1200, imageQuality: 85);
    } catch (_) {
      throw MinhaContaException(
          'Não foi possível abrir a câmara ou a galeria. Tenta de novo.'.tr);
    }
    if (ficheiro == null) return false;
    final bytes = await ficheiro.readAsBytes();
    final url = await DriverFotoUpload.enviar(
      bytes: bytes,
      kind: item.kindFoto!,
      rotulo: item.rotulo.toLowerCase(),
    );
    await MinhaContaService.gravarRegisto(item.chave, url);
    return true;
  }

  Future<String?> _pedirTexto(String titulo,
      {String? dica,
      TextInputType teclado = TextInputType.text,
      String? Function(String)? validar,
      TextCapitalization maiusculas = TextCapitalization.sentences}) async {
    final ctrl = TextEditingController();
    String? erro;
    final valor = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(titulo),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: teclado,
            textCapitalization: maiusculas,
            decoration: InputDecoration(
              hintText: dica,
              errorText: erro,
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancelar'.tr),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: context.tema.acao),
              onPressed: () {
                final t = ctrl.text.trim();
                final e = t.isEmpty ? 'Escreve aqui primeiro.'.tr : validar?.call(t);
                if (e != null) {
                  setD(() => erro = e);
                  return;
                }
                Navigator.pop(ctx, t);
              },
              child: Text('Enviar'.tr),
            ),
          ],
        ),
      ),
    );
    return valor;
  }

  Future<bool> _escreverRegisto(ItemConta item) async {
    final v = await _pedirTexto(item.rotulo,
        dica: item.chave == 'license_plate' ? 'AA-00-AA' : null,
        maiusculas: TextCapitalization.characters);
    if (v == null) return false;
    await MinhaContaService.gravarRegisto(item.chave, v);
    return true;
  }

  Future<bool> _escreverMorada() async {
    final v = await _pedirTexto('Morada'.tr, dica: 'Rua, número, código postal'.tr);
    if (v == null) return false;
    await MinhaContaService.gravarLegal(morada: v);
    return true;
  }

  Future<bool> _escolherNascimento() async {
    final hoje = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime(hoje.year - 30, 1, 1),
      firstDate: DateTime(hoje.year - 90),
      lastDate: DateTime(hoje.year - 18, hoje.month, hoje.day),
      helpText: 'Data de nascimento'.tr,
    );
    if (d == null) return false;
    await MinhaContaService.gravarLegal(nascimento: d);
    return true;
  }

  Future<bool> _escreverIban() async {
    final v = await _pedirTexto(
      'IBAN para receberes'.tr,
      dica: 'PT50 0000 0000 0000 0000 0000 0'.tr,
      maiusculas: TextCapitalization.characters,
      validar: (t) => ibanPtValido(t)
          ? null
          : 'Confere o IBAN: PT seguido de 23 números.'.tr,
    );
    if (v == null) return false;
    await MinhaContaService.gravarLegal(iban: v);
    return true;
  }

  Future<bool> _confirmarFiscal() async {
    final r = await confirmarNifEAtividade(context);
    return r != null;
  }

  Future<bool> _abrirComprovativo() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => const ComprovativoAtividadeScreen(),
    ));
    await _carregar();
    return false; // o ecrã próprio já disse o resultado
  }

  Future<bool> _abrirStripe() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => const ConnectPaymentsScreen(connectRole: 'driver'),
    ));
    await _carregar();
    return false;
  }

  Future<bool> _comoPagar(ItemConta item) async {
    final cents = _estado?.dividaCents ?? 0;
    final iban = await MinhaContaService.ibanBora();
    if (!mounted) return false;
    final pagou = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Como pagar {0} à Bora'.trArgs([euros(cents)]),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              Text(
                  iban.isEmpty
                      ? 'Não foi possível mostrar o IBAN. Fecha e tenta outra vez, ou fala connosco no Suporte.'.tr
                      : 'Paga por transferência para o IBAN da Bora. Depois carrega em "Já paguei" e a nossa equipa confirma.'.tr),
              const SizedBox(height: 14),
              if (iban.isNotEmpty)
                Container(
                padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                decoration: BoxDecoration(
                  color: context.tema.marca.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(Icons.account_balance, color: context.tema.marcaTexto),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('IBAN: {0}'.trArgs([iban]),
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 16)),
                    ),
                    IconButton(
                      tooltip: 'Copiar IBAN'.tr,
                      icon: const Icon(Icons.copy),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(
                            text: iban.replaceAll(' ', '')));
                        ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('IBAN copiado.'.tr)));
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const Key('minha_conta_ja_paguei'),
                  style: FilledButton.styleFrom(
                      backgroundColor: context.tema.acao,
                      padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.check),
                  label: Text('Já paguei'.tr),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (pagou != true) return false;
    await MinhaContaService.avisarQueJaPaguei(cents);
    _msg('Avisámos a equipa. Assim que confirmarmos o pagamento, isto fica verde.'.tr, ok: true);
    return false; // fica vermelho até o admin confirmar
  }

  /// 04/12/2026 (pedido do Danilo): o recibo verde do mês passado — câmara,
  /// galeria ou PDF; sobe para o armazenamento, fica gravado e o robô lê-o.
  /// Espera pela resposta do robô e diz em português simples o que achou.
  Future<bool> _enviarRecibo() async {
    final ant = DateTime(DateTime.now().year, DateTime.now().month - 1, 1);
    final enviou = await anexarReciboVerde(context,
        ano: ant.year, mes: ant.month, nomeMes: mesAnteriorPorExtenso(DateTime.now()));
    if (!enviou || !mounted) return false;
    _msg('Recibo enviado. O robô está a ler… (uns segundos)'.tr, ok: true);
    MinhaContaService.versao.value++;
    await _carregar();
    final v = await ReciboVerdeService.esperarVeredito(ant.year, ant.month);
    if (!mounted) return false;
    await _carregar();
    final outraVez = await _mostrarVeredito(v);
    if (outraVez && mounted) return _enviarRecibo();
    return false; // a mensagem certa já foi dada
  }

  /// Mostra o que o robô decidiu. true = a pessoa quer enviar outro recibo.
  Future<bool> _mostrarVeredito(Map<String, dynamic>? v) async {
    final estado = v?['estado']?.toString();
    final motivo = (v?['motivo_pt'] ?? '').toString();
    final (titulo, texto, cor) = switch (estado) {
      'aprovado' => ('Recibo confirmado'.tr, motivo, context.tema.sucesso),
      'recusado' => ('O recibo não bate'.tr, motivo, context.tema.erro),
      'duvida' => ('Recibo recebido'.tr, motivo, Colors.amber.shade800),
      _ => (
          'Recibo recebido'.tr,
          'O robô ainda está a ler o teu recibo. O resultado aparece aqui na tua conta daqui a pouco.'.tr,
          Colors.amber.shade800
        ),
    };
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('minha_conta_recibo_veredito'),
        title: Text(titulo, style: TextStyle(color: cor)),
        content: Text(texto.isEmpty ? titulo : texto),
        actions: [
          if (estado == 'recusado')
            TextButton(
              key: const Key('minha_conta_recibo_outro'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Enviar outro'.tr),
            ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: context.tema.acao),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return r == true;
  }

  /// Toque numa linha amarela (em análise) ou na aprovação: explica o que se
  /// passa, em vez de não fazer nada.
  void _explicar(ItemConta item) {
    final texto = item.detalhe ??
        (item.estado == EstadoItemConta.emAnalise
            ? 'Já recebemos. Estamos a confirmar — fica verde assim que estiver tudo certo.'.tr
            : 'Esta parte trata-a a nossa equipa. Se tiveres dúvidas, fala connosco no Suporte.'.tr);
    _msg('${item.rotulo}: $texto');
  }

  /// O que acontece quando se toca na linha ou no botão (null = nada a fazer:
  /// a linha está verde; a nota do rodapé explica como mudar).
  VoidCallback? _acaoDoItem(ItemConta item) {
    if (_aTratar != null) return null;
    if (item.chave == 'stripe' && item.estado != EstadoItemConta.ok) {
      return () => _tratar(item, _abrirStripe);
    }
    if (item.estado == EstadoItemConta.ok) return null;
    if (item.estado == EstadoItemConta.emAnalise) return () => _explicar(item);
    if (item.eFoto) return () => _tratar(item, () => _enviarFoto(item));
    return switch (item.chave) {
      'document_number' ||
      'license_plate' =>
        () => _tratar(item, () => _escreverRegisto(item)),
      'morada' => () => _tratar(item, _escreverMorada),
      'nascimento' => () => _tratar(item, _escolherNascimento),
      'iban' => () => _tratar(item, _escreverIban),
      'fiscal' => () => _tratar(item, _confirmarFiscal),
      'atividade' => () => _tratar(item, _abrirComprovativo),
      'recibo' => () => _tratar(item, _enviarRecibo),
      'divida' => () => _tratar(item, () => _comoPagar(item)),
      _ => () => _explicar(item),
    };
  }

  /// O botão de cada linha (null = nada a fazer aqui).
  Widget? _botao(ItemConta item) {
    if (_aTratar == item.chave) {
      return const SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    final ocupado = _aTratar != null;
    if (item.chave == 'stripe' && item.estado != EstadoItemConta.ok) {
      return _acao('Configurar'.tr, ocupado, () => _tratar(item, _abrirStripe));
    }
    if (item.estado != EstadoItemConta.falta) return null;
    if (item.eFoto) {
      return _acao('Enviar foto'.tr, ocupado,
          () => _tratar(item, () => _enviarFoto(item)),
          icone: Icons.camera_alt, cheio: true);
    }
    return switch (item.chave) {
      'recibo' => _acao('Enviar recibo'.tr, ocupado,
          () => _tratar(item, _enviarRecibo),
          icone: Icons.upload_file, cheio: true),
      'document_number' || 'license_plate' => _acao('Escrever'.tr, ocupado,
          () => _tratar(item, () => _escreverRegisto(item))),
      'morada' => _acao('Escrever'.tr, ocupado, () => _tratar(item, _escreverMorada)),
      'nascimento' =>
        _acao('Escolher'.tr, ocupado, () => _tratar(item, _escolherNascimento)),
      'iban' => _acao('Escrever'.tr, ocupado, () => _tratar(item, _escreverIban)),
      'fiscal' =>
        _acao('Confirmar'.tr, ocupado, () => _tratar(item, _confirmarFiscal),
            cheio: true),
      'atividade' =>
        _acao('Enviar'.tr, ocupado, () => _tratar(item, _abrirComprovativo)),
      'divida' => _acao('Como pagar'.tr, ocupado,
          () => _tratar(item, () => _comoPagar(item)),
          cheio: true),
      _ => null,
    };
  }

  Widget _acao(String texto, bool ocupado, VoidCallback onTap,
      {IconData? icone, bool cheio = false}) {
    final cb = ocupado ? null : onTap;
    if (cheio) {
      return icone == null
          ? FilledButton(
              onPressed: cb,
              style: FilledButton.styleFrom(backgroundColor: context.tema.acao),
              child: Text(texto))
          : FilledButton.icon(
              onPressed: cb,
              style: FilledButton.styleFrom(backgroundColor: context.tema.acao),
              icon: Icon(icone, size: 18),
              label: Text(texto));
    }
    return OutlinedButton(onPressed: cb, child: Text(texto));
  }

  static (IconData, Color) _cor(EstadoItemConta e) => switch (e) {
        EstadoItemConta.ok => (Icons.check_circle, AppColors.success),
        EstadoItemConta.emAnalise => (Icons.hourglass_top, Colors.amber.shade800),
        EstadoItemConta.falta => (Icons.error, AppColors.error),
      };

  Widget _linha(ItemConta item) {
    final (icone, cor) = _cor(item.estado);
    final botao = _botao(item);
    final destaque = widget.focar == item.chave;
    final subtitulo = <String>{
      if (item.detalhe != null) item.detalhe!,
      if (item.bloqueiaOnline) 'Sem isto não podes ficar online.'.tr,
    }.join(' ');
    // 04/12/2026 (pedido do Danilo): a linha INTEIRA é tocável quando há
    // alguma coisa a fazer — não só o botão.
    final aoTocar = _acaoDoItem(item);
    return Padding(
      key: Key('minha_conta_item_${item.chave}'),
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: Key('minha_conta_toque_${item.chave}'),
          borderRadius: BorderRadius.circular(12),
          onTap: aoTocar,
          child: _linhaConteudo(item, icone, cor, destaque, subtitulo, botao),
        ),
      ),
    );
  }

  Widget _linhaConteudo(ItemConta item, IconData icone, Color cor,
      bool destaque, String subtitulo, Widget? botao) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: destaque ? cor : cor.withValues(alpha: 0.35),
          width: destaque ? 2 : 1,
        ),
      ),
      child: Row(
        children: [
          Icon(icone, color: cor, size: 24),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.rotulo,
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: item.emFalta && !item.opcional
                            ? context.tema.erro
                            : context.tema.texto)),
                if (subtitulo.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitulo,
                        style: TextStyle(
                            fontSize: 12, color: context.tema.pedra700)),
                  ),
              ],
            ),
          ),
          if (botao != null) ...[const SizedBox(width: 8), botao],
        ],
      ),
    );
  }

  Widget _cabecalho(EstadoMinhaConta e) {
    final falta = e.emFalta;
    final ok = falta.isEmpty;
    return Container(
      key: const Key('minha_conta_cabecalho'),
      padding: const EdgeInsets.all(14),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: ok
            ? context.tema.sucesso.withValues(alpha: 0.08)
            : context.tema.erroFundo,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(ok ? Icons.verified : Icons.assignment_late_outlined,
              color: ok ? context.tema.sucesso : context.tema.erro, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              ok
                  ? 'Está tudo em ordem com a tua conta.'.tr
                  : falta.length == 1
                      ? 'Falta tratar de 1 coisa. Toca no botão ao lado.'.tr
                      : 'Faltam tratar {0} coisas. Toca no botão ao lado de cada uma.'.trArgs([falta.length]),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = _estado;
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: AppBar(
        title: Text('A minha conta'.tr),
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : e == null || e.itens.isEmpty
              ? _semResposta()
              : RefreshIndicator(
                  onRefresh: _carregar,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                    children: [
                      _cabecalho(e),
                      // 08/12/2026 (cae-cadastro): o que a lei pede (CAE certo, seguro, carta, mochila…).
                      RegrasAtividadeCartao(key: ValueKey('regras-${MinhaContaService.versao.value}')),
                      for (final item in e.itens) ...[
                        _linha(item),
                        if (item.chave == 'recibo' && item.emFalta)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: ReciboVerdeSecao(aoMarcar: () {
                              MinhaContaService.versao.value++;
                              _carregar();
                            }),
                          ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        'Para mudar alguma coisa que já está a verde (por exemplo o IBAN), fala connosco no Suporte.'.tr,
                        style: TextStyle(
                            fontSize: 12, color: context.tema.pedra600),
                      ),
                    ],
                  ),
                ),
    );
  }

  Widget _semResposta() => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.wifi_off, size: 48, color: context.tema.pedra500),
              const SizedBox(height: 12),
              Text(
                'Não conseguimos ler a tua conta agora. Verifica a ligação.'.tr,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () {
                  setState(() => _carregando = true);
                  _carregar();
                },
                child: Text('Tentar de novo'.tr),
              ),
            ],
          ),
        ),
      );
}
