import 'dart:async';
import 'package:setgo/src/data/constants/color_constants.dart';
import 'package:setgo/src/data/providers/screen_size_provider.dart';
import 'package:setgo/src/data/models/shop_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../components/loading_indicator.dart';
import '../../components/shimmers/card_shimmers.dart';
import '../../components/shops/shop_header.dart';
import '../../components/shops/shop_about.dart';
import '../../components/shops/shop_gallery.dart';
import '../../components/shops/shop_hero_media.dart';
import '../../components/shops/shop_address.dart';
import '../../components/shops/shop_reviews.dart';
import '../../components/shops/shop_socials.dart';
import '../../components/shops/shop_operating_hours.dart';
import '../../components/shops/shop_faqs.dart';
import '../../components/offers/deal_card.dart';
import '../../components/shops/product_card.dart';
import '../../components/services/service_card.dart';
import '../../../data/providers/shops_provider.dart';
import '../../../data/providers/shop_products_provider.dart';
import '../../../data/providers/services_provider.dart';
import '../../../data/providers/bulk_redemption_provider.dart';
import '../../../data/providers/user_type_provider.dart';
import '../../../data/models/service_model.dart';
import '../../../data/utils/global_variables.dart';
import '../../../data/utils/interactive_feedback_button.dart';
import '../services/service_details_page.dart';

import '../../components/shops/shop_branches.dart';
import '../../../../src/data/models/business_info.dart';
import '../../../data/providers/branches.dart';
import '../../components/guest_login_dialog.dart';
import '../../components/primary_button.dart';
import '../../components/offers/redeemable_offers_sheet.dart';

class ShopDetailPage extends ConsumerStatefulWidget {
  final String? shopName;
  final ShopModel? shop;

  const ShopDetailPage({super.key, this.shopName, this.shop});

  @override
  ConsumerState<ShopDetailPage> createState() => _ShopDetailPageState();
}

class _ShopDetailPageState extends ConsumerState<ShopDetailPage> {
  BusinessBranch? _selectedBranch;

  @override
  void didUpdateWidget(ShopDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shop?.id != widget.shop?.id) {
      _selectedBranch = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = ref.watch(screenSizeProvider);
    final shopId = widget.shop?.id ?? '';

    // Listen to branches provider to set the initial selected branch to the primary one
    if (shopId.isNotEmpty) {
      ref.listen<AsyncValue<List<BusinessBranch>>>(
        shopBranchesProvider(shopId),
        (previous, next) {
          if (next.hasValue && _selectedBranch == null) {
            final list = next.value ?? [];
            if (list.isNotEmpty) {
              final primary = list.firstWhere(
                (b) => b.isPrimary == true,
                orElse: () => list.first,
              );
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  setState(() {
                    _selectedBranch = primary;
                  });
                }
              });
            }
          }
        },
      );
    }
    // Featured shops return a minimal payload (no address, no branches, no contact info)
    // Full shops return complete nested objects.
    final needsFetch =
        widget.shop == null ||
        (widget.shop!.businessDetails?.address == null &&
            widget.shop!.businessInfo?.contactPhone == null &&
            (widget.shop!.businessInfo?.branches == null ||
                widget.shop!.businessInfo!.branches!.isEmpty));

    final fullShopAsync = (shopId.isNotEmpty && needsFetch)
        ? ref.watch(getShopByPartnerIdProvider(shopId))
        : null;
    final currentShop = fullShopAsync?.value ?? widget.shop;

    final currentShopName =
        currentShop?.businessDetails?.businessName ??
        widget.shopName ??
        'Unknown Shop';
    final heroMedia =
        currentShop?.businessInfo?.heroMedia ?? const <BusinessMediaItem>[];
    final galleryMedia =
        currentShop?.businessInfo?.galleryMedia ?? const <BusinessMediaItem>[];

    final offersAsync = shopId.isNotEmpty
        ? ref.watch(shopOffersProvider(shopId))
        : null;
    final offersBundleAsync = shopId.isNotEmpty
        ? ref.watch(shopOffersBundleProvider(shopId))
        : null;
    final productsState = shopId.isNotEmpty
        ? ref.watch(paginatedShopProductsProvider(shopId))
        : null;
    // Shop id === partner id in mobile shops API; same source as getPartnerServicesPublic.
    final servicesAsync = shopId.isNotEmpty
        ? ref.watch(storeServicesProvider(shopId))
        : null;

    final category = currentShop?.serviceCategories?.isNotEmpty == true
        ? currentShop!.serviceCategories!.first
        : (currentShop?.businessDetails?.businessType ?? 'General');

    // Food / Restaurants / Cafes — same group as the home restaurant banner.
    final isFoodOrRestaurantShop =
        currentShop != null && isShopInCategory(currentShop, 'Restaurants');
    final servicesSectionTitle = isFoodOrRestaurantShop
        ? 'Menu'
        : 'Explore Services';
    final servicesModalTitle = isFoodOrRestaurantShop
        ? 'Menu'
        : 'Explore Services';

    final isPartner =
        ref.watch(userTypeProvider) == UserType.partner ||
        GlobalVariables.isPartner;
    final showShopRedeemBar =
        !isPartner &&
        shopId.isNotEmpty &&
        !(fullShopAsync?.isLoading == true && widget.shop == null);

    return Scaffold(
      backgroundColor: kWhite,
      bottomNavigationBar: showShopRedeemBar
          ? Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(
                  top: BorderSide(color: Color(0xFFF1F5F9), width: 1),
                ),
              ),
              padding: EdgeInsets.fromLTRB(
                screenSize.responsivePadding(16),
                12,
                screenSize.responsivePadding(16),
                MediaQuery.of(context).padding.bottom > 0
                    ? MediaQuery.of(context).padding.bottom + 8
                    : 16,
              ),
              child: Row(
                children: [
                  SizedBox(
                    height: 52,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        if (GlobalVariables.isGuest) {
                          GuestLoginDialog.show(
                            context,
                            title: 'Login Required',
                            subtitle:
                                'Please login or register to scan & redeem at this shop.',
                          );
                          return;
                        }
                        Navigator.of(context).pushNamed(
                          'customerStaticQrScanner',
                          arguments: {
                            'shopId': shopId,
                            'shopName': currentShopName,
                          },
                        );
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kPrimaryColor,
                        side: const BorderSide(
                          color: kPrimaryColor,
                          width: 1.5,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
                      label: const Text(
                        'Scan QR',
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PrimaryButton(
                      text: 'Redeem',
                      onPressed: () {
                        if (GlobalVariables.isGuest) {
                          GuestLoginDialog.show(
                            context,
                            title: 'Login Required',
                            subtitle:
                                'Please login or register to redeem at this shop.',
                          );
                          return;
                        }
                        final coverImage =
                            currentShop?.businessInfo?.coverImage ??
                            currentShop?.businessInfo?.businessLogo;
                        Navigator.of(context).pushNamed(
                          'redemptionInstructions',
                          arguments: {
                            'isShopRedemption': true,
                            'shopId': shopId,
                            'id': shopId,
                            'title': currentShopName,
                            'shopName': currentShopName,
                            'imageUrl': ?coverImage,
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            )
          : null,
      body: fullShopAsync?.isLoading == true && widget.shop == null
          ? const Center(child: CircularProgressIndicator(color: kPrimaryColor))
          : CustomScrollView(
              slivers: [
                SliverAppBar(
                  expandedHeight: screenSize.responsivePadding(210),
                  scrolledUnderElevation: 0,
                  floating: false,
                  pinned: true,
                  backgroundColor: kWhite,
                  elevation: 0,
                  leading: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.85),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: IconButton(
                        icon: const Icon(
                          Icons.arrow_back_ios_new,
                          color: Color(0xFF111827),
                          size: 16,
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                  ),
                  flexibleSpace: FlexibleSpaceBar(
                    background: Stack(
                      fit: StackFit.expand,
                      children: [
                        ShopHeroMedia(
                          media: heroMedia,
                          height: screenSize.responsivePadding(210) +
                              MediaQuery.paddingOf(context).top,
                        ),
                        Positioned(
                          top: MediaQuery.paddingOf(context).top + 10,
                          right: 16,
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: screenSize.responsivePadding(10),
                              vertical: screenSize.responsivePadding(5),
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.75),
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.06),
                                  blurRadius: 4,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Text(
                              category,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF292929),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(screenSize.responsivePadding(16)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ShopHeader(
                          shopName: currentShopName,
                          shop: currentShop,
                          selectedBranch: _selectedBranch,
                        ),
                        SizedBox(height: screenSize.responsivePadding(16)),
                        ShopBranches(
                          shopId: shopId,
                          selectedBranch: _selectedBranch,
                          onBranchSelected: (branch) {
                            setState(() {
                              _selectedBranch = branch;
                            });
                          },
                        ),
                        ShopAbout(shop: currentShop),
                        if (galleryMedia.length > 1) ...[
                          ShopGallery(media: galleryMedia),
                          SizedBox(height: screenSize.responsivePadding(20)),
                        ],
                        ShopAddress(
                          shop: currentShop,
                          selectedBranch: _selectedBranch,
                        ),
                        ShopReviews(shop: currentShop),
                        SizedBox(height: screenSize.responsivePadding(20)),
                        ShopSocials(shop: currentShop),
                        SizedBox(height: screenSize.responsivePadding(24)),
                        ShopOperatingHours(
                          operatingHours:
                              _selectedBranch?.operatingHours ??
                              currentShop?.businessInfo?.operatingHours,
                        ),
                        if ((_selectedBranch?.operatingHours ??
                                currentShop?.businessInfo?.operatingHours) !=
                            null)
                          SizedBox(height: screenSize.responsivePadding(24)),
                        if (currentShop?.businessInfo?.faqs?.isNotEmpty ==
                            true) ...[
                          ShopFaqs(faqs: currentShop?.businessInfo?.faqs),
                          SizedBox(height: screenSize.responsivePadding(24)),
                        ],
                        if (offersAsync != null)
                          offersAsync.when(
                            data: (offers) {
                              if (offers.isEmpty) {
                                return const SizedBox.shrink();
                              }
                              final displayOffers = offers.take(5).toList();
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Text(
                                        'Offers',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF111827),
                                        ),
                                      ),
                                      if (offers.length > 2)
                                        _buildViewAllButton(
                                          onTap: () {
                                            _showAllOffersModal(
                                              context,
                                              offers,
                                              screenSize,
                                            );
                                          },
                                          screenSize: screenSize,
                                        ),
                                    ],
                                  ),
                                  SizedBox(
                                    height: screenSize.responsivePadding(12),
                                  ),
                                  SizedBox(
                                    height: screenSize.responsivePadding(195),
                                    child: ListView.separated(
                                      clipBehavior: Clip.none,
                                      scrollDirection: Axis.horizontal,
                                      itemCount: displayOffers.length,
                                      separatorBuilder: (context, index) =>
                                          SizedBox(
                                            width: screenSize.responsivePadding(
                                              12,
                                            ),
                                          ),
                                      itemBuilder: (context, index) {
                                        return SizedBox(
                                          width: screenSize.responsivePadding(
                                            190,
                                          ),
                                          child: DealCard.fromOffer(
                                            displayOffers[index],
                                            margin: EdgeInsets.zero,
                                            hideShopName: true,
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                  if (offersBundleAsync != null)
                                    offersBundleAsync.when(
                                      data: (bundle) {
                                        final eligible =
                                            bundle.eligibleOffersCount > 0 ||
                                            bundle.eligibleOffers.isNotEmpty ||
                                            offers.length >= 2;
                                        if (!eligible) {
                                          return const SizedBox.shrink();
                                        }
                                        final linkedCount =
                                            bundle.cart?.selectedOfferIds
                                                .length ??
                                            0;
                                        return Padding(
                                          padding: EdgeInsets.only(
                                            top: screenSize.responsivePadding(
                                              12,
                                            ),
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              if (bundle.eligibleOffersCount >
                                                  0)
                                                Padding(
                                                  padding: const EdgeInsets.only(
                                                    bottom: 8,
                                                  ),
                                                  child: Text(
                                                    '${bundle.eligibleOffersCount} offer(s) ready to redeem'
                                                    '${linkedCount > 0 ? ' · $linkedCount linked to cart' : ''}',
                                                    style: TextStyle(
                                                      fontFamily: 'Poppins',
                                                      fontSize: 12,
                                                      color: kPrimaryColor,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                    ),
                                                  ),
                                                ),
                                              PrimaryButton(
                                                text: 'Select / redeem offers',
                                                onPressed: () async {
                                                  final selection =
                                                      await showRedeemableOffersSheet(
                                                    context: context,
                                                    shopId: shopId,
                                                    shopName: currentShopName,
                                                  );
                                                  if (selection == null ||
                                                      !context.mounted) {
                                                    return;
                                                  }
                                                  await Navigator.of(context)
                                                      .pushNamed(
                                                    'bulkRedemption',
                                                    arguments: {
                                                      'partnerId': shopId,
                                                      'shopId': shopId,
                                                      'shopName':
                                                          currentShopName,
                                                      'cartId':
                                                          selection.cartId ??
                                                          bundle.cartId,
                                                      'offerIds':
                                                          selection.offerIds,
                                                      'redeemAll':
                                                          selection.redeemAll,
                                                      'saleAmount': selection
                                                          .cartSubtotal,
                                                      'cartSubtotal': selection
                                                          .cartSubtotal,
                                                    },
                                                  );
                                                },
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                      loading: () => const SizedBox.shrink(),
                                      error: (_, _) => const SizedBox.shrink(),
                                    ),
                                  SizedBox(
                                    height: screenSize.responsivePadding(24),
                                  ),
                                ],
                              );
                            },
                            loading: () => const Center(
                              child: CircularProgressIndicator(
                                color: kPrimaryColor,
                              ),
                            ),
                            error: (e, s) => const SizedBox.shrink(),
                          ),
                        if (productsState != null)
                          Builder(
                            builder: (context) {
                              if (productsState.isLoading &&
                                  productsState.products.isEmpty) {
                                return const Center(
                                  child: CircularProgressIndicator(
                                    color: kPrimaryColor,
                                  ),
                                );
                              }
                              if (productsState.products.isEmpty) {
                                return const SizedBox.shrink();
                              }
                              final displayProducts =
                                  productsState.products.take(5).toList();
                              final totalCount =
                                  productsState.pagination?.total ??
                                  productsState.products.length;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Text(
                                        'Explore Products',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF111827),
                                        ),
                                      ),
                                      if (totalCount > 2 ||
                                          productsState.products.length > 2)
                                        _buildViewAllButton(
                                          onTap: () {
                                            _showAllProductsModal(
                                              context,
                                              shopId,
                                              screenSize,
                                            );
                                          },
                                          screenSize: screenSize,
                                        ),
                                    ],
                                  ),
                                  SizedBox(
                                    height: screenSize.responsivePadding(12),
                                  ),
                                  ListView.separated(
                                    shrinkWrap: true,
                                    physics:
                                        const NeverScrollableScrollPhysics(),
                                    itemCount: displayProducts.length,
                                    separatorBuilder: (context, index) =>
                                        SizedBox(
                                      height:
                                          screenSize.responsivePadding(12),
                                    ),
                                    itemBuilder: (context, index) {
                                      final product = displayProducts[index];
                                      return ProductCard(
                                        index: index,
                                        name: product.title,
                                        image: product.images?.isNotEmpty ==
                                                true
                                            ? product.images!.first
                                            : null,
                                        description: product.description,
                                        price: (product.price != null &&
                                                product.price! > 0)
                                            ? '₹${product.price!.toStringAsFixed(2)}'
                                            : null,
                                        tags: product.tags,
                                        rawProduct: product,
                                        hideShopInfo: true,
                                      );
                                    },
                                  ),
                                  SizedBox(
                                    height: screenSize.responsivePadding(32),
                                  ),
                                ],
                              );
                            },
                          ),
                        if (servicesAsync != null)
                          servicesAsync.when(
                            data: (services) {
                              if (services.isEmpty) {
                                return const SizedBox.shrink();
                              }
                              final displayServices = services.take(5).toList();
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        servicesSectionTitle,
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF111827),
                                        ),
                                      ),
                                      if (services.length > 2)
                                        _buildViewAllButton(
                                          onTap: () {
                                            _showAllServicesModal(
                                              context,
                                              services,
                                              screenSize,
                                              title: servicesModalTitle,
                                            );
                                          },
                                          screenSize: screenSize,
                                        ),
                                    ],
                                  ),
                                  SizedBox(
                                    height: screenSize.responsivePadding(12),
                                  ),
                                  SizedBox(
                                    // Image (16:9) + compact details (no shop row).
                                    height:
                                        screenSize.responsivePadding(180) *
                                            9 /
                                            16 +
                                        screenSize.responsivePadding(74),
                                    child: ListView.separated(
                                      clipBehavior: Clip.none,
                                      scrollDirection: Axis.horizontal,
                                      itemCount: displayServices.length,
                                      separatorBuilder: (context, index) =>
                                          SizedBox(
                                            width: screenSize.responsivePadding(
                                              12,
                                            ),
                                          ),
                                      itemBuilder: (context, index) {
                                        final service = displayServices[index];
                                        return SizedBox(
                                          width: screenSize.responsivePadding(
                                            180,
                                          ),
                                          child: ServiceCard(
                                            service: service,
                                            hideShopInfo: true,
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                  SizedBox(
                                    height: screenSize.responsivePadding(32),
                                  ),
                                ],
                              );
                            },
                            loading: () => Padding(
                              padding: EdgeInsets.only(
                                bottom: screenSize.responsivePadding(24),
                              ),
                              child: const Center(
                                child: CircularProgressIndicator(
                                  color: kPrimaryColor,
                                ),
                              ),
                            ),
                            error: (e, s) => const SizedBox.shrink(),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildViewAllButton({
    required VoidCallback onTap,
    required ScreenSizeData screenSize,
  }) {
    return InteractiveFeedbackButton(
      onPressed: onTap,
      scaleFactor: 0.95,
      child: Container(
        color: Colors.transparent,
        padding: EdgeInsets.fromLTRB(
          screenSize.responsivePadding(12),
          screenSize.responsivePadding(8),
          0,
          screenSize.responsivePadding(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const Text(
              'View All',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFF07982C),
              ),
            ),
            SizedBox(
              width: screenSize.responsivePadding(2),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: Color(0xFF07982C),
            ),
          ],
        ),
      ),
    );
  }

  void _showAllOffersModal(
    BuildContext context,
    List<dynamic> offers,
    ScreenSizeData screenSize,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final crossAxisCount = screenSize.isTablet ? 3 : 2;
        final totalPadding =
            screenSize.responsivePadding(32) +
            screenSize.responsivePadding(12 * (crossAxisCount - 1));
        final offerItemWidth =
            (screenSize.width - totalPadding) / crossAxisCount;
        final offerItemHeight = screenSize.responsivePadding(175);
        final offerAspectRatio = offerItemWidth / offerItemHeight;

        return DraggableScrollableSheet(
          initialChildSize: 0.85,
          maxChildSize: 0.95,
          minChildSize: 0.5,
          builder: (_, controller) {
            return Container(
              decoration: const BoxDecoration(
                color: kWhite,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              padding: EdgeInsets.symmetric(
                horizontal: screenSize.responsivePadding(16),
                vertical: screenSize.responsivePadding(12),
              ),
              child: Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE5E7EB),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'All Offers (${offers.length})',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF111827),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const Divider(color: Color(0xFFF3F4F6)),
                  Expanded(
                    child: GridView.builder(
                      controller: controller,
                      padding: EdgeInsets.symmetric(
                        vertical: screenSize.responsivePadding(12),
                      ),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        childAspectRatio: offerAspectRatio,
                        crossAxisSpacing: screenSize.responsivePadding(12),
                        mainAxisSpacing: screenSize.responsivePadding(12),
                      ),
                      itemCount: offers.length,
                      itemBuilder: (context, index) {
                        return DealCard.fromOffer(
                          offers[index],
                          margin: EdgeInsets.zero,
                          hideShopName: true,
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showAllProductsModal(
    BuildContext context,
    String shopId,
    ScreenSizeData screenSize,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return _AllShopProductsModal(
          shopId: shopId,
          screenSize: screenSize,
        );
      },
    );
  }

  void _showAllServicesModal(
    BuildContext context,
    List<ServiceModel> services,
    ScreenSizeData screenSize, {
    String title = 'All Services',
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final crossAxisCount = screenSize.isTablet ? 3 : 2;
        final totalPadding =
            screenSize.responsivePadding(32) +
            screenSize.responsivePadding(12 * (crossAxisCount - 1));
        final itemWidth = (screenSize.width - totalPadding) / crossAxisCount;
        final itemHeight =
            itemWidth * 9 / 16 + screenSize.responsivePadding(74);
        final aspectRatio = itemWidth / itemHeight;

        return DraggableScrollableSheet(
          initialChildSize: 0.85,
          maxChildSize: 0.95,
          minChildSize: 0.5,
          builder: (_, controller) {
            return Container(
              decoration: const BoxDecoration(
                color: kWhite,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              padding: EdgeInsets.symmetric(
                horizontal: screenSize.responsivePadding(16),
                vertical: screenSize.responsivePadding(12),
              ),
              child: Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE5E7EB),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '$title (${services.length})',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF111827),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const Divider(color: Color(0xFFF3F4F6)),
                  Expanded(
                    child: GridView.builder(
                      controller: controller,
                      padding: EdgeInsets.symmetric(
                        vertical: screenSize.responsivePadding(12),
                      ),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        childAspectRatio: aspectRatio,
                        crossAxisSpacing: screenSize.responsivePadding(12),
                        mainAxisSpacing: screenSize.responsivePadding(12),
                      ),
                      itemCount: services.length,
                      itemBuilder: (context, index) {
                        return ServiceCard(
                          service: services[index],
                          hideShopInfo: true,
                          onTap: () {
                            Navigator.pop(ctx);
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ServiceDetailsPage(
                                  service: services[index],
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _AllShopProductsModal extends ConsumerStatefulWidget {
  final String shopId;
  final ScreenSizeData screenSize;

  const _AllShopProductsModal({
    required this.shopId,
    required this.screenSize,
  });

  @override
  ConsumerState<_AllShopProductsModal> createState() =>
      _AllShopProductsModalState();
}

class _AllShopProductsModalState extends ConsumerState<_AllShopProductsModal> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    if (_searchController.text.trim().isNotEmpty) {
      final notifier =
          ref.read(paginatedShopProductsProvider(widget.shopId).notifier);
      Future.microtask(() => notifier.updateSearch(''));
    }
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      ref
          .read(paginatedShopProductsProvider(widget.shopId).notifier)
          .updateSearch(query);
    });
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    ref
        .read(paginatedShopProductsProvider(widget.shopId).notifier)
        .updateSearch('');
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (_, controller) {
        return _PaginatedProductsSheetContent(
          shopId: widget.shopId,
          screenSize: widget.screenSize,
          scrollController: controller,
          searchController: _searchController,
          onSearchChanged: _onSearchChanged,
          onClearSearch: _clearSearch,
        );
      },
    );
  }
}

class _PaginatedProductsSheetContent extends ConsumerStatefulWidget {
  final String shopId;
  final ScreenSizeData screenSize;
  final ScrollController scrollController;
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;

  const _PaginatedProductsSheetContent({
    required this.shopId,
    required this.screenSize,
    required this.scrollController,
    required this.searchController,
    required this.onSearchChanged,
    required this.onClearSearch,
  });

  @override
  ConsumerState<_PaginatedProductsSheetContent> createState() =>
      _PaginatedProductsSheetContentState();
}

class _PaginatedProductsSheetContentState
    extends ConsumerState<_PaginatedProductsSheetContent> {
  @override
  void initState() {
    super.initState();
    widget.scrollController.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(_PaginatedProductsSheetContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController.removeListener(_onScroll);
      widget.scrollController.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    if (!mounted || !widget.scrollController.hasClients) return;
    final position = widget.scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200) {
      ref
          .read(paginatedShopProductsProvider(widget.shopId).notifier)
          .loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final productsState =
        ref.watch(paginatedShopProductsProvider(widget.shopId));
    final crossAxisCount = widget.screenSize.isTablet ? 3 : 2;
    final totalPadding =
        widget.screenSize.responsivePadding(32) +
        widget.screenSize.responsivePadding(12 * (crossAxisCount - 1));
    final productItemWidth =
        (widget.screenSize.width - totalPadding) / crossAxisCount;
    final productItemHeight = productItemWidth * 9 / 16 +
        widget.screenSize.responsivePadding(70);
    final productAspectRatio = productItemWidth / productItemHeight;

    final totalCount =
        productsState.pagination?.total ?? productsState.products.length;

    return Container(
      decoration: const BoxDecoration(
        color: kWhite,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: widget.screenSize.responsivePadding(16),
        vertical: widget.screenSize.responsivePadding(12),
      ),
      child: Column(
        children: [
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              color: const Color(0xFFE5E7EB),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                totalCount > 0
                    ? 'All Products ($totalCount)'
                    : 'All Products',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF111827),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          Container(
            height: widget.screenSize.responsivePadding(44),
            margin: EdgeInsets.only(
              top: widget.screenSize.responsivePadding(8),
              bottom: widget.screenSize.responsivePadding(8),
            ),
            padding: EdgeInsets.symmetric(
              horizontal: widget.screenSize.responsivePadding(14),
            ),
            decoration: BoxDecoration(
              color: const Color(0xFFF3F4F6),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.search, color: Color(0xFF7D848D), size: 20),
                SizedBox(width: widget.screenSize.responsivePadding(8)),
                Expanded(
                  child: TextField(
                    controller: widget.searchController,
                    onChanged: (val) {
                      setState(() {});
                      widget.onSearchChanged(val);
                    },
                    decoration: const InputDecoration(
                      hintText: "Search products...",
                      hintStyle: TextStyle(
                        fontSize: 14,
                        color: Color(0xFF9CA3AF),
                      ),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
                if (widget.searchController.text.isNotEmpty)
                  GestureDetector(
                    onTap: widget.onClearSearch,
                    behavior: HitTestBehavior.opaque,
                    child: const Padding(
                      padding: EdgeInsets.only(left: 6),
                      child: Icon(
                        Icons.close_rounded,
                        color: Color(0xFF7D848D),
                        size: 18,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(color: Color(0xFFF3F4F6)),
          Expanded(
            child: RefreshIndicator(
              color: kPrimaryColor,
              onRefresh: () async {
                await ref
                    .read(paginatedShopProductsProvider(widget.shopId).notifier)
                    .refresh();
              },
              child: NotificationListener<ScrollNotification>(
                onNotification: (ScrollNotification scrollInfo) {
                  if (scrollInfo.metrics.pixels >=
                      scrollInfo.metrics.maxScrollExtent - 200) {
                    ref
                        .read(
                          paginatedShopProductsProvider(widget.shopId).notifier,
                        )
                        .loadMore();
                  }
                  return false;
                },
                child: CustomScrollView(
                  controller: widget.scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    if (productsState.isLoading &&
                        productsState.products.isEmpty)
                      SliverPadding(
                        padding: EdgeInsets.symmetric(
                          vertical: widget.screenSize.responsivePadding(12),
                        ),
                        sliver: SliverGrid(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: crossAxisCount,
                            childAspectRatio: productAspectRatio,
                            crossAxisSpacing:
                                widget.screenSize.responsivePadding(12),
                            mainAxisSpacing:
                                widget.screenSize.responsivePadding(12),
                          ),
                          delegate: SliverChildBuilderDelegate(
                            (context, index) => CardShimmers.productCardShimmer(
                              widget.screenSize,
                            ),
                            childCount: 4,
                          ),
                        ),
                      )
                    else if (productsState.products.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 32),
                            child: Text(
                              productsState.searchQuery.isNotEmpty
                                  ? 'No products match "${productsState.searchQuery}"'
                                  : 'No products found',
                              style: const TextStyle(
                                fontSize: 14,
                                color: Color(0xFF6B7280),
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      )
                    else ...[
                      SliverPadding(
                        padding: EdgeInsets.symmetric(
                          vertical: widget.screenSize.responsivePadding(12),
                        ),
                        sliver: SliverGrid(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: crossAxisCount,
                            childAspectRatio: productAspectRatio,
                            crossAxisSpacing:
                                widget.screenSize.responsivePadding(12),
                            mainAxisSpacing:
                                widget.screenSize.responsivePadding(12),
                          ),
                          delegate: SliverChildBuilderDelegate(
                            (context, index) {
                              final product = productsState.products[index];
                              return ProductCard(
                                index: index,
                                name: product.title,
                                image: product.images?.isNotEmpty == true
                                    ? product.images!.first
                                    : null,
                                description: product.description,
                                price: (product.price != null &&
                                        product.price! > 0)
                                    ? '₹${product.price!.toStringAsFixed(2)}'
                                    : null,
                                tags: product.tags,
                                rawProduct: product,
                                hideShopInfo: true,
                              );
                            },
                            childCount: productsState.products.length,
                          ),
                        ),
                      ),
                      if (productsState.isLoadingMore)
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(
                              child: LoadingAnimation(
                                loadingColor: kPrimaryColor,
                              ),
                            ),
                          ),
                        ),
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: widget.screenSize.responsivePadding(16),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

