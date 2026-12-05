// Fotos no nosso servidor (05/12/2026, missão nota-90, Bloco 2) — painel admin, PT-BR.
//
// 35 mil produtos mostravam a foto a partir do servidor de outra empresa
// (Glovo, Uber, Auchan...). Quando esse servidor recusa ou muda, a app fica sem
// fotos. O robô `espelho-fotos-lote` copia as fotos para o nosso Storage, de
// minuto a minuto, e troca o endereço do produto. Este ecrã mostra quanto já
// foi copiado, o que falhou e porquê, e deixa mandar tentar de novo.
//
// Fonte: RPC `espelho_fotos_estado()` (só admin). A foto em si nunca é
// alterada: guarda-se o que a origem serviu. O endereço antigo de cada produto
// fica guardado numa tabela de cópia, para poder voltar atrás.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';
import 'admin_platform_settings_screen.dart';

int _inteiro(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

List<Map<String, dynamic>> _lista(Object? v) => [
      if (v is List)
        for (final e in v)
          if (e is Map) Map<String, dynamic>.from(e),
    ];

/// A frase do topo: quanto já está no nosso servidor.
String espelhoResumo(Map<String, dynamic> estado) {
  final total = _inteiro(estado['disponiveis_com_foto']);
  final nossas = _inteiro(estado['no_nosso_servidor']);
  final fora = _inteiro(estado['fora']);
  if (total == 0) return 'Nenhum produto disponível com foto.';
  final pct = (100.0 * nossas / total).toStringAsFixed(1).replaceAll('.', ',');
  final falta = fora == 0
      ? 'Não falta nenhuma.'
      : fora == 1
          ? 'Falta 1.'
          : 'Faltam $fora.';
  return '$nossas de $total produtos com foto já mostram a foto do nosso servidor ($pct%). $falta';
}

/// Quantas FOTOS o robô ainda vai mesmo copiar. `fora` conta PRODUTOS e inclui o que o robô
/// nunca copia sozinho (falhas paradas, origens fora da lista): dava um "termina em N min"
/// que nunca chegava. Servidor antigo, sem `por_copiar`: vale o `fora`.
int _porCopiar(Map<String, dynamic> estado) =>
    estado.containsKey('por_copiar') ? _inteiro(estado['por_copiar']) : _inteiro(estado['fora']);

/// As fotos que o robô não copia sozinho, em português simples. Vazio quando não há nenhuma.
String espelhoSemCopia(Map<String, dynamic> estado) {
  final paradas = _inteiro(estado['paradas']);
  final foraDaLista = _inteiro(estado['fora_da_lista']);
  if (paradas == 0 && foraDaLista == 0) return '';
  final partes = <String>[
    if (paradas == 1) '1 falhou todas as tentativas' else if (paradas > 1) '$paradas falharam todas as tentativas',
    if (foraDaLista == 1)
      '1 é de uma origem que o robô não copia'
    else if (foraDaLista > 1)
      '$foraDaLista são de origens que o robô não copia',
  ];
  return 'O robô não copia sozinho: ${partes.join(' e ')}. Veja as listas abaixo.';
}

/// Ligado/desligado e o ritmo, em português simples.
String espelhoRitmo(Map<String, dynamic> estado) {
  final ligado = estado['ativo'] == true || '${estado['ativo']}' == 'true';
  if (!ligado) return 'Cópia desligada: nenhuma foto está sendo copiada agora.';
  final lote = _inteiro(estado['lote']);
  final porCopiar = _porCopiar(estado);
  if (porCopiar == 0) {
    return espelhoSemCopia(estado).isEmpty
        ? 'Cópia ligada. Não há fotos por copiar.'
        : 'Cópia ligada. O robô já copiou tudo o que conseguia.';
  }
  if (lote <= 0) return 'Cópia ligada.';
  final minutos = (porCopiar / lote).ceil();
  final tempo = minutos < 90 ? '$minutos min' : '${(minutos / 60).toStringAsFixed(1).replaceAll('.', ',')} h';
  final quantas = porCopiar == 1 ? 'Falta copiar 1 foto' : 'Faltam copiar $porCopiar fotos';
  return 'Cópia ligada: até $lote fotos por minuto. $quantas: no ritmo atual, termina em cerca de $tempo.';
}

/// O motivo de uma falha, do código do robô para português.
String espelhoMotivo(String motivo) {
  if (motivo == 'http_404') return 'A origem apagou a foto (erro 404)';
  if (motivo == 'http_403') return 'A origem recusou o nosso servidor (erro 403)';
  if (motivo == 'http_429') return 'A origem pediu para ir mais devagar (erro 429)';
  if (motivo.startsWith('http_')) return 'A origem respondeu com erro ${motivo.substring(5)}';
  switch (motivo) {
    case 'maior_que_3mb':
      return 'Foto grande demais (mais de 3 MB)';
    case 'vazia':
      return 'A origem mandou um arquivo vazio';
    case 'redireciona_para_fora':
      return 'A origem mandou buscar a foto em outro servidor, fora da lista permitida';
    case 'redireciona_demais':
      return 'A origem ficou mandando de um endereço para outro sem entregar a foto';
    case 'nao_e_imagem':
      return 'O que veio não é uma imagem';
    case 'tempo_esgotado':
      return 'A origem demorou demais para responder';
    case 'rede':
      return 'Falha de rede ao buscar a foto';
    case 'url_insegura':
      return 'Endereço da foto inválido';
    case 'guardar_falhou':
      return 'Não deu para guardar no nosso servidor';
    case 'nao_se_leu_de_volta':
      return 'Guardou, mas não deu para ler de volta';
    case 'troca_falhou':
      return 'Não deu para trocar o endereço no produto';
    case 'erro_inesperado':
      return 'Erro inesperado';
    default:
      return motivo;
  }
}

class AdminEspelhoFotosScreen extends StatefulWidget {
  const AdminEspelhoFotosScreen({super.key, this.carregar, this.repetir});

  /// Para testes: trocam as chamadas ao servidor.
  final Future<Map<String, dynamic>> Function()? carregar;
  final Future<int> Function()? repetir;

  @override
  State<AdminEspelhoFotosScreen> createState() => _AdminEspelhoFotosScreenState();
}

class _AdminEspelhoFotosScreenState extends State<AdminEspelhoFotosScreen> {
  late Future<Map<String, dynamic>> _future;
  bool _aRepetir = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<Map<String, dynamic>> _load() async {
    final carregar = widget.carregar;
    if (carregar != null) return carregar();
    final r = await Supabase.instance.client.rpc('espelho_fotos_estado');
    return r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
  }

  Future<void> _refresh() async {
    // O "Tentar de novo" e o regresso das definições chamam isto depois de uma espera:
    // o ecrã pode já ter sido fechado.
    if (!mounted) return;
    setState(() => _future = _load());
    try {
      await _future;
    } catch (_) {
      // O erro aparece no próprio ecrã (FutureBuilder).
    }
  }

  Future<void> _repetirFalhas() async {
    if (_aRepetir) return;
    setState(() => _aRepetir = true);
    final mensageiro = ScaffoldMessenger.of(context);
    try {
      final int n;
      final repetir = widget.repetir;
      if (repetir != null) {
        n = await repetir();
      } else {
        n = _inteiro(await Supabase.instance.client.rpc('espelho_fotos_repetir_falhas'));
      }
      mensageiro.showSnackBar(SnackBar(
        content: Text(n == 0
            ? 'Não havia falhas para tentar de novo.'
            : n == 1
                ? '1 foto volta para a fila. O robô tenta de novo no próximo minuto.'
                : '$n fotos voltam para a fila. O robô tenta de novo no próximo minuto.'),
      ));
      await _refresh();
    } catch (e) {
      mensageiro.showSnackBar(SnackBar(content: Text('Não deu para mandar tentar de novo: $e')));
    } finally {
      if (mounted) setState(() => _aRepetir = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(
        title: 'Fotos no nosso servidor',
        actions: [
          IconButton(icon: const Icon(Icons.refresh), tooltip: 'Atualizar', onPressed: _refresh),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<Map<String, dynamic>>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  const SizedBox(height: 60),
                  const Icon(Icons.error_outline, size: 44, color: AppColors.error),
                  const SizedBox(height: 12),
                  Text('Erro ao carregar: ${snap.error}', textAlign: TextAlign.center),
                ],
              );
            }
            final estado = snap.data ?? const <String, dynamic>{};
            final origens = _lista(estado['por_origem']);
            final falhas = _lista(estado['falhas']);
            final totalFalhas = falhas.fold<int>(0, (s, f) => s + _inteiro(f['fotos']));
            return ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Container(
                  key: const Key('espelho_fotos_resumo'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(Radii.lg),
                  ),
                  child: Text(
                    '${espelhoResumo(estado)}\n${espelhoRitmo(estado)}\n'
                    '${espelhoSemCopia(estado).isEmpty ? '' : '${espelhoSemCopia(estado)}\n'}'
                    'A foto não é redesenhada nem retocada: guarda-se o ficheiro que a loja de origem '
                    'serve. Nas fotos da Glovo guarda-se a versão mais leve que a própria Glovo serve '
                    '(lado até 800 px). '
                    'O endereço antigo de cada produto fica guardado, para poder voltar atrás.',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('espelho_fotos_ajustar'),
                    icon: const Icon(Icons.tune, size: 18),
                    label: const Text('Ligar, desligar ou mudar o ritmo nas Configurações da plataforma'),
                    onPressed: () => Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => const AdminPlatformSettingsScreen()))
                        .then((_) => _refresh()),
                  ),
                ),
                const SizedBox(height: 4),
                const Text('Fotos ainda fora do nosso servidor, por origem',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                const SizedBox(height: 6),
                if (origens.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text('Nenhuma. Todas as fotos dos produtos disponíveis já são nossas.',
                        style: TextStyle(color: AppColors.textSecondary)),
                  ),
                for (final o in origens) ...[_Origem(row: o), const SizedBox(height: 6)],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        totalFalhas == 0 ? 'Sem falhas por resolver' : 'Falhas por resolver: $totalFalhas',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                      ),
                    ),
                    if (totalFalhas > 0)
                      OutlinedButton.icon(
                        key: const Key('espelho_fotos_repetir'),
                        icon: _aRepetir
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.replay, size: 18),
                        label: const Text('Tentar de novo'),
                        onPressed: _aRepetir ? null : _repetirFalhas,
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                if (totalFalhas > 0)
                  Text(
                    'Cada foto é tentada até ${_inteiro(estado['max_tentativas'])} vezes. '
                    'Quando a origem apagou a foto (erro 404), o produto fica com o endereço antigo até a loja ser atualizada.',
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                for (final f in falhas) ...[const SizedBox(height: 6), _Falha(row: f)],
                const SizedBox(height: 24),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Origem extends StatelessWidget {
  const _Origem({required this.row});
  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final naLista = row['na_lista'] != false;
    return Card(
      elevation: 1,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${row['host'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            const SizedBox(height: 2),
            Text('${_inteiro(row['fotos'])} foto(s) em ${_inteiro(row['produtos'])} produto(s)',
                style: const TextStyle(fontSize: 12.5)),
            if (!naLista)
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Text('Fora da lista de origens que o robô copia (por exemplo, o Continente, que só deixa copiar pelo PC).',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ),
          ],
        ),
      ),
    );
  }
}

class _Falha extends StatelessWidget {
  const _Falha({required this.row});
  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 1,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(espelhoMotivo('${row['motivo'] ?? ''}'),
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  Text('${row['host'] ?? '—'}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                ],
              ),
            ),
            Text('${_inteiro(row['fotos'])}',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.error)),
          ],
        ),
      ),
    );
  }
}
