import 'package:flutter/material.dart';

import '../app/activation_service.dart';

/// The owner's messages, one dialog each. Gone on both sides once closed.
Future<void> showOwnerMessages(BuildContext context, ActivationService service) async {
  for (final m in await service.messages()) {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (d) => AlertDialog(
        title: const Text('Meddelande från Quee'),
        content: SingleChildScrollView(child: SelectableText(m.text)),
        actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Stäng'))],
      ),
    );
    await service.dismiss(m);
  }
}
