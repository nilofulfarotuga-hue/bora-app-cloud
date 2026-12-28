import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../l10n/bora_lang.dart';
import '../../l10n/tr.dart';
import '../../services/interruptores_app.dart';
import '../language_toggle.dart';

/// nota-90 B24 (06/12/2026): a app do estafeta em inglês, com a escolha no
/// separador "Conta".
///
/// Igual ao painel do parceiro (`partner_lang_sync.dart`): a escolha muda já
/// neste aparelho ([BoraLang.set]) e grava-se na conta do estafeta
/// (`drivers.driver_lang`, pela RPC `driver_set_lang`), para valer também
/// noutro telemóvel e o admin a ver. Tudo atrás do interruptor
/// `feature_estafeta_ingles` (nasce DESLIGADO): desligado, a linha não
/// aparece e a conta não muda o idioma de ninguém.
///
/// Identidade (skill `identidade-estafeta`): lê-se e grava-se sempre por
/// `user_id`, nunca por `drivers.id`.
class EstafetaIdioma {
  EstafetaIdioma._();

  /// Contas já aplicadas nesta sessão: depois de o estafeta carregar no
  /// botão, a escolha dele ganha e não se volta a ler do servidor.
  static final Set<String> _aplicadas = <String>{};

  /// Idioma do aparelho posto de lado enquanto o modo estafeta está aberto
  /// com o interruptor desligado (ver [entrarModoEstafeta]).
  static AppLang? _postoDeLado;

  @visibleForTesting
  static void esquecerParaTeste() {
    _aplicadas.clear();
    _postoDeLado = null;
  }

  /// Chamar ao abrir o modo estafeta (`DriverMainScreen.initState`).
  ///
  /// O idioma ([BoraLang]) é um só para a app inteira e fica no aparelho: quem
  /// escolheu inglês no lado do cliente veria o estafeta em inglês mesmo com o
  /// interruptor `feature_estafeta_ingles` DESLIGADO. Desligado, o modo
  /// estafeta fica em português SEM mexer na escolha gravada no aparelho; ao
  /// sair ([sairModoEstafeta]) volta o idioma que estava. Se o servidor disser
  /// que o interruptor está ligado, devolve-se logo o idioma do aparelho.
  static Future<void> entrarModoEstafeta() async {
    if (!InterruptoresApp.instance
        .ligadoAgora(InterruptoresApp.estafetaIngles)) {
      _forcarPortugues();
    }
    bool ligado;
    try {
      ligado = await InterruptoresApp.instance
          .ligado(InterruptoresApp.estafetaIngles);
    } catch (_) {
      ligado = false;
    }
    if (ligado) {
      _devolverIdioma();
    } else {
      _forcarPortugues();
    }
  }

  /// Chamar ao fechar o modo estafeta (`DriverMainScreen.dispose`).
  static void sairModoEstafeta() => _devolverIdioma();

  static void _forcarPortugues() {
    if (BoraLang.current == AppLang.pt) return;
    _postoDeLado ??= BoraLang.current;
    // Só em memória: as preferências do aparelho guardam a escolha da pessoa.
    BoraLang.notifier.value = AppLang.pt;
  }

  static void _devolverIdioma() {
    final antes = _postoDeLado;
    if (antes == null) return;
    _postoDeLado = null;
    BoraLang.notifier.value = antes;
  }

  /// Lê `drivers.driver_lang` da conta com sessão e aplica-o ao aparelho.
  /// Nunca lança e nunca bloqueia o ecrã: sem rede, sem interruptor ou sem a
  /// coluna (migração por aplicar) fica o idioma que o aparelho já tinha.
  static Future<void> aplicarDaConta() async {
    try {
      if (!await InterruptoresApp.instance.ligado(InterruptoresApp.estafetaIngles)) {
        return;
      }
      final uid = Supabase.instance.client.auth.currentUser?.id;
      if (uid == null || _aplicadas.contains(uid)) return;
      final row = await Supabase.instance.client
          .from('drivers')
          .select('driver_lang')
          .eq('user_id', uid)
          .maybeSingle();
      // Só depois de a leitura correr bem: sem rede no arranque, a próxima
      // abertura do modo estafeta volta a tentar.
      _aplicadas.add(uid);
      final lang = row?['driver_lang'] as String?;
      if (lang == 'en') {
        await BoraLang.set(AppLang.en);
      } else if (lang == 'pt') {
        await BoraLang.set(AppLang.pt);
      }
    } catch (e) {
      debugPrint('[EstafetaIdioma] leitura falhou: $e');
    }
  }

  /// Grava a escolha na conta. Falhar não desfaz a troca neste aparelho.
  static Future<void> gravarNaConta(AppLang lang) async {
    try {
      await Supabase.instance.client.rpc('driver_set_lang',
          params: {'p_lang': lang == AppLang.en ? 'en' : 'pt'});
    } catch (e) {
      debugPrint('[EstafetaIdioma] gravação falhou: $e');
    }
  }
}

/// Linha "Idioma da app" do separador "Conta" do estafeta, com o botão
/// PT | EN. Só aparece com o interruptor `feature_estafeta_ingles` ligado.
class EstafetaIdiomaTile extends StatefulWidget {
  const EstafetaIdiomaTile({super.key});

  @override
  State<EstafetaIdiomaTile> createState() => _EstafetaIdiomaTileState();
}

class _EstafetaIdiomaTileState extends State<EstafetaIdiomaTile> {
  late bool _ligado = InterruptoresApp.instance
      .ligadoAgora(InterruptoresApp.estafetaIngles);

  @override
  void initState() {
    super.initState();
    InterruptoresApp.instance
        .ligado(InterruptoresApp.estafetaIngles)
        .then((v) {
      if (mounted && v != _ligado) setState(() => _ligado = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ligado) return const SizedBox.shrink();
    return Card(
      key: const Key('estafeta_idioma'),
      margin: const EdgeInsets.only(top: 12),
      child: ListTile(
        leading: const Icon(Icons.translate, color: AppColors.primary),
        title: Text('Idioma da app'.tr),
        subtitle: Text('Português ou inglês. Muda já neste telemóvel.'.tr),
        trailing: const LanguageToggle(
          onDark: false,
          onChanged: EstafetaIdioma.gravarNaConta,
        ),
      ),
    );
  }
}
