import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:setgo/src/data/models/service_model.dart';
import 'package:setgo/src/data/providers/api_provider.dart';
import 'package:setgo/src/data/providers/services_provider.dart';
import 'package:setgo/src/data/services/secure_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform({
      'bearer_token': 'tok',
    });
  });

  ApiProvider makeApi(http.Client client) => ApiProvider(
        baseUrl: 'https://example.test/api/mobile',
        secureStorage: SecureStorageService(
          storage: const FlutterSecureStorage(),
        ),
        client: client,
      );

  group('ServiceModel.advancePaymentRequired', () {
    test('defaults to false when omitted', () {
      final service = ServiceModel.fromJson({
        '_id': 'svc_1',
        'name': 'Haircut',
        'price': 500,
      });
      expect(service.advancePaymentRequired, isFalse);
    });

    test('parses true and serializes in toJson', () {
      final service = ServiceModel.fromJson({
        '_id': 'svc_2',
        'name': 'Spa',
        'price': 1200,
        'advancePaymentRequired': true,
      });
      expect(service.advancePaymentRequired, isTrue);
      expect(service.toJson()['advancePaymentRequired'], isTrue);
    });
  });

  group('BookingModel redemption & payment fields', () {
    test('parses pay_at_venue and canRedeem fields', () {
      final booking = BookingModel.fromJson({
        '_id': 'bk_1',
        'bookingNumber': 'BK-261203-1234',
        'tokenNumber': 'TK-01',
        'bookingDate': '2026-12-10',
        'startTime': '10:00',
        'totalAmount': 590,
        'status': 'confirmed',
        'paymentStatus': 'pay_at_venue',
        'paymentMethod': 'pay_at_venue',
        'canRedeem': true,
        'redeemAmount': 590,
        'redemptionId': null,
        'pointsEarned': 0,
      });

      expect(booking.isPayAtVenue, isTrue);
      expect(booking.canRedeem, isTrue);
      expect(booking.redeemAmount, 590);
      expect(booking.redemptionId, isNull);
      expect(booking.pointsEarned, 0);
    });
  });

  group('BookingService Part 1 & Part 2 APIs', () {
    test('createBooking sends paymentMethod=pay_at_venue and skips payment', () async {
      late Map<String, dynamic> capturedBody;
      final client = MockClient((request) async {
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'booking': {
                '_id': 'bk_2',
                'bookingNumber': 'BK-100',
                'tokenNumber': 'TK-100',
                'bookingDate': '2026-12-10',
                'startTime': '11:00',
                'totalAmount': 590,
                'status': 'confirmed',
                'paymentStatus': 'pay_at_venue',
                'paymentMethod': 'pay_at_venue',
                'canRedeem': true,
              },
              'razorpayOrder': null,
            },
          }),
          201,
          headers: {'content-type': 'application/json'},
        );
      });

      final api = makeApi(client);
      final res = await BookingService.createBooking(
        api: api,
        partnerId: 'partner_1',
        items: [
          {'serviceId': 'svc_1', 'quantity': 1},
        ],
        bookingDate: '2026-12-10',
        startTime: '11:00',
        paymentMethod: 'pay_at_venue',
      );

      expect(res.success, isTrue);
      expect(capturedBody['paymentMethod'], 'pay_at_venue');
      expect(res.data!.requiresPayment, isFalse);
      expect(res.data!.booking.isPayAtVenue, isTrue);
    });

    test('getRedeemPreview, initiateBookingRedeem, and verifyBookingRedeem hit documented endpoints', () async {
      final calls = <String>[];
      final client = MockClient((request) async {
        calls.add('${request.method} ${request.url.path}');
        if (request.url.path.endsWith('/redeem-preview')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'bookingId': 'bk_1',
                'bookingNumber': 'BK-261203-1234',
                'shopId': 'shop_1',
                'shopName': 'Demo Salon',
                'canRedeem': true,
                'serviceAmount': 590,
                'amount': 590,
                'services': [
                  {
                    'serviceId': 'svc_1',
                    'name': 'Haircut',
                    'quantity': 1,
                    'totalPrice': 590,
                  },
                ],
                'paymentMethod': 'pay_at_venue',
                'paymentStatus': 'pay_at_venue',
                'status': 'confirmed',
                'userPointsBalance': 250,
                'pointsToRupeeRate': 0.1,
                'maxPointsUsable': 250,
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/redeem')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'message': 'OTP sent to partner.',
              'data': {
                'redemptionId': 'red_1',
                'bookingId': 'bk_1',
                'bookingNumber': 'BK-261203-1234',
                'amount': 590,
                'shopId': 'shop_1',
                'shopName': 'Demo Salon',
                'expiresAt': '2026-12-03T10:15:00.000Z',
              },
            }),
            201,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/redeem/verify')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'redemptionId': 'red_1',
                'bookingId': 'bk_1',
                'pointsEarned': 59,
                'pointsBalance': 309,
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 404);
      });

      final api = makeApi(client);

      final preview = await BookingService.getRedeemPreview(
        api: api,
        bookingId: 'bk_1',
      );
      expect(preview.success, isTrue);
      expect(preview.data!.serviceAmount, 590);
      expect(preview.data!.services.single.name, 'Haircut');

      final init = await BookingService.initiateBookingRedeem(
        api: api,
        bookingId: 'bk_1',
        pointsToUse: 0,
      );
      expect(init.success, isTrue);
      expect(init.data!.redemptionId, 'red_1');

      final verify = await BookingService.verifyBookingRedeem(
        api: api,
        bookingId: 'bk_1',
        otp: '123456',
        redemptionId: 'red_1',
      );
      expect(verify.success, isTrue);
      expect(verify.data!['pointsEarned'], 59);

      expect(calls, [
        'GET /api/mobile/bookings/bk_1/redeem-preview',
        'POST /api/mobile/bookings/bk_1/redeem',
        'POST /api/mobile/bookings/bk_1/redeem/verify',
      ]);
    });
  });
}
