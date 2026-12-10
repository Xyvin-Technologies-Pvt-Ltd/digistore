import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pin_code_fields/pin_code_fields.dart';

import '../../../data/constants/color_constants.dart';
import '../../../data/providers/api_provider.dart';
import '../../../data/providers/screen_size_provider.dart';
import '../../../data/providers/services_provider.dart';
import '../../../data/providers/user_provider.dart';
import '../../../data/services/toast_service.dart';
import '../../components/loading_indicator.dart';

class BookingRedeemPage extends ConsumerStatefulWidget {
  final String bookingId;
  final String? bookingNumber;
  final String? shopName;
  final double? fallbackAmount;

  const BookingRedeemPage({
    super.key,
    required this.bookingId,
    this.bookingNumber,
    this.shopName,
    this.fallbackAmount,
  });

  @override
  ConsumerState<BookingRedeemPage> createState() => _BookingRedeemPageState();
}

class _BookingRedeemPageState extends ConsumerState<BookingRedeemPage> {
  final PinInputController _otpController = PinInputController();
  final TextEditingController _pointsController = TextEditingController();
  final TextEditingController _voucherController = TextEditingController();

  bool _isLoadingPreview = true;
  String? _loadError;
  BookingRedeemPreview? _preview;

  bool _isSendingOtp = false;
  bool _isVerifyingOtp = false;

  BookingRedeemInitiateResult? _initiated;
  String _otp = '';
  Timer? _otpTicker;
  Duration _otpRemaining = Duration.zero;

  int _pointsToUse = 0;

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  @override
  void dispose() {
    _otpTicker?.cancel();
    _otpController.dispose();
    _pointsController.dispose();
    _voucherController.dispose();
    super.dispose();
  }

  String _money(double value) {
    return value.truncateToDouble() == value
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(2);
  }

  int get _maxUsablePoints {
    final preview = _preview;
    if (preview == null) return 0;
    final rate = preview.pointsToRupeeRate > 0 ? preview.pointsToRupeeRate : 0.1;
    final maxForAmount = (preview.serviceAmount / rate).floor();
    final cap = preview.maxPointsUsable > 0
        ? preview.maxPointsUsable
        : preview.userPointsBalance;
    return cap.clamp(0, maxForAmount > 0 ? maxForAmount : cap);
  }

  double get _pointsDiscountRupees {
    final rate = _preview?.pointsToRupeeRate ?? 0.1;
    return _pointsToUse * rate;
  }

  double get _cashPayable {
    final total = _preview?.serviceAmount ?? widget.fallbackAmount ?? 0;
    final rem = total - _pointsDiscountRupees;
    return rem < 0 ? 0 : rem;
  }

  Future<void> _loadPreview() async {
    setState(() {
      _isLoadingPreview = true;
      _loadError = null;
    });

    final res = await BookingService.getRedeemPreview(
      api: ref.read(publicApiProvider),
      bookingId: widget.bookingId,
    );

    if (!mounted) return;
    if (res.success && res.data != null) {
      setState(() {
        _preview = res.data;
        _isLoadingPreview = false;
      });
    } else {
      setState(() {
        _isLoadingPreview = false;
        _loadError = res.message ?? 'Unable to load booking redemption details';
      });
    }
  }

  void _setPoints(int pts) {
    final clamped = pts.clamp(0, _maxUsablePoints);
    setState(() {
      _pointsToUse = clamped;
      _pointsController.text = clamped > 0 ? clamped.toString() : '';
    });
  }

  void _startOtpTimer(DateTime? expiresAt) {
    _otpTicker?.cancel();
    if (expiresAt == null) return;
    void update() {
      final diff = expiresAt.difference(DateTime.now());
      if (!mounted) return;
      setState(() {
        _otpRemaining = diff.isNegative ? Duration.zero : diff;
      });
      if (diff.isNegative) {
        _otpTicker?.cancel();
      }
    }

    update();
    _otpTicker = Timer.periodic(const Duration(seconds: 1), (_) => update());
  }

  Future<void> _handleSendOtp() async {
    if (_isSendingOtp) return;
    FocusManager.instance.primaryFocus?.unfocus();

    setState(() => _isSendingOtp = true);
    final voucher = _voucherController.text.trim();

    final res = await BookingService.initiateBookingRedeem(
      api: ref.read(publicApiProvider),
      bookingId: widget.bookingId,
      pointsToUse: _pointsToUse,
      voucherCode: voucher.isEmpty ? null : voucher,
    );

    if (!mounted) return;
    setState(() => _isSendingOtp = false);

    if (res.success && res.data != null) {
      setState(() {
        _initiated = res.data;
        _otp = '';
        _otpController.clear();
      });
      _startOtpTimer(res.data!.expiresAt);
      ToastService().showToast(
        context,
        res.data!.message ??
            'OTP sent to partner. Ask them for the OTP to complete redemption.',
        type: ToastType.success,
      );
    } else {
      ToastService().showToast(
        context,
        res.message ?? 'Failed to send OTP to merchant',
        type: ToastType.error,
      );
    }
  }

  Future<void> _handleVerifyOtp() async {
    if (_isVerifyingOtp) return;
    FocusManager.instance.primaryFocus?.unfocus();

    if (_otp.trim().length < 6) {
      ToastService().showToast(
        context,
        'Please enter the 6-digit OTP from the merchant',
        type: ToastType.warning,
      );
      return;
    }

    setState(() => _isVerifyingOtp = true);
    final voucher = _voucherController.text.trim();

    final res = await BookingService.verifyBookingRedeem(
      api: ref.read(publicApiProvider),
      bookingId: widget.bookingId,
      otp: _otp.trim(),
      redemptionId: _initiated?.redemptionId,
      pointsToUse: _pointsToUse,
      voucherCode: voucher.isEmpty ? null : voucher,
    );

    if (!mounted) return;
    setState(() => _isVerifyingOtp = false);

    if (res.success && res.data != null) {
      final dataMap = res.data!;
      ref.invalidate(allCustomerBookingsProvider);
      ref.read(userProvider.notifier).getProfile();

      ToastService().showToast(
        context,
        'Booking redeemed and reward points credited!',
        type: ToastType.success,
      );

      final shopName =
          _preview?.shopName ?? widget.shopName ?? 'Partner Store';
      final bookingNum =
          _preview?.bookingNumber ?? widget.bookingNumber ?? '';

      Navigator.of(context).pushReplacementNamed(
        'redemptionVerified',
        arguments: {
          'redemption': dataMap,
          'offer': {
            'title': bookingNum.isNotEmpty
                ? 'Booking #$bookingNum'
                : 'Service Booking',
            'shopName': shopName,
          },
          'pointsUsed': dataMap['pointsUsed'] ?? _pointsToUse,
          'cashDue': dataMap['cashAmount'] ?? _cashPayable,
          'paymentMode': dataMap['paymentMode'],
          'saleAmount': dataMap['saleAmount'] ?? _preview?.serviceAmount,
          'pointsEarned': dataMap['pointsEarned'],
          'pointConversionRate': dataMap['pointConversionRate'],
        },
      );
    } else {
      ToastService().showToast(
        context,
        res.message ?? 'Invalid OTP or verification failed',
        type: ToastType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = ref.watch(screenSizeProvider);
    final isOtpStep = _initiated != null;

    return GestureDetector(
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F5F4),
        appBar: AppBar(
          backgroundColor: const Color(0xFFF3F5F4),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: IconButton(
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              color: Color(0xFF111827),
              size: 20,
            ),
            onPressed: () {
              if (isOtpStep) {
                setState(() => _initiated = null);
              } else {
                Navigator.pop(context);
              }
            },
          ),
          title: Text(
            isOtpStep ? 'Enter Merchant OTP' : 'Redeem Booking',
            style: const TextStyle(
              fontFamily: 'Poppins',
              color: Color(0xFF373737),
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          centerTitle: false,
          titleSpacing: 0,
        ),
        body: _isLoadingPreview
            ? const Center(child: LoadingAnimation(size: 36))
            : _loadError != null
            ? _buildErrorState()
            : isOtpStep
            ? _buildOtpStep(screenSize)
            : _buildPreviewStep(screenSize),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 48,
              color: Color(0xFFEF4444),
            ),
            const SizedBox(height: 12),
            Text(
              _loadError!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Poppins',
                fontSize: 14,
                color: Color(0xFF374151),
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _loadPreview,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF6155F5),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text(
                'Retry',
                style: TextStyle(fontFamily: 'Poppins'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewStep(ScreenSizeData screenSize) {
    final preview = _preview!;
    final canRedeem = preview.canRedeem;

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(screenSize.responsivePadding(16)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Booking Summary Card
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              preview.shopName,
                              style: const TextStyle(
                                fontFamily: 'Poppins',
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF111827),
                              ),
                            ),
                          ),
                          if (preview.bookingNumber.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF6155F5)
                                    .withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                preview.bookingNumber,
                                style: const TextStyle(
                                  fontFamily: 'Poppins',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF6155F5),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Divider(height: 1, color: Color(0xFFF3F4F6)),
                      const SizedBox(height: 12),
                      ...preview.services.map(
                        (s) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  s.quantity > 1
                                      ? '${s.name} ×${s.quantity}'
                                      : s.name,
                                  style: const TextStyle(
                                    fontFamily: 'Poppins',
                                    fontSize: 13.5,
                                    color: Color(0xFF374151),
                                  ),
                                ),
                              ),
                              Text(
                                '₹${_money(s.totalPrice)}',
                                style: const TextStyle(
                                  fontFamily: 'Poppins',
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF111827),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Divider(height: 20, color: Color(0xFFE5E7EB)),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Service Amount',
                            style: TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF4B5563),
                            ),
                          ),
                          Text(
                            '₹${_money(preview.serviceAmount)}',
                            style: const TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF07838C),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // Optional Points Redemption Card
                if (preview.userPointsBalance > 0 && _maxUsablePoints > 0) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Use Reward Points (Optional)',
                              style: TextStyle(
                                fontFamily: 'Poppins',
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF111827),
                              ),
                            ),
                            Text(
                              'Balance: ${preview.userPointsBalance} pts',
                              style: const TextStyle(
                                fontFamily: 'Poppins',
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF07982C),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _pointsController,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: InputDecoration(
                            hintText: 'Max $_maxUsablePoints pts',
                            hintStyle: const TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: 13,
                              color: Color(0xFF9CA3AF),
                            ),
                            suffixIcon: TextButton(
                              onPressed: () => _setPoints(
                                _pointsToUse == _maxUsablePoints
                                    ? 0
                                    : _maxUsablePoints,
                              ),
                              child: Text(
                                _pointsToUse == _maxUsablePoints
                                    ? 'Clear'
                                    : 'Use Max',
                                style: const TextStyle(
                                  fontFamily: 'Poppins',
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF6155F5),
                                ),
                              ),
                            ),
                            filled: true,
                            fillColor: const Color(0xFFF9FAFB),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: Color(0xFFE5E7EB),
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: Color(0xFFE5E7EB),
                              ),
                            ),
                          ),
                          onChanged: (val) {
                            final parsed = int.tryParse(val.trim()) ?? 0;
                            setState(() {
                              _pointsToUse = parsed.clamp(0, _maxUsablePoints);
                            });
                          },
                        ),
                        if (_pointsToUse > 0) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Saving ₹${_money(_pointsDiscountRupees)} • Cash to pay at shop: ₹${_money(_cashPayable)}',
                            style: const TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF07982C),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // Optional Voucher Code Card
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Voucher Code (Optional)',
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF111827),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _voucherController,
                        textCapitalization: TextCapitalization.characters,
                        decoration: InputDecoration(
                          hintText: 'Enter voucher code if any',
                          hintStyle: const TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 13,
                            color: Color(0xFF9CA3AF),
                          ),
                          filled: true,
                          fillColor: const Color(0xFFF9FAFB),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                              color: Color(0xFFE5E7EB),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                              color: Color(0xFFE5E7EB),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                if (!canRedeem) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFFECACA)),
                    ),
                    child: const Text(
                      'This booking is not eligible for redemption.',
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 12.5,
                        color: Color(0xFFB91C1C),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          decoration: const BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Color(0x14000000),
                blurRadius: 16,
                offset: Offset(0, -4),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 52,
              width: double.infinity,
              child: ElevatedButton(
                onPressed: (!canRedeem || _isSendingOtp)
                    ? null
                    : _handleSendOtp,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF6155F5),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _isSendingOtp
                    ? const LoadingAnimation(
                        size: 22,
                        loadingColor: Colors.white,
                      )
                    : const Text(
                        'Confirm & Send OTP to Merchant',
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOtpStep(ScreenSizeData screenSize) {
    final init = _initiated!;
    final mins = _otpRemaining.inMinutes;
    final secs = _otpRemaining.inSeconds % 60;
    final timerText = _otpRemaining > Duration.zero
        ? 'Expires in ${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}'
        : null;

    return SingleChildScrollView(
      padding: EdgeInsets.all(screenSize.responsivePadding(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const SizedBox(height: 12),
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: const Color(0xFF6155F5).withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.lock_clock_rounded,
              color: Color(0xFF6155F5),
              size: 34,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Ask ${init.shopName} for the OTP',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Poppins',
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Enter the 6-digit OTP shared by the merchant to confirm payment of ₹${_money(init.amount)} and earn reward points.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Poppins',
              fontSize: 13,
              color: Color(0xFF6B7280),
            ),
          ),
          if (timerText != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                timerText,
                style: const TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFB45309),
                ),
              ),
            ),
          ],
          const SizedBox(height: 28),
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: MaterialPinField(
                length: 6,
                pinController: _otpController,
                keyboardType: TextInputType.number,
                theme: MaterialPinTheme(
                  shape: MaterialPinShape.outlined,
                  borderRadius: BorderRadius.circular(12),
                  cellSize: const Size(44, 52),
                  focusedBorderColor: kPrimaryColor,
                  disabledBorderColor: const Color(0xFFE2E8F0),
                  borderColor: const Color(0xFFE2E8F0),
                  fillColor: kWhite,
                  filledFillColor: const Color(0xFFF8FAFC),
                  focusedFillColor: kWhite,
                  cursorColor: kPrimaryColor,
                ),
                onChanged: (value) {
                  _otp = value;
                },
                onCompleted: (value) {
                  _otp = value;
                },
              ),
            ),
          ),
          const SizedBox(height: 28),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: _isVerifyingOtp ? null : _handleVerifyOtp,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF6155F5),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _isVerifyingOtp
                  ? const LoadingAnimation(
                      size: 22,
                      loadingColor: Colors.white,
                    )
                  : const Text(
                      'Verify OTP & Claim Points',
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: _isSendingOtp ? null : _handleSendOtp,
            child: const Text(
              'Resend OTP to Merchant',
              style: TextStyle(
                fontFamily: 'Poppins',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF6155F5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
