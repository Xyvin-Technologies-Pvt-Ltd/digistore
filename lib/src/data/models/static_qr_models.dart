import 'dart:convert';
import 'dart:typed_data';

import '../providers/api_provider.dart';

/// Decodes a `data:image/png;base64,...` (or raw base64) QR string to bytes.
Uint8List? decodeStaticQrDataUrl(String? dataUrl) {
  if (dataUrl == null || dataUrl.trim().isEmpty) return null;
  final trimmed = dataUrl.trim();
  final marker = 'base64,';
  final idx = trimmed.indexOf(marker);
  final raw = idx >= 0 ? trimmed.substring(idx + marker.length) : trimmed;
  try {
    return base64Decode(raw);
  } catch (_) {
    return null;
  }
}

/// Maps backend `errorCode` values for static counter QR redemption to clear UI messages.
String resolveStaticQrErrorMessage(
  ApiResponse<dynamic> response, {
  String fallback = 'Could not complete QR redemption. Please try again.',
}) {
  final body = response.data is Map ? response.data as Map : null;
  final code = (body?['errorCode'] ?? body?['code'])?.toString().trim();
  final serverMessage = response.message?.trim();

  switch (code) {
    case 'INVALID_QR':
      return 'Invalid, unrecognized, or tampered store QR code.';
    case 'STORE_QR_MISMATCH':
      return 'This QR code belongs to a different store than the selected offer or shop.';
    case 'INVALID_SALE_AMOUNT':
      return 'Please enter a valid bill amount (0 or greater).';
    case 'OFFER_NOT_FOUND':
      return 'This offer could not be found.';
    case 'OFFER_NOT_ACTIVE':
      return 'This offer is no longer active.';
    case 'OFFER_EXPIRED':
      return 'This offer has expired.';
    case 'OFFER_NOT_YET_VALID':
      return 'This offer is not active yet.';
    case 'REDEMPTION_LIMIT_REACHED':
      return 'This offer has reached its maximum number of redemptions.';
    case 'USER_REDEMPTION_LIMIT':
      return 'You have reached your redemption limit for this offer.';
    case 'TIER_REQUIRED':
      return (serverMessage != null && serverMessage.isNotEmpty)
          ? serverMessage
          : 'Your membership tier does not qualify for this offer.';
    case 'INVALID_VOUCHER':
      return (serverMessage != null && serverMessage.isNotEmpty)
          ? serverMessage
          : 'Promo or voucher code is invalid or not applicable.';
    default:
      if (serverMessage != null && serverMessage.isNotEmpty) {
        return serverMessage;
      }
      return fallback;
  }
}

class StaticQrOfferSummary {
  final String id;
  final String title;
  final String? description;
  final String? offerTypeCode;
  final String? discountType;
  final double? discountValue;
  final double? offerPrice;
  final double? originalPrice;
  final DateTime? validTo;

  const StaticQrOfferSummary({
    required this.id,
    required this.title,
    this.description,
    this.offerTypeCode,
    this.discountType,
    this.discountValue,
    this.offerPrice,
    this.originalPrice,
    this.validTo,
  });

  factory StaticQrOfferSummary.fromJson(Map<String, dynamic> json) {
    return StaticQrOfferSummary(
      id: (json['_id'] ?? json['id'] ?? '').toString(),
      title: (json['title'] ?? 'Special Offer').toString(),
      description: json['description']?.toString(),
      offerTypeCode: json['offerTypeCode']?.toString(),
      discountType: json['discountType']?.toString(),
      discountValue: (json['discountValue'] as num?)?.toDouble(),
      offerPrice: (json['offerPrice'] as num?)?.toDouble(),
      originalPrice: (json['originalPrice'] as num?)?.toDouble(),
      validTo: json['validTo'] != null
          ? DateTime.tryParse(json['validTo'].toString())
          : null,
    );
  }

  String? get badgeLabel {
    if (discountValue == null || discountValue! <= 0) return null;
    final valStr = discountValue == discountValue!.roundToDouble()
        ? discountValue!.round().toString()
        : discountValue!.toStringAsFixed(1);
    if (discountType == 'percentage') return '$valStr% OFF';
    if (discountType == 'fixed') return '₹$valStr OFF';
    return null;
  }
}

class StaticQrShopPreview {
  final String partnerId;
  final String shopName;
  final String? logo;
  final String? address;
  final List<StaticQrOfferSummary> offers;

  const StaticQrShopPreview({
    required this.partnerId,
    required this.shopName,
    this.logo,
    this.address,
    this.offers = const [],
  });

  factory StaticQrShopPreview.fromJson(Map<String, dynamic> json) {
    final rawOffers = json['offers'];
    final offers = <StaticQrOfferSummary>[];
    if (rawOffers is List) {
      for (final item in rawOffers) {
        if (item is Map<String, dynamic>) {
          offers.add(StaticQrOfferSummary.fromJson(item));
        } else if (item is Map) {
          offers.add(
            StaticQrOfferSummary.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    return StaticQrShopPreview(
      partnerId: (json['partnerId'] ?? json['shopId'] ?? '').toString(),
      shopName: (json['shopName'] ?? 'SetGo Partner').toString(),
      logo: json['logo']?.toString(),
      address: json['address']?.toString(),
      offers: offers,
    );
  }
}

class PartnerStaticQrData {
  final String partnerId;
  final String shopName;
  final String? logo;
  final String? address;
  final String qrPayload;
  final String qrCodeDataUrl;

  const PartnerStaticQrData({
    required this.partnerId,
    required this.shopName,
    this.logo,
    this.address,
    required this.qrPayload,
    required this.qrCodeDataUrl,
  });

  factory PartnerStaticQrData.fromJson(Map<String, dynamic> json) {
    return PartnerStaticQrData(
      partnerId: (json['partnerId'] ?? '').toString(),
      shopName: (json['shopName'] ?? 'SetGo Partner').toString(),
      logo: json['logo']?.toString(),
      address: json['address']?.toString(),
      qrPayload: (json['qrPayload'] ?? '').toString(),
      qrCodeDataUrl: (json['qrCodeDataUrl'] ?? '').toString(),
    );
  }

  Uint8List? get qrImageBytes => decodeStaticQrDataUrl(qrCodeDataUrl);
}
