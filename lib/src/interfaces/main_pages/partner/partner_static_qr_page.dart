import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../data/constants/color_constants.dart';
import '../../../data/constants/style_constants.dart';
import '../../../data/models/static_qr_models.dart';
import '../../../data/providers/screen_size_provider.dart';
import '../../../data/services/partner_static_qr_repository.dart';
import '../../../data/services/toast_service.dart';
import '../../components/advanced_network_image.dart';
import '../../components/primary_button.dart';

/// Displays the logged-in partner's permanent Static Counter QR standee
/// (`GET /api/loyalty/mobile/partner/profile/static-qr`) with Download & Share actions.
class PartnerStaticQrPage extends ConsumerStatefulWidget {
  const PartnerStaticQrPage({super.key});

  @override
  ConsumerState<PartnerStaticQrPage> createState() =>
      _PartnerStaticQrPageState();
}

class _PartnerStaticQrPageState extends ConsumerState<PartnerStaticQrPage> {
  final GlobalKey _standeeBoundaryKey = GlobalKey();
  bool _isSaving = false;
  bool _isSharing = false;

  String _safeFileName(String shopName) {
    final cleaned = shopName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return '${cleaned.isEmpty ? 'setgo-store' : cleaned}-counter-qr';
  }

  Future<Uint8List?> _captureStandeeOrQrBytes(PartnerStaticQrData data) async {
    try {
      final boundary = _standeeBoundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary != null && !boundary.debugNeedsPaint) {
        final image = await boundary.toImage(pixelRatio: 3.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        if (byteData != null) {
          return byteData.buffer.asUint8List();
        }
      }
    } catch (_) {}
    return data.qrImageBytes;
  }

  Future<void> _downloadPng(PartnerStaticQrData data) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      final bytes = await _captureStandeeOrQrBytes(data);
      if (bytes == null) {
        throw Exception('QR image data unavailable');
      }
      final fileName = _safeFileName(data.shopName);
      if (kIsWeb) {
        await FileSaver.instance.saveFile(
          name: fileName,
          bytes: bytes,
          fileExtension: 'png',
          mimeType: MimeType.png,
        );
      } else {
        await Gal.putImageBytes(bytes, name: fileName);
      }
      if (!mounted) return;
      ToastService().showToast(
        context,
        'Store QR saved to Gallery',
        type: ToastType.success,
      );
    } on GalException catch (e) {
      if (!mounted) return;
      final msg = e.type == GalExceptionType.permissionDenied
          ? 'Gallery permission denied. Allow photo access in settings to save.'
          : 'Could not save QR image to Gallery. Please try again.';
      ToastService().showToast(context, msg, type: ToastType.error);
    } catch (_) {
      if (!mounted) return;
      ToastService().showToast(
        context,
        'Could not save QR image. Please try again.',
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _shareQr(PartnerStaticQrData data) async {
    if (_isSharing) return;
    setState(() => _isSharing = true);
    try {
      final bytes = await _captureStandeeOrQrBytes(data);
      if (bytes == null) {
        throw Exception('QR image data unavailable');
      }
      final tempDir = await getTemporaryDirectory();
      final file = File(
        '${tempDir.path}/${_safeFileName(data.shopName)}.png',
      );
      await file.writeAsBytes(bytes);

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text:
              'Scan this QR at ${data.shopName} with the SetGo App to redeem offers & earn loyalty points!',
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ToastService().showToast(
        context,
        'Could not share store QR. Please try again.',
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = ref.watch(screenSizeProvider);
    final qrAsync = ref.watch(partnerStaticQrProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF6F8FC),
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        centerTitle: false,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            size: 18,
            color: Color(0xFF0F172A),
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Store Counter QR',
          style: kSubHeadingM.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF0F172A),
          ),
        ),
        actions: [
          IconButton(
            onPressed: () => ref.invalidate(partnerStaticQrProvider),
            icon: const Icon(Icons.refresh_rounded, color: Color(0xFF0F172A)),
            tooltip: 'Refresh QR',
          ),
        ],
      ),
      body: qrAsync.when(
        loading: () => const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: kPrimaryColor),
              SizedBox(height: 12),
              Text(
                'Loading store counter QR...',
                style: TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 13,
                  color: Color(0xFF64748B),
                ),
              ),
            ],
          ),
        ),
        error: (err, _) => Center(
          child: Padding(
            padding: EdgeInsets.all(screenSize.responsivePadding(24)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.qr_code_2_rounded,
                  size: 56,
                  color: Color(0xFF94A3B8),
                ),
                const SizedBox(height: 12),
                Text(
                  err.toString().replaceFirst('Exception: ', ''),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 14,
                    color: Color(0xFF475569),
                  ),
                ),
                const SizedBox(height: 16),
                PrimaryButton(
                  text: 'Retry',
                  onPressed: () => ref.invalidate(partnerStaticQrProvider),
                ),
              ],
            ),
          ),
        ),
        data: (data) {
          final qrBytes = data.qrImageBytes;
          return SingleChildScrollView(
            padding: EdgeInsets.all(screenSize.responsivePadding(20)),
            child: Column(
              children: [
                RepaintBoundary(
                  key: _standeeBoundaryKey,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: const Color(0xFFE2E8F0),
                        width: 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF0F172A).withValues(alpha: 0.05),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFECFDF5),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.verified_rounded,
                                size: 14,
                                color: Color(0xFF059669),
                              ),
                              SizedBox(width: 6),
                              Text(
                                'SETGO VERIFIED COUNTER QR',
                                style: TextStyle(
                                  fontFamily: 'Poppins',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF047857),
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (data.logo != null && data.logo!.trim().isNotEmpty) ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: AdvancedNetworkImage(
                              imageUrl: data.logo!,
                              width: 56,
                              height: 56,
                              fit: BoxFit.cover,
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        Text(
                          data.shopName,
                          style: const TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                          textAlign: TextAlign.center,
                        ),
                        if (data.address != null &&
                            data.address!.trim().isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            data.address!,
                            style: const TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                        const SizedBox(height: 20),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: const Color(0xFFE2E8F0),
                              width: 1.5,
                            ),
                          ),
                          child: qrBytes != null
                              ? Image.memory(
                                  qrBytes,
                                  width: screenSize.responsivePadding(220),
                                  height: screenSize.responsivePadding(220),
                                  fit: BoxFit.contain,
                                )
                              : const SizedBox(
                                  width: 220,
                                  height: 220,
                                  child: Center(
                                    child: Text('QR image unavailable'),
                                  ),
                                ),
                        ),
                        const SizedBox(height: 18),
                        const Text(
                          'Scan to Redeem Offers & Earn Points',
                          style: TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Display this permanent standee QR at your billing counter for instant customer checkout.',
                          style: TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 12,
                            color: Color(0xFF64748B),
                            height: 1.4,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 50,
                        child: OutlinedButton.icon(
                          onPressed:
                              _isSaving ? null : () => _downloadPng(data),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: kPrimaryColor,
                            side: const BorderSide(
                              color: kPrimaryColor,
                              width: 1.4,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: _isSaving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: kPrimaryColor,
                                  ),
                                )
                              : const Icon(Icons.download_rounded, size: 20),
                          label: const Text(
                            'Download PNG',
                            style: TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: PrimaryButton(
                        text: 'Share / Print',
                        isLoading: _isSharing,
                        icon: const Icon(
                          Icons.share_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                        onPressed: () => _shareQr(data),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
