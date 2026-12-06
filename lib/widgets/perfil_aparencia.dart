import 'package:flutter/material.dart';

import '../config/bora_tema.dart';
import '../l10n/tr.dart';
import '../services/aparencia.dart';
import 'bora/bora_folha.dart';
import 'bora/bora_linha_lista.dart';

/// Perfil → Aparência (nota-90 · B0.1, 05/12/2026): a pessoa escolhe
/// Automático / Claro / Escuro. A escolha fica guardada no telemóvel.
///
/// Só se vê com os DOIS interruptores ligados (`feature_visual_v2` e
/// `feature_modo_escuro`). Desligados — é assim que nascem — esta linha não
/// existe e o Perfil fica igual ao de sempre.
class PerfilAparenciaLinha extends StatelessWidget {
  const PerfilAparenciaLinha({super.key});

  static String nomeDe(EscolhaAparencia e) {
    switch (e) {
      case EscolhaAparencia.automatico:
        return 'Automático'.tr;
      case EscolhaAparencia.claro:
        return 'Claro'.tr;
      case EscolhaAparencia.escuro:
        return 'Escuro'.tr;
    }
  }

  static String _fraseDe(EscolhaAparencia e) {
    switch (e) {
      case EscolhaAparencia.automatico:
        return 'Segue o modo do telemóvel'.tr;
      case EscolhaAparencia.claro:
        return 'Sempre claro'.tr;
      case EscolhaAparencia.escuro:
        return 'Sempre escuro'.tr;
    }
  }

  static IconData _iconeDe(EscolhaAparencia e) {
    switch (e) {
      case EscolhaAparencia.automatico:
        return Icons.brightness_auto_outlined;
      case EscolhaAparencia.claro:
        return Icons.light_mode_outlined;
      case EscolhaAparencia.escuro:
        return Icons.dark_mode_outlined;
    }
  }

  Future<void> _abrir(BuildContext context) {
    return mostrarBoraFolha<void>(
      context: context,
      titulo: 'Aparência'.tr,
      builder: (folha) => ListenableBuilder(
        listenable: Aparencia.instance,
        builder: (context, _) {
          final t = context.tema;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in EscolhaAparencia.values)
                BoraLinhaLista(
                  key: Key('aparencia_${e.name}'),
                  icon: _iconeDe(e),
                  titulo: nomeDe(e),
                  subtitulo: _fraseDe(e),
                  trailing: Icon(
                    Aparencia.instance.escolha == e
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: Aparencia.instance.escolha == e
                        ? t.marcaTexto
                        : t.textoSuave,
                  ),
                  onTap: () => Aparencia.instance.escolher(e),
                ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Aparencia.instance,
      builder: (context, _) {
        if (!Aparencia.instance.podeEscolher) return const SizedBox.shrink();
        return ListTile(
          key: const Key('perfil_aparencia'),
          leading: Icon(Icons.contrast, color: context.tema.marcaTexto),
          title: Text('Aparência'.tr),
          subtitle: Text(nomeDe(Aparencia.instance.escolha)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _abrir(context),
        );
      },
    );
  }
}

/// Perfil → Tamanho da letra (nota-90 · B0.1, 06/12/2026): Normal / Grande /
/// Muito grande. Multiplica a letra do telemóvel (não a substitui) e fica
/// guardado no aparelho.
///
/// Só se vê com o interruptor `feature_letra_grande` ligado. Desligado — é
/// assim que nasce — esta linha não existe e a letra é a de sempre.
class PerfilLetraLinha extends StatelessWidget {
  const PerfilLetraLinha({super.key});

  static String nomeDe(TamanhoLetra t) {
    switch (t) {
      case TamanhoLetra.normal:
        return 'Normal'.tr;
      case TamanhoLetra.grande:
        return 'Grande'.tr;
      case TamanhoLetra.muitoGrande:
        return 'Muito grande'.tr;
    }
  }

  Future<void> _abrir(BuildContext context) {
    return mostrarBoraFolha<void>(
      context: context,
      titulo: 'Tamanho da letra'.tr,
      builder: (folha) => ListenableBuilder(
        listenable: Aparencia.instance,
        builder: (context, _) {
          final t = context.tema;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in TamanhoLetra.values)
                Semantics(
                  selected: Aparencia.instance.tamanhoLetra == e,
                  child: BoraLinhaLista(
                    key: Key('letra_${e.name}'),
                    icon: Icons.format_size,
                    titulo: nomeDe(e),
                    trailing: Icon(
                      Aparencia.instance.tamanhoLetra == e
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: Aparencia.instance.tamanhoLetra == e
                          ? t.marcaTexto
                          : t.textoSuave,
                    ),
                    onTap: () => Aparencia.instance.escolherLetra(e),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Aparencia.instance,
      builder: (context, _) {
        if (!Aparencia.instance.podeEscolherLetra) {
          return const SizedBox.shrink();
        }
        return ListTile(
          key: const Key('perfil_letra'),
          leading: Icon(Icons.format_size, color: context.tema.marcaTexto),
          title: Text('Tamanho da letra'.tr),
          subtitle: Text(nomeDe(Aparencia.instance.tamanhoLetra)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _abrir(context),
        );
      },
    );
  }
}
