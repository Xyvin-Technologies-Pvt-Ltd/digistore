import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../models/product_model.dart';
import 'api_provider.dart';

class ShopProductsState {
  final List<ProductModel> products;
  final bool isLoading;
  final bool isLoadingMore;
  final String? error;
  final PaginationModel? pagination;
  final String searchQuery;

  const ShopProductsState({
    this.products = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.error,
    this.pagination,
    this.searchQuery = '',
  });

  ShopProductsState copyWith({
    List<ProductModel>? products,
    bool? isLoading,
    bool? isLoadingMore,
    String? Function()? error,
    PaginationModel? pagination,
    String? searchQuery,
  }) {
    return ShopProductsState(
      products: products ?? this.products,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      error: error != null ? error() : this.error,
      pagination: pagination ?? this.pagination,
      searchQuery: searchQuery ?? this.searchQuery,
    );
  }
}

class ShopProductsNotifier extends StateNotifier<ShopProductsState> {
  final Ref ref;
  final String shopId;

  ShopProductsNotifier(this.ref, this.shopId)
      : super(const ShopProductsState()) {
    if (shopId.isNotEmpty) {
      getProducts(page: 1);
    }
  }

  Future<void> getProducts({
    int page = 1,
    int limit = 20,
    String? search,
    bool isRefresh = false,
  }) async {
    if (shopId.isEmpty) return;
    final currentSearch = search ?? state.searchQuery;

    if (page == 1) {
      state = state.copyWith(
        isLoading: true,
        error: () => null,
        searchQuery: currentSearch,
        products: (search != null || isRefresh) ? [] : state.products,
      );
    } else {
      state = state.copyWith(isLoadingMore: true, error: () => null);
    }

    try {
      final api = ref.read(apiProvider);
      final queryParams = <String, String>{
        'page': page.toString(),
        'limit': limit.clamp(1, 100).toString(),
        'shuffle': 'false',
      };
      if (currentSearch.isNotEmpty) {
        queryParams['search'] = currentSearch;
      }

      final response = await api.get(
        '/shops/$shopId/products',
        queryParams: queryParams,
      );

      if (response.success && response.data != null) {
        final List<dynamic> data =
            response.data!['data'] as List<dynamic>? ?? [];
        final pagination = response.data!['pagination'] != null
            ? PaginationModel.fromJson(
                response.data!['pagination'] as Map<String, dynamic>,
              )
            : null;
        final newProducts = data
            .map((e) => ProductModel.fromJson(e as Map<String, dynamic>))
            .toList();

        if (page == 1) {
          state = state.copyWith(
            products: newProducts,
            pagination: pagination,
            isLoading: false,
          );
        } else {
          state = state.copyWith(
            products: [...state.products, ...newProducts],
            pagination: pagination,
            isLoadingMore: false,
          );
        }
      } else {
        state = state.copyWith(
          error: () => response.message ?? 'Failed to load products',
          isLoading: false,
          isLoadingMore: false,
        );
      }
    } catch (e) {
      state = state.copyWith(
        error: () => e.toString(),
        isLoading: false,
        isLoadingMore: false,
      );
    }
  }

  Future<void> loadMore() async {
    if (state.isLoading || state.isLoadingMore || state.pagination == null) return;
    if (state.pagination!.page >= state.pagination!.pages) return;
    await getProducts(page: state.pagination!.page + 1);
  }

  Future<void> refresh() async {
    await getProducts(page: 1, isRefresh: true);
  }

  void updateSearch(String query) {
    final trimmed = query.trim();
    if (state.searchQuery == trimmed) return;
    getProducts(page: 1, search: trimmed);
  }
}

final paginatedShopProductsProvider = StateNotifierProvider.family<
    ShopProductsNotifier, ShopProductsState, String>((ref, shopId) {
  return ShopProductsNotifier(ref, shopId);
});
