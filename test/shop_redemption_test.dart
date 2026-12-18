import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:setgo/src/data/models/business_details.dart';
import 'package:setgo/src/data/models/business_info.dart';
import 'package:setgo/src/data/models/product_model.dart';
import 'package:setgo/src/data/models/shop_model.dart';
import 'package:setgo/src/data/providers/api_provider.dart';
import 'package:setgo/src/data/providers/screen_size_provider.dart';
import 'package:setgo/src/data/services/secure_storage_service.dart';
import 'package:setgo/src/data/services/shop_redemption_repository.dart';
import 'package:setgo/src/interfaces/components/shops/product_card.dart';
import 'package:setgo/src/interfaces/main_pages/offer_pages/offer_detail_page.dart';
import 'package:setgo/src/interfaces/main_pages/offer_pages/redemption_instructions_page.dart';
import 'package:setgo/src/interfaces/main_pages/shop_pages/shop_detail_page.dart';

class _FakeSecureStorageService extends SecureStorageService {
  @override
  Future<String?> getBearerToken() async => 'fake_token';
}

class _RecordedRequest {
  final String method;
  final Uri url;
  final Map<String, String> headers;
  final String? body;
  final Map<String, String>? fields;

  _RecordedRequest({
    required this.method,
    required this.url,
    required this.headers,
    this.body,
    this.fields,
  });
}

class _RecordingClient extends http.BaseClient {
  final List<_RecordedRequest> requests = [];
  final List<(int, Object)> _queued = [];

  void enqueue(int status, Object body) {
    _queued.add((status, body));
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    String? body;
    Map<String, String>? fields;
    if (request is http.Request) {
      body = request.body;
    } else if (request is http.MultipartRequest) {
      fields = Map<String, String>.from(request.fields);
    }

    requests.add(
      _RecordedRequest(
        method: request.method,
        url: request.url,
        headers: Map<String, String>.from(request.headers),
        body: body,
        fields: fields,
      ),
    );

    final (status, payload) = _queued.isNotEmpty
        ? _queued.removeAt(0)
        : (200, {'success': true, 'data': <String, dynamic>{}});

    final encoded = utf8.encode(jsonEncode(payload));
    return http.StreamedResponse(
      Stream<List<int>>.value(encoded),
      status,
      headers: {'content-type': 'application/json'},
      request: request,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _RecordingClient client;
  late ApiProvider publicApi;
  late ProviderContainer container;

  setUp(() {
    client = _RecordingClient();
    publicApi = ApiProvider(
      baseUrl: 'https://api-deals.setgoinnovations.com/api/mobile',
      secureStorage: _FakeSecureStorageService(),
      client: client,
    );
    container = ProviderContainer(
      overrides: [
        publicApiProvider.overrideWithValue(publicApi),
        apiProvider.overrideWithValue(publicApi),
      ],
    );
  });

  tearDown(() {
    container.dispose();
  });

  test('ShopRedemptionRepository calls all 5 shop redemption endpoints', () async {
    final repo = container.read(shopRedemptionRepositoryProvider);

    client.enqueue(201, {
      'success': true,
      'data': {'redemptionId': 'r1', 'shopId': 's1', 'shopName': 'Demo Store'},
    });
    final initOtpResp = await repo.initiateOtp(
      shopId: 's1',
      voucherCode: 'SAVE10',
      saleAmount: 1200,
    );
    expect(initOtpResp.success, isTrue);
    expect(client.requests.last.method, 'POST');
    expect(client.requests.last.url.path, '/api/mobile/shops/s1/redeem');
    expect(
      jsonDecode(client.requests.last.body!),
      {'voucherCode': 'SAVE10', 'saleAmount': 1200},
    );

    client.enqueue(200, {
      'success': true,
      'data': {'redemptionId': 'r1', 'pointsUsed': 100, 'cashAmount': 1190},
    });
    final verifyResp = await repo.verifyOtp(
      redemptionId: 'r1',
      otp: '123456',
      saleAmount: 1200,
      pointsToUse: 100,
      voucherCode: 'SAVE10',
    );
    expect(verifyResp.success, isTrue);
    expect(
      client.requests.last.url.path,
      '/api/mobile/shops/redemptions/r1/verify',
    );
    expect(jsonDecode(client.requests.last.body!), {
      'otp': '123456',
      'saleAmount': 1200,
      'pointsToUse': 100,
      'voucherCode': 'SAVE10',
    });

    client.enqueue(201, {
      'success': true,
      'data': {'redemptionId': 'r2', 'pointsUsed': 50, 'cashAmount': 495},
    });
    final billResp = await repo.redeemWithBill(
      shopId: 's1',
      saleAmount: 500,
      pointsToUse: 50,
      voucherCode: 'SAVE10',
    );
    expect(billResp.success, isTrue);
    expect(
      client.requests.last.url.path,
      '/api/mobile/shops/s1/redeem-with-bill',
    );
    expect(client.requests.last.fields, {
      'saleAmount': '500.0',
      'pointsToUse': '50',
      'voucherCode': 'SAVE10',
    });

    client.enqueue(201, {
      'success': true,
      'data': {
        'redemptionId': 'r3',
        'qrCode': 'data:image/png;base64,AAAA',
      },
    });
    final qrResp = await repo.initiateQr(
      shopId: 's1',
      voucherCode: 'SAVE10',
      saleAmount: 1200,
    );
    expect(qrResp.success, isTrue);
    expect(client.requests.last.url.path, '/api/mobile/shops/s1/redeem-qr');
    expect(
      jsonDecode(client.requests.last.body!),
      {'voucherCode': 'SAVE10', 'saleAmount': 1200},
    );

    client.enqueue(200, {
      'success': true,
      'data': {'redemptionId': 'r3', 'pointsEarned': 120},
    });
    final scanResp = await repo.partnerScanQr(
      redemptionId: 'r3',
      qrToken: 'jwt.token.here',
      saleAmount: 1200,
      pointsToUse: 100,
      voucherCode: 'SAVE10',
    );
    expect(scanResp.success, isTrue);
    expect(
      client.requests.last.url.path,
      '/api/mobile/shops/redemptions/r3/scan-qr',
    );
    expect(jsonDecode(client.requests.last.body!), {
      'qrToken': 'jwt.token.here',
      'saleAmount': 1200,
      'pointsToUse': 100,
      'voucherCode': 'SAVE10',
    });
  });

  testWidgets(
    'OfferDetailPage Redeem button redirects customer to shopDetail instead of single-offer redemption',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const shop = ShopModel(
        id: 'shop_42',
        businessDetails: BusinessDetails(
          businessName: 'Demo Store',
          address: 'MG Road, Kochi',
        ),
        businessInfo: BusinessInfo(contactPhone: '9999999999'),
      );

      client.enqueue(200, {
        'success': true,
        'data': {
          '_id': 'shop_42',
          'businessDetails': {
            'businessName': 'Demo Store',
            'address': 'MG Road, Kochi',
          },
          'businessInfo': {'contactPhone': '9999999999'},
        },
      });

      final pushedRoutes = <(String?, Object?)>[];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            publicApiProvider.overrideWithValue(publicApi),
            apiProvider.overrideWithValue(publicApi),
          ],
          child: MaterialApp(
            onGenerateRoute: (settings) {
              pushedRoutes.add((settings.name, settings.arguments));
              if (settings.name == 'shopDetail') {
                return MaterialPageRoute(
                  builder: (_) => const Scaffold(body: Text('Shop Detail Stub')),
                );
              }
              return null;
            },
            home: ScreenSizeScope(
              child: OfferDetailPage(
                args: {
                  'id': 'offer_1',
                  'title': '10% Off Coffee',
                  'isScratchCard': true,
                  'isScratched': false,
                  'partnerId': {
                    '_id': shop.id,
                    'businessDetails': {'businessName': 'Demo Store'},
                  },
                },
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      await tester.tap(find.text('Redeem at Shop'));
      await tester.pumpAndSettle();

      expect(find.text('Shop Detail Stub'), findsOneWidget);
      expect(
        pushedRoutes.any((r) => r.$1 == 'shopDetail'),
        isTrue,
      );
      expect(
        pushedRoutes.any(
          (r) =>
              r.$1 == 'redemptionInstructions' || r.$1 == 'scratchCard',
        ),
        isFalse,
      );
    },
  );

  testWidgets(
    'RedemptionInstructionsPage in shop mode shows OTP, QR, and Redeem with Bill and hits /shops/:shopId/redeem',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            publicApiProvider.overrideWithValue(publicApi),
            apiProvider.overrideWithValue(publicApi),
          ],
          child: const MaterialApp(
            home: ScreenSizeScope(
              child: RedemptionInstructionsPage(
                args: {
                  'isShopRedemption': true,
                  'shopId': 'shop_42',
                  'id': 'shop_42',
                  'title': 'Demo Store',
                  'shopName': 'Demo Store',
                },
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      client.requests.clear();

      client.enqueue(201, {
        'success': true,
        'data': {
          'redemptionId': 'red_shop_1',
          'shopId': 'shop_42',
          'shopName': 'Demo Store',
          'message': 'OTP sent to partner.',
          'expiresAt': DateTime.now()
              .add(const Duration(minutes: 5))
              .toIso8601String(),
        },
      });

      expect(find.text('Send OTP to Partner'), findsOneWidget);
      expect(find.text('Show QR Code'), findsOneWidget);
      expect(find.text('Redeem with Bill'), findsOneWidget);

      await tester.ensureVisible(find.text('Send OTP to Partner'));
      await tester.tap(find.text('Send OTP to Partner'));
      await tester.pumpAndSettle();

      expect(
        client.requests.any(
          (r) => r.url.path == '/api/mobile/shops/shop_42/redeem',
        ),
        isTrue,
      );
      expect(find.text('Enter Merchant OTP'), findsOneWidget);
      expect(
        find.textContaining('We sent a 6-digit code to the merchant'),
        findsOneWidget,
      );

      // Go back and verify Bill Upload view is reachable.
      await tester.ensureVisible(find.text('Cancel / Go Back'));
      await tester.tap(find.text('Cancel / Go Back'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Redeem with Bill'));
      await tester.tap(find.text('Redeem with Bill'));
      await tester.pumpAndSettle();

      expect(
        find.text('Bill / Sale Amount (Required)', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Submit & Complete Redemption'), findsOneWidget);

      // Let ToastService's 3s timer + exit animation finish before unmounting.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'ShopDetailPage shows Redeem CTA and opens RedemptionInstructionsPage in shop mode',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const shop = ShopModel(
        id: 'shop_42',
        businessDetails: BusinessDetails(
          businessName: 'Demo Store',
          address: 'MG Road, Kochi',
        ),
        businessInfo: BusinessInfo(contactPhone: '9999999999'),
      );

      final pushedRoutes = <(String?, Map<String, dynamic>?)>[];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            publicApiProvider.overrideWithValue(publicApi),
            apiProvider.overrideWithValue(publicApi),
          ],
          child: MaterialApp(
            onGenerateRoute: (settings) {
              if (settings.name == 'redemptionInstructions') {
                final args = settings.arguments as Map<String, dynamic>?;
                pushedRoutes.add((settings.name, args));
                return MaterialPageRoute(
                  builder: (_) => const Scaffold(
                    body: Text('Shop Redemption Screen Stub'),
                  ),
                );
              }
              return null;
            },
            home: const ScreenSizeScope(
              child: ShopDetailPage(
                shopName: 'Demo Store',
                shop: shop,
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Redeem'), findsOneWidget);
      await tester.tap(find.text('Redeem'));
      await tester.pumpAndSettle();

      expect(find.text('Shop Redemption Screen Stub'), findsOneWidget);
      expect(pushedRoutes, hasLength(1));
      expect(pushedRoutes.single.$2?['isShopRedemption'], isTrue);
      expect(pushedRoutes.single.$2?['shopId'], 'shop_42');
    },
  );

  testWidgets(
    'ProductCard hides price when product price is 0',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const zeroProduct = ProductModel(
        id: 'p_zero',
        title: 'Custom Quote Item',
        price: 0,
      );
      const pricedProduct = ProductModel(
        id: 'p_priced',
        title: 'Coffee Beans',
        price: 299,
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: ScreenSizeScope(
              child: Scaffold(
                body: ListView(
                  children: const [
                    ProductCard(
                      index: 0,
                      name: 'Custom Quote Item',
                      price: '₹0.00',
                      rawProduct: zeroProduct,
                      hideShopInfo: true,
                    ),
                    ProductCard(
                      index: 1,
                      name: 'Coffee Beans',
                      price: '₹299.00',
                      rawProduct: pricedProduct,
                      hideShopInfo: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Custom Quote Item'), findsOneWidget);
      expect(find.text('₹0'), findsNothing);
      expect(find.text('₹0.00'), findsNothing);
      expect(find.text('Coffee Beans'), findsOneWidget);
      expect(find.text('₹299'), findsOneWidget);
    },
  );
}
