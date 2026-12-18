import 'dart:convert';
import 'dart:io';

import 'package:home_widget/home_widget.dart';

/// The home screen widgets (ci/android). Android only.
String? _last;

/// Sends the "Att göra" lines to the widget. They are visible without the PIN,
/// so a line must never carry an amount or a supplier's name.
Future<void> pushTodoWidget(List<({String key, String text, String? date})> lines) async {
  if (!Platform.isAndroid) return;
  final json = jsonEncode([for (final l in lines) {'key': l.key, 'text': l.text, 'date': l.date ?? ''}]);
  if (json == _last) return;
  try {
    await HomeWidget.saveWidgetData<String>('todo', json);
    await HomeWidget.updateWidget(qualifiedAndroidName: 'se.bokforing.bokforing.TodoWidget');
    _last = json;
  } catch (_) {
    // The widget is a convenience: the app works without it.
  }
}
