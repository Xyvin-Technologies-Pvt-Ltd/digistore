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
    expect(find.text('Redemption Payment Mode'), findsOneWidget);
    expect(find.text('Full Points'), findsOneWidget);
    expect(find.text('Full Cash'), findsOneWidget);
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

    expect(find.text('Available: 500 pts (10 pts = ₹1)'), findsOneWidget);
    expect(find.text('Max: 500 pts'), findsOneWidget);
    expect(find.text('Use 250 pts'), findsOneWidget);
    expect(find.text('(₹25 saved)'), findsOneWidget);
    expect(
      find.text('Pay ₹75 cash at counter • Earn coins on cash portion!'),
      findsOneWidget,
    );

    // Tap Full Points with 1500 coins -> uses 1000 coins for ₹100 bill.
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: ScreenSizeScope(
            child: RedemptionInstructionsPage(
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

    expect(find.text('Max: 1000 pts'), findsOneWidget);
    expect(find.text('Use 1000 pts'), findsOneWidget);
    expect(
      find.text('₹0 cash due at counter • 100% covered with points'),
      findsOneWidget,
    );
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
