import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../data/constants/color_constants.dart';
import '../../../data/constants/style_constants.dart';
import '../../../data/models/home_data_model.dart';
import '../../../data/models/static_qr_models.dart';
import '../../../data/providers/api_provider.dart';
import '../../../data/providers/home_provider.dart';
import '../../../data/providers/screen_size_provider.dart';
import '../../../data/providers/user_provider.dart';
import '../../../data/services/permission_manager_service.dart';
import '../../../data/services/shop_redemption_repository.dart';
import '../../../data/services/toast_service.dart';
import '../../components/advanced_network_image.dart';
import '../../components/confirmation_dialog.dart';
import '../../components/primary_button.dart';
import '../../components/primary_text_field.dart';

/// Customer scanner & checkout page for Merchant Static Counter QR redemption.
///
/// Supports all three flows in the Notion integration guide:
/// - **Flow A (Global Scan & Redeem):** no `offerId` / `shopId` -> scans QR, calls
///   `POST /shops/scan-static-qr/preview`, displays store + active offers, lets user
///   pick an offer or general shop purchase and pay via Offer or Shop endpoint.
/// - **Flow B (Specific Offer):** `offerId` provided -> scans store QR and calls
///   `POST /offers/:offerId/redeem-static-qr`.
/// - **Flow C (Specific Shop):** `shopId` provided -> scans store QR and calls
///   `POST /shops/:shopId/redeem-static-qr`.
class CustomerStaticQrScannerPage extends ConsumerStatefulWidget {
  final Map<String, dynamic> args;

  const CustomerStaticQrScannerPage({super.key, this.args = const {}});

  @override
  ConsumerState<CustomerStaticQrScannerPage> createState() =>
      _CustomerStaticQrScannerPageState();
}

class _CustomerStaticQrScannerPageState
    extends ConsumerState<CustomerStaticQrScannerPage>
    with WidgetsBindingObserver {
  static const int _coinsPerRupee = 10;

  MobileScannerController? _controller;
  final TextEditingController _saleAmountController = TextEditingController();
  final TextEditingController _pointsController = TextEditingController(text: '0');
  final TextEditingController _voucherController = TextEditingController();

  bool _starting = true;
  bool _permissionReady = false;
  bool _torchOn = false;
  bool _isPreviewLoading = false;
  bool _isSubmitting = false;
  bool _usePoints = false;
  bool _isCameraPermissionError = false;
  bool _openedAppSettings = false;
  String? _fatalError;
  String? _inlineError;

  String? _scannedQrData;
  StaticQrShopPreview? _preview;
  StaticQrOfferSummary? _selectedOffer;

  String? get _lockedOfferId {
    final id = widget.args['offerId'] ?? widget.args['id'] ?? widget.args['_id'];
    final s = id?.toString().trim();
    return (s == null || s.isEmpty) ? null : s;
  }

  String? get _lockedShopId {
    final id = widget.args['shopId'];
    final s = id?.toString().trim();
    return (s == null || s.isEmpty) ? null : s;
  }

  bool get _isGlobalFlow => _lockedOfferId == null && _lockedShopId == null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _saleAmountController.addListener(_onFormChanged);
    _pointsController.addListener(_onFormChanged);

    final prefillSale = widget.args['saleAmount'] ?? widget.args['offerPrice'];
    if (prefillSale is num && prefillSale > 0) {
      _saleAmountController.text = _formatNumber(prefillSale.toDouble());
    }
    final prefillVoucher = widget.args['voucherCode']?.toString().trim();
    if (prefillVoucher != null && prefillVoucher.isNotEmpty) {
      _voucherController.text = prefillVoucher;
    }
    final prefillPoints = (widget.args['pointsToUse'] as num?)?.toInt();
    if (prefillPoints != null && prefillPoints > 0) {
      _usePoints = true;
      _pointsController.text = prefillPoints.toString();
    }

    final testQr = widget.args['scannedQrData']?.toString();
    if (testQr != null && testQr.trim().isNotEmpty) {
      _starting = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) handleScannedQr(testQr);
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrapCamera());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saleAmountController.removeListener(_onFormChanged);
    _pointsController.removeListener(_onFormChanged);
    _saleAmountController.dispose();
    _pointsController.dispose();
    _voucherController.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _openedAppSettings) {
      _openedAppSettings = false;
      if (!mounted || _scannedQrData != null) return;
      _retryCameraBootstrap();
    }
  }

  void _onFormChanged() {
    if (mounted) setState(() {});
  }

  int _getUserPointsBalance() {
    int pts = (widget.args['userPointsBalance'] as num?)?.toInt() ?? 0;
    final userPts = ref.watch(userProvider)?.pointsBalance ?? 0;
    if (userPts > pts) pts = userPts;
    try {
      final homeDataState = ref.watch(homeDataProvider).value;
      if (homeDataState is CustomerHomeState) {
        final cardPts = homeDataState.data.loyaltyCard?.pointsBalance;
        if (cardPts != null && cardPts > pts) pts = cardPts;
      }
    } catch (_) {}
    return pts;
  }

  double get _enteredSaleAmount {
    return double.tryParse(_saleAmountController.text.trim()) ?? -1;
  }

  int _maxUsablePoints(int userBalance, double saleAmt) {
    if (userBalance <= 0) return 0;
    if (saleAmt > 0) {
      return math.min(userBalance, (saleAmt * _coinsPerRupee).ceil());
    }
    return userBalance;
  }

  int _effectivePointsToUse(int userBalance) {
    if (!_usePoints) return 0;
    final parsed = int.tryParse(_pointsController.text.trim()) ?? 0;
    final maxPts = _maxUsablePoints(userBalance, _enteredSaleAmount);
    return parsed.clamp(0, maxPts);
  }

  String _formatNumber(double val) {
    final rounded = (val * 100).roundToDouble() / 100;
    if ((rounded - rounded.roundToDouble()).abs() < 0.001) {
      return rounded.round().toString();
    }
    return rounded.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  Future<void> _showCameraPermissionDialog(
    PermissionManagerService permissionManager,
    bool isPermanentlyDenied,
  ) async {
    await showConfirmationDialog(
      context: context,
      title: 'Camera Permission Required',
      message: isPermanentlyDenied
          ? 'Camera access is disabled for Setgo. Please enable Camera permission in app settings to scan store QR codes.'
          : 'Camera permission is required to scan the store QR code. Open app settings to allow camera access.',
      confirmText: 'Open Settings',
      cancelText: 'Not Now',
      icon: Icons.videocam_off_rounded,
      confirmColor: kPrimaryColor,
      onConfirm: () async {
        _openedAppSettings = true;
        await permissionManager.openSettings();
      },
    );
  }

  void _retryCameraBootstrap() {
    _controller?.dispose();
    _controller = null;
    setState(() {
      _fatalError = null;
      _isCameraPermissionError = false;
      _permissionReady = false;
      _starting = true;
    });
    _bootstrapCamera();
  }

  Future<void> _bootstrapCamera() async {
    if (!mounted) return;

    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.windows)) {
      setState(() {
        _starting = false;
        _isCameraPermissionError = false;
        _fatalError =
            'QR scanning is only available on Android and iOS devices.';
      });
      return;
    }

    final permissionManager = ref.read(permissionManagerServiceProvider);
    final isGranted = await permissionManager.requestCameraPermission();
    if (!mounted) return;

    if (!isGranted) {
      final isPermanentlyDenied =
          await permissionManager.isCameraPermanentlyDenied();
      if (!mounted) return;
      setState(() {
        _starting = false;
        _isCameraPermissionError = true;
        _fatalError = isPermanentlyDenied
            ? 'Camera permission is blocked. Enable it in system settings.'
            : 'Camera permission is required to scan the store QR code.';
      });
      await _showCameraPermissionDialog(permissionManager, isPermanentlyDenied);
      return;
    }

    final controller = MobileScannerController(
      autoStart: false,
      detectionSpeed: DetectionSpeed.normal,
      formats: const [BarcodeFormat.qrCode],
    );

    setState(() {
      _controller = controller;
      _permissionReady = true;
      _starting = false;
    });

    try {
      await controller.start();
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        _fatalError =
            'QR scanner plugin is not linked. Stop the app and run a full rebuild.';
      });
    } on MobileScannerException catch (e) {
      if (!mounted) return;
      setState(() {
        _fatalError = e.errorDetails?.message ?? e.errorCode.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _fatalError = 'Unable to start camera. Please try again.';
      });
    }
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_isPreviewLoading || _isSubmitting || _scannedQrData != null) return;
    final raw = capture.barcodes
        .map((b) => b.rawValue)
        .firstWhere((v) => v != null && v.trim().isNotEmpty, orElse: () => null);
    if (raw == null) return;
    await handleScannedQr(raw);
  }

  @visibleForTesting
  Future<void> handleScannedQr(String rawQrData) async {
    final trimmed = rawQrData.trim();
    if (trimmed.isEmpty) return;

    try {
      await _controller?.stop();
    } catch (_) {}

    if (!mounted) return;

    if (!_isGlobalFlow) {
      // Flow B (locked offer) or Flow C (locked shop): open confirmation sheet
      setState(() {
        _scannedQrData = trimmed;
        _inlineError = null;
      });
      return;
    }

    // Flow A: Call /shops/scan-static-qr/preview with raw scanned qrData
    setState(() {
      _isPreviewLoading = true;
      _inlineError = null;
    });

    final response = await ref
        .read(shopRedemptionRepositoryProvider)
        .previewStaticQr(qrData: trimmed);

    if (!mounted) return;

    if (response.success && response.data != null) {
      final rawData = response.data!['data'];
      final map = rawData is Map<String, dynamic>
          ? rawData
          : (rawData is Map
              ? Map<String, dynamic>.from(rawData)
              : response.data!);
      setState(() {
        _isPreviewLoading = false;
        _scannedQrData = trimmed;
        _preview = StaticQrShopPreview.fromJson(map);
        _selectedOffer = null;
      });
    } else {
      final errMsg = resolveStaticQrErrorMessage(
        response,
        fallback: 'Invalid or unrecognized merchant QR code.',
      );
      setState(() {
        _isPreviewLoading = false;
        _inlineError = errMsg;
      });
      ToastService().showToast(context, errMsg, type: ToastType.error);
      await _resumeScanner();
    }
  }

  Future<void> _resumeScanner() async {
    setState(() {
      _scannedQrData = null;
      _preview = null;
      _selectedOffer = null;
    });
    if (_controller != null) {
      try {
        await _controller!.start();
      } catch (_) {}
    }
  }

  Future<void> _submitRedemption() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final qrData = _scannedQrData;
    if (qrData == null || qrData.isEmpty) return;

    final saleAmt = double.tryParse(_saleAmountController.text.trim());
    if (saleAmt == null || saleAmt < 0) {
      setState(() {
        _inlineError = 'Please enter a valid bill amount (0 or greater).';
      });
      ToastService().showToast(
        context,
        'Please enter a valid bill amount',
        type: ToastType.warning,
      );
      return;
    }

    final userBalance = _getUserPointsBalance();
    final ptsToUse = _effectivePointsToUse(userBalance);
    final voucher = _voucherController.text.trim();
    final repo = ref.read(shopRedemptionRepositoryProvider);

    setState(() {
      _isSubmitting = true;
      _inlineError = null;
    });

    final String? effectiveOfferId = _lockedOfferId ?? _selectedOffer?.id;
    final ApiResponse<Map<String, dynamic>> response;

    if (effectiveOfferId != null && effectiveOfferId.isNotEmpty) {
      response = await repo.redeemOfferByStaticQr(
        offerId: effectiveOfferId,
        qrData: qrData,
        saleAmount: saleAmt,
        pointsToUse: ptsToUse,
        voucherCode: voucher.isEmpty ? null : voucher,
      );
    } else {
      response = await repo.redeemShopByStaticQr(
        shopId: _lockedShopId ?? _preview?.partnerId,
        qrData: qrData,
        saleAmount: saleAmt,
        pointsToUse: ptsToUse,
        voucherCode: voucher.isEmpty ? null : voucher,
      );
    }

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (response.success) {
      final raw = response.data?['data'];
      final dataMap = raw is Map<String, dynamic>
          ? raw
          : (raw is Map
              ? Map<String, dynamic>.from(raw)
              : <String, dynamic>{});

      ref.read(userProvider.notifier).getProfile();
      ToastService().showToast(
        context,
        'Redemption completed successfully!',
        type: ToastType.success,
      );

      final shopName = _preview?.shopName ??
          widget.args['shopName']?.toString() ??
          'SetGo Store';
      final offerTitle = _selectedOffer?.title ??
          widget.args['offerTitle']?.toString() ??
          shopName;
      final savedRupees = ptsToUse / _coinsPerRupee;
      final fallbackCashDue = math.max(0.0, saleAmt - savedRupees);

      Navigator.of(context).pushReplacementNamed(
        'redemptionVerified',
        arguments: {
          'redemption': dataMap,
          'offer': {
            'title': offerTitle,
            'shopName': shopName,
          },
          'pointsUsed': dataMap['pointsUsed'] ?? ptsToUse,
          'cashDue': dataMap['cashAmount'] ?? fallbackCashDue,
          'paymentMode': dataMap['paymentMode'] ??
              (ptsToUse == 0
                  ? 'full_cash'
                  : (fallbackCashDue == 0 ? 'full_points' : 'partial')),
          'saleAmount': dataMap['saleAmount'] ?? saleAmt,
          'pointsEarned': dataMap['pointsEarned'],
          'pointConversionRate': dataMap['pointConversionRate'],
        },
      );
    } else {
      final errMsg = resolveStaticQrErrorMessage(response);
      setState(() => _inlineError = errMsg);
      ToastService().showToast(context, errMsg, type: ToastType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = ref.watch(screenSizeProvider);
    final showCheckout = _scannedQrData != null;

    return GestureDetector(
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      behavior: HitTestBehavior.opaque,
      child: Scaffold(
        backgroundColor: showCheckout ? const Color(0xFFF6F8FC) : Colors.black,
        appBar: AppBar(
          backgroundColor: showCheckout ? const Color(0xFFF6F8FC) : Colors.black,
          foregroundColor: showCheckout ? const Color(0xFF0F172A) : Colors.white,
          elevation: 0,
          scrolledUnderElevation: 0,
          titleSpacing: 0,
          centerTitle: false,
          leading: IconButton(
            icon: Icon(
              Icons.arrow_back_ios_new,
              size: 18,
              color: showCheckout ? const Color(0xFF0F172A) : Colors.white,
            ),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Text(
            showCheckout ? 'Complete Store Redemption' : 'Scan Store QR',
            style: kSubHeadingM.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: showCheckout ? const Color(0xFF0F172A) : Colors.white,
            ),
          ),
          actions: [
            if (!showCheckout && _permissionReady && _fatalError == null)
              IconButton(
                onPressed: () async {
                  try {
                    await _controller?.toggleTorch();
                    if (mounted) setState(() => _torchOn = !_torchOn);
                  } catch (_) {}
                },
                icon: Icon(
                  _torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                  color: _torchOn ? Colors.amber : Colors.white,
                ),
                tooltip: 'Toggle Flashlight',
              ),
          ],
        ),
        body: showCheckout
            ? _buildCheckoutBody(screenSize)
            : _buildScannerBody(screenSize),
      ),
    );
  }

  Widget _buildScannerBody(ScreenSizeData screenSize) {
    if (_starting) {
      return const Center(
        child: CircularProgressIndicator(color: kPrimaryColor),
      );
    }
    if (_fatalError != null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(screenSize.responsivePadding(24)),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.qr_code_scanner_rounded,
                  color: Colors.white70,
                  size: 52,
                ),
                const SizedBox(height: 14),
                Text(
                  _fatalError!,
                  style: kSmallTitleR.copyWith(color: Colors.white),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 18),
                if (_isCameraPermissionError) ...[
                  PrimaryButton(
                    text: 'Open Settings',
                    onPressed: () async {
                      _openedAppSettings = true;
                      await ref
                          .read(permissionManagerServiceProvider)
                          .openSettings();
                    },
                  ),
                  const SizedBox(height: 10),
                  PrimaryButton(
                    text: 'Retry',
                    backgroundColor: Colors.white24,
                    onPressed: _retryCameraBootstrap,
                  ),
                  const SizedBox(height: 10),
                ],
                PrimaryButton(
                  text: 'Go Back',
                  backgroundColor:
                      _isCameraPermissionError ? Colors.white12 : kPrimaryColor,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Stack(
      children: [
        if (_controller != null)
          MobileScanner(
            controller: _controller!,
            onDetect: _onDetect,
          ),
        // Darkened viewfinder border
        IgnorePointer(
          child: Center(
            child: Container(
              width: screenSize.responsivePadding(240),
              height: screenSize.responsivePadding(240),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: kPrimaryColor,
                  width: 3,
                ),
              ),
            ),
          ),
        ),
        // Instruction pill at bottom
        Positioned(
          left: 20,
          right: 20,
          bottom: 36,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.78),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white24),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_isPreviewLoading)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: LinearProgressIndicator(color: kPrimaryColor),
                  ),
                Text(
                  _lockedOfferId != null
                      ? 'Point at the store counter QR to redeem "${widget.args['offerTitle'] ?? 'Offer'}"'
                      : (_lockedShopId != null
                          ? 'Point at ${widget.args['shopName'] ?? 'this store'}\'s counter QR'
                          : 'Point your camera at the SetGo QR at the store billing counter'),
                  style: const TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: Colors.white,
                  ),
                  textAlign: TextAlign.center,
                ),
                if (_inlineError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _inlineError!,
                    style: const TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFFCA5A5),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCheckoutBody(ScreenSizeData screenSize) {
    final userBalance = _getUserPointsBalance();
    final saleAmt = _enteredSaleAmount;
    final maxUsable = _maxUsablePoints(userBalance, saleAmt);
    final ptsToUse = _effectivePointsToUse(userBalance);
    final savedRupees = ptsToUse / _coinsPerRupee;
    final cashDue = saleAmt >= 0 ? math.max(0.0, saleAmt - savedRupees) : 0.0;

    final shopName = _preview?.shopName ??
        widget.args['shopName']?.toString() ??
        'SetGo Partner Store';
    final shopAddress = _preview?.address;
    final shopLogo = _preview?.logo;
    final offers = _preview?.offers ?? const <StaticQrOfferSummary>[];

    return SingleChildScrollView(
      padding: EdgeInsets.all(screenSize.responsivePadding(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Store Header Card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFE8EEF5)),
            ),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: (shopLogo != null && shopLogo.isNotEmpty)
                      ? AdvancedNetworkImage(
                          imageUrl: shopLogo,
                          fit: BoxFit.cover,
                        )
                      : const Icon(
                          Icons.storefront_rounded,
                          color: kPrimaryColor,
                          size: 26,
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'QR VERIFIED',
                          style: TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF15803D),
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        shopName,
                        style: const TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      if (shopAddress != null && shopAddress.trim().isNotEmpty)
                        Text(
                          shopAddress,
                          style: const TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                    ],
                  ),
                ),
                if (widget.args['scannedQrData'] == null)
                  TextButton(
                    onPressed: _isSubmitting ? null : _resumeScanner,
                    child: const Text('Rescan'),
                  ),
              ],
            ),
          ),

          // Locked Offer Banner (Flow B)
          if (_lockedOfferId != null) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFEEF2FF),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: kPrimaryColor.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.local_offer_rounded,
                    color: kPrimaryColor,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Redeeming Offer: ${widget.args['offerTitle'] ?? 'Selected Offer'}',
                      style: const TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF312E81),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Flow A: Choose General Shop Purchase or an Active Store Offer
          if (_isGlobalFlow) ...[
            const SizedBox(height: 16),
            const Text(
              'Choose Redemption Type',
              style: TextStyle(
                fontFamily: 'Poppins',
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 10),
            _OfferChoiceTile(
              title: 'General Shop Purchase',
              subtitle: 'Pay your bill & earn loyalty coins without a specific offer',
              isSelected: _selectedOffer == null,
              onTap: () => setState(() => _selectedOffer = null),
            ),
            for (final offer in offers) ...[
              const SizedBox(height: 8),
              _OfferChoiceTile(
                title: offer.title,
                subtitle: offer.description ??
                    (offer.offerPrice != null
                        ? 'Offer price: ₹${_formatNumber(offer.offerPrice!)}'
                        : 'Store special offer'),
                badge: offer.badgeLabel,
                isSelected: _selectedOffer?.id == offer.id,
                onTap: () {
                  setState(() {
                    _selectedOffer = offer;
                    if (offer.offerPrice != null &&
                        offer.offerPrice! > 0 &&
                        _saleAmountController.text.trim().isEmpty) {
                      _saleAmountController.text =
                          _formatNumber(offer.offerPrice!);
                    }
                  });
                },
              ),
            ],
          ],

          const SizedBox(height: 16),

          // Bill Amount + Points + Voucher Card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFE8EEF5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PrimaryTextField(
                  controller: _saleAmountController,
                  label: 'Bill / Sale Amount (Required)',
                  hint: 'Enter total bill amount (₹)',
                  type: TextFieldType.number,
                  prefixIcon: const Icon(
                    Icons.currency_rupee_rounded,
                    color: kPrimaryColor,
                    size: 20,
                  ),
                ),
                if (userBalance > 0) ...[
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Use SetGo Points',
                              style: TextStyle(
                                fontFamily: 'Poppins',
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            Text(
                              'Available: $userBalance pts (10 pts = ₹1)',
                              style: const TextStyle(
                                fontFamily: 'Poppins',
                                fontSize: 11,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: _usePoints,
                        activeThumbColor: kPrimaryColor,
                        onChanged: (val) {
                          setState(() {
                            _usePoints = val;
                            if (!val) {
                              _pointsController.text = '0';
                            } else {
                              final current =
                                  int.tryParse(_pointsController.text.trim()) ??
                                      0;
                              if (current <= 0) {
                                final half = maxUsable > 0
                                    ? (maxUsable ~/ 2).clamp(1, maxUsable)
                                    : 0;
                                _pointsController.text = half.toString();
                              }
                            }
                          });
                        },
                      ),
                    ],
                  ),
                  if (_usePoints) ...[
                    const SizedBox(height: 8),
                    PrimaryTextField(
                      controller: _pointsController,
                      label: 'Points to Redeem (Max: $maxUsable pts)',
                      hint: 'Enter points',
                      type: TextFieldType.number,
                      prefixIcon: const Icon(
                        Icons.stars_rounded,
                        color: kPrimaryColor,
                        size: 20,
                      ),
                    ),
                    if (saleAmt >= 0) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF4F7FF),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFDBEAFE)),
                        ),
                        child: Text(
                          'Using $ptsToUse pts (₹${_formatNumber(savedRupees)} saved) · ₹${_formatNumber(cashDue)} cash due at counter',
                          style: const TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1E3A8A),
                          ),
                        ),
                      ),
                    ],
                  ],
                ],
                const SizedBox(height: 12),
                PrimaryTextField(
                  controller: _voucherController,
                  label: 'Voucher / Promo Code (Optional)',
                  hint: 'Enter voucher code',
                ),
              ],
            ),
          ),

          if (_inlineError != null) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Text(
                _inlineError!,
                style: const TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFB91C1C),
                ),
              ),
            ),
          ],

          const SizedBox(height: 20),

          PrimaryButton(
            text: _selectedOffer != null || _lockedOfferId != null
                ? 'Redeem Offer & Earn Points'
                : 'Complete Store Redemption',
            isLoading: _isSubmitting,
            onPressed: _submitRedemption,
          ),

          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _OfferChoiceTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final String? badge;
  final bool isSelected;
  final VoidCallback onTap;

  const _OfferChoiceTile({
    required this.title,
    required this.subtitle,
    this.badge,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFF5F3FF) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? kPrimaryColor : const Color(0xFFE2E8F0),
            width: isSelected ? 1.6 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              isSelected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: isSelected ? kPrimaryColor : const Color(0xFF94A3B8),
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDCFCE7),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            badge!,
                            style: const TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF15803D),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 11,
                      color: Color(0xFF64748B),
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
