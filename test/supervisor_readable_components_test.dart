import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_animated_nav_bar.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

void main() {
  testWidgets(
      'long page titles and navigation labels remain visible at double text size',
      (tester) async {
    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
      data: const MediaQueryData(
          size: Size(320, 844), textScaler: TextScaler.linear(2)),
      child: Builder(
          builder: (context) => Scaffold(
                appBar: SAppBar.adaptive(context,
                    title: 'Collection points for Ward B',
                    subtitle: 'Assigned household collection routes',
                    actions: [
                      IconButton(
                          onPressed: () {}, icon: const Icon(Icons.refresh))
                    ]),
                bottomNavigationBar: SupervisorAnimatedNavBar(
                    activeIndex: 0,
                    onTabSelected: (_) {},
                    items: const [
                      SupervisorNavItem(icon: Icons.home, label: 'Today'),
                      SupervisorNavItem(icon: Icons.route, label: 'Trips'),
                      SupervisorNavItem(icon: Icons.inbox, label: 'Inbox'),
                      SupervisorNavItem(icon: Icons.person, label: 'Me'),
                    ]),
              )),
    )));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final element in find.byType(RichText).evaluate()) {
      final paragraph = element.renderObject! as RenderParagraph;
      expect(paragraph.didExceedMaxLines, isFalse,
          reason: paragraph.text.toPlainText());
    }
  });

  for (final width in [320.0, 390.0, 600.0]) {
    for (final scale in [1.0, 1.6, 2.0]) {
      testWidgets('full labels at width $width and scale $scale',
          (tester) async {
        tester.view.physicalSize = Size(width, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var selected = '';
        await tester.pumpWidget(MaterialApp(
            home: MediaQuery(
          data: MediaQueryData(
              size: Size(width, 1600), textScaler: TextScaler.linear(scale)),
          child: Scaffold(
              body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(children: [
                    SStatRow(children: [
                      SStatTile(
                          value: '1',
                          label: 'Not started',
                          onTap: () => selected = 'scheduled'),
                      const SStatTile(value: '133', label: 'Unresolved'),
                      const SStatTile(value: '1', label: 'Remaining'),
                      const SStatTile(
                          value: '12,345',
                          label: 'Assigned today',
                          icon: Icons.groups_outlined),
                    ]),
                    const SizedBox(height: 16),
                    SSectionHeader(
                        title: 'Collection outcomes',
                        trailing: const SPill(
                            label: 'Awaiting supervisor review',
                            color: Colors.orange)),
                    SSegmented<String>(segments: const [
                      SSegment('day', 'Day'),
                      SSegment('week', 'Week'),
                      SSegment('month', 'Month'),
                      SSegment('custom', 'Custom range')
                    ], selected: 'day', onChanged: (v) => selected = v),
                    SPrimaryButton(
                        label: 'Review collection details',
                        icon: Icons.fact_check_outlined,
                        expand: true,
                        onPressed: () => selected = 'review'),
                    SSecondaryButton(
                        label: 'Assign replacement vehicle',
                        icon: Icons.local_shipping_outlined,
                        expand: true,
                        onPressed: () {}),
                    const SInfoChip(
                        icon: Icons.route_outlined,
                        label: 'Remaining collection points'),
                    const SPersonRow(
                        name: 'Ashish Kumar Kasana',
                        subtitle: 'Driver · Assigned to Ward B collection',
                        status: 'Present',
                        phone: '1234567890'),
                  ]))),
        )));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final element in find.byType(RichText).evaluate()) {
          final paragraph = element.renderObject! as RenderParagraph;
          expect(paragraph.didExceedMaxLines, isFalse,
              reason: paragraph.text.toPlainText());
        }
        final tiles = find.byType(SStatTile);
        final firstRect = tester.getRect(tiles.at(0));
        final secondRect = tester.getRect(tiles.at(1));
        if (firstRect.top == secondRect.top) {
          expect(firstRect.height, secondRect.height);
        }
        await tester.tap(find.text('Not started'));
        expect(selected, 'scheduled');
        await tester.ensureVisible(find.text('Custom range'));
        await tester.tap(find.text('Custom range'));
        expect(selected, 'custom');
        expect(tester.takeException(), isNull);
      });
    }
  }
}
