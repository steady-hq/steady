import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady_ui/steady_ui.dart';

import 'helpers.dart';

/// How rows, titles and controls behave at the largest text sizes.
void main() {
  Widget row({Widget? trailing}) => GroupedSection(
    children: [
      GroupedRow(
        title: 'Target range',
        trailing:
            trailing ??
            const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: GroupedValue('70–180 mg/dL')),
                SizedBox(width: 8),
                GroupedChevron(),
              ],
            ),
      ),
    ],
  );

  Rect rectOf(WidgetTester tester, String text) =>
      tester.getRect(find.text(text));

  testWidgets('a value sits beside its title at the standard sizes', (
    tester,
  ) async {
    await pumpThemed(tester, row(), textScale: 1.3);
    final title = rectOf(tester, 'Target range');
    final value = rectOf(tester, '70–180 mg/dL');
    expect(value.left, greaterThan(title.right));
    expect((value.center.dy - title.center.dy).abs(), lessThan(2));
  });

  testWidgets('a wide value goes under its title at accessibility sizes', (
    tester,
  ) async {
    await pumpThemed(tester, row(), textScale: 3.1, height: 600);
    final title = rectOf(tester, 'Target range');
    final value = rectOf(tester, '70–180 mg/dL');
    expect(value.top, greaterThanOrEqualTo(title.bottom));
    // The title keeps the row's width: one word per line at most.
    expect(title.width, greaterThan(200));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a switch stays beside its title at accessibility sizes', (
    tester,
  ) async {
    await pumpThemed(
      tester,
      row(trailing: CupertinoSwitch(value: true, onChanged: (_) {})),
      textScale: 3.1,
      height: 600,
    );
    final title = rectOf(tester, 'Target range');
    final toggle = tester.getRect(find.byType(CupertinoSwitch));
    expect(toggle.left, greaterThan(title.left + 100));
    expect(toggle.top, lessThan(title.bottom));
  });

  testWidgets('a large title stops growing at its cap', (tester) async {
    await pumpThemed(
      tester,
      const NavHeader(title: 'Settings'),
      textScale: 3.1,
    );
    final text = tester.widget<Text>(find.text('Settings'));
    expect(text.textScaler!.scale(10), 10 * SteadyType.largeTitleMaxScale);
    // One line: the word is never broken.
    expect(rectOf(tester, 'Settings').height, lessThan(80));
  });

  testWidgets('segments and buttons grow instead of cutting their words', (
    tester,
  ) async {
    await pumpThemed(
      tester,
      Column(
        children: [
          SegmentedPicker<int>(
            options: const [
              SegmentOption(0, '3H'),
              SegmentOption(1, '12H'),
              SegmentOption(2, '7D'),
            ],
            selected: 0,
            onChanged: (_) {},
            semanticLabel: 'Window',
          ),
          PrimaryButton(label: 'Get started', onPressed: () {}),
        ],
      ),
      textScale: 3.1,
      height: 600,
    );
    final segment = rectOf(tester, '12H');
    final picker = tester.getRect(find.byType(SegmentedPicker<int>));
    expect(picker.height, greaterThan(34));
    expect(segment.top, greaterThanOrEqualTo(picker.top));
    expect(segment.bottom, lessThanOrEqualTo(picker.bottom));
    final label = rectOf(tester, 'Get started');
    final button = tester.getRect(find.byType(PrimaryButton));
    expect(label.top, greaterThanOrEqualTo(button.top));
    expect(label.bottom, lessThanOrEqualTo(button.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a button is its own item for a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpThemed(
      tester,
      NavHeader(
        title: 'Insights',
        actions: [
          Pressable(
            onTap: () {},
            semanticLabel: 'Share report',
            child: const SizedBox(width: 44, height: 44),
          ),
        ],
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Share report')),
      isSemantics(label: 'Share report', isButton: true, isHeader: false),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Insights')),
      isSemantics(label: 'Insights', isHeader: true, isButton: false),
    );
    handle.dispose();
  });
}
