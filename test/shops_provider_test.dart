import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:setgo/src/data/models/user_model.dart';
import 'package:setgo/src/data/providers/api_provider.dart';
import 'package:setgo/src/data/providers/shops_provider.dart';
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

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final recorded = http.Request(request.method, request.url)
      ..headers.addAll(request.headers);
    requests.add(recorded);

    final body = jsonEncode({
      'success': true,
      'message': 'Success',
      'data': [],
      'pagination': {
        'page': 1,
        'limit': 20,
        'total': 0,
        'pages': 0,
        'hasMore': false,
      },
    });

    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(body)),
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
    'shopsProvider and allShopsProvider pass section, lat, lng, sortBy=distance, and search',
    () async {
      createContainer(storedUser: _userWithCoords(lat: 9.9312, lng: 76.2673));

      // Trigger user load + initial builds, then let async Future(() => getShops()) settle.
      container.read(userProvider);
      container.read(shopsProvider);
      container.read(allShopsProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      client.requests.clear();

      container.read(shopsProvider.notifier).updateSearch('trends');
      container.read(allShopsProvider.notifier).updateSearch('trends');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(client.requests, hasLength(2));

      final nearbyQuery = client.requests[0].url.queryParameters;
      expect(client.requests[0].url.path, '/api/mobile/shops');
      expect(nearbyQuery['lat'], '9.9312');
      expect(nearbyQuery['lng'], '76.2673');
      expect(nearbyQuery['search'], 'trends');
      expect(nearbyQuery['section'], 'nearby');
      expect(nearbyQuery['sortBy'], 'distance');

      final exploreQuery = client.requests[1].url.queryParameters;
      expect(client.requests[1].url.path, '/api/mobile/shops');
      expect(exploreQuery['lat'], '9.9312');
      expect(exploreQuery['lng'], '76.2673');
      expect(exploreQuery['search'], 'trends');
      expect(exploreQuery['section'], 'explore');
      expect(exploreQuery['sortBy'], 'distance');
    },
  );

  test(
    'allShopsProvider refetches with lat, lng, section=explore, and sortBy=distance once user coordinates load',
    () async {
      createContainer(storedUser: _userWithCoords(lat: 10.5276, lng: 76.2144));

      // Keep providers alive via listeners while userProvider loads asynchronously.
      final subUser = container.listen(userProvider, (_, _) {});
      final subExplore = container.listen(allShopsProvider, (_, _) {});

      await Future<void>.delayed(const Duration(milliseconds: 50));

      final withCoordsRequests = client.requests.where(
        (r) =>
            r.url.path == '/api/mobile/shops' &&
            r.url.queryParameters['section'] == 'explore' &&
            r.url.queryParameters['lat'] == '10.5276' &&
            r.url.queryParameters['lng'] == '76.2144' &&
            r.url.queryParameters['sortBy'] == 'distance',
      );

      expect(withCoordsRequests, isNotEmpty);

      subUser.close();
      subExplore.close();
    },
  );

  test(
    'without coordinates, allShopsProvider still sends section=explore while shopsProvider skips API call',
    () async {
      createContainer(storedUser: null);

      container.read(userProvider);
      container.read(shopsProvider);
      container.read(allShopsProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      client.requests.clear();

      container.read(shopsProvider.notifier).updateSearch('trends');
      container.read(allShopsProvider.notifier).updateSearch('trends');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(client.requests, hasLength(1));
      final exploreQuery = client.requests.single.url.queryParameters;
      expect(exploreQuery['section'], 'explore');
      expect(exploreQuery['search'], 'trends');
      expect(exploreQuery.containsKey('lat'), isFalse);
      expect(exploreQuery.containsKey('lng'), isFalse);
    },
  );
}
