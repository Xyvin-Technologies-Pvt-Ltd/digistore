import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../../data/constants/color_constants.dart';
import '../../../data/constants/style_constants.dart';
import '../../../data/providers/screen_size_provider.dart';
import '../../../data/providers/user_provider.dart';
import '../../main_pages/home_pages/profile_page.dart';
import '../../main_pages/partner/partner_profile_page.dart';
import '../../../data/utils/global_variables.dart';
import '../../../data/utils/interactive_feedback_button.dart';
import '../../animations/index.dart';
import '../../../data/providers/notifications_provider.dart';
import '../../main_pages/history.dart';
import '../../../data/providers/home_provider.dart';
import '../../../data/models/home_data_model.dart';
import '../guest_login_dialog.dart';

enum HomeAppBarVariant { standard, hero }

class HomeAppBar extends ConsumerWidget {
  final HomeAppBarVariant variant;

  const HomeAppBar({super.key, this.variant = HomeAppBarVariant.standard});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final screenSize = ref.watch(screenSizeProvider);
    final user = ref.watch(userProvider);
    final name = (user?.name != null && user!.name!.isNotEmpty)
        ? user.name!
        : 'Guest User';
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'G';
    final locationName =
        (user?.location?.localBody != null &&
            user!.location!.localBody!.isNotEmpty)
        ? user.location!.localBody!.split(' ').first
        : (user?.location?.district != null &&
              user!.location!.district!.isNotEmpty)
        ? user.location!.district!.split(' ').first
        : 'Unspecified Location';
    final homeDataState = ref.watch(homeDataProvider).value;
    int points = user?.pointsBalance ?? 0;
    String tierName = user?.currentTier?.name ?? '';

    if (homeDataState is CustomerHomeState) {
      final loyaltyCard = homeDataState.data.loyaltyCard;
      if (loyaltyCard != null) {
        if (loyaltyCard.pointsBalance != null) {
          points = loyaltyCard.pointsBalance!;
        }
        if (loyaltyCard.tier != null) {
          tierName = loyaltyCard.tier!;
        }
      }
    }

    final isHero = variant == HomeAppBarVariant.hero;

    if (isHero) {
      return _buildHeroBar(
        context,
        ref,
        screenSize,
        name: name,
        initial: initial,
        locationName: locationName,
        points: points,
      );
    }

    return _buildStandardBar(
      context,
      ref,
      screenSize,
      name: name,
      initial: initial,
      locationName: locationName,
      points: points,
      tierName: tierName,
    );
  }

  Widget _buildHeroBar(
    BuildContext context,
    WidgetRef ref,
    ScreenSizeData screenSize, {
    required String name,
    required String initial,
    required String locationName,
    required int points,
  }) {
    return Row(
      children: [
        Expanded(
          child: InteractiveFeedbackButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => GlobalVariables.isPartner
                      ? const PartnerProfilePage()
                      : const ProfilePage(),
                ),
              );
            },
            scaleFactor: 0.98,
            child: Row(
              children: [
                Container(
                  width: screenSize.responsivePadding(44),
                  height: screenSize.responsivePadding(44),
                  decoration: const BoxDecoration(
                    color: kHeroAccentGreen,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    initial,
                    style: kSubHeadingB.copyWith(color: kWhite, fontSize: 18),
                  ),
                ).fadeIn(),
                SizedBox(width: screenSize.responsivePadding(12)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: kBodyTitleB.copyWith(color: kWhite, height: 1.1),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            color: kHeroLocationText,
                            size: screenSize.responsivePadding(18),
                          ),
                          SizedBox(width: screenSize.responsivePadding(4)),
                          Expanded(
                            child: Text(
                              locationName,
                              style: kSmallerTitleL.copyWith(
                                color: kHeroLocationText,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ).fadeSlideInFromLeft(delayMilliseconds: 100),
                ),
              ],
            ),
          ),
        ),
        if (!GlobalVariables.isPartner) ...[
          InteractiveFeedbackButton(
            onPressed: () {
              if (GlobalVariables.isGuest) {
                GuestLoginDialog.show(
                  context,
                  title: 'Login Required',
                  subtitle:
                      'Please login or register to scan store QR codes & earn loyalty points.',
                );
                return;
              }
              Navigator.pushNamed(context, 'customerStaticQrScanner');
            },
            scaleFactor: 1.08,
            child: Container(
              width: screenSize.responsivePadding(40),
              height: screenSize.responsivePadding(40),
              decoration: BoxDecoration(
                color: kWhite.withValues(alpha: 0.13),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.qr_code_scanner_rounded,
                color: kWhite,
                size: 19,
              ),
            ),
          ).fadeIn(delayMilliseconds: 130),
          SizedBox(width: screenSize.responsivePadding(8)),
          InteractiveFeedbackButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const HistoryPage()),
              );
            },
            scaleFactor: 1.05,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: screenSize.responsivePadding(10),
                vertical: screenSize.responsivePadding(8),
              ),
              decoration: BoxDecoration(
                color: kWhite.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SvgPicture.asset('assets/svg/coin.svg', height: 16),
                  SizedBox(width: screenSize.responsivePadding(6)),
                  Text(
                    '$points',
                    style: kSmallerTitleSB.copyWith(
                      fontSize: 12,
                      color: kWhite,
                    ),
                  ),
                ],
              ),
            ),
          ).fadeIn(delayMilliseconds: 150),
          SizedBox(width: screenSize.responsivePadding(10)),
        ],
        InteractiveFeedbackButton(
          onPressed: () {
            Navigator.pushNamed(context, 'notifications');
          },
          scaleFactor: 1.1,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: screenSize.responsivePadding(40),
                height: screenSize.responsivePadding(40),
                decoration: BoxDecoration(
                  color: kWhite.withValues(alpha: 0.13),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: SvgPicture.asset(
                  'assets/svg/bell.svg',
                  colorFilter: const ColorFilter.mode(kWhite, BlendMode.srcIn),
                  width: 18,
                  height: 18,
                ),
              ),
              if (ref.watch(notificationsProvider).unreadCount > 0)
                Positioned(
                  right: -2,
                  top: -2,
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: const BoxDecoration(
                      color: kRed,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      ref.watch(notificationsProvider).unreadCount.toString(),
                      style: const TextStyle(
                        color: kWhite,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ).fadeIn(delayMilliseconds: 200),
      ],
    );
  }

  Widget _buildStandardBar(
    BuildContext context,
    WidgetRef ref,
    ScreenSizeData screenSize, {
    required String name,
    required String initial,
    required String locationName,
    required int points,
    required String tierName,
  }) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: screenSize.responsivePadding(16),
        vertical: screenSize.responsivePadding(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: InteractiveFeedbackButton(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => GlobalVariables.isPartner
                        ? const PartnerProfilePage()
                        : const ProfilePage(),
                  ),
                );
              },
              scaleFactor: 0.98,
              child: Row(
                children: [
                  Container(
                    width: screenSize.responsivePadding(50),
                    height: screenSize.responsivePadding(50),
                    decoration: BoxDecoration(
                      color: kSecondaryColor,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      initial,
                      style: kLargeTitleM.copyWith(color: kWhite),
                    ),
                  ).fadeIn(),
                  SizedBox(width: screenSize.responsivePadding(12)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: kSubHeadingM.copyWith(height: 1.1)),
                        Row(
                          children: [
                            const Icon(
                              Icons.location_on_outlined,
                              color: kSecondaryTextColor,
                              size: 16,
                            ),
                            SizedBox(width: screenSize.responsivePadding(4)),
                            Expanded(
                              child: Text(
                                locationName,
                                style: kSmallTitleR.copyWith(
                                  color: kSecondaryTextColor,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ).fadeSlideInFromLeft(delayMilliseconds: 100),
                  ),
                ],
              ),
            ),
          ),
          if (!GlobalVariables.isPartner) ...[
            InteractiveFeedbackButton(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const HistoryPage()),
                );
              },
              scaleFactor: 1.05,
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: screenSize.responsivePadding(12),
                  vertical: screenSize.responsivePadding(8),
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: kBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SvgPicture.asset('assets/svg/coin.svg', height: 16),
                    SizedBox(width: screenSize.responsivePadding(6)),
                    Text(
                      '$points',
                      style: kSmallerTitleSB.copyWith(
                        fontSize: 10,
                        color: const Color(0xFF3B4859),
                      ),
                    ),
                  ],
                ),
              ),
            ).fadeIn(delayMilliseconds: 200),
            SizedBox(width: screenSize.responsivePadding(12)),
          ],
          InteractiveFeedbackButton(
            onPressed: () {
              Navigator.pushNamed(context, 'notifications');
            },
            scaleFactor: 1.1,
            child: Stack(
              children: [
                Container(
                  padding: EdgeInsets.all(screenSize.responsivePadding(10)),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: kBorder),
                  ),
                  child: SvgPicture.asset('assets/svg/bell.svg'),
                ),
                if (ref.watch(notificationsProvider).unreadCount > 0)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: const BoxDecoration(
                        color: kRed,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        ref.watch(notificationsProvider).unreadCount.toString(),
                        style: const TextStyle(
                          color: kWhite,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ).fadeIn(delayMilliseconds: 200),
        ],
      ),
    );
  }
}
