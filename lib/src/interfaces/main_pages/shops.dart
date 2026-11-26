import 'dart:async';
import 'package:setgo/src/interfaces/components/shimmers/card_shimmers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/constants/color_constants.dart';
import '../../data/constants/style_constants.dart';
import '../../data/providers/screen_size_provider.dart';
import '../../data/providers/shops_provider.dart';
import '../../data/providers/user_provider.dart';
import '../../data/models/shop_model.dart';
import '../../data/models/business_info.dart';
import '../../data/utils/location_utils.dart';
import '../../data/utils/global_variables.dart';
import '../../data/utils/name_case.dart';
import '../components/shops/shop_grid_card.dart';
import '../components/loading_indicator.dart';
import '../../data/providers/banners_provider.dart';
import '../components/common/paginated_banner_grid.dart';
import '../../data/router/nav_router.dart';

class ShopsPage extends ConsumerStatefulWidget {
  const ShopsPage({super.key});

  @override
  ConsumerState<ShopsPage> createState() => _ShopsPageState();
}

class _ShopsPageState extends ConsumerState<ShopsPage> {
  final Map<String, Map<String, dynamic>> _distanceCache = {};
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      if (!GlobalVariables.isGuest) {
        ref.read(shopsProvider.notifier).updateSearch(query);
      }
      ref.read(allShopsProvider.notifier).updateSearch(query);
    });
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;

    final position = _scrollController.position;
    // Prefetch early so long shop cards don't miss the bottom threshold.
    if (position.pixels < position.maxScrollExtent - 600) return;

    _loadMoreIfNeeded();
  }

  void _loadMoreIfNeeded() {
    final nearbyState = ref.read(shopsProvider);
    final exploreState = ref.read(allShopsProvider);

    final nearbyHasMore =
        nearbyState.pagination != null &&
        nearbyState.pagination!.page < nearbyState.pagination!.pages &&
        !nearbyState.isLoading &&
        !nearbyState.isLoadingMore;

    final exploreHasMore =
        exploreState.pagination != null &&
        exploreState.pagination!.page < exploreState.pagination!.pages &&
        !exploreState.isLoading &&
        !exploreState.isLoadingMore;

    if (!GlobalVariables.isGuest && nearbyHasMore) {
      ref.read(shopsProvider.notifier).loadMore();
    }
    if (exploreHasMore) {
      ref.read(allShopsProvider.notifier).loadMore();
    }
  }

  Color _getCategoryColor(String? type) {
    switch (type) {
      case 'Restaurants & Cafes':
        return Colors.orange;
      case 'Beauty & Wellness':
        return Colors.pink;
      case 'Fitness & Sports':
        return Colors.green;
      case 'Automotive Services':
        return Colors.blue;
      case 'Construction':
        return Colors.amber;
      case 'Medical':
        return Colors.red;
      case 'PG Hostels':
        return Colors.indigo;
      default:
        return kPrimaryColor;
    }
  }

  IconData _getCategoryIcon(String? type) {
    switch (type) {
      case 'Restaurants & Cafes':
        return Icons.restaurant;
      case 'Beauty & Wellness':
        return Icons.spa;
      case 'Fitness & Sports':
        return Icons.fitness_center;
      case 'Automotive Services':
        return Icons.home_repair_service;
      case 'Construction':
        return Icons.construction;
      case 'Medical':
        return Icons.medical_services;
      case 'PG Hostels':
        return Icons.home_filled;
      default:
        return Icons.store;
    }
  }

  Widget _buildShopCard(
    ShopModel shop,
    int index,
    double? userLat,
    double? userLng,
    screenSize,
  ) {
    final type = shop.businessDetails?.businessType;
    final coverImage =
        shop.businessInfo?.coverImage ??
        (shop.businessInfo?.businessLogo != null
            ? shop.businessInfo!.businessLogo!
            : null);

    final branches = shop.businessInfo?.branches ?? [];
    BusinessBranch? primaryBranch;
    for (final b in branches) {
      if (b.isPrimary == true) {
        primaryBranch = b;
        break;
      }
    }
    if (primaryBranch == null && branches.isNotEmpty) {
      primaryBranch = branches.first;
    }

    String address = 'No address provided';
    if (primaryBranch != null) {
      if (primaryBranch.address != null && primaryBranch.address!.isNotEmpty) {
        address = primaryBranch.address!;
      }
    } else if (shop.businessDetails?.address != null) {
      address = shop.businessDetails!.address!;
      if (shop.businessDetails?.pincode != null) {
        address += ', ${shop.businessDetails!.pincode}';
      }
    }

    String distance = '0 km';
    final shopId = shop.id ?? index.toString();
    final shopCoords = primaryBranch?.location?.coordinates;

    final cachedData = _distanceCache[shopId];
    if (cachedData != null) {
      distance = cachedData['distance'] as String;
    } else if (userLat != null &&
        userLng != null &&
        shopCoords != null &&
        shopCoords.length >= 2) {
      final initialDistance =
          shop.distance ??
          LocationUtils.calculateDistance(
            userLat,
            userLng,
            shopCoords[1],
            shopCoords[0],
          );
      distance = '${initialDistance.toStringAsFixed(1)} km';

      LocationUtils.calculateRoadDistanceAndDuration(
        fromLat: userLat,
        fromLng: userLng,
        toLat: shopCoords[1],
        toLng: shopCoords[0],
      ).then((result) {
        if (mounted && result != null) {
          setState(() {
            _distanceCache[shopId] = {
              'distance': '${result['distance']!.toStringAsFixed(1)} km',
              'duration': result['duration'],
            };
          });
        }
      });
    } else if (shop.distance != null) {
      distance = '${shop.distance!.toStringAsFixed(1)} km';
    }

    final passingShop = shop.copyWith(
      roadDistance: cachedData?['distance'] != null
          ? (cachedData!['distance'] as String).replaceAll(' km', '')
          : null,
      roadDuration: cachedData?['duration'] as double?,
    );

    return ShopGridCard(
      category: shop.serviceCategories?.isNotEmpty == true
          ? shop.serviceCategories!.first
          : 'Other',
      shopName: NameCase.toTitleCase(
        shop.businessDetails?.businessName ?? 'Unnamed Shop',
      ),
      address: address,
      distance: distance,
      rating: shop.businessInfo?.rating?.toString() ?? '',
      avatarColor: _getCategoryColor(type),
      avatarIcon: _getCategoryIcon(type),
      logoUrl: coverImage,
      imageUrl: coverImage,
      shop: passingShop,
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = ref.watch(screenSizeProvider);
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;
    final crossAxisCount = 1;
    final totalPadding =
        screenSize.responsivePadding(32) +
        screenSize.responsivePadding(16) * (crossAxisCount - 1);
    final itemWidth = (screenSize.width - totalPadding) / crossAxisCount;
    // Image is 16:9; rest is name + location + rating + distance/chip row.
    final imageHeight = itemWidth * 9 / 16;
    final detailsHeight = screenSize.responsivePadding(isLandscape ? 104 : 114);
    final itemHeight = imageHeight + detailsHeight;
    final aspectRatio = itemWidth / itemHeight;

    final selectedCategory = ref.watch(selectedShopsCategoryProvider);
    final nearbyState = ref.watch(shopsProvider);
    final exploreState = ref.watch(allShopsProvider);
    final bannersAsync = ref.watch(
      bannersProvider(const BannerFilter(page: 'shops')),
    );
    final banners = bannersAsync.value ?? [];
    final nearbyShopsList = sortShopsByNearest(
      selectedCategory != null
          ? nearbyState.shops
                .where((s) => isShopInCategory(s, selectedCategory))
                .toList()
          : nearbyState.shops,
    );

    final exploreShopsList = sortShopsByNearest(
      selectedCategory != null
          ? exploreState.shops
                .where((s) => isShopInCategory(s, selectedCategory))
                .toList()
          : exploreState.shops,
    );

    final user = ref.watch(userProvider);
    final userLat = user?.location?.coordinates?.lat;
    final userLng = user?.location?.coordinates?.lng;

    return Scaffold(
      backgroundColor: kWhite,
      appBar: AppBar(
        leading: selectedCategory != null
            ? IconButton(
                icon: const Icon(Icons.arrow_back, color: Color(0xFF373737)),
                onPressed: () {
                  ref.read(selectedShopsCategoryProvider.notifier).state = null;
                  if (!GlobalVariables.isGuest) {
                    ref.read(shopsProvider.notifier).updateCategory(null);
                  }
                  ref.read(allShopsProvider.notifier).updateCategory(null);
                },
              )
            : null,
        title: Text(
          selectedCategory ?? 'Shops',
          style: kSubHeadingM.copyWith(color: const Color(0xFF373737)),
        ),
        backgroundColor: kWhite,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        child: RefreshIndicator(
          color: kPrimaryColor,
          onRefresh: () async {
            if (!GlobalVariables.isGuest) {
              ref.read(shopsProvider.notifier).refresh();
            }
            await ref.read(allShopsProvider.notifier).refresh();
          },
          child: CustomScrollView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    screenSize.responsivePadding(16),
                    screenSize.responsivePadding(16),
                    screenSize.responsivePadding(16),
                    screenSize.responsivePadding(8),
                  ),
                  child: Container(
                    height: screenSize.responsivePadding(54),
                    padding: EdgeInsets.symmetric(
                      horizontal: screenSize.responsivePadding(20),
                    ),
                    decoration: BoxDecoration(
                      color: kField,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.search,
                          color: Color(0xFF7D848D),
                          size: 24,
                        ),
                        SizedBox(width: screenSize.responsivePadding(12)),
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            focusNode: _searchFocusNode,
                            onTapOutside: (event) => _searchFocusNode.unfocus(),
                            onChanged: _onSearchChanged,
                            style: kSmallerTitleL.copyWith(color: kBlack),
                            decoration: InputDecoration(
                              hintText: "Search for 'shops'",
                              hintStyle: kSmallerTitleL.copyWith(
                                color: kBlack.withValues(alpha: .5),
                              ),
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (!GlobalVariables.isGuest) ...[
                SliverToBoxAdapter(
                  child: _sectionHeader('Shops Nearby', screenSize),
                ),
                if (nearbyState.isLoading)
                  SliverPadding(
                    padding: EdgeInsets.symmetric(
                      horizontal: screenSize.responsivePadding(16),
                    ),
                    sliver: SliverGrid(
                      delegate: SliverChildBuilderDelegate(
                        (_, _) => CardShimmers.shopCardShimmer(screenSize),
                        childCount: crossAxisCount * 2,
                      ),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        mainAxisSpacing: screenSize.responsivePadding(16),
                        crossAxisSpacing: screenSize.responsivePadding(16),
                        childAspectRatio: aspectRatio,
                      ),
                    ),
                  )
                else if (nearbyState.error != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: screenSize.responsivePadding(16),
                        vertical: screenSize.responsivePadding(8),
                      ),
                      child: Text(
                        'No nearby shops.',
                        style: kSmallerTitleL.copyWith(
                          color: kSecondaryTextColor,
                        ),
                      ),
                    ),
                  )
                else if (nearbyShopsList.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: screenSize.responsivePadding(16),
                        vertical: screenSize.responsivePadding(8),
                      ),
                      child: Text(
                        'No shops found near your location.',
                        style: kSmallerTitleL.copyWith(
                          color: kSecondaryTextColor,
                        ),
                      ),
                    ),
                  )
                else
                  ...buildPaginatedGridSliversWithBanners(
                    items: nearbyShopsList,
                    itemBuilder: (_, index, shop) => _buildShopCard(
                      shop,
                      index,
                      userLat,
                      userLng,
                      screenSize,
                    ),
                    banners: banners,
                    hasMore:
                        nearbyState.pagination != null &&
                        nearbyState.pagination!.page <
                            nearbyState.pagination!.pages,
                    screenSize: screenSize,
                    childAspectRatio: aspectRatio,
                    crossAxisCount: crossAxisCount,
                  ),
                SliverToBoxAdapter(
                  child: SizedBox(height: screenSize.responsivePadding(24)),
                ),
                SliverToBoxAdapter(
                  child: _sectionHeader('Explore More Shops', screenSize),
                ),
              ],
              if (exploreState.isLoading)
                SliverPadding(
                  padding: EdgeInsets.symmetric(
                    horizontal: screenSize.responsivePadding(16),
                  ),
                  sliver: SliverGrid(
                    delegate: SliverChildBuilderDelegate(
                      (_, _) => CardShimmers.shopCardShimmer(screenSize),
                      childCount: crossAxisCount * 2,
                    ),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      mainAxisSpacing: screenSize.responsivePadding(16),
                      crossAxisSpacing: screenSize.responsivePadding(16),
                      childAspectRatio: aspectRatio,
                    ),
                  ),
                )
              else if (exploreState.error != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(screenSize.responsivePadding(32)),
                    child: Center(
                      child: Text(
                        'No more shops to explore.',
                        style: kSmallerTitleL.copyWith(
                          color: kSecondaryTextColor,
                        ),
                      ),
                    ),
                  ),
                )
              else ...[
                () {
                  final nearbyIds = GlobalVariables.isGuest
                      ? const <String>{}
                      : nearbyShopsList
                            .map((s) => s.id)
                            .whereType<String>()
                            .toSet();
                  final exploreShops = exploreShopsList
                      .where((s) => !nearbyIds.contains(s.id))
                      .toList();
                  final exploreHasMore =
                      exploreState.pagination != null &&
                      exploreState.pagination!.page <
                          exploreState.pagination!.pages;

                  // Nearby already showed page-1 shops; keep fetching explore
                  // pages until unique shops appear or pagination ends.
                  if (exploreShops.isEmpty &&
                      exploreHasMore &&
                      !exploreState.isLoadingMore) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted) return;
                      ref.read(allShopsProvider.notifier).loadMore();
                    });
                  }

                  if (exploreShops.isEmpty) {
                    if (exploreHasMore || exploreState.isLoadingMore) {
                      return SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.all(
                            screenSize.responsivePadding(16),
                          ),
                          child: const Center(
                            child: LoadingAnimation(
                              loadingColor: kPrimaryColor,
                            ),
                          ),
                        ),
                      );
                    }
                    return SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.all(
                          screenSize.responsivePadding(32),
                        ),
                        child: Center(
                          child: Text(
                            'No more shops to explore.',
                            style: kSmallerTitleL.copyWith(
                              color: kSecondaryTextColor,
                            ),
                          ),
                        ),
                      ),
                    );
                  }

                  return SliverMainAxisGroup(
                    slivers: buildPaginatedGridSliversWithBanners(
                      items: exploreShops,
                      itemBuilder: (_, index, shop) => _buildShopCard(
                        shop,
                        index,
                        userLat,
                        userLng,
                        screenSize,
                      ),
                      banners: banners,
                      hasMore: exploreHasMore,
                      screenSize: screenSize,
                      childAspectRatio: aspectRatio,
                      bannerIndexOffset: nearbyShopsList.length ~/ 10,
                      crossAxisCount: crossAxisCount,
                    ),
                  );
                }(),
                if (exploreState.isLoadingMore)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(screenSize.responsivePadding(16)),
                      child: const Center(
                        child: LoadingAnimation(loadingColor: kPrimaryColor),
                      ),
                    ),
                  ),
                if (!GlobalVariables.isGuest && nearbyState.isLoadingMore)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(screenSize.responsivePadding(16)),
                      child: const Center(
                        child: LoadingAnimation(loadingColor: kPrimaryColor),
                      ),
                    ),
                  ),
              ],

              SliverToBoxAdapter(
                child: SizedBox(height: screenSize.responsivePadding(24)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader(String title, screenSize) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        screenSize.responsivePadding(16.0),
        screenSize.responsivePadding(8.0),
        screenSize.responsivePadding(16.0),
        screenSize.responsivePadding(12.0),
      ),
      child: Text(
        title,
        style: kBodyTitleM.copyWith(color: const Color(0xFF373737)),
      ),
    );
  }
}
