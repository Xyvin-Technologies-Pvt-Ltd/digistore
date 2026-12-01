import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../providers/api_provider.dart';

final shopRedemptionRepositoryProvider = Provider<ShopRedemptionRepository>((
  ref,
) {
  return ShopRedemptionRepository(ref.watch(publicApiProvider));
});

/// Handles shop-level redemption endpoints under `/api/mobile/shops`:
/// - OTP initiate & verify
/// - Bill upload redemption (multipart)
/// - QR code generate & partner scan
class ShopRedemptionRepository {
  final ApiProvider _api;

  ShopRedemptionRepository(this._api);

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
