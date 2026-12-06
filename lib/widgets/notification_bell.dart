import 'package:flutter/material.dart';

import '../screens/notifications_screen.dart';
import '../services/in_app_notifications_service.dart';
import '../utils/relogio_primeiro_plano.dart';

/// T2.3 — Sino com badge de unread count. Polling 30s.
class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key});
  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  RelogioPrimeiroPlano? _timer;
  int _unread = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
    // 03/12/2026 (Bloco 5): de 30 em 30 s só com a app à frente e este ecrã
    // à vista; ao voltar à app relê logo.
    _timer = RelogioPrimeiroPlano(const Duration(seconds: 30), () {
      if (mounted && ecraVisivel(context)) _refresh();
    }, tiqueAoVoltar: true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final n = await InAppNotificationsService.instance.unreadCount();
    if (!mounted) return;
    setState(() => _unread = n);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        IconButton(
          key: const Key('notification_bell'),
          icon: const Icon(Icons.notifications_outlined),
          onPressed: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => const NotificationsScreen()),
            );
            _refresh();
          },
        ),
        if (_unread > 0)
          Positioned(
            right: 6,
            top: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: Colors.red,
                borderRadius: BorderRadius.circular(10),
              ),
              constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
              child: Text(
                _unread > 99 ? '99+' : '$_unread',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
            ),
          ),
      ],
    );
  }
}
