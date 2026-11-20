import 'package:flutter_test/flutter_test.dart';
import 'package:setgo/src/data/models/service_model.dart';

void main() {
  group('ServiceModel durationMode', () {
    test('defaults to auto when durationMode is absent', () {
      final json = {
        'name': 'Regular Service',
        'price': 100,
        'durationMinutes': 30,
      };
      final service = ServiceModel.fromJson(json);
      expect(service.durationMode, 'auto');
      expect(service.isAutoDuration, isTrue);
      expect(service.isParallelDuration, isFalse);
      expect(service.isSequentialDuration, isFalse);
    });

    test('parses parallel mode correctly', () {
      final json = {
        'name': 'Mandhi Plate',
        'price': 250,
        'durationMinutes': 30,
        'durationMode': 'parallel',
      };
      final service = ServiceModel.fromJson(json);
      expect(service.durationMode, 'parallel');
      expect(service.isParallelDuration, isTrue);
      expect(service.isSequentialDuration, isFalse);
      expect(service.isAutoDuration, isFalse);
    });

    test('parses sequential mode correctly', () {
      final json = {
        'name': 'Haircut',
        'price': 200,
        'durationMinutes': 45,
        'durationMode': 'sequential',
      };
      final service = ServiceModel.fromJson(json);
      expect(service.durationMode, 'sequential');
      expect(service.isSequentialDuration, isTrue);
      expect(service.isParallelDuration, isFalse);
      expect(service.isAutoDuration, isFalse);
    });

    test('parses duration_mode snake_case correctly', () {
      final json = {
        'name': 'Cafe Dine-in',
        'duration_mode': 'parallel',
      };
      final service = ServiceModel.fromJson(json);
      expect(service.durationMode, 'parallel');
      expect(service.isParallelDuration, isTrue);
    });

    test('includes durationMode in toJson', () {
      const service = ServiceModel(
        name: 'Dining Table Buffet',
        durationMinutes: 60,
        durationMode: 'parallel',
      );
      final json = service.toJson();
      expect(json['durationMode'], 'parallel');
    });
  });

  group('BookingDurationHelper.isParallelSession', () {
    test('returns true when all services explicitly set to parallel', () {
      final s1 = ServiceModel.fromJson({
        'name': 'Special Dish 1',
        'durationMode': 'parallel',
        'durationMinutes': 30,
      });
      final s2 = ServiceModel.fromJson({
        'name': 'Special Dish 2',
        'durationMode': 'parallel',
        'durationMinutes': 30,
      });

      expect(
        BookingDurationHelper.isParallelSession(services: [s1, s2]),
        isTrue,
      );
    });

    test('returns false if any service explicitly specifies sequential', () {
      final s1 = ServiceModel.fromJson({
        'name': 'Meal',
        'durationMode': 'parallel',
        'durationMinutes': 30,
      });
      final s2 = ServiceModel.fromJson({
        'name': 'Massage',
        'durationMode': 'sequential',
        'durationMinutes': 45,
      });

      expect(
        BookingDurationHelper.isParallelSession(services: [s1, s2]),
        isFalse,
      );
    });

    test('returns true for table_booking requested type', () {
      final s1 = ServiceModel.fromJson({
        'name': 'Standard Service',
        'durationMinutes': 30,
      });

      expect(
        BookingDurationHelper.isParallelSession(
          services: [s1],
          requestedBookingType: 'table_booking',
        ),
        isTrue,
      );
    });

    test('returns true for table_booking bookingType on service', () {
      final s1 = ServiceModel.fromJson({
        'name': 'Table Reservation',
        'bookingType': 'table_booking',
        'durationMinutes': 30,
      });

      expect(
        BookingDurationHelper.isParallelSession(services: [s1]),
        isTrue,
      );
    });

    test('returns true when partner category has food keywords (e.g. restaurant/cafe)', () {
      final s1 = ServiceModel.fromJson({
        'name': 'Special item',
        'durationMinutes': 30,
      });

      expect(
        BookingDurationHelper.isParallelSession(
          services: [s1],
          partner: const ServicePartnerModel(name: 'Al-Reem', category: 'Restaurant & Dining'),
        ),
        isTrue,
      );
    });

    test('returns true when service name or category matches food keyword', () {
      final mandi = ServiceModel.fromJson({
        'name': 'Chicken Mandhi Full',
        'durationMinutes': 30,
      });
      final beefFry = ServiceModel.fromJson({
        'name': 'Beef Fry Quarter',
        'durationMinutes': 25,
      });

      expect(
        BookingDurationHelper.isParallelSession(services: [mandi, beefFry]),
        isTrue,
      );
    });

    test('returns false for salon & clinic services', () {
      final haircut = ServiceModel.fromJson({
        'name': 'Haircut & Styling',
        'category': 'Salon & Spa',
        'durationMinutes': 30,
        'totalTimeMinutes': 35,
      });
      final beard = ServiceModel.fromJson({
        'name': 'Beard Grooming',
        'category': 'Salon & Spa',
        'durationMinutes': 20,
        'totalTimeMinutes': 25,
      });

      expect(
        BookingDurationHelper.isParallelSession(
          services: [haircut, beard],
          partner: const ServicePartnerModel(name: 'Gentlemen Salon', category: 'Men Salon'),
        ),
        isFalse,
      );
    });
  });

  group('BookingDurationHelper.calculateDuration', () {
    test('restaurant order with multiple dishes occupies 1 slot (max duration)', () {
      // 5 food dishes ordered for dining
      final mandi = ServiceModel.fromJson({
        'name': 'Kuzhi Mandhi',
        'durationMinutes': 30,
        'totalTimeMinutes': 35,
      });
      final beefFry = ServiceModel.fromJson({
        'name': 'Beef Fry',
        'durationMinutes': 30,
        'totalTimeMinutes': 30,
      });
      final biriyani = ServiceModel.fromJson({
        'name': 'Dum Biryani',
        'durationMinutes': 45,
        'totalTimeMinutes': 50,
      });
      final limeJuice = ServiceModel.fromJson({
        'name': 'Fresh Lime Juice',
        'durationMinutes': 15,
        'totalTimeMinutes': 15,
      });
      final dessert = ServiceModel.fromJson({
        'name': 'Dessert Ice Cream',
        'durationMinutes': 15,
        'totalTimeMinutes': 15,
      });

      final total = BookingDurationHelper.calculateDuration(
        services: [mandi, beefFry, biriyani, limeJuice, dessert],
        categoryName: 'Restaurant',
      );

      // In 1-slot dining session, duration does NOT stack to 145 mins.
      // It occupies 1 dining slot: max(30, 45) = 45 mins!
      expect(total, 45);
    });

    test('sequential salon services stack durations back-to-back', () {
      final haircut = ServiceModel.fromJson({
        'name': 'Men Haircut',
        'category': 'Salon',
        'durationMinutes': 30,
        'totalTimeMinutes': 35,
      });
      final facial = ServiceModel.fromJson({
        'name': 'Gold Facial',
        'category': 'Salon',
        'durationMinutes': 60,
        'totalTimeMinutes': 65,
      });

      final total = BookingDurationHelper.calculateDuration(
        services: [haircut, facial],
        categoryName: 'Salon & Spa',
      );

      // Back-to-back sequential: 35 + 65 = 100 mins
      expect(total, 100);
    });

    test('prefers serverDuration when provided by slots engine API', () {
      final s1 = ServiceModel.fromJson({
        'name': 'Any Service',
        'durationMinutes': 30,
        'totalTimeMinutes': 30,
      });

      final total = BookingDurationHelper.calculateDuration(
        services: [s1],
        serverDuration: 60,
      );

      expect(total, 60);
    });
  });
}
