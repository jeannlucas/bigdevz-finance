import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'session_controller.dart';

/// No navegador, avisa e encerra a sessão parada. Fica acima das rotas para
/// valer em qualquer tela; no app instalado, só observa a saída.
class IdleGuard extends StatefulWidget {
  const IdleGuard({super.key, required this.navigator, required this.child});

  final GlobalKey<NavigatorState> navigator;
  final Widget child;

  @override
  State<IdleGuard> createState() => _IdleGuardState();
}

class _IdleGuardState extends State<IdleGuard> {
  static const _warning = Duration(minutes: 1);

  late final SessionController _session = context.read<SessionController>();
  SessionStatus? _status;
  Timer? _timer;
  int? _secondsLeft;

  bool get _active =>
      _session.idleLimit != null && _status == SessionStatus.signedIn;

  @override
  void initState() {
    super.initState();
    _session.addListener(_statusChanged);
    HardwareKeyboard.instance.addHandler(_key);
    _statusChanged();
  }

  @override
  void dispose() {
    _timer?.cancel();
    HardwareKeyboard.instance.removeHandler(_key);
    _session.removeListener(_statusChanged);
    super.dispose();
  }

  void _statusChanged() {
    final previous = _status;
    if (previous == _session.status) return;
    _status = _session.status;
    _timer?.cancel();
    if (_secondsLeft != null) setState(() => _secondsLeft = null);
    if (previous == SessionStatus.signedIn &&
        _status == SessionStatus.signedOut) {
      // Nenhuma tela aberta por cima pode continuar visível após a saída.
      widget.navigator.currentState?.popUntil((route) => route.isFirst);
    }
    if (_active) _check();
  }

  bool _key(KeyEvent event) {
    _used();
    return false;
  }

  /// Com o aviso na tela, só o botão mantém a sessão.
  void _used() {
    if (!_active || _secondsLeft != null) return;
    if (_session.idleFor >= _session.idleLimit!) {
      _check();
    } else {
      _session.touch();
    }
  }

  Future<void> _check() async {
    _timer?.cancel();
    // Outra aba do mesmo navegador pode estar em uso.
    await _session.syncActivity();
    if (!mounted || !_active) return;

    final left = _session.idleLimit! - _session.idleFor;
    if (left <= Duration.zero) {
      setState(() => _secondsLeft = null);
      await _session.expireIdle();
      return;
    }
    final warn = left <= _warning;
    final seconds = warn ? (left.inMilliseconds / 1000).ceil() : null;
    if (seconds != _secondsLeft) setState(() => _secondsLeft = seconds);
    _timer = Timer(warn ? const Duration(seconds: 1) : left - _warning, _check);
  }

  void _stay() {
    setState(() => _secondsLeft = null);
    _session.touch(force: true);
    _check();
  }

  @override
  Widget build(BuildContext context) {
    final seconds = _secondsLeft;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _used(),
      onPointerHover: (_) => _used(),
      onPointerSignal: (_) => _used(),
      child: Stack(
        children: [
          ExcludeFocus(excluding: seconds != null, child: widget.child),
          if (seconds != null) ...[
            const ModalBarrier(color: Colors.black54, dismissible: false),
            Center(
              child: AlertDialog(
                title: const Text('Você ainda está aí?'),
                content: Text(
                  'Por segurança, o Finance vai sair em $seconds s.',
                ),
                actions: [
                  TextButton(
                    onPressed: _session.expireIdle,
                    child: const Text('Sair agora'),
                  ),
                  FilledButton(
                    onPressed: _stay,
                    child: const Text('Continuar conectado'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
