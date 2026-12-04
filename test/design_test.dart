import 'package:flutter_test/flutter_test.dart';
import 'package:hyprhole/models.dart';
import 'package:hyprhole/screens/recents.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  WindowInfo w(String ws, {bool onPhone = false}) =>
      WindowInfo(addr: '0x1', title: 't', cls: 'kitty', workspace: ws, onPhone: onPhone);

  test('workspace chip label', () {
    expect(workspaceLabel(w('5')), 'WS 5');
    expect(workspaceLabel(w('special:magic')), 'Hidden');
    expect(workspaceLabel(w('special')), 'Hidden');
    expect(workspaceLabel(w('hyprhole', onPhone: true)), 'On phone');
    expect(workspaceLabel(w('')), '');
  });

  testWidgets('empty state offers the app drawer', (tester) async {
    var opened = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: EmptyWindows(onOpen: () => opened++))));
    expect(find.text('No open windows'), findsOneWidget);
    expect(find.text('Start an app to use it here'), findsOneWidget);
    await tester.tap(find.text('Open an app'));
    expect(opened, 1);
  });
}
