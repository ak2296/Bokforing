import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/calculator.dart';
import '../app_icons.dart';
import '../theme.dart';
import 'blur_overlay.dart';

/// The calculator icon in a title bar; the calculator opens as a window on the page.
class CalculatorButton extends StatelessWidget {
  const CalculatorButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Kalkylator',
        icon: const Icon(AppIcons.calculator),
        onPressed: () => showBlurDialog<void>(context: context, builder: (_) => const _Calculator()),
      );
}

class _Calculator extends StatefulWidget {
  const _Calculator();

  @override
  State<_Calculator> createState() => _CalculatorState();
}

class _CalculatorState extends State<_Calculator> {
  String _sum = '';

  static const _keys = ['C', '⌫', '%', '÷', '7', '8', '9', '×', '4', '5', '6', '−', '1', '2', '3', '+', '00', '0', ',', '='];

  void _press(String k) => setState(() {
        final last = _sum.isEmpty ? '' : _sum[_sum.length - 1];
        final digits = RegExp(r'[0-9,]*$').firstMatch(_sum)![0]!;
        switch (k) {
          case 'C':
            _sum = '';
          case '⌫':
            if (_sum.isNotEmpty) _sum = _sum.substring(0, _sum.length - 1);
          case '=':
            _sum = calculate(_sum, decimals: 6) ?? _sum;
          case '+' || '−' || '×' || '÷':
            if (_sum.isEmpty) {
              if (k == '−') _sum = k;
            } else if ('+−×÷'.contains(last)) {
              if (_sum.length > 1) _sum = _sum.substring(0, _sum.length - 1) + k;
            } else {
              _sum += k;
            }
          case '%':
            if (RegExp(r'[0-9,]').hasMatch(last)) _sum += k;
          case ',':
            if (!digits.contains(',')) _sum += digits.isEmpty ? '0,' : ',';
          default:
            if (last != '%') _sum += k;
        }
      });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final result = calculate(_sum);
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(_sum.isEmpty ? '0' : _sum, textAlign: TextAlign.end, maxLines: 2, style: t.titleMedium?.copyWith(color: AppTheme.muted)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(result == null ? ' ' : '= $result', style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w600)),
            ),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.35,
              children: [
                for (final k in _keys)
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(48, 48)),
                    onPressed: () => _press(k),
                    child: Text(k, style: t.titleLarge, semanticsLabel: k == '⌫' ? 'Radera' : null),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(children: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Stäng')),
              const Spacer(),
              TextButton.icon(
                onPressed: result == null
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(text: result.replaceFirst('−', '-')));
                        if (context.mounted) Navigator.pop(context);
                      },
                icon: const Icon(AppIcons.copy),
                label: const Text('Kopiera svaret'),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
