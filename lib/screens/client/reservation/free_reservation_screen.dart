import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../auth/auth_store.dart';
import '../../../config/bora_tema.dart';
import '../../../l10n/bora_lang.dart';
import '../../../l10n/tr.dart';
import '../../../utils/falha_servidor.dart';
import '../../../utils/hora_lisboa.dart';
import '../../../utils/sessao.dart';
import '../../../widgets/bora/bora_screen_app_bar.dart';
import '../../client_login_screen.dart';

/// Reserva de mesa GRÁTIS, com mesa escolhida pelo cliente (missão
/// jyosmi-parceiro-2026-12-02). Só abre nas lojas com
/// `restaurants.reservation_mode = 'free'` — as outras continuam no
/// pré-pagamento de 3 € ([ReservationAvailabilityScreen]).
///
/// Copia o formulário do site do Jyosmi (strangeroasis.com/#booking): dia,
/// almoço ou jantar, hora, pessoas e uma mesa livre da lista da loja. A mesa
/// fica presa enquanto o pedido está pendente; um grupo maior do que a maior
/// mesa é um pedido sem mesa presa, que o restaurante organiza.
///
/// O servidor decide tudo (`client_reserva_mesas_livres`,
/// `client_create_free_reservation`): este ecrã só mostra e envia.
class FreeReservationScreen extends StatefulWidget {
  const FreeReservationScreen({
    super.key,
    required this.restaurantId,
    required this.restaurantName,
    this.temConta,
    this.pedirConta,
    this.servidor,
  });

  final String restaurantId;
  final String restaurantName;

  /// Há sessão? Só os testes o trocam; em produção é [temSessao].
  @visibleForTesting
  final bool Function()? temConta;

  /// Abre "Entrar ou criar conta" POR CIMA deste ecrã (o que já se escreveu
  /// fica cá) e devolve se entrou. Só os testes o trocam.
  @visibleForTesting
  final Future<bool> Function(BuildContext context)? pedirConta;

  /// Chamadas ao servidor (nome da função, parâmetros). Só os testes o trocam.
  @visibleForTesting
  final Future<dynamic> Function(String funcao, Map<String, dynamic> params)?
      servidor;

  @override
  State<FreeReservationScreen> createState() => _FreeReservationScreenState();
}

class _FreeReservationScreenState extends State<FreeReservationScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  late DateTime _date;
  String _meal = 'dinner';
  int _people = 2;
  String? _time;
  String? _tableId;

  bool _loading = false;
  bool _sending = false;
  Map<String, dynamic>? _avail;
  String? _erro;
  int _pedido = 0;

  @override
  void initState() {
    super.initState();
    final hoje = horaLisboa(DateTime.now());
    _date = DateTime(hoje.year, hoje.month, hoje.day);
    if (hoje.hour >= 14) _meal = 'dinner';
    final client = context.read<AuthStore?>()?.currentClient;
    if (client != null) {
      _nameCtrl.text = client.name;
      _phoneCtrl.text = client.phone;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _carregar());
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<dynamic> _rpc(String funcao, Map<String, dynamic> params) =>
      widget.servidor?.call(funcao, params) ??
      Supabase.instance.client.rpc(funcao, params: params);

  bool get _temConta => widget.temConta?.call() ?? temSessao();

  /// Visitante sem conta (erros-visitante-2026-12-15): pede a entrada na conta
  /// LOGO ao tocar em reservar, por cima deste ecrã — dia, turno, hora, mesa,
  /// nome, telemóvel e notas ficam como estavam. Antes deixava preencher tudo
  /// e só no fim dizia "Não foi possível enviar o pedido".
  Future<bool> _garantirConta() async {
    if (_temConta) return true;
    final pedir = widget.pedirConta;
    final bool entrou;
    if (pedir != null) {
      entrou = await pedir(context);
    } else {
      final navegador = Navigator.of(context);
      entrou = await navegador.push<bool>(
            MaterialPageRoute<bool>(
              fullscreenDialog: true,
              builder: (_) => const ClientLoginScreen(voltarAoChamador: true),
            ),
          ) ==
          true;
    }
    if (!mounted) return false;
    if (!entrou) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Entra ou cria conta para reservar.'.tr)));
      return false;
    }
    // Acabou de entrar: completa o que ficou vazio com os dados da conta.
    final client = context.read<AuthStore?>()?.currentClient;
    if (client != null) {
      if (_nameCtrl.text.trim().isEmpty) _nameCtrl.text = client.name;
      if (_phoneCtrl.text.trim().isEmpty) _phoneCtrl.text = client.phone;
    }
    return true;
  }

  String get _dataIso =>
      '${_date.year.toString().padLeft(4, '0')}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';

  Future<void> _carregar() async {
    final meu = ++_pedido;
    setState(() {
      _loading = true;
      _erro = null;
      _tableId = null;
      _time = null;
    });
    try {
      final res = await _rpc(
        'client_reserva_mesas_livres',
        {
          'p_restaurant_id': widget.restaurantId,
          'p_date': _dataIso,
          'p_meal': _meal,
          'p_people': _people,
        },
      );
      if (!mounted || meu != _pedido) return;
      setState(() => _avail = Map<String, dynamic>.from(res as Map));
    } catch (e) {
      if (!mounted || meu != _pedido) return;
      setState(() {
        _avail = null;
        _erro = 'Não foi possível ver as mesas. Tenta de novo.'.tr;
      });
    } finally {
      if (mounted && meu == _pedido) setState(() => _loading = false);
    }
  }

  /// Horas possíveis de 15 em 15 minutos dentro do turno.
  List<String> get _horas {
    final a = _avail;
    if (a == null || a['ok'] != true) return const [];
    int min(String s) {
      final p = s.split(':');
      return int.parse(p[0]) * 60 + int.parse(p[1]);
    }

    final ini = min(a['inicio'] as String);
    final fim = min(a['fim'] as String);
    final agora = horaLisboa(DateTime.now());
    final hoje = DateTime(agora.year, agora.month, agora.day) == _date;
    final limite = hoje ? agora.hour * 60 + agora.minute + 30 : -1;
    final out = <String>[];
    for (var m = ini; m <= fim; m += 15) {
      if (m < limite) continue;
      out.add('${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}');
    }
    return out;
  }

  bool get _grupo => _avail?['large_group'] == true;

  List<Map<String, dynamic>> get _mesas => ((_avail?['mesas'] as List?) ?? const [])
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();

  String _motivo(String? m) {
    switch (m) {
      case 'fechado':
        return 'O restaurante está fechado neste turno. Escolhe outro dia ou turno.'.tr;
      case 'reservas_desligadas':
        return 'Este restaurante ainda não aceita reservas pela app.'.tr;
      case 'data_fora_do_prazo':
        return 'Escolhe um dia nos próximos 60 dias.'.tr;
      case 'sem_mesas':
        return 'O restaurante ainda não tem mesas na app.'.tr;
      default:
        return 'Não foi possível ver as mesas. Tenta de novo.'.tr;
    }
  }

  Future<void> _escolherDia() async {
    final hoje = horaLisboa(DateTime.now());
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(hoje.year, hoje.month, hoje.day),
      lastDate: hoje.add(const Duration(days: 60)),
      locale: BoraLang.locale,
    );
    if (d != null && mounted) {
      setState(() => _date = d);
      _carregar();
    }
  }

  String _erroServidor(Object e) {
    final s = e.toString();
    if (s.contains('mesa_ocupada')) return 'Essa mesa acabou de ser reservada. Escolhe outra.'.tr;
    if (s.contains('ja_tem_reserva_neste_turno')) return 'Já tens uma reserva neste restaurante para este turno.'.tr;
    if (s.contains('demasiadas_pendentes')) return 'Tens demasiadas reservas à espera de resposta.'.tr;
    if (s.contains('hora_ja_passou')) return 'Essa hora já passou. Escolhe outra.'.tr;
    if (s.contains('hora_fora_do_turno')) return 'Escolhe uma hora dentro do turno.'.tr;
    if (s.contains('nome_obrigatorio')) return 'Escreve o teu nome.'.tr;
    if (s.contains('convidado_sem_conta')) return 'Entra ou cria conta para reservar.'.tr;
    // O servidor recusa quem não tem conta por PERMISSÃO (401/42501), não com
    // `convidado_sem_conta` — era isso que caía no "Não foi possível enviar".
    switch (classificarFalha(e)) {
      case FalhaServidor.semPermissao:
        return 'Entra ou cria conta para reservar.'.tr;
      case FalhaServidor.semRede:
        return 'Sem ligação à internet. O pedido não foi enviado; tenta de novo.'.tr;
      case FalhaServidor.outra:
        return 'Não foi possível enviar o pedido. Tenta de novo.'.tr;
    }
  }

  Future<void> _enviar() async {
    if (_sending) return;
    // Visitante: a conta primeiro, já ao tocar (o que escreveu fica cá).
    if (!await _garantirConta() || !mounted) return;
    // O primeiro aviso é o do campo mais acima no ecrã (hora → mesa → nome →
    // telemóvel). Antes ganhava o último teste e, com tudo vazio, aparecia o
    // do telemóvel, lá em baixo.
    String? falta;
    if (_time == null) falta = 'Escolhe a hora.'.tr;
    if (!_grupo && _tableId == null) falta ??= 'Escolhe uma mesa.'.tr;
    if (_nameCtrl.text.trim().length < 2) falta ??= 'Escreve o teu nome.'.tr;
    if (_phoneCtrl.text.replaceAll(RegExp(r'\D'), '').length < 9) {
      falta ??= 'Escreve o teu número de telemóvel.'.tr;
    }
    if (falta != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(falta)));
      return;
    }
    setState(() => _sending = true);
    try {
      final res = await _rpc(
        'client_create_free_reservation',
        {
          'p_restaurant_id': widget.restaurantId,
          'p_date': _dataIso,
          'p_meal': _meal,
          'p_time': '$_time:00',
          'p_people': _people,
          'p_table_id': _grupo ? null : _tableId,
          'p_client_name': _nameCtrl.text.trim(),
          'p_client_phone': _phoneCtrl.text.trim(),
          'p_notes': _notesCtrl.text.trim(),
        },
      );
      if (!mounted) return;
      final mesa = (res as Map)['mesa'] as String?;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Pedido de reserva enviado'.tr),
          content: Text(
            (mesa != null
                    ? 'Mesa {0}, {1} às {2}, {3} pessoas.'.trArgs([mesa, _dataCurta, _time, _people])
                    : 'Pedido de grupo, {0} às {1}, {2} pessoas.'.trArgs([_dataCurta, _time, _people])) +
                '\n\n' +
                'Ainda não está confirmada: o restaurante vai responder e recebes a confirmação aqui na app.'.tr,
          ),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(ctx), child: Text('Ok'.tr)),
          ],
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_erroServidor(e))));
      if (e.toString().contains('mesa_ocupada')) _carregar();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String get _dataCurta => '${_date.day.toString().padLeft(2, '0')}/${_date.month.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final a = _avail;
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Reservar mesa — {0}'.trArgs([widget.restaurantName])),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.tema.marcaLavada,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(children: [
                Icon(Icons.event_seat_outlined, color: context.tema.marcaTexto),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Reserva grátis: não pagas nada para reservar. O restaurante confirma o pedido.'.tr,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 16),
            _titulo('Dia'.tr),
            OutlinedButton.icon(
              onPressed: _escolherDia,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(_dataCurta),
            ),
            const SizedBox(height: 16),
            _titulo('Turno'.tr),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'lunch', label: Text('Almoço'.tr), icon: const Icon(Icons.wb_sunny_outlined)),
                ButtonSegment(value: 'dinner', label: Text('Jantar'.tr), icon: const Icon(Icons.nightlight_outlined)),
              ],
              selected: {_meal},
              onSelectionChanged: (s) {
                setState(() => _meal = s.first);
                _carregar();
              },
            ),
            const SizedBox(height: 16),
            _titulo('Pessoas'.tr),
            Row(children: [
              IconButton.filledTonal(
                tooltip: 'Menos pessoas'.tr,
                onPressed: _people > 1
                    ? () {
                        setState(() => _people--);
                        _carregar();
                      }
                    : null,
                icon: const Icon(Icons.remove),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text('$_people', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              ),
              IconButton.filledTonal(
                tooltip: 'Mais pessoas'.tr,
                onPressed: _people < 30
                    ? () {
                        setState(() => _people++);
                        _carregar();
                      }
                    : null,
                icon: const Icon(Icons.add),
              ),
            ]),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_erro != null)
              Text(_erro!, style: TextStyle(color: context.tema.erro))
            else if (a != null && a['ok'] != true)
              Text(_motivo(a['motivo'] as String?), style: TextStyle(color: context.tema.erro))
            else if (a != null) ...[
              _titulo('Hora'.tr),
              Text('Entre {0} e {1}'.trArgs([a['inicio'], a['fim']]),
                  style: TextStyle(color: context.tema.textoSecundario)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final h in _horas)
                    ChoiceChip(
                      label: Text(h),
                      selected: _time == h,
                      onSelected: (_) => setState(() => _time = h),
                    ),
                ],
              ),
              if (_horas.isEmpty)
                Text('Já não há horas para hoje neste turno.'.tr,
                    style: TextStyle(color: context.tema.erro)),
              const SizedBox(height: 16),
              if (_grupo)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.tema.superficie2,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Grupo grande: este pedido não prende nenhuma mesa. O restaurante organiza as mesas e confirma.'.tr,
                  ),
                )
              else ...[
                _titulo('Mesa'.tr),
                if (_mesas.isEmpty)
                  Text('Não há mesas livres para este grupo neste turno. Escolhe outro turno ou dia.'.tr,
                      style: TextStyle(color: context.tema.erro))
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final m in _mesas)
                        ChoiceChip(
                          avatar: const Icon(Icons.table_restaurant_outlined, size: 18),
                          label: Text('{0} · até {1}'.trArgs([m['numero'], m['capacity']])),
                          selected: _tableId == m['id'],
                          onSelected: (_) => setState(() => _tableId = m['id'] as String),
                        ),
                    ],
                  ),
                const SizedBox(height: 6),
                Text('A mesa fica guardada para ti enquanto o restaurante responde.'.tr,
                    style: TextStyle(color: context.tema.textoSecundario, fontSize: 12)),
              ],
              const SizedBox(height: 16),
              if (!_temConta) ...[
                Container(
                  key: const Key('reserva-precisa-conta'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.tema.marcaLavada,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Para reservar precisas de conta. Ao tocar em reservar pedimos-te para entrar; o que escreveste fica guardado.'.tr,
                    style: TextStyle(color: context.tema.texto, fontSize: 13),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              _titulo('Os teus dados'.tr),
              TextField(
                controller: _nameCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: 'Nome'.tr, border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: 'Telemóvel'.tr, border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _notesCtrl,
                maxLines: 3,
                maxLength: 500,
                decoration: InputDecoration(
                  labelText: 'Notas (opcional)'.tr,
                  hintText: 'Ex.: aniversário, cadeira de bebé, alergias'.tr,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: _sending ? null : _enviar,
                  child: _sending
                      ? SizedBox(
                          width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: context.tema.sobreAcao))
                      : Text('Pedir reserva (grátis)'.tr,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _titulo(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
      );
}
