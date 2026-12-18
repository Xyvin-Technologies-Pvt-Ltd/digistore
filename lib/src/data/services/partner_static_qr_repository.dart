import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/static_qr_models.dart';
import '../providers/api_provider.dart';

final partnerStaticQrRepositoryProvider =
    Provider<PartnerStaticQrRepository>((ref) {
  return PartnerStaticQrRepository(ref.watch(apiProvider));
});

final partnerStaticQrProvider =
    FutureProvider.autoDispose<PartnerStaticQrData>((ref) async {
  final repo = ref.watch(partnerStaticQrRepositoryProvider);
  final response = await repo.fetchStaticQr();
  if (!response.success || response.data == null) {
    throw Exception(response.message ?? 'Unable to load store QR right now.');
  }
  final raw = response.data!['data'];
  final map = raw is Map<String, dynamic>
      ? raw
      : (raw is Map ? Map<String, dynamic>.from(raw) : response.data!);
  return PartnerStaticQrData.fromJson(map);
});

/// Partner API client for fetching the merchant's permanent Static Counter QR.
class PartnerStaticQrRepository {
  final ApiProvider _api;

  PartnerStaticQrRepository(this._api);

  /// GET /api/loyalty/mobile/partner/profile/static-qr
  Future<ApiResponse<Map<String, dynamic>>> fetchStaticQr() {
    return _api.get('/profile/static-qr', requireAuth: true);
  }
}
