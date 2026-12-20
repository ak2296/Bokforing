import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_icons.dart';

import '../../domain/dates.dart';
import '../../domain/money.dart';
import '../../domain/text_patterns.dart';
import '../theme.dart';

/// ✓ for confident values, ⚠ for values the user should check.
class ConfidenceBadge extends StatelessWidget {
  final Confidence? confidence;
  const ConfidenceBadge(this.confidence, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = confidence;
    if (c == null) return const SizedBox.shrink();
    // Säker green check, Kontrollera yellow triangle, Osäker pumpkin question mark.
    final (icon, color) = switch (c) {
      Confidence.high => (AppIcons.checkCircle, AppTheme.ok),
      _ => (AppIcons.warning, AppTheme.unsure),
    };
    return Tooltip(message: c.label, child: Icon(icon, color: color, semanticLabel: c.label));
  }
}

InputDecoration _decoration(BuildContext context, Confidence? c, {String? hint, String? suffix}) {
  final low = c != null && c != Confidence.high;
  return InputDecoration(
    hintText: hint,
    suffixText: suffix,
    filled: true,
    fillColor: low ? AppTheme.unsureTint : AppTheme.surface,
    helperText: low ? 'Kontrollera' : null,
    helperStyle: !low ? null : TextStyle(color: AppTheme.unsure),
    prefixIcon: c == null ? null : Padding(padding: const EdgeInsets.all(12), child: ConfidenceBadge(c)),
  );
}

class MoneyField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final Confidence? confidence;
  final bool enabled;
  final bool required;
  final ValueChanged<String>? onChanged;
  final String hint;

  /// A return: the amount gets its minus while it is typed.
  final bool minus;

  const MoneyField({
    super.key,
    required this.controller,
    required this.label,
    this.confidence,
    this.enabled = true,
    this.required = true,
    this.onChanged,
    this.hint = 't.ex. 1250,50',
    this.minus = false,
  });

  @override
  State<MoneyField> createState() => _MoneyFieldState();
}

/// Shows 1 250,50 when the field is not being edited, and 1250,50 while it is.
class _MoneyFieldState extends State<MoneyField> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
    widget.controller.addListener(_tidy);
    WidgetsBinding.instance.addPostFrameCallback((_) => _tidy());
  }

  @override
  void didUpdateWidget(MoneyField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_tidy);
      widget.controller.addListener(_tidy);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_tidy);
    _focus.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (!_focus.hasFocus) return _tidy();
    final text = widget.controller.text;
    final plain = text.replaceAll(RegExp(r'\s'), '');
    if (plain != text) {
      widget.controller.value = TextEditingValue(text: plain, selection: TextSelection.collapsed(offset: plain.length));
    }
  }

  void _tidy() {
    if (!mounted || _focus.hasFocus) return;
    final m = Money.parse(widget.controller.text);
    if (m == null) return;
    final shown = m.format(unit: false);
    if (shown != widget.controller.text) widget.controller.text = shown;
  }

  @override
  Widget build(BuildContext context) => LabeledField(widget.label, TextFormField(
        controller: widget.controller,
        focusNode: _focus,
        enabled: widget.enabled,
        style: moneyStyle,
        textAlign: TextAlign.right,
        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
        decoration: _decoration(context, widget.confidence, hint: widget.hint, suffix: 'kr'),
        inputFormatters: [if (widget.minus) MinusFormatter()],
        onChanged: widget.onChanged,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        validator: (v) {
          if ((v ?? '').trim().isEmpty) return widget.required ? 'Fyll i beloppet' : null;
          return Money.parse(v!) == null ? 'Ange ett belopp, t.ex. 1250,50' : null;
        },
      ));
}

/// Puts a minus before what is typed; the minus goes when the last digit does.
class MinusFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp('[-−]'), '');
    final text = digits.isEmpty ? '' : '-$digits';
    final at = newValue.selection.end + text.length - newValue.text.length;
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: at.clamp(0, text.length)));
  }
}

class DateField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final Confidence? confidence;
  final bool enabled;
  final bool required;
  final ValueChanged<String>? onChanged;

  const DateField({
    super.key,
    required this.controller,
    required this.label,
    this.confidence,
    this.enabled = true,
    this.required = true,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) => LabeledField(label, TextFormField(
        controller: controller,
        enabled: enabled,
        keyboardType: TextInputType.number,
        inputFormatters: [_IsoDateFormatter()],
        decoration: _decoration(context, confidence, hint: 'ÅÅÅÅ-MM-DD').copyWith(
          suffixIcon: IconButton(
            tooltip: 'Välj datum',
            icon: const Icon(AppIcons.calendar),
            onPressed: !enabled
                ? null
                : () async {
                    final initial = SwedishDates.parseIso(controller.text) ?? DateTime.now();
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: initial,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) {
                      controller.text = SwedishDates.iso(picked);
                      onChanged?.call(controller.text);
                    }
                  },
          ),
        ),
        onChanged: onChanged,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        validator: (v) {
          if ((v ?? '').trim().isEmpty) return required ? 'Fyll i datum' : null;
          return SwedishDates.isValidIso(v!) ? null : 'Skriv datum som ÅÅÅÅ-MM-DD';
        },
      ));
}

/// Types a date as digits; the dashes are put in: 20261028 becomes 2026-10-28.
class _IsoDateFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    final d = digits.length > 8 ? digits.substring(0, 8) : digits;
    final b = StringBuffer();
    for (var i = 0; i < d.length; i++) {
      if (i == 4 || i == 6) b.write('-');
      b.write(d[i]);
    }
    final text = b.toString();
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

class PlainField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final Confidence? confidence;
  final bool enabled;
  final ValueChanged<String>? onChanged;
  final TextInputType? keyboardType;
  final FocusNode? focusNode;

  const PlainField({
    super.key,
    required this.controller,
    required this.label,
    this.confidence,
    this.enabled = true,
    this.onChanged,
    this.keyboardType,
    this.focusNode,
  });

  @override
  Widget build(BuildContext context) => LabeledField(label, TextFormField(
        controller: controller,
        focusNode: focusNode,
        enabled: enabled,
        keyboardType: keyboardType,
        decoration: _decoration(context, confidence),
        onChanged: onChanged,
      ));
}

/// A titled white group in a form, so a long form can be scanned.
class FormCard extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const FormCard(this.title, this.children, {super.key});

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            ...children,
          ]),
        ),
      );
}

/// Two short fields on one line. With [side] false (a confidence badge takes
/// the room) or large text they stack.
Widget fieldPair(BuildContext context, Widget a, Widget b, {required bool side}) =>
    side && MediaQuery.textScalerOf(context).scale(1) <= 1
        ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)])
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 12), b]);

/// The name above the box. A screen reader gets it on the box itself, not twice.
class LabeledField extends StatelessWidget {
  final String label;
  final Widget child;
  const LabeledField(this.label, this.child, {super.key});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        ExcludeSemantics(child: Text(label, style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600))),
        const SizedBox(height: 4),
        Semantics(label: label, child: child),
      ]);
}
