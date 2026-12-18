import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pin_code_fields/pin_code_fields.dart';
import '../../../data/constants/color_constants.dart';
import '../../../data/constants/style_constants.dart';
import '../../../data/providers/screen_size_provider.dart';
import '../../../data/providers/user_provider.dart';
import '../../components/primary_button.dart';
import '../../components/primary_text_field.dart';
import '../../../data/providers/offers_provider.dart';
import '../../../data/providers/home_provider.dart';
import '../../../data/models/home_data_model.dart';
import '../../../data/services/shop_redemption_repository.dart';
import '../../../data/services/toast_service.dart';

enum _RedemptionView { instructions, otp, qr, bill }

class RedemptionInstructionsPage extends ConsumerStatefulWidget {
  final Map<String, dynamic>? args;
  const RedemptionInstructionsPage({super.key, this.args});

  @override
  ConsumerState<RedemptionInstructionsPage> createState() =>
      _RedemptionInstructionsPageState();
}

class _RedemptionInstructionsPageState
    extends ConsumerState<RedemptionInstructionsPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final PinInputController _otpController = PinInputController();
  final TextEditingController _saleAmountController = TextEditingController();
  final TextEditingController _pointsInputController = TextEditingController();
  final TextEditingController _voucherController = TextEditingController();

  String _otp = '';
  String? _redemptionId;
  String? _returnedOtp;
  int? _pointsUsed;
  double? _cashDue;
  String? _paymentMode;
  int? _overridePointsToUse;
  String? _overridePaymentMode;
  bool _userEditedPoints = false;
  String? _billImagePath;

  int _getUserPointsBalance({bool watch = true}) {
    int pts = (widget.args?['userPointsBalance'] ?? widget.args?['pointsBalance']) as int? ?? 0;
    final userPts = (watch ? ref.watch(userProvider) : ref.read(userProvider))
            ?.pointsBalance ??
        0;
    if (userPts > pts) pts = userPts;
    try {
      final homeDataState =
          (watch ? ref.watch(homeDataProvider) : ref.read(homeDataProvider))
              .value;
      if (homeDataState is CustomerHomeState) {
        final loyaltyCard = homeDataState.data.loyaltyCard;
        if (loyaltyCard?.pointsBalance != null) {
          final cardPts = loyaltyCard!.pointsBalance!;
          if (cardPts > pts) pts = cardPts;
        }
      }
    } catch (_) {}
    return pts;
  }

  bool _isInitiatingOtp = false;
  bool _isGeneratingQr = false;
  bool _isVerifying = false;
  bool _isSubmittingBill = false;

  _RedemptionView _view = _RedemptionView.instructions;
  Uint8List? _qrImageBytes;
  Timer? _qrTicker;
  Duration _qrRemaining = Duration.zero;

  DateTime? _otpExpiresAt;
  Timer? _otpTicker;
  Duration _otpRemaining = Duration.zero;

  @override
  void initState() {
    super.initState();
    _saleAmountController.addListener(_onSaleAmountChanged);
    final initialPts = (widget.args?['pointsToUse'] as num?)?.toInt();
    if (initialPts != null && initialPts > 0) {
      _pointsInputController.text = initialPts.toString();
      _overridePointsToUse = initialPts;
      _userEditedPoints = true;
    } else {
      final balance = _getUserPointsBalance(watch: false);
      final defaultMode = _resolvePaymentModeForBalance(balance);
      final defaultPts = _defaultPointsFor(balance, defaultMode);
      _pointsInputController.text = defaultPts.toString();
    }
  }

  void _onSaleAmountChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _qrTicker?.cancel();
    _otpTicker?.cancel();
    _otpController.dispose();
    _saleAmountController.removeListener(_onSaleAmountChanged);
    _saleAmountController.dispose();
    _pointsInputController.dispose();
    _voucherController.dispose();
    super.dispose();
  }

  bool get _isShopRedemption =>
      widget.args?['isShopRedemption'] == true ||
      (widget.args?['shopId'] != null &&
          widget.args!['shopId'].toString().trim().isNotEmpty);

  String? get _shopId {
    final id = widget.args?['shopId'] ?? widget.args?['id'] ?? widget.args?['_id'];
    return id?.toString().trim();
  }

  String? get _offerId {
    final id = widget.args?['id'] ?? widget.args?['_id'];
    return id?.toString();
  }

  String? get _optionalVoucherCode {
    final v = _voucherController.text.trim();
    return v.isEmpty ? null : v;
  }

  double? get _optionalEnteredSaleAmount {
    final parsed = double.tryParse(_saleAmountController.text.trim());
    if (parsed != null && parsed > 0) return parsed;
    return _effectiveBillAmount > 0 ? _effectiveBillAmount : null;
  }

  static const int _coinsPerRupee = 10;

  int get _computedPointsCost {
    return (widget.args?['pointsCost'] as num?)?.toInt() ?? 0;
  }

  double get _effectiveBillAmount {
    final entered = double.tryParse(_saleAmountController.text.trim());
    if (entered != null && entered > 0) return entered;
    final saleArg = widget.args?['saleAmount'];
    if (saleArg is num && saleArg > 0) return saleArg.toDouble();
    final offerPrice = widget.args?['offerPrice'];
    if (offerPrice is num && offerPrice > 0) return offerPrice.toDouble();
    final originalPrice = widget.args?['originalPrice'];
    if (originalPrice is num && originalPrice > 0) {
      return originalPrice.toDouble();
    }
    return _pointsToRupees(_computedPointsCost);
  }

  double _pointsToRupees(int points) => points / _coinsPerRupee;

  int _maxPointsForBill(double billAmt) {
    if (billAmt > 0) return (billAmt * _coinsPerRupee).ceil();
    return _computedPointsCost;
  }

  int get _maxPointsUsable {
    final userBalance = _getUserPointsBalance();
    final maxTarget = _maxPointsForBill(_effectiveBillAmount);
    return maxTarget > 0 ? math.min(userBalance, maxTarget) : userBalance;
  }

  String _formatRupees(double amount) {
    final rounded = (amount * 100).roundToDouble() / 100;
    if ((rounded - rounded.roundToDouble()).abs() < 0.001) {
      return rounded.round().toString();
    }
    return rounded.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  String _resolvePaymentModeForBalance(int userBalance) {
    if (_overridePaymentMode != null) return _overridePaymentMode!;
    if (_paymentMode != null) return _paymentMode!;
    if (widget.args?['paymentMode'] != null) {
      return widget.args!['paymentMode'].toString();
    }
    if (userBalance > 0) {
      final requiredFullPts = _maxPointsForBill(_effectiveBillAmount);
      if (requiredFullPts > 0 && userBalance >= requiredFullPts) {
        return 'full_points';
      }
      return 'partial';
    }
    return 'full_cash';
  }

  int _defaultPointsFor(int userBalance, String mode) {
    if (mode == 'full_cash') return 0;
    final maxTarget = _maxPointsForBill(_effectiveBillAmount);
    final maxUsable =
        maxTarget > 0 ? math.min(userBalance, maxTarget) : userBalance;
    if (mode == 'full_points') return maxUsable;
    return maxUsable > 0 ? (maxUsable ~/ 2).clamp(1, maxUsable) : 0;
  }

  String get _effectivePaymentMode =>
      _resolvePaymentModeForBalance(_getUserPointsBalance());

  int get _effectivePointsToUse {
    final mode = _effectivePaymentMode;
    if (mode == 'full_cash') return 0;
    final maxUsable = _maxPointsUsable;
    if (_overridePointsToUse != null) {
      return maxUsable > 0
          ? _overridePointsToUse!.clamp(0, maxUsable)
          : _overridePointsToUse!;
    }
    if (_pointsUsed != null) return _pointsUsed!;
    if (widget.args?['pointsToUse'] != null) {
      final initial = (widget.args!['pointsToUse'] as num).toInt();
      return maxUsable > 0 ? initial.clamp(0, maxUsable) : initial;
    }
    if (mode == 'full_points') {
      return maxUsable;
    }
    return maxUsable > 0 ? (maxUsable ~/ 2).clamp(1, maxUsable) : 0;
  }

  double get _effectiveCashDue {
    if (_cashDue != null) return _cashDue!;
    final total = _effectiveBillAmount;
    final pts = _effectivePointsToUse;
    return math.max(0.0, total - _pointsToRupees(pts));
  }

  void _resetToInstructions() {
    _qrTicker?.cancel();
    _otpTicker?.cancel();
    setState(() {
      _view = _RedemptionView.instructions;
      _redemptionId = null;
      _returnedOtp = null;
      _qrImageBytes = null;
      _qrRemaining = Duration.zero;
      _otpExpiresAt = null;
      _otpRemaining = Duration.zero;
      _otp = '';
      _otpController.clear();
    });
  }

  void _startQrCountdown(DateTime expiresAt) {
    _qrTicker?.cancel();
    void tick() {
      final left = expiresAt.difference(DateTime.now());
      if (!mounted) return;
      setState(() {
        _qrRemaining = left.isNegative ? Duration.zero : left;
      });
      if (left.isNegative || left == Duration.zero) {
        _qrTicker?.cancel();
      }
    }

    tick();
    _qrTicker = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  void _startOtpCountdown(DateTime expiresAt) {
    _otpTicker?.cancel();
    void tick() {
      final left = expiresAt.difference(DateTime.now());
      if (!mounted) return;
      setState(() {
        _otpRemaining = left.isNegative ? Duration.zero : left;
      });
      if (left.isNegative || left == Duration.zero) {
        _otpTicker?.cancel();
      }
    }

    tick();
    _otpTicker = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  Uint8List? _decodeQrDataUrl(String? dataUrl) {
    if (dataUrl == null || dataUrl.isEmpty) return null;
    final marker = 'base64,';
    final idx = dataUrl.indexOf(marker);
    final raw = idx >= 0 ? dataUrl.substring(idx + marker.length) : dataUrl;
    try {
      return base64Decode(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> _initiateRedemption() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final isShop = _isShopRedemption;
    final targetId = isShop ? _shopId : _offerId;
    if (targetId == null || targetId.isEmpty) {
      ToastService().showToast(
        context,
        isShop ? 'Invalid shop details' : 'Invalid offer details',
        type: ToastType.error,
      );
      return;
    }

    setState(() => _isInitiatingOtp = true);

    final response = isShop
        ? await ref
            .read(shopRedemptionRepositoryProvider)
            .initiateOtp(
              shopId: targetId,
              voucherCode: _optionalVoucherCode,
              saleAmount: _optionalEnteredSaleAmount,
            )
        : await ref
            .read(offersProvider.notifier)
            .customerInitiateRedemption(
              targetId,
              pointsToUse: _effectivePointsToUse,
            );

    setState(() => _isInitiatingOtp = false);

    if (response.success && mounted) {
      final dataMap = response.data?['data'] is Map
          ? Map<String, dynamic>.from(response.data!['data'] as Map)
          : (response.data is Map
              ? Map<String, dynamic>.from(response.data as Map)
              : <String, dynamic>{});

      final redId = dataMap['redemptionId'] ?? dataMap['id'];
      final otpVal = dataMap['otp']?.toString();
      if (otpVal != null && otpVal.isNotEmpty) {
        _returnedOtp = otpVal;
        _otp = otpVal;
        _otpController.text = otpVal;
      }
      if (dataMap['pointsUsed'] != null) {
        _pointsUsed = (dataMap['pointsUsed'] as num).toInt();
      }
      if (dataMap['cashDue'] != null) {
        _cashDue = (dataMap['cashDue'] as num).toDouble();
      }
      if (dataMap['paymentMode'] != null) {
        _paymentMode = dataMap['paymentMode'].toString();
      }

      final rawExpiry = dataMap['otpExpiresAt'] ?? dataMap['expiresAt'];
      if (rawExpiry != null) {
        _otpExpiresAt = DateTime.tryParse(rawExpiry.toString())?.toLocal();
      }
      _otpExpiresAt ??= DateTime.now().add(const Duration(minutes: 5));
      _startOtpCountdown(_otpExpiresAt!);

      if (redId != null) {
        setState(() {
          _redemptionId = redId.toString();
          _view = _RedemptionView.otp;
        });
        ToastService().showToast(
          context,
          dataMap['message'] ??
              (_returnedOtp != null
                  ? 'Redemption initiated! Share OTP with merchant.'
                  : 'OTP sent to merchant!'),
          type: ToastType.success,
        );
      } else {
        ToastService().showToast(
          context,
          dataMap['message'] ?? 'Redemption initiated successfully',
          type: ToastType.success,
        );
      }
    } else if (mounted) {
      ToastService().showToast(
        context,
        response.message ?? 'Failed to initiate redemption',
        type: ToastType.error,
      );
    }
  }

  Future<void> _generateQr() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final isShop = _isShopRedemption;
    final targetId = isShop ? _shopId : _offerId;
    if (targetId == null || targetId.isEmpty) {
      ToastService().showToast(
        context,
        isShop ? 'Invalid shop details' : 'Invalid offer details',
        type: ToastType.error,
      );
      return;
    }

    setState(() => _isGeneratingQr = true);

    final response = isShop
        ? await ref
            .read(shopRedemptionRepositoryProvider)
            .initiateQr(
              shopId: targetId,
              voucherCode: _optionalVoucherCode,
              saleAmount: _optionalEnteredSaleAmount,
            )
        : await ref
            .read(offersProvider.notifier)
            .customerInitiateQrRedemption(targetId);

    setState(() => _isGeneratingQr = false);

    if (!mounted) return;

    if (response.success) {
      final dataMap = response.data?['data'] is Map
          ? Map<String, dynamic>.from(response.data!['data'] as Map)
          : (response.data is Map
              ? Map<String, dynamic>.from(response.data as Map)
              : <String, dynamic>{});

      final qrBytes = _decodeQrDataUrl(dataMap['qrCode']?.toString());
      if (qrBytes == null) {
        ToastService().showToast(
          context,
          'QR code could not be generated. Please try again.',
          type: ToastType.error,
        );
        return;
      }

      DateTime? expiresAt;
      final rawExpiry = dataMap['expiresAt'];
      if (rawExpiry != null) {
        expiresAt = DateTime.tryParse(rawExpiry.toString())?.toLocal();
      }
      expiresAt ??= DateTime.now().add(const Duration(minutes: 5));

      setState(() {
        _redemptionId = (dataMap['redemptionId'] ?? dataMap['id'])?.toString();
        _qrImageBytes = qrBytes;
        _view = _RedemptionView.qr;
      });
      _startQrCountdown(expiresAt);

      ToastService().showToast(
        context,
        dataMap['message']?.toString() ??
            'Show this QR code to the cashier to scan',
        type: ToastType.success,
      );
    } else {
      ToastService().showToast(
        context,
        response.message ?? 'Failed to generate QR code',
        type: ToastType.error,
      );
    }
  }

  void _navigateToVerified(
    Map<String, dynamic> dataMap,
    double? saleAmt,
    int ptsToUse,
  ) {
    ref.read(userProvider.notifier).getProfile();

    ToastService().showToast(
      context,
      'Redemption completed successfully!',
      type: ToastType.success,
    );
    Navigator.of(context).pushReplacementNamed(
      'redemptionVerified',
      arguments: {
        'redemption': dataMap,
        'offer': widget.args,
        'pointsUsed': dataMap['pointsUsed'] ?? ptsToUse,
        'cashDue': dataMap['cashAmount'] ?? _effectiveCashDue,
        'paymentMode': dataMap['paymentMode'] ?? _effectivePaymentMode,
        'saleAmount': dataMap['saleAmount'] ?? saleAmt,
        'pointsEarned': dataMap['pointsEarned'],
        'pointConversionRate': dataMap['pointConversionRate'],
      },
    );
  }

  Future<void> _verifyOtp() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_redemptionId == null) return;
    if (_otp.length < 6) {
      ToastService().showToast(
        context,
        'Please enter the 6-digit OTP',
        type: ToastType.warning,
      );
      return;
    }

    if (_formKey.currentState?.validate() == false) return;

    setState(() => _isVerifying = true);

    final saleAmt = double.tryParse(_saleAmountController.text.trim()) ??
        (_effectiveBillAmount > 0 ? _effectiveBillAmount : null);
    final ptsToUse = _effectivePointsToUse;

    final response = _isShopRedemption
        ? await ref
            .read(shopRedemptionRepositoryProvider)
            .verifyOtp(
              redemptionId: _redemptionId!,
              otp: _otp,
              saleAmount: saleAmt,
              pointsToUse: ptsToUse,
              voucherCode: _optionalVoucherCode,
            )
        : await ref
            .read(offersProvider.notifier)
            .customerVerifyRedemptionOtp(
              redemptionId: _redemptionId!,
              otp: _otp,
              saleAmount: saleAmt,
              pointsToUse: ptsToUse,
            );

    setState(() => _isVerifying = false);

    if (response.success && mounted) {
      final dataMap = response.data?['data'] is Map
          ? Map<String, dynamic>.from(response.data!['data'] as Map)
          : (response.data is Map
              ? Map<String, dynamic>.from(response.data as Map)
              : <String, dynamic>{});
      _navigateToVerified(dataMap, saleAmt, ptsToUse);
    } else if (mounted) {
      ToastService().showToast(
        context,
        response.message ?? 'Verification failed',
        type: ToastType.error,
      );
    }
  }

  Future<void> _pickBillImage() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (file == null || !mounted) return;
    final bytes = await File(file.path).length();
    if (!mounted) return;
    if (bytes > 10 * 1024 * 1024) {
      ToastService().showToast(
        context,
        'Bill image must be 10 MB or smaller.',
        type: ToastType.warning,
      );
      return;
    }
    setState(() => _billImagePath = file.path);
  }

  Future<void> _submitBillRedemption() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final shopId = _shopId;
    if (shopId == null || shopId.isEmpty) {
      ToastService().showToast(
        context,
        'Invalid shop details',
        type: ToastType.error,
      );
      return;
    }

    final enteredSale = double.tryParse(_saleAmountController.text.trim());
    final saleAmt = enteredSale ?? (_effectiveBillAmount > 0 ? _effectiveBillAmount : null);
    if (saleAmt == null || saleAmt < 0) {
      ToastService().showToast(
        context,
        'Please enter a valid bill amount',
        type: ToastType.warning,
      );
      return;
    }

    setState(() => _isSubmittingBill = true);

    final ptsToUse = _effectivePointsToUse;
    final response = await ref
        .read(shopRedemptionRepositoryProvider)
        .redeemWithBill(
          shopId: shopId,
          saleAmount: saleAmt,
          pointsToUse: ptsToUse,
          voucherCode: _optionalVoucherCode,
          billFilePath: _billImagePath,
        );

    if (!mounted) return;
    setState(() => _isSubmittingBill = false);

    if (response.success) {
      final dataMap = response.data?['data'] is Map
          ? Map<String, dynamic>.from(response.data!['data'] as Map)
          : (response.data is Map
              ? Map<String, dynamic>.from(response.data as Map)
              : <String, dynamic>{});
      _navigateToVerified(dataMap, saleAmt, ptsToUse);
    } else {
      ToastService().showToast(
        context,
        response.message ?? 'Bill redemption failed',
        type: ToastType.error,
      );
    }
  }

  String _formatRemaining(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = ref.watch(screenSizeProvider);
    final title = switch (_view) {
      _RedemptionView.instructions => 'Redemption Steps',
      _RedemptionView.otp => _returnedOtp != null ? 'Share OTP with Cashier' : 'Enter Merchant OTP',
      _RedemptionView.qr => 'Show QR to Merchant',
      _RedemptionView.bill => 'Redeem with Bill',
    };

    final pointsCost = _computedPointsCost;
    final pointsToUse = _effectivePointsToUse;
    final cashDue = _effectiveCashDue;
    final mode = _effectivePaymentMode;

    return GestureDetector(
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      behavior: HitTestBehavior.opaque,
      child: Scaffold(
        backgroundColor: const Color(0xFFF6F8FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF6F8FC),
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        centerTitle: false,
        title: Text(
          'Redeem Points',
          style: kSubHeadingM.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF0F172A),
          ),
        ),
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            size: 18,
            color: Color(0xFF0F172A),
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(screenSize.responsivePadding(20)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Points + Cash Breakdown & Payment Mode Selector (Always shown on Redeem Page)
              _buildPointsBreakdownBanner(
                pointsCost: pointsCost,
                pointsToUse: pointsToUse,
                cashDue: cashDue,
                mode: mode,
              ),
              const SizedBox(height: 16),

              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFE8EEF5)),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.03),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_view == _RedemptionView.instructions) ...[
                      Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: const Color(0xFF5046E5),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.storefront_rounded,
                              size: 22,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            'Redemption Steps',
                            style: kSubHeadingM.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      _buildInstructionStep(
                        'STEP 1',
                        _isShopRedemption
                            ? 'Visit the store and confirm your bill at the billing counter.'
                            : 'Visit the store that is providing this offer.',
                        Icons.location_on_outlined,
                        showConnector: true,
                      ),
                      _buildInstructionStep(
                        'STEP 2',
                        _isShopRedemption
                            ? 'Send an OTP to the partner, show a QR code, or upload your bill at the counter.'
                            : 'Send an OTP to the partner or have the cashier scan your QR code at the billing counter.',
                        Icons.sms_outlined,
                        showConnector: false,
                      ),
                    ] else ...[
                      Center(
                        child: Column(
                          children: [
                            Icon(
                              switch (_view) {
                                _RedemptionView.qr => Icons.qr_code_2_rounded,
                                _RedemptionView.bill => Icons.receipt_long_rounded,
                                _RedemptionView.otp => _returnedOtp != null
                                    ? Icons.pin_rounded
                                    : Icons.storefront_rounded,
                                _RedemptionView.instructions =>
                                  Icons.storefront_rounded,
                              },
                              size: 58,
                              color: kPrimaryColor,
                            ),
                            const SizedBox(height: 18),
                            Text(
                              title,
                              style: kSubHeadingM.copyWith(fontSize: 22),
                            ),
                            const SizedBox(height: 24),
                          ],
                        ),
                      ),
                      if (_view == _RedemptionView.otp) ...[
                      if (_returnedOtp != null) ...[
                        // Prominent OTP Display for Customer to Share
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 18,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEEF2FF),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: const Color(0xFF6155F5).withValues(alpha: 0.3),
                              width: 1.5,
                            ),
                          ),
                          child: Column(
                            children: [
                              const Text(
                                'Share this OTP with the cashier:',
                                style: TextStyle(
                                  fontFamily: 'Poppins',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF4338CA),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _returnedOtp!.split('').join('  '),
                                style: const TextStyle(
                                  fontFamily: 'Poppins',
                                  fontSize: 32,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 4,
                                  color: Color(0xFF312E81),
                                ),
                              ),
                              if (_otpRemaining.inSeconds > 0) ...[
                                const SizedBox(height: 10),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(
                                      Icons.timer_outlined,
                                      size: 16,
                                      color: Color(0xFF6155F5),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Expires in ${_formatRemaining(_otpRemaining)}',
                                      style: const TextStyle(
                                        fontFamily: 'Poppins',
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF6155F5),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        const Text(
                          'The cashier will verify this code in their terminal to apply your points and discounts.',
                          style: TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 13,
                            color: Color(0xFF64748B),
                            height: 1.45,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                      ] else ...[
                        Text(
                          'We sent a 6-digit code to the merchant\'s phone. Ask the merchant for the code and enter it below to complete redemption.',
                          style: kSmallerTitleM.copyWith(
                            color: kSecondaryTextColor,
                            height: 1.5,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 24),
                      ],

                      Form(
                        key: _formKey,
                        child: Column(
                          children: [
                            PrimaryTextField(
                              controller: _saleAmountController,
                              label: 'Bill / Sale Amount (Optional)',
                              hint: 'Enter amount (₹)',
                              type: TextFieldType.number,
                              prefixIcon: const Icon(
                                Icons.currency_rupee_rounded,
                                color: kPrimaryColor,
                                size: 20,
                              ),
                            ),
                            const SizedBox(height: 20),
                            if (_returnedOtp == null) ...[
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: MaterialPinField(
                                  length: 6,
                                  pinController: _otpController,
                                  keyboardType: TextInputType.number,
                                  theme: MaterialPinTheme(
                                    shape: MaterialPinShape.outlined,
                                    borderRadius: BorderRadius.circular(12),
                                    cellSize: const Size(42, 50),
                                    focusedBorderColor: kPrimaryColor,
                                    disabledBorderColor:
                                        const Color(0xFFE2E8F0),
                                    borderColor: const Color(0xFFE2E8F0),
                                    fillColor: kWhite,
                                    filledFillColor: const Color(0xFFF8FAFC),
                                    focusedFillColor: kWhite,
                                    cursorColor: kPrimaryColor,
                                  ),
                                  onChanged: (value) {
                                    _otp = value;
                                    if (value.length == 6) {
                                      FocusManager.instance.primaryFocus?.unfocus();
                                    }
                                  },
                                  onCompleted: (value) {
                                    _otp = value;
                                    FocusManager.instance.primaryFocus?.unfocus();
                                  },
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ] else if (_view == _RedemptionView.bill) ...[
                      Text(
                        'Enter the bill amount and optionally upload a photo of your receipt (JPEG, PNG, or WebP, max 10 MB).',
                        style: kSmallerTitleM.copyWith(
                          color: kSecondaryTextColor,
                          height: 1.5,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 20),
                      PrimaryTextField(
                        controller: _saleAmountController,
                        label: 'Bill / Sale Amount (Required)',
                        hint: 'Enter amount (₹)',
                        type: TextFieldType.number,
                        prefixIcon: const Icon(
                          Icons.currency_rupee_rounded,
                          color: kPrimaryColor,
                          size: 20,
                        ),
                      ),
                      const SizedBox(height: 12),
                      PrimaryTextField(
                        controller: _voucherController,
                        label: 'Voucher / Promo Code (Optional)',
                        hint: 'Enter voucher code',
                      ),
                      const SizedBox(height: 16),
                      if (_billImagePath != null) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.file(
                            File(_billImagePath!),
                            height: 140,
                            width: double.infinity,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton.icon(
                          onPressed: _isSubmittingBill ? null : _pickBillImage,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: kPrimaryColor,
                            side: const BorderSide(
                              color: kPrimaryColor,
                              width: 1.2,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.upload_file_rounded, size: 20),
                          label: Text(
                            _billImagePath == null
                                ? 'Attach Bill Photo (Optional)'
                                : 'Change Bill Photo',
                            style: kSmallerTitleSB.copyWith(color: kPrimaryColor),
                          ),
                        ),
                      ),
                    ] else ...[
                      Text(
                        'Show this QR code to the cashier. They will scan it in the partner app to complete your redemption.',
                        style: kSmallerTitleM.copyWith(
                          color: kSecondaryTextColor,
                          height: 1.5,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      if (_qrImageBytes != null)
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: kWhite,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFE5E7EB)),
                          ),
                          child: Image.memory(
                            _qrImageBytes!,
                            width: screenSize.responsivePadding(220),
                            height: screenSize.responsivePadding(220),
                            fit: BoxFit.contain,
                            gaplessPlayback: true,
                          ),
                        ),
                      const SizedBox(height: 20),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: (_qrRemaining.inSeconds <= 60
                                  ? Colors.orange
                                  : kPrimaryColor)
                              .withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.timer_outlined,
                              size: 18,
                              color: _qrRemaining.inSeconds <= 60
                                  ? Colors.orange.shade800
                                  : kPrimaryColor,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _qrRemaining.inSeconds > 0
                                  ? 'Expires in ${_formatRemaining(_qrRemaining)}'
                                  : 'QR expired — generate a new one',
                              style: kSmallerTitleB.copyWith(
                                color: _qrRemaining.inSeconds <= 60
                                    ? Colors.orange.shade800
                                    : kPrimaryColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      ],
                    ],
                  ],
                ),
              ),

              if (_view == _RedemptionView.instructions && _isShopRedemption) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFFE8EEF5)),
                  ),
                  child: Column(
                    children: [
                      PrimaryTextField(
                        controller: _saleAmountController,
                        label: 'Bill / Sale Amount (Optional for OTP / QR)',
                        hint: 'Enter amount (₹)',
                        type: TextFieldType.number,
                        prefixIcon: const Icon(
                          Icons.currency_rupee_rounded,
                          color: kPrimaryColor,
                          size: 20,
                        ),
                      ),
                      const SizedBox(height: 12),
                      PrimaryTextField(
                        controller: _voucherController,
                        label: 'Voucher / Promo Code (Optional)',
                        hint: 'Enter voucher code',
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 20),

              if (_view == _RedemptionView.instructions) ...[
                PrimaryButton(
                  text: 'Send OTP to Partner',
                  isLoading: _isInitiatingOtp,
                  isEnabled: !(_isInitiatingOtp || _isGeneratingQr || _isSubmittingBill),
                  onPressed: () => _initiateRedemption(),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: OutlinedButton.icon(
                    onPressed: (_isGeneratingQr || _isInitiatingOtp || _isSubmittingBill)
                        ? null
                        : _generateQr,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kPrimaryColor,
                      side: const BorderSide(color: kPrimaryColor, width: 1.5),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: _isGeneratingQr
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: kPrimaryColor,
                            ),
                          )
                        : const Icon(Icons.qr_code_2_rounded, size: 20),
                    label: Text(
                      'Show QR Code',
                      style: kSmallTitleR.copyWith(
                        color: kPrimaryColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: OutlinedButton.icon(
                    onPressed: (_isGeneratingQr || _isInitiatingOtp || _isSubmittingBill)
                        ? null
                        : () {
                            Navigator.of(context).pushNamed(
                              'customerStaticQrScanner',
                              arguments: {
                                if (_isShopRedemption && _shopId != null)
                                  'shopId': _shopId
                                else if (_offerId != null)
                                  'offerId': _offerId,
                                'shopName': widget.args?['shopName'] ??
                                    widget.args?['title'],
                                'offerTitle': widget.args?['title'],
                                if (_optionalEnteredSaleAmount != null)
                                  'saleAmount': _optionalEnteredSaleAmount,
                                'pointsToUse': _effectivePointsToUse,
                                if (_optionalVoucherCode != null)
                                  'voucherCode': _optionalVoucherCode,
                                'userPointsBalance': _getUserPointsBalance(),
                              },
                            );
                          },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kPrimaryColor,
                      side: const BorderSide(color: kPrimaryColor, width: 1.5),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
                    label: Text(
                      'Scan Store QR',
                      style: kSmallTitleR.copyWith(
                        color: kPrimaryColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (_isShopRedemption) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: OutlinedButton.icon(
                      onPressed: (_isGeneratingQr || _isInitiatingOtp || _isSubmittingBill)
                          ? null
                          : () {
                              setState(() {
                                _view = _RedemptionView.bill;
                              });
                            },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kPrimaryColor,
                        side: const BorderSide(color: kPrimaryColor, width: 1.5),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.receipt_long_rounded, size: 20),
                      label: Text(
                        'Redeem with Bill',
                        style: kSmallTitleR.copyWith(
                          color: kPrimaryColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    'Close',
                    style: kSmallerTitleM.copyWith(color: kSecondaryTextColor),
                  ),
                ),
              ] else if (_view == _RedemptionView.otp) ...[
                PrimaryButton(
                  text: 'Verify & Complete Redemption',
                  isLoading: _isVerifying,
                  onPressed: () => _verifyOtp(),
                ),
                const SizedBox(height: 16),
                TextButton(
                  onPressed: _resetToInstructions,
                  child: Text(
                    'Cancel / Go Back',
                    style: kSmallerTitleM.copyWith(color: kSecondaryTextColor),
                  ),
                ),
              ] else if (_view == _RedemptionView.bill) ...[
                PrimaryButton(
                  text: 'Submit & Complete Redemption',
                  isLoading: _isSubmittingBill,
                  onPressed: _submitBillRedemption,
                ),
                const SizedBox(height: 16),
                TextButton(
                  onPressed: _resetToInstructions,
                  child: Text(
                    'Cancel / Go Back',
                    style: kSmallerTitleM.copyWith(color: kSecondaryTextColor),
                  ),
                ),
              ] else ...[
                if (_qrRemaining.inSeconds <= 0)
                  PrimaryButton(
                    text: 'Generate New QR',
                    isLoading: _isGeneratingQr,
                    icon: const Icon(
                      Icons.refresh_rounded,
                      color: kWhite,
                      size: 20,
                    ),
                    onPressed: () => _generateQr(),
                  )
                else
                  PrimaryButton(
                    text: 'Done',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                const SizedBox(height: 16),
                TextButton(
                  onPressed: _resetToInstructions,
                  child: Text(
                    'Back to options',
                    style: kSmallerTitleM.copyWith(color: kSecondaryTextColor),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildPointsBreakdownBanner({
    required int pointsCost,
    required int pointsToUse,
    required double cashDue,
    required String mode,
  }) {
    final userBalance = _getUserPointsBalance();
    final billAmt = _effectiveBillAmount;
    final requiredFullPts = _maxPointsForBill(billAmt);
    final maxPointsUsable = _maxPointsUsable;
    final userBalanceRupees = _pointsToRupees(userBalance);
    final savedRupees = _pointsToRupees(pointsToUse);
    final remainingAfterMax = math.max(0.0, billAmt - userBalanceRupees);
    final hasKnownBill = billAmt > 0 || _cashDue != null;

    if (!_userEditedPoints &&
        _pointsInputController.text != pointsToUse.toString()) {
      final target = pointsToUse.toString();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _userEditedPoints) return;
        if (_pointsInputController.text != target) {
          _pointsInputController.value = TextEditingValue(
            text: target,
            selection: TextSelection.collapsed(offset: target.length),
          );
        }
      });
    }

    const primaryIndigo = Color(0xFF5046E5);

    Color badgeBg;
    Color badgeColor;
    String badgeText;
    switch (mode) {
      case 'full_points':
        badgeText = 'Full Points';
        badgeBg = const Color(0xFFDCFCE7);
        badgeColor = const Color(0xFF15803D);
        break;
      case 'partial':
        badgeText = 'Split';
        badgeBg = const Color(0xFFDBEAFE);
        badgeColor = const Color(0xFF2563EB);
        break;
      default:
        badgeText = 'Full Cash';
        badgeBg = const Color(0xFFFEF3C7);
        badgeColor = const Color(0xFF92400E);
    }

    final inputBorderColor = switch (mode) {
      'full_points' => const Color(0xFF10B981),
      'partial' => primaryIndigo,
      _ => const Color(0xFFE2E8F0),
    };
    final inputBorderWidth = mode == 'full_cash' ? 1.2 : 1.5;
    final inputStarColor = switch (mode) {
      'full_points' => const Color(0xFF10B981),
      'partial' => primaryIndigo,
      _ => const Color(0xFF94A3B8),
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE8EEF5)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.03),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row: Icon + Title & Available Balance
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF2FF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.stars_rounded,
                  color: primaryIndigo,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Redemption Payment',
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 1),
                    RichText(
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      text: TextSpan(
                        style: const TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF64748B),
                        ),
                        children: [
                          const TextSpan(text: 'Available: '),
                          TextSpan(
                            text: '$userBalance pts',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: primaryIndigo,
                            ),
                          ),
                          const TextSpan(text: ' · 10 pts = ₹1'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // PAYMENT MODE Row + Active Badge Pill
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'PAYMENT MODE',
                style: TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                  color: Color(0xFF64748B),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: badgeColor,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // 3-way Mode Selection Segmented Control
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _buildSelectorTab(
                    label: 'Full Cash',
                    icon: Icons.payments_outlined,
                    isSelected: mode == 'full_cash',
                    onTap: () {
                      setState(() {
                        _userEditedPoints = true;
                        _overridePaymentMode = 'full_cash';
                        _overridePointsToUse = 0;
                        _pointsInputController.text = '0';
                      });
                    },
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: _buildSelectorTab(
                    label: 'Split',
                    icon: Icons.tune_rounded,
                    isSelected: mode == 'partial',
                    isEnabled: userBalance > 0,
                    onTap: () {
                      if (userBalance == 0) {
                        ToastService().showToast(
                          context,
                          'You have 0 points. Earn points to use Split mode!',
                          type: ToastType.warning,
                        );
                        return;
                      }
                      setState(() {
                        _userEditedPoints = true;
                        _overridePaymentMode = 'partial';
                        if (_overridePointsToUse == null ||
                            _overridePointsToUse == 0 ||
                            (maxPointsUsable > 1 &&
                                _overridePointsToUse! >= maxPointsUsable)) {
                          _overridePointsToUse = maxPointsUsable > 0
                              ? (maxPointsUsable ~/ 2).clamp(1, maxPointsUsable)
                              : 1;
                        }
                        _pointsInputController.text = _overridePointsToUse.toString();
                      });
                    },
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: _buildSelectorTab(
                    label: 'Full Points',
                    icon: Icons.star_outline_rounded,
                    isSelected: mode == 'full_points',
                    isEnabled: userBalance > 0,
                    onTap: () {
                      if (userBalance == 0) {
                        ToastService().showToast(
                          context,
                          'You have 0 points. Earn points to redeem with points!',
                          type: ToastType.warning,
                        );
                        return;
                      }
                      final fullPts = maxPointsUsable > 0 ? maxPointsUsable : userBalance;
                      setState(() {
                        _userEditedPoints = true;
                        _overridePaymentMode = 'full_points';
                        _overridePointsToUse = fullPts;
                        _pointsInputController.text = fullPts.toString();
                      });
                    },
                  ),
                ),
              ],
            ),
          ),

          // Mention Full Points Requirement Note when Full Points is selected
          if (mode == 'full_points') ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFDBEAFE)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.info_outline_rounded,
                      color: Color(0xFF1E40AF),
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Full Points Requirement',
                          style: TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1E3A8A),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          billAmt > 0 && userBalance < requiredFullPts
                              ? 'To pay 100% with points for a ₹${_formatRupees(billAmt)} bill, you need $requiredFullPts pts (10 pts = ₹1). Since you have $userBalance pts, $userBalance pts will be used (saves ₹${_formatRupees(userBalanceRupees)}) and the remaining ₹${_formatRupees(remainingAfterMax)} is due in cash.'
                              : (requiredFullPts > 0
                                  ? 'You need $requiredFullPts pts (10 pts = ₹1) to cover 100% of your total bill amount in Full Points mode. Once applied, cash due at counter will be ₹0.'
                                  : 'You need loyalty points equal to 100% of your total bill amount (10 pts = ₹1) to use Full Points mode. Once applied, cash due at counter will be ₹0.'),
                          style: const TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF334155),
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Points to Redeem Label + Max Hint
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: RichText(
                  overflow: TextOverflow.ellipsis,
                  text: TextSpan(
                    style: const TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                    ),
                    children: [
                      const TextSpan(text: 'Points to redeem'),
                      if (mode == 'full_points')
                        const TextSpan(
                          text: ' (Full Points)',
                          style: TextStyle(
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF64748B),
                          ),
                        )
                      else if (mode == 'full_cash')
                        const TextSpan(
                          text: ' (Full Cash)',
                          style: TextStyle(
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF64748B),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Max: $maxPointsUsable pts',
                style: const TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF64748B),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Points Input Box
          Container(
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: inputBorderColor,
                width: inputBorderWidth,
              ),
            ),
            padding: const EdgeInsets.only(left: 14, right: 8),
            child: Row(
              children: [
                Icon(
                  Icons.stars_rounded,
                  color: inputStarColor,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _pointsInputController,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                    decoration: const InputDecoration(
                      hintText: 'Type points to use (e.g. 50)',
                      hintStyle: TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 14,
                        color: Color(0xFF94A3B8),
                      ),
                      border: InputBorder.none,
                      isDense: true,
                    ),
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: mode == 'full_points'
                          ? const Color(0xFF065F46)
                          : const Color(0xFF0F172A),
                    ),
                    onChanged: (val) {
                      final parsed = int.tryParse(val) ?? 0;
                      final clamped = maxPointsUsable > 0
                          ? parsed.clamp(0, maxPointsUsable)
                          : parsed;
                      setState(() {
                        _userEditedPoints = true;
                        _overridePointsToUse = clamped;
                        if (clamped == 0) {
                          _overridePaymentMode = 'full_cash';
                        } else if (requiredFullPts > 0 &&
                            clamped >= requiredFullPts &&
                            userBalance >= requiredFullPts) {
                          _overridePaymentMode = 'full_points';
                        } else {
                          _overridePaymentMode = 'partial';
                        }
                      });
                    },
                  ),
                ),
                if (mode == 'partial')
                  const Padding(
                    padding: EdgeInsets.only(right: 6),
                    child: Text(
                      'pts',
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  )
                else if (maxPointsUsable > 0)
                  GestureDetector(
                    onTap: () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      setState(() {
                        _userEditedPoints = true;
                        final maxPts = maxPointsUsable;
                        _overridePointsToUse = maxPts;
                        _pointsInputController.text = maxPts.toString();
                        if (requiredFullPts > 0 &&
                            maxPts >= requiredFullPts &&
                            userBalance >= requiredFullPts) {
                          _overridePaymentMode = 'full_points';
                        } else {
                          _overridePaymentMode = 'partial';
                        }
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        'Max',
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: primaryIndigo,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Live Summary Card
          if (mode == 'full_cash')
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF9E7),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFDE68A).withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.payments_outlined,
                      size: 16,
                      color: Color(0xFF92400E),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Full Cash Payment',
                          style: TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF78350F),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            _buildSummaryChip('0 points used'),
                            _buildSummaryChip(
                              cashDue > 0
                                  ? 'Pay ₹${_formatRupees(cashDue)} at counter'
                                  : 'Pay bill at counter',
                            ),
                            _buildSummaryChip('Earn loyalty coins!'),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )
          else if (mode == 'full_points')
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFA7F3D0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Use $pointsToUse pts',
                        style: const TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF064E3B),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          '100% Points',
                          style: TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF059669),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: cashDue == 0
                          ? 1.0
                          : (billAmt > 0 ? (savedRupees / billAmt).clamp(0.0, 1.0) : 1.0),
                      minHeight: 5,
                      backgroundColor: const Color(0xFFD1FAE5),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFF10B981),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          hasKnownBill
                              ? '₹${_formatRupees(cashDue)} cash due at counter'
                              : 'Covers up to ₹${_formatRupees(savedRupees)}',
                          style: const TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF065F46),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          hasKnownBill
                              ? (cashDue == 0
                                  ? '100% covered with points'
                                  : 'Covers ₹${_formatRupees(savedRupees)}')
                              : 'Enter bill amount',
                          style: const TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF047857),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            )
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF4F7FF),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFDBEAFE)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Use $pointsToUse pts',
                        style: const TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '₹${_formatRupees(savedRupees)} saved',
                          style: const TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF15803D),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Divider(
                    height: 1,
                    thickness: 1,
                    color: Color(0xFFE2E8F0),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          hasKnownBill
                              ? (cashDue > 0 ? 'Pay at counter' : 'Covered with points')
                              : 'Cash due at counter',
                          style: const TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF475569),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          hasKnownBill
                              ? '₹${_formatRupees(cashDue)} cash due'
                              : 'Enter bill amount',
                          textAlign: TextAlign.end,
                          style: const TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1E3A8A),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSummaryChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontFamily: 'Poppins',
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: Color(0xFF92400E),
        ),
      ),
    );
  }

  Widget _buildSelectorTab({
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
    bool isEnabled = true,
  }) {
    const primaryIndigo = Color(0xFF5046E5);
    return GestureDetector(
      onTap: () {
        FocusManager.instance.primaryFocus?.unfocus();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 14,
              color: isSelected
                  ? primaryIndigo
                  : (isEnabled ? const Color(0xFF64748B) : const Color(0xFFCBD5E1)),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected
                      ? primaryIndigo
                      : (isEnabled ? const Color(0xFF475569) : const Color(0xFF94A3B8)),
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInstructionStep(
    String step,
    String instruction,
    IconData icon, {
    bool showConnector = false,
  }) {
    const primaryIndigo = Color(0xFF5046E5);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(
                  color: Color(0xFFEEF2FF),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 17, color: primaryIndigo),
              ),
              if (showConnector)
                Expanded(
                  child: Center(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: const Color(0xFFE2E8F0),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: showConnector ? 18 : 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    step,
                    style: const TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: primaryIndigo,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    instruction,
                    style: const TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: Color(0xFF334155),
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
