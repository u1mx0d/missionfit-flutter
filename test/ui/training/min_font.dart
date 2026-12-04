import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ekrandaki bütün metin parçaları en az 12 pt olmalı.
void expectNoTextBelow12(WidgetTester t) {
  void check(InlineSpan span) {
    final size = span.style?.fontSize;
    if (size != null) {
      expect(size, greaterThanOrEqualTo(12), reason: '"${span.toPlainText()}" 12 pt altında');
    }
    if (span is TextSpan) span.children?.forEach(check);
  }

  final texts = t.widgetList<RichText>(find.byType(RichText)).toList();
  expect(texts, isNotEmpty);
  for (final r in texts) {
    check(r.text);
  }
}
