import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:setgo/src/data/models/business_details.dart';
import 'package:setgo/src/data/models/business_info.dart';
import 'package:setgo/src/data/models/shop_model.dart';
import 'package:setgo/src/data/models/static_qr_models.dart';
import 'package:setgo/src/data/providers/api_provider.dart';
import 'package:setgo/src/data/providers/screen_size_provider.dart';
import 'package:setgo/src/data/services/partner_static_qr_repository.dart';
import 'package:setgo/src/data/services/permission_manager_service.dart';
import 'package:setgo/src/data/services/secure_storage_service.dart';
import 'package:setgo/src/data/services/shop_redemption_repository.dart';
import 'package:setgo/src/interfaces/main_pages/offer_pages/customer_static_qr_scanner_page.dart';
import 'package:setgo/src/interfaces/main_pages/offer_pages/offer_detail_page.dart';
import 'package:setgo/src/interfaces/main_pages/offer_pages/redemption_instructions_page.dart';
import 'package:setgo/src/interfaces/main_pages/partner/partner_static_qr_page.dart';
import 'package:setgo/src/interfaces/main_pages/shop_pages/shop_detail_page.dart';

// 1x1 transparent PNG base64
const _tinyPngDataUrl =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

class _FakeSecureStorageService extends SecureStorageService {
  @override
  Future<String?> getBearerToken() async => 'fake_token';
}

class _DeniedCameraPermissionService extends PermissionManagerService {
  int openSettingsCalls = 0;

  @override
  Future<bool> requestCameraPermission() async => false;

  @override
  Future<bool> isCameraPermanentlyDenied() async => true;

  @override
  Future<bool> openSettings() async {
    openSettingsCalls += 1;
    return true;
  }
}

class _RecordedRequest {
  final String method;
  final Uri url;
  final String? body;

  _RecordedRequest({required this.method, required this.url, this.body});
}

class _RecordingClient extends http.BaseClient {
  final List<_RecordedRequest> requests = [];
  final List<(int, Object)> _queued = [];
  final Map<String, (int, Object)> pathResponses = {};

  void enqueue(int status, Object body) {
    _queued.add((status, body));
  }

  void stubPath(String pathContains, int status, Object body) {
    pathResponses[pathContains] = (status, body);
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    String? body;
    if (request is http.Request) {
      body = request.body;
    }
    requests.add(
      _RecordedRequest(method: request.method, url: request.url, body: body),
    );

    (int, Object)? matched;
    for (final entry in pathResponses.entries) {
      if (request.url.path.contains(entry.key)) {
        matched = entry.value;
        break;
      }
    }

    final (status, payload) = matched ??
        (_queued.isNotEmpty
            ? _queued.removeAt(0)
            : (200, {'success': true, 'data': <String, dynamic>{}}));
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(jsonEncode(payload))),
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
  late ApiProvider partnerApi;
  late ProviderContainer container;

  setUp(() {
    client = _RecordingClient();
    publicApi = ApiProvider(
      baseUrl: 'https://api-deals.setgoinnovations.com/api/mobile',
      secureStorage: _FakeSecureStorageService(),
      client: client,
    );
    partnerApi = ApiProvider(
      baseUrl: 'https://api-deals.setgoinnovations.com/api/mobile/partner',
      secureStorage: _FakeSecureStorageService(),
      client: client,
    );
    container = ProviderContainer(
      overrides: [
        publicApiProvider.overrideWithValue(publicApi),
        apiProvider.overrideWithValue(partnerApi),
      ],
    );
  });

  tearDown(() {
    container.dispose();
  });

  test('Static QR repository endpoints and error code mapping work', () async {
    final customerRepo = container.read(shopRedemptionRepositoryProvider);
    final partnerRepo = container.read(partnerStaticQrRepositoryProvider);

    client.enqueue(200, {
      'success': true,
      'data': {'partnerId': 'p1', 'shopName': 'Royal Salon', 'offers': []},
    });
    final previewResp = await customerRepo.previewStaticQr(
      qrData: 'SETGO_SHOP_QR:p1:sig',
    );
    expect(previewResp.success, isTrue);
    expect(
      client.requests.last.url.path,
      '/api/mobile/shops/scan-static-qr/preview',
    );
    expect(
      jsonDecode(client.requests.last.body!),
      {'qrData': 'SETGO_SHOP_QR:p1:sig'},
    );

    client.enqueue(201, {
      'success': true,
      'data': {'redemptionId': 'r_offer', 'pointsEarned': 50},
    });
    final offerResp = await customerRepo.redeemOfferByStaticQr(
      offerId: 'o1',
      qrData: 'SETGO_SHOP_QR:p1:sig',
      saleAmount: 1000,
      pointsToUse: 100,
      voucherCode: 'PROMO10',
    );
    expect(offerResp.success, isTrue);
    expect(
      client.requests.last.url.path,
      '/api/mobile/offers/o1/redeem-static-qr',
    );
    expect(jsonDecode(client.requests.last.body!), {
      'qrData': 'SETGO_SHOP_QR:p1:sig',
      'saleAmount': 1000.0,
      'pointsToUse': 100,
      'voucherCode': 'PROMO10',
    });

    client.enqueue(201, {
      'success': true,
      'data': {'redemptionId': 'r_shop_global', 'pointsEarned': 25},
    });
    await customerRepo.redeemShopByStaticQr(
      qrData: 'SETGO_SHOP_QR:p1:sig',
      saleAmount: 500,
      pointsToUse: 0,
    );
    expect(
      client.requests.last.url.path,
      '/api/mobile/shops/scan-static-qr/redeem',
    );

    client.enqueue(201, {
      'success': true,
      'data': {'redemptionId': 'r_shop_specific', 'pointsEarned': 25},
    });
    await customerRepo.redeemShopByStaticQr(
      shopId: 'p1',
      qrData: 'SETGO_SHOP_QR:p1:sig',
      saleAmount: 500,
    );
    expect(
      client.requests.last.url.path,
      '/api/mobile/shops/p1/redeem-static-qr',
    );

    client.enqueue(200, {
      'success': true,
      'data': {
        'partnerId': 'p1',
        'shopName': 'Royal Salon',
        'qrPayload': 'SETGO_SHOP_QR:p1:sig',
        'qrCodeDataUrl': _tinyPngDataUrl,
      },
    });
    final partnerQrResp = await partnerRepo.fetchStaticQr();
    expect(partnerQrResp.success, isTrue);
    expect(
      client.requests.last.url.path,
      '/api/mobile/partner/profile/static-qr',
    );

    expect(
      resolveStaticQrErrorMessage(
        ApiResponse.error('err', 403, {'errorCode': 'STORE_QR_MISMATCH'}),
      ),
      contains('different store'),
    );
    expect(
      resolveStaticQrErrorMessage(
        ApiResponse.error('err', 400, {'errorCode': 'INVALID_QR'}),
      ),
      contains('Invalid'),
    );
    expect(
      resolveStaticQrErrorMessage(
        ApiResponse.error('err', 400, {'errorCode': 'OFFER_EXPIRED'}),
      ),
      contains('expired'),
    );
  });

  testWidgets(
    'Flow A: CustomerStaticQrScannerPage previews store & offers, redeems selected offer or general shop purchase',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      client.stubPath('/shops/scan-static-qr/preview', 200, {
        'success': true,
        'data': {
          'partnerId': 'p1',
          'shopName': 'Royal Salon & Spa',
          'address': 'MG Road, Kochi',
          'offers': [
            {
              '_id': 'off_1',
              'title': '20% Off Hair Spa',
              'discountType': 'percentage',
              'discountValue': 20,
              'offerPrice': 800,
              'originalPrice': 1000,
            },
          ],
        },
      });
      client.stubPath('/offers/off_1/redeem-static-qr', 201, {
        'success': true,
        'data': {
          'redemptionId': 'red_1',
          'pointsEarned': 50,
          'saleAmount': 800,
          'pointsBalance': 250,
          'tier': 'Silver',
        },
      });

      final pushedRoutes = <String?>[];

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('shop_scope'),
          overrides: [
            publicApiProvider.overrideWithValue(publicApi),
            apiProvider.overrideWithValue(publicApi),
          ],
          child: MaterialApp(
            key: const ValueKey('shop_app'),
            onGenerateRoute: (settings) {
              pushedRoutes.add(settings.name);
              if (settings.name == 'redemptionVerified') {
                return MaterialPageRoute(
                  builder: (_) => const Scaffold(body: Text('Verified Page')),
                );
              }
              return null;
            },
            home: const ScreenSizeScope(
              child: CustomerStaticQrScannerPage(
                args: {'scannedQrData': 'SETGO_SHOP_QR:p1:sig'},
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Royal Salon & Spa'), findsOneWidget);
      expect(find.text('General Shop Purchase'), findsOneWidget);
      expect(find.text('20% Off Hair Spa'), findsOneWidget);
      expect(find.text('20% OFF'), findsOneWidget);

      // Selecting the offer prefills its ₹800 offer price
      await tester.tap(find.text('20% Off Hair Spa'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Redeem Offer & Earn Points'));
      await tester.pumpAndSettle();

      expect(find.text('Verified Page'), findsOneWidget);
      final redeemReq = client.requests.firstWhere(
        (r) => r.url.path == '/api/mobile/offers/off_1/redeem-static-qr',
      );
      final reqBody = jsonDecode(redeemReq.body!) as Map<String, dynamic>;
      expect(reqBody['qrData'], 'SETGO_SHOP_QR:p1:sig');
      expect(reqBody['saleAmount'], 800.0);

      // Allow ToastService timer to complete cleanly before teardown.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'Flow B: Locked offer QR scanner handles STORE_QR_MISMATCH error clearly',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      client.stubPath('/offers/off_42/redeem-static-qr', 403, {
        'success': false,
        'errorCode': 'STORE_QR_MISMATCH',
        'message': 'Mismatch',
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            publicApiProvider.overrideWithValue(publicApi),
            apiProvider.overrideWithValue(publicApi),
          ],
          child: const MaterialApp(
            home: ScreenSizeScope(
              child: CustomerStaticQrScannerPage(
                args: {
                  'offerId': 'off_42',
                  'offerTitle': 'Coffee Special',
                  'offerPrice': 200,
                  'shopName': 'Demo Cafe',
                  'scannedQrData': 'SETGO_SHOP_QR:other:sig',
                },
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Redeeming Offer: Coffee Special'), findsOneWidget);
      await tester.tap(find.text('Redeem Offer & Earn Points'));
      await tester.pumpAndSettle();

      expect(
        client.requests.any(
          (r) => r.url.path == '/api/mobile/offers/off_42/redeem-static-qr',
        ),
        isTrue,
      );
      expect(
        find.text(
          'This QR code belongs to a different store than the selected offer or shop.',
        ),
        findsAtLeastNWidgets(1),
      );

      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'Flow C & Partner UI: Shop/Offer/Instructions launch scanner and PartnerStaticQrPage renders standee',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // 1. PartnerStaticQrPage renders store standee from GET /profile/static-qr
      client.enqueue(200, {
        'success': true,
        'data': {
          'partnerId': 'p1',
          'shopName': 'Royal Salon & Spa',
          'address': 'MG Road, Kochi',
          'qrPayload': 'SETGO_SHOP_QR:p1:sig',
          'qrCodeDataUrl': _tinyPngDataUrl,
        },
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            publicApiProvider.overrideWithValue(publicApi),
            apiProvider.overrideWithValue(partnerApi),
          ],
          child: const MaterialApp(
            home: ScreenSizeScope(child: PartnerStaticQrPage()),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Store Counter QR'), findsOneWidget);
      expect(find.text('SETGO VERIFIED COUNTER QR'), findsOneWidget);
      expect(find.text('Royal Salon & Spa'), findsOneWidget);
      expect(find.text('MG Road, Kochi'), findsOneWidget);
      expect(find.text('Download PNG'), findsOneWidget);
      expect(find.text('Share / Print'), findsOneWidget);
      expect(
        client.requests.last.url.path,
        '/api/mobile/partner/profile/static-qr',
      );

      // 2. ShopDetailPage "Scan QR" opens customerStaticQrScanner with shopId
      final pushed = <(String?, Object?)>[];
      const shop = ShopModel(
        id: 'shop_77',
        businessDetails: BusinessDetails(
          businessName: 'Cafe Indigo',
          address: 'MG Road, Kochi',
        ),
        businessInfo: BusinessInfo(contactPhone: '9876543210'),
      );

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('shop_scope'),
          overrides: [
            publicApiProvider.overrideWithValue(publicApi),
            apiProvider.overrideWithValue(publicApi),
          ],
          child: MaterialApp(
            key: const ValueKey('shop_app'),
            onGenerateRoute: (settings) {
              pushed.add((settings.name, settings.arguments));
              return MaterialPageRoute(
                builder: (_) => const Scaffold(body: Text('Scanner Stub')),
              );
            },
            home: const ScreenSizeScope(
              child: ShopDetailPage(shop: shop),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan QR'));
      await tester.pumpAndSettle();

      expect(find.text('Scanner Stub'), findsOneWidget);
      expect(pushed.last.$1, 'customerStaticQrScanner');
      expect((pushed.last.$2 as Map)['shopId'], 'shop_77');

      // 3. OfferDetailPage "Scan QR" opens customerStaticQrScanner with offerId
      pushed.clear();
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('offer_scope'),
          overrides: [
            publicApiProvider.overrideWithValue(publicApi),
            apiProvider.overrideWithValue(publicApi),
          ],
          child: MaterialApp(
            key: const ValueKey('offer_app'),
            onGenerateRoute: (settings) {
              pushed.add((settings.name, settings.arguments));
              return MaterialPageRoute(
                builder: (_) => const Scaffold(body: Text('Offer Scanner Stub')),
              );
            },
            home: const ScreenSizeScope(
              child: OfferDetailPage(
                args: {
                  'id': 'offer_88',
                  'title': '20% Off Coffee',
                  'offerPrice': 150,
                  'partnerId': {
                    '_id': 'shop_77',
                    'businessDetails': {'businessName': 'Cafe Indigo'},
                  },
                },
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan QR'));
      await tester.pumpAndSettle();

      expect(find.text('Offer Scanner Stub'), findsOneWidget);
      expect(pushed.last.$1, 'customerStaticQrScanner');
      expect((pushed.last.$2 as Map)['offerId'], 'offer_88');

      // 4. RedemptionInstructionsPage shows Scan Store QR button
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('instructions_scope'),
          overrides: [
            publicApiProvider.overrideWithValue(publicApi),
            apiProvider.overrideWithValue(publicApi),
          ],
          child: MaterialApp(
            key: const ValueKey('instructions_app'),
            onGenerateRoute: (settings) {
              pushed.add((settings.name, settings.arguments));
              return MaterialPageRoute(
                builder: (_) => const Scaffold(body: Text('Shop Scanner Stub')),
              );
            },
            home: const ScreenSizeScope(
              child: RedemptionInstructionsPage(
                args: {
                  'isShopRedemption': true,
                  'shopId': 'shop_77',
                  'shopName': 'Cafe Indigo',
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Scan Store QR'), findsOneWidget);
    },
  );

  testWidgets(
    'Denied camera permission prompts Open Settings dialog and shows fallback Open Settings button',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final permService = _DeniedCameraPermissionService();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            publicApiProvider.overrideWithValue(publicApi),
            apiProvider.overrideWithValue(publicApi),
            permissionManagerServiceProvider.overrideWithValue(permService),
          ],
          child: const MaterialApp(
            home: ScreenSizeScope(
              child: CustomerStaticQrScannerPage(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Dialog prompt + fallback button both present 'Open Settings'
      expect(find.text('Camera Permission Required'), findsOneWidget);
      expect(find.text('Not Now'), findsOneWidget);

      await tester.tap(find.text('Not Now'));
      await tester.pumpAndSettle();

      expect(find.text('Camera Permission Required'), findsNothing);
      expect(find.text('Open Settings'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      await tester.tap(find.text('Open Settings'));
      await tester.pumpAndSettle();

      expect(permService.openSettingsCalls, 1);
    },
  );
}
