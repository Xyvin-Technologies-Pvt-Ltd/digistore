import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../providers/api_provider.dart';

final shopRedemptionRepositoryProvider = Provider<ShopRedemptionRepository>((
  ref,
) {
  return ShopRedemptionRepository(ref.watch(publicApiProvider));
});

/// Handles shop-level and merchant static counter QR redemption endpoints
/// under `/api/loyalty/mobile`:
/// - OTP initiate & verify (`/shops/...`)
/// - Bill upload redemption (`/shops/:id/redeem-with-bill`)
/// - Dynamic QR generate & partner scan (`/shops/...`)
/// - Static counter QR preview & customer scan-to-redeem (`scan-static-qr`, `/offers/:id/redeem-static-qr`)
class ShopRedemptionRepository {
  final ApiProvider _api;

  ShopRedemptionRepository(this._api);

  /// POST /shops/scan-static-qr/preview — validates merchant static QR and returns store + active offers.
  Future<ApiResponse<Map<String, dynamic>>> previewStaticQr({
    required String qrData,
  }) {
    return _api.post(
      '/shops/scan-static-qr/preview',
      {'qrData': qrData},
      requireAuth: true,
    );
  }

  /// POST /offers/:offerId/redeem-static-qr — customer redeems a specific offer by scanning merchant static QR.
  Future<ApiResponse<Map<String, dynamic>>> redeemOfferByStaticQr({
    required String offerId,
    required String qrData,
    required double saleAmount,
    int? pointsToUse,
    String? voucherCode,
  }) {
    final payload = <String, dynamic>{
      'qrData': qrData,
      'saleAmount': saleAmount,
      'pointsToUse': ?pointsToUse,
      if (voucherCode != null && voucherCode.trim().isNotEmpty)
        'voucherCode': voucherCode.trim(),
    };
    return _api.post(
      '/offers/$offerId/redeem-static-qr',
      payload,
      requireAuth: true,
    );
  }

  /// POST /shops/:shopId/redeem-static-qr or /shops/scan-static-qr/redeem
  /// — customer completes general shop redemption by scanning merchant static QR.
  Future<ApiResponse<Map<String, dynamic>>> redeemShopByStaticQr({
    String? shopId,
    required String qrData,
    required double saleAmount,
    int? pointsToUse,
    String? voucherCode,
  }) {
    final payload = <String, dynamic>{
      'qrData': qrData,
      'saleAmount': saleAmount,
      'pointsToUse': ?pointsToUse,
      if (voucherCode != null && voucherCode.trim().isNotEmpty)
        'voucherCode': voucherCode.trim(),
    };
    final endpoint = (shopId != null && shopId.trim().isNotEmpty)
        ? '/shops/${shopId.trim()}/redeem-static-qr'
        : '/shops/scan-static-qr/redeem';
    return _api.post(endpoint, payload, requireAuth: true);
  }

  /// POST /shops/:shopId/redeem — sends OTP to partner.
  Future<ApiResponse<Map<String, dynamic>>> initiateOtp({
    required String shopId,
    String? voucherCode,
    double? saleAmount,
  }) {
    final payload = <String, dynamic>{};
    if (voucherCode != null && voucherCode.trim().isNotEmpty) {
      payload['voucherCode'] = voucherCode.trim();
    }
    if (saleAmount != null) {
      payload['saleAmount'] = saleAmount;
    }
    return _api.post('/shops/$shopId/redeem', payload, requireAuth: true);
  }

  /// POST /shops/redemptions/:redemptionId/verify — verifies OTP and completes redemption.
  Future<ApiResponse<Map<String, dynamic>>> verifyOtp({
    required String redemptionId,
    required String otp,
    double? saleAmount,
    int? pointsToUse,
    String? voucherCode,
  }) {
    final payload = <String, dynamic>{'otp': otp};
    if (saleAmount != null) {
      payload['saleAmount'] = saleAmount;
    }
    if (pointsToUse != null) {
      payload['pointsToUse'] = pointsToUse;
    }
    if (voucherCode != null && voucherCode.trim().isNotEmpty) {
      payload['voucherCode'] = voucherCode.trim();
    }
    return _api.post(
      '/shops/redemptions/$redemptionId/verify',
      payload,
      requireAuth: true,
    );
  }

  /// POST /shops/:shopId/redeem-with-bill — multipart bill upload redemption.
  Future<ApiResponse<Map<String, dynamic>>> redeemWithBill({
    required String shopId,
    required double saleAmount,
    int? pointsToUse,
    String? voucherCode,
    String? billFilePath,
  }) async {
    final fields = <String, String>{
      'saleAmount': saleAmount.toString(),
      if (pointsToUse != null) 'pointsToUse': pointsToUse.toString(),
      if (voucherCode != null && voucherCode.trim().isNotEmpty)
        'voucherCode': voucherCode.trim(),
    };

    final files = <http.MultipartFile>[];
    if (billFilePath != null && billFilePath.isNotEmpty) {
      files.add(await http.MultipartFile.fromPath('bill', billFilePath));
    }

    return _api.postMultipart(
      '/shops/$shopId/redeem-with-bill',
      fields,
      files: files.isEmpty ? null : files,
      requireAuth: true,
    );
  }

  /// POST /shops/:shopId/redeem-qr — generates QR code for partner scanning.
  Future<ApiResponse<Map<String, dynamic>>> initiateQr({
    required String shopId,
    String? voucherCode,
    double? saleAmount,
  }) {
    final payload = <String, dynamic>{};
    if (voucherCode != null && voucherCode.trim().isNotEmpty) {
      payload['voucherCode'] = voucherCode.trim();
    }
    if (saleAmount != null) {
      payload['saleAmount'] = saleAmount;
    }
    return _api.post('/shops/$shopId/redeem-qr', payload, requireAuth: true);
  }

  /// POST /shops/redemptions/:redemptionId/scan-qr — partner completes shop QR redemption.
  Future<ApiResponse<Map<String, dynamic>>> partnerScanQr({
    required String redemptionId,
    required String qrToken,
    double? saleAmount,
    int? pointsToUse,
    String? voucherCode,
  }) {
    final payload = <String, dynamic>{'qrToken': qrToken};
    if (saleAmount != null) {
      payload['saleAmount'] = saleAmount;
    }
    if (pointsToUse != null) {
      payload['pointsToUse'] = pointsToUse;
    }
    if (voucherCode != null && voucherCode.trim().isNotEmpty) {
      payload['voucherCode'] = voucherCode.trim();
    }
    return _api.post(
      '/shops/redemptions/$redemptionId/scan-qr',
      payload,
      requireAuth: true,
    );
  }
}
