import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('basic Flutter test environment works', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: Text('Kayfy')),
        ),
      ),
    );

    expect(find.text('Kayfy'), findsOneWidget);
  });
}
