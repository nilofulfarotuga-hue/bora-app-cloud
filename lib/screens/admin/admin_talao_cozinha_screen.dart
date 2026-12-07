// PAINEL ADMIN (PT-BR) — Talão de cozinha dos parceiros (nota-90 B19, 06/12/2026).
// Ver: quantas impressões cada loja fez (30 dias), quantas sozinhas ao aceitar.
// Ligar/desligar: interruptor feature_talao_cozinha (platform_settings).
// Configurar: frase do rodapé do talão (talao_cozinha_rodape).
// Exportar: CSV com a contagem por loja.
// Pré-visualizar: o talão de teste, igual ao que o parceiro imprime.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../services/admin_export_service.dart';
import '../../services/interruptores_app.dart';
import '../../services/talao_cozinha.dart';
import '../../services/talao_cozinha_service.dart';
import '../../utils/hora_lisboa.dart';
import '../partner/talao_cozinha_screen.dart' show PreVisualizacaoTalao;

/// "dd/MM/aaaa HH:mm" em hora de Lisboa (nunca o fuso do navegador).
String quandoLisboaTalao(Object? iso) {
  final d = iso == null ? null : DateTime.tryParse(iso.toString());
  if (d == null) return '';
  final l = horaLisboa(d);
  String dd(int n) => n.toString().padLeft(2, '0');
  return '${dd(l.day)}/${dd(l.month)}/${l.year} ${dd(l.hour)}:${dd(l.minute)}';
}

/// Linhas do CSV do painel (uma por loja). Fora do ecrã para o teste conferir.
List<List<Object?>> linhasCsvTalao(List<Map<String, dynamic>> lojas) => [
      for (final l in lojas)
        [
          l['restaurant_id'],
          l['nome'],
          l['impressoes'],
          l['automaticas'],
          l['testes'],
          quandoLisboaTalao(l['ultima']),
        ],
    ];

const List<String> cabecalhoCsvTalao = [
  'ID da loja',
  'Loja',
  'Impressões (30 dias)',
  'Sozinhas ao aceitar',
  'Talões de teste',
  'Última impressão (hora de Lisboa)',
];

class AdminTalaoCozinhaScreen extends StatefulWidget {
  const AdminTalaoCozinhaScreen({super.key});

  @override
  State<AdminTalaoCozinhaScreen> createState() => _AdminTalaoCozinhaScreenState();
}

class _AdminTalaoCozinhaScreenState extends State<AdminTalaoCozinhaScreen> {
  final _sb = Supabase.instance.client;
  final _rodapeCtrl = TextEditingController();
  bool _carregando = true;
  String? _erro;
  bool? _ligado;
  List<Map<String, dynamic>> _lojas = const [];
  LarguraPapel _largura = LarguraPapel.mm58;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _rodapeCtrl.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final defs = await _sb
          .from('platform_settings')
          .select('key, value')
          .inFilter('key', [InterruptoresApp.talaoCozinha, TalaoCozinhaService.chaveRodape]);
      bool? ligado;
      var rodape = '';
      for (final d in (defs as List)) {
        if (d['key'] == InterruptoresApp.talaoCozinha) {
          ligado = d['value'] == true || d['value'] == 'true';
        } else {
          rodape = (d['value'] ?? '').toString();
        }
      }
      List<Map<String, dynamic>> lojas = const [];
      String? erroLojas;
      try {
        final r = await _sb.rpc('admin_talao_resumo', params: {'p_dias': 30});
        lojas = (r as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      } catch (e) {
        erroLojas = 'A contagem ainda não existe no servidor (falta aplicar a PROPOSTA do B19): $e';
      }
      if (!mounted) return;
      setState(() {
        _ligado = ligado;
        _rodapeCtrl.text = rodape;
        _lojas = lojas;
        _erro = erroLojas;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = 'Não deu para carregar: $e';
        _carregando = false;
      });
    }
  }

  Future<void> _guardar(String chave, Object valor, String ok) async {
    try {
      await _sb.rpc('admin_update_setting', params: {'p_key': chave, 'p_value': valor});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ok), backgroundColor: AppColors.primary));
      await _carregar();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Não deu para salvar (a chave existe no servidor?): $e'),
        backgroundColor: Colors.red.shade700,
      ));
    }
  }

  Future<void> _exportar() => AdminExportService.instance.exportCsv(
        filename: 'talao_cozinha_30_dias.csv',
        headers: cabecalhoCsvTalao,
        rows: linhasCsvTalao(_lojas),
      );

  @override
  Widget build(BuildContext context) {
    final teste = TalaoCozinha.deTeste(
        rodape: _rodapeCtrl.text.trim().isEmpty ? null : _rodapeCtrl.text.trim());
    return Scaffold(
      appBar: AppBar(
        title: const Text('Talão de cozinha'),
        actions: [
          IconButton(
            tooltip: 'Exportar CSV (planilha)',
            onPressed: _lojas.isEmpty ? null : _exportar,
            icon: const Icon(Icons.download_outlined),
          ),
          IconButton(onPressed: _carregar, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'O parceiro imprime o talão de cozinha (pratos, opções e nota do cliente, sem preços) '
                  'pela janela de impressão do navegador ou do Android, ou gera o arquivo ESC/POS '
                  '(a linguagem das impressoras térmicas de cupom) para um app de impressão. '
                  'Pode também ligar "imprimir sozinho ao aceitar" no aparelho dele.',
                ),
                const SizedBox(height: 12),
                Card(
                  child: SwitchListTile.adaptive(
                    key: const ValueKey('admin_talao_interruptor'),
                    value: _ligado ?? false,
                    onChanged: _ligado == null
                        ? null
                        : (v) => _guardar(InterruptoresApp.talaoCozinha, v,
                            v ? 'Talão de cozinha LIGADO.' : 'Talão de cozinha DESLIGADO.'),
                    activeThumbColor: AppColors.primary,
                    title: const Text('Talão de cozinha na app do parceiro'),
                    subtitle: Text(_ligado == null
                        ? 'Chave feature_talao_cozinha ainda não existe (falta aplicar a PROPOSTA do B19).'
                        : _ligado!
                            ? 'Ligado: os parceiros veem o cartão "Talão de cozinha" e o botão "Imprimir talão".'
                            : 'Desligado: nada aparece na app do parceiro.'),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('admin_talao_rodape'),
                  controller: _rodapeCtrl,
                  maxLength: 64,
                  decoration: const InputDecoration(
                    labelText: 'Frase do rodapé do talão (talao_cozinha_rodape)',
                    helperText: 'Ex.: "Obrigado! Bora". Vazio = sem rodapé.',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: () => _guardar(TalaoCozinhaService.chaveRodape,
                        _rodapeCtrl.text.trim(), 'Rodapé salvo.'),
                    child: const Text('Salvar rodapé'),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Expanded(
                      child: Text('Pré-visualização do talão de teste',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    SegmentedButton<LarguraPapel>(
                      segments: const [
                        ButtonSegment(value: LarguraPapel.mm58, label: Text('58 mm')),
                        ButtonSegment(value: LarguraPapel.mm80, label: Text('80 mm')),
                      ],
                      selected: {_largura},
                      onSelectionChanged: (s) => setState(() => _largura = s.first),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                PreVisualizacaoTalao(texto: talaoEmTexto(teste, largura: _largura)),
                const SizedBox(height: 16),
                const Text('Impressões por loja (últimos 30 dias)',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                if (_erro != null)
                  Text(_erro!, style: TextStyle(color: Colors.red.shade700))
                else if (_lojas.isEmpty)
                  const Text('Nenhuma loja imprimiu talões ainda.')
                else
                  for (final l in _lojas)
                    ListTile(
                      dense: true,
                      title: Text('${l['nome'] ?? l['restaurant_id']}'),
                      subtitle: Text(
                          '${l['impressoes']} impressões · ${l['automaticas']} sozinhas ao aceitar · '
                          '${l['testes']} de teste'),
                    ),
              ],
            ),
    );
  }
}
