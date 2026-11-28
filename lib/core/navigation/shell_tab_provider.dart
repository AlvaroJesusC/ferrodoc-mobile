import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Notifier ligero para cambiar de pestaña en `MainShellScaffold` desde subpantallas
/// (por ejemplo, volver automáticamente a P02 Inicio tras restaurar un respaldo).
class ShellTabIndexNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void setTab(int index) {
    if (index < 0 || index > 4) return;
    state = index;
  }
}

final shellTabIndexProvider =
    NotifierProvider<ShellTabIndexNotifier, int>(ShellTabIndexNotifier.new);
