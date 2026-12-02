import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:setgo/src/data/providers/screen_size_provider.dart';
import 'package:setgo/src/interfaces/main_pages/offer_pages/redemption_instructions_page.dart';
import 'package:setgo/src/interfaces/main_pages/offer_pages/redemption_verified_page.dart';

void main() {
  void setTestScreenSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  testWidgets('RedemptionInstructionsPage renders cleanly without Stack Overflow', (tester) async {
    setTestScreenSize(tester);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: ScreenSizeScope(
            child: RedemptionInstructionsPage(
              args: {
                'id': 'offer_999',
                'title': 'Test 50% Off Deal',
                'pointsCost': 200,
                'pointsToUse': 100,
                'paymentMode': 'partial',
              },
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(RedemptionInstructionsPage), findsOneWidget);
    expect(find.text('Redeem Points'), findsOneWidget);
    expect(find.text('Redemption Payment'), findsOneWidget);
    expect(find.text('Redemption Steps'), findsOneWidget);
    expect(find.text('QR expired — generate a new one'), findsNothing);
    expect(
      find.text(
        'Show this QR code to the cashier. They will scan it in the partner app to complete your redemption.',
      ),
      findsNothing,
    );
    expect(find.text('Full Points'), findsOneWidget);
    expect(find.text('Full Cash'), findsOneWidget);
    expect(find.text('Split'), findsAtLeastNWidgets(1));

    // Verify tapping Full Cash displays Full Cash summary chips.
    await tester.tap(find.text('Full Cash'));
    await tester.pumpAndSettle();
    expect(find.text('Full Cash Payment'), findsOneWidget);
    expect(find.text('0 points used'), findsOneWidget);
    expect(find.text('Earn loyalty coins!'), findsOneWidget);
  });

  testWidgets('RedemptionInstructionsPage renders with null args without Stack Overflow', (tester) async {
    setTestScreenSize(tester);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: ScreenSizeScope(
            child: RedemptionInstructionsPage(args: null),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(RedemptionInstructionsPage), findsOneWidget);
  });

  testWidgets('RedemptionInstructionsPage applies 10 coins = ₹1 for partial and full points', (tester) async {
    setTestScreenSize(tester);

    // ₹100 offer with 500 coins balance -> partial (500 coins < 1000 required).
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: ScreenSizeScope(
            child: RedemptionInstructionsPage(
              args: {
                'id': 'offer_100',
                'title': 'Rs 100 Deal',
                'offerPrice': 100,
                'pointsCost': 1000,
                'userPointsBalance': 500,
              },
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(
      find.text('Available: 500 pts · 10 pts = ₹1', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Max: 500 pts'), findsOneWidget);
    expect(find.text('Max'), findsNothing);
    expect(find.text('pts'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      '250',
    );
    expect(find.text('Use 250 pts'), findsOneWidget);
    expect(find.text('₹25 saved'), findsOneWidget);
    expect(find.text('Pay at counter'), findsOneWidget);
    expect(find.text('₹75 cash due'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '375');
    await tester.pumpAndSettle();
    expect(find.text('Use 375 pts'), findsOneWidget);
    expect(find.text('₹37.5 saved'), findsOneWidget);
    expect(find.text('₹62.5 cash due'), findsOneWidget);

    // Mount with 1500 coins -> defaults to Full Points and uses 1000 coins for ₹100 bill.
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: ScreenSizeScope(
            child: RedemptionInstructionsPage(
              key: ValueKey('offer_100_full'),
              args: {
                'id': 'offer_100_full',
                'title': 'Rs 100 Deal',
                'offerPrice': 100,
                'pointsCost': 1000,
                'userPointsBalance': 1500,
              },
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Full Points Requirement'), findsOneWidget);
    expect(find.text('Max: 1000 pts'), findsOneWidget);
    expect(find.text('Max'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      '1000',
    );
    expect(find.text('Use 1000 pts'), findsOneWidget);
    expect(find.text('100% Points'), findsOneWidget);
    expect(find.text('₹0 cash due at counter'), findsOneWidget);
    expect(find.text('100% covered with points'), findsOneWidget);
  });

  testWidgets('Shop entry defaults Split input to half of user coins balance', (tester) async {
    setTestScreenSize(tester);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: ScreenSizeScope(
            child: RedemptionInstructionsPage(
              args: {
                'shopId': 'shop_4010',
                'isShopRedemption': true,
                'userPointsBalance': 4010,
              },
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller?.text,
      '2005',
    );
    expect(find.text('Use 2005 pts'), findsOneWidget);
    expect(find.text('₹0 cash due'), findsNothing);
    expect(find.text('Covered with points'), findsNothing);
    expect(find.text('Cash due at counter'), findsOneWidget);
    expect(find.text('Enter bill amount'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Enter amount (₹)'),
      '500',
    );
    await tester.pumpAndSettle();
    expect(find.text('Pay at counter'), findsOneWidget);
    expect(find.text('₹299.5 cash due'), findsOneWidget);
  });

  testWidgets('RedemptionVerifiedPage shows ₹ savings at 10 coins = ₹1', (tester) async {
    setTestScreenSize(tester);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: ScreenSizeScope(
            child: RedemptionVerifiedPage(
              args: {
                'offer': {'title': 'Coffee Deal', 'shopName': 'Cafe Test'},
                'pointsUsed': 250,
                'cashDue': 75,
                'saleAmount': 100,
                'paymentMode': 'partial',
              },
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('You saved ₹25 with points!'), findsOneWidget);
    expect(find.text('250 pts (₹25 saved)'), findsOneWidget);
  });
}
