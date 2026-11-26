import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:setgo/src/data/models/user_model.dart';
import 'package:setgo/src/data/providers/api_provider.dart';
import 'package:setgo/src/data/providers/offers_provider.dart';
import 'package:setgo/src/data/providers/user_provider.dart';
import 'package:setgo/src/data/services/secure_storage_service.dart';

class _FakeSecureStorageService extends SecureStorageService {
  _FakeSecureStorageService({this.storedUser});

  final UserModel? storedUser;

  @override
  Future<String?> getBearerToken() async => 'fake_token';

  @override
  Future<UserModel?> getUserData() async => storedUser;
}

class _RecordingClient extends http.BaseClient {
  final List<http.Request> requests = [];
  final List<Object> _queuedBodies = [];

  void enqueueBody(Object body) {
    _queuedBodies.add(body);
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final recorded = http.Request(request.method, request.url)
      ..headers.addAll(request.headers);
    requests.add(recorded);

    final body = _queuedBodies.isNotEmpty
        ? _queuedBodies.removeAt(0)
        : {
            'success': true,
            'message': 'Success',
            'data': <dynamic>[],
            'pagination': {
              'page': 1,
              'limit': 20,
              'total': 0,
              'pages': 1,
              'hasMore': false,
            },
          };

    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(jsonEncode(body))),
      200,
      headers: {'content-type': 'application/json'},
      request: request,
    );
  }
}

UserModel _userWithCoords({required double lat, required double lng}) {
  return UserModel(
    id: 'u1',
    location: LocationModel(
      district: 'Ernakulam',
      localBody: 'Kochi',
      coordinates: CoordinatesModel(coordinates: [lng, lat]),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _RecordingClient client;
  late ProviderContainer container;

  void createContainer({UserModel? storedUser}) {
    client = _RecordingClient();
    final storage = _FakeSecureStorageService(storedUser: storedUser);
    final api = ApiProvider(
      baseUrl: 'https://api-deals.setgoinnovations.com/api/mobile',
      secureStorage: storage,
      client: client,
    );

    container = ProviderContainer(
      overrides: [
        apiProvider.overrideWithValue(api),
        secureStorageServiceProvider.overrideWithValue(storage),
      ],
    );
  }

  tearDown(() {
    container.dispose();
  });

  test(
    'offers search queries both nearby and explore without section param and splits results by 25km radius',
    () async {
      createContainer(storedUser: _userWithCoords(lat: 9.9312, lng: 76.2673));

      final subUser = container.listen(userProvider, (_, _) {});
      final subOffers = container.listen(offersProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 50));

      client.requests.clear();

      final searchPayload = {
        'success': true,
        'message': 'Success',
        'data': [
          {'_id': 'near_1', 'title': 'Trends Near', 'distance': 4.2},
          {'_id': 'far_1', 'title': 'Trends Far', 'distance': 82.5},
          {'_id': 'far_no_dist', 'title': 'Trends Online'},
        ],
        'pagination': {
          'page': 1,
          'limit': 20,
          'total': 3,
          'pages': 1,
          'hasMore': false,
        },
      };

      // First response is for nearby fetchOffers, second is for fetchExploreOffers.
      client.enqueueBody(searchPayload);
      client.enqueueBody(searchPayload);

      await container
          .read(offersProvider.notifier)
          .fetchOffers(categoryId: 'cat1', search: 'trends', isRefresh: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(client.requests, hasLength(2));

      final nearbyQuery = client.requests[0].url.queryParameters;
      expect(client.requests[0].url.path, '/api/mobile/offers');
      expect(nearbyQuery['lat'], '9.9312');
      expect(nearbyQuery['lng'], '76.2673');
      expect(nearbyQuery['search'], 'trends');
      expect(nearbyQuery['category'], 'cat1');
      expect(nearbyQuery.containsKey('section'), isFalse);

      final exploreQuery = client.requests[1].url.queryParameters;
      expect(client.requests[1].url.path, '/api/mobile/offers');
      expect(exploreQuery['lat'], '9.9312');
      expect(exploreQuery['lng'], '76.2673');
      expect(exploreQuery['search'], 'trends');
      expect(exploreQuery['category'], 'cat1');
      expect(exploreQuery['sortBy'], 'relevance');
      expect(exploreQuery.containsKey('section'), isFalse);

      final state = container.read(offersProvider);
      expect(state.offers.map((o) => o.id).toList(), ['near_1']);
      expect(
        state.exploreOffers.map((o) => o.id).toList(),
        ['far_1', 'far_no_dist'],
      );

      subUser.close();
      subOffers.close();
    },
  );

  test(
    'updateSearch preserves currentCategoryId and forwards search to both calls',
    () async {
      createContainer(storedUser: _userWithCoords(lat: 9.9312, lng: 76.2673));

      final subUser = container.listen(userProvider, (_, _) {});
      final subOffers = container.listen(offersProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 50));

      await container
          .read(offersProvider.notifier)
          .fetchOffers(categoryId: 'cat_food', isRefresh: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      client.requests.clear();
      container.read(offersProvider.notifier).updateSearch('pizza');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(client.requests, hasLength(2));
      expect(client.requests[0].url.queryParameters['category'], 'cat_food');
      expect(client.requests[0].url.queryParameters['search'], 'pizza');
      expect(client.requests[1].url.queryParameters['category'], 'cat_food');
      expect(client.requests[1].url.queryParameters['search'], 'pizza');

      subUser.close();
      subOffers.close();
    },
  );
}
