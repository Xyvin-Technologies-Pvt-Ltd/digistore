import '../utils/name_case.dart';

class ServicePartnerModel {
  final String? id;
  final String? name;
  final String? category;
  final String? logo;
  final String? phone;
  final String? addressLine1;
  final String? city;
  final List<double>? coordinates;
  final String? businessMode;
  final double rating;

  const ServicePartnerModel({
    this.id,
    this.name,
    this.category,
    this.logo,
    this.phone,
    this.addressLine1,
    this.city,
    this.coordinates,
    this.businessMode,
    this.rating = 0,
  });

  factory ServicePartnerModel.fromJson(Map<String, dynamic> json) {
    List<double>? coords;
    final rawAddress = json['address'];
    String? addr1;
    String? cityName;

    if (rawAddress is Map) {
      addr1 =
          rawAddress['addressLine1']?.toString() ??
          rawAddress['address']?.toString() ??
          rawAddress['street']?.toString();
      cityName = rawAddress['city']?.toString();
      if (rawAddress['coordinates'] is List) {
        coords = (rawAddress['coordinates'] as List)
            .whereType<num>()
            .map((e) => e.toDouble())
            .toList();
      }
    } else if (rawAddress is String) {
      addr1 = rawAddress;
    } else if (json['businessDetails'] is Map) {
      final bd = json['businessDetails'] as Map;
      addr1 = bd['address']?.toString() ?? bd['addressLine1']?.toString();
      cityName = bd['city']?.toString();
    }

    String? logoUrl =
        json['logo']?.toString() ??
        json['image']?.toString() ??
        json['shopLogo']?.toString();
    if (logoUrl == null && json['businessInfo'] is Map) {
      logoUrl = json['businessInfo']['businessLogo']?.toString();
    }

    String? partnerName =
        json['name']?.toString() ??
        json['shopName']?.toString() ??
        json['businessName']?.toString();
    if (partnerName == null && json['businessDetails'] is Map) {
      partnerName = json['businessDetails']['businessName']?.toString();
    }

    double rat = 0;
    if (json['rating'] is num) {
      rat = (json['rating'] as num).toDouble();
    } else if (json['rating'] != null) {
      rat = double.tryParse(json['rating'].toString()) ?? 0;
    }

    return ServicePartnerModel(
      id: (json['_id'] ?? json['id'])?.toString(),
      name: NameCase.maybe(partnerName),
      category: NameCase.maybe(json['category']?.toString()),
      logo: logoUrl,
      phone: json['phone']?.toString(),
      addressLine1: addr1,
      city: NameCase.maybe(cityName),
      coordinates: coords,
      businessMode: json['businessMode']?.toString(),
      rating: rat,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      '_id': id,
      'name': name,
      'category': category,
      'logo': logo,
      'phone': phone,
      'address': {
        'addressLine1': addressLine1,
        'city': city,
        'coordinates': coordinates,
      },
      'businessMode': businessMode,
      'rating': rating,
    };
  }
}

class ServiceAddOnModel {
  final String? id;
  final String name;
  final double price;
  final int durationMinutes;

  const ServiceAddOnModel({
    this.id,
    required this.name,
    required this.price,
    this.durationMinutes = 0,
  });

  factory ServiceAddOnModel.fromJson(Map<String, dynamic> json) {
    double p = 0.0;
    if (json['price'] is num) {
      p = (json['price'] as num).toDouble();
    } else if (json['price'] != null) {
      p =
          double.tryParse(
            json['price'].toString().replaceAll(RegExp(r'[^0-9.]'), ''),
          ) ??
          0.0;
    }

    int dur = 0;
    final rawDur =
        json['durationMinutes'] ?? json['duration'] ?? json['duration_minutes'];
    if (rawDur is num) {
      dur = rawDur.toInt();
    } else if (rawDur != null) {
      final m = RegExp(r'\d+').firstMatch(rawDur.toString());
      if (m != null) dur = int.tryParse(m.group(0)!) ?? 0;
    }

    return ServiceAddOnModel(
      id: (json['_id'] ?? json['id'])?.toString(),
      name: (json['name'] ?? json['title'] ?? 'Add-on').toString(),
      price: p,
      durationMinutes: dur,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      '_id': id,
      'name': name,
      'price': price,
      'durationMinutes': durationMinutes,
    };
  }
}

class ServiceModel {
  final String? id;
  final String? partnerId;
  final String name;
  final String? category;
  final String? categoryId;
  final String? categoryName;
  final String? subCategory;
  final List<String> tags;
  final String? description;
  final double originalPrice;
  final double effectivePrice;
  final bool hasOffer;
  final String? offerType;
  final double? offerValue;
  final double? offerPrice;
  final double? savings;
  final int durationMinutes;
  final int bufferMinutes;
  final int totalTimeMinutes;
  final String bookingType;

  /// Slot duration mode: 'auto' | 'parallel' | 'sequential'.
  /// In 'parallel' mode (1 Slot Dining), multiple ordered items/portions share 1 slot.
  final String durationMode;
  final int maxConcurrentGuests;
  final String spaceLabel;
  final List<String> availableDays;
  final bool hasCustomHours;
  final String? customStartTime;
  final String? customEndTime;
  final List<String> images;
  final List<ServiceAddOnModel> addOns;
  final ServicePartnerModel? partner;
  final bool isActive;
  final double rating;
  final int reviewsCount;

  /// GST slab % applied on the taxable (effective) amount. Backend default: 5.
  final double gstPercent;

  /// Optional server-computed GST breakdown (preferred when present).
  final double? gstAmount;
  final double? priceWithGst;
  final double? gstAddedOriginalPrice;
  final double? gstAddedOfferPrice;

  /// Portions & size variants (mirrors product variants).
  final bool hasVariants;
  final List<Map<String, dynamic>> variants;

  /// Per-day custom schedule used when hasCustomHours + daily mode.
  final List<Map<String, dynamic>> dailyCustomSlots;

  /// When true, customers must pay online while booking (cannot pay at venue).
  final bool advancePaymentRequired;

  const ServiceModel({
    this.id,
    this.partnerId,
    required this.name,
    this.category,
    this.categoryId,
    this.categoryName,
    this.subCategory,
    this.tags = const [],
    this.description,
    this.originalPrice = 0.0,
    this.effectivePrice = 0.0,
    this.hasOffer = false,
    this.offerType,
    this.offerValue,
    this.offerPrice,
    this.savings,
    this.durationMinutes = 30,
    this.bufferMinutes = 0,
    this.totalTimeMinutes = 30,
    this.bookingType = 'appointment',
    this.durationMode = 'auto',
    this.maxConcurrentGuests = 1,
    this.spaceLabel = 'Chairs',
    this.availableDays = const [
      'monday',
      'tuesday',
      'wednesday',
      'thursday',
      'friday',
      'saturday',
      'sunday',
    ],
    this.hasCustomHours = false,
    this.customStartTime,
    this.customEndTime,
    this.images = const [],
    this.addOns = const [],
    this.partner,
    this.isActive = true,
    this.rating = 0,
    this.reviewsCount = 0,
    this.gstPercent = 5.0,
    this.gstAmount,
    this.priceWithGst,
    this.gstAddedOriginalPrice,
    this.gstAddedOfferPrice,
    this.hasVariants = false,
    this.variants = const [],
    this.dailyCustomSlots = const [],
    this.advancePaymentRequired = false,
  });

  /// Best display price (ex-GST): effectivePrice → offerPrice → originalPrice.
  double? get displayPrice {
    if (effectivePrice > 0) return effectivePrice;
    if (hasOffer && offerPrice != null && offerPrice! > 0) return offerPrice;
    return originalPrice > 0 ? originalPrice : null;
  }

  bool get showStrikeThrough {
    final base = originalPrice;
    final sale = displayPrice ?? 0;
    return hasOffer && base > 0 && sale > 0 && sale < base;
  }

  double get taxableAmount => displayPrice ?? 0;

  double get cgstRate => double.parse((gstPercent / 2).toStringAsFixed(2));

  double get sgstRate => cgstRate;

  double get computedCgstAmount =>
      double.parse(((taxableAmount * cgstRate) / 100).toStringAsFixed(2));

  double get computedSgstAmount =>
      double.parse(((taxableAmount * sgstRate) / 100).toStringAsFixed(2));

  /// Total GST on the taxable amount (server value when available).
  double get totalGstAmount {
    if (gstAmount != null) return gstAmount!;
    return double.parse(
      (computedCgstAmount + computedSgstAmount).toStringAsFixed(2),
    );
  }

  /// Customer-facing payable amount (effective + GST).
  double get payablePrice {
    if (priceWithGst != null && priceWithGst! > 0) return priceWithGst!;
    return double.parse((taxableAmount + totalGstAmount).toStringAsFixed(2));
  }

  /// Original (MRP) with GST — used for strike-through on GST-inclusive UI.
  double get originalPayablePrice {
    if (gstAddedOriginalPrice != null && gstAddedOriginalPrice! > 0) {
      return gstAddedOriginalPrice!;
    }
    if (originalPrice <= 0) return 0;
    return double.parse(
      (originalPrice * (1 + gstPercent / 100)).toStringAsFixed(2),
    );
  }

  bool get showGstStrikeThrough {
    final sale = payablePrice;
    final base = originalPayablePrice;
    return hasOffer && base > 0 && sale > 0 && sale < base;
  }

  bool get isParallelDuration => durationMode.toLowerCase() == 'parallel';
  bool get isSequentialDuration => durationMode.toLowerCase() == 'sequential';
  bool get isAutoDuration => durationMode.toLowerCase() == 'auto';

  factory ServiceModel.fromJson(Map<String, dynamic> json) {
    final rawPartner =
        json['partner'] ??
        json['partnerId'] ??
        json['partner_id'] ??
        json['shop'] ??
        json['store'];
    ServicePartnerModel? partnerModel;
    String? partnerIdStr;

    if (rawPartner is Map<String, dynamic>) {
      partnerModel = ServicePartnerModel.fromJson(rawPartner);
      partnerIdStr = partnerModel.id;
    } else if (rawPartner is Map) {
      partnerModel = ServicePartnerModel.fromJson(
        Map<String, dynamic>.from(rawPartner),
      );
      partnerIdStr = partnerModel.id;
    } else if (rawPartner is String) {
      partnerIdStr = rawPartner;
    }

    double parseDouble(dynamic v, [double def = 0.0]) {
      if (v == null) return def;
      if (v is num) return v.toDouble();
      final s = v.toString().replaceAll(RegExp(r'[^0-9.]'), '');
      return double.tryParse(s) ?? def;
    }

    int parseInt(dynamic v, [int def = 0]) {
      if (v == null) return def;
      if (v is num) return v.toInt();
      final m = RegExp(r'\d+').firstMatch(v.toString());
      return m != null ? int.tryParse(m.group(0)!) ?? def : def;
    }

    final origPrice = parseDouble(
      json['originalPrice'] ?? json['price'] ?? json['mrp'],
    );
    final offPrice = json['offerPrice'] != null
        ? parseDouble(json['offerPrice'])
        : (json['discountPrice'] != null
              ? parseDouble(json['discountPrice'])
              : null);
    final effPrice = parseDouble(
      json['effectivePrice'] ?? offPrice ?? origPrice,
    );
    final hasOff =
        json['hasOffer'] == true || (offPrice != null && offPrice < origPrice);

    List<String> imgList = [];
    if (json['images'] is List) {
      for (var img in json['images'] as List) {
        if (img is String && img.isNotEmpty) {
          imgList.add(img);
        } else if (img is Map && img['url'] != null) {
          imgList.add(img['url'].toString());
        }
      }
    } else if (json['image'] is String &&
        (json['image'] as String).isNotEmpty) {
      imgList.add(json['image'].toString());
    } else if (json['imageUrl'] is String &&
        (json['imageUrl'] as String).isNotEmpty) {
      imgList.add(json['imageUrl'].toString());
    } else if (json['bannerImage'] is String &&
        (json['bannerImage'] as String).isNotEmpty) {
      imgList.add(json['bannerImage'].toString());
    }

    List<String> daysList = [];
    if (json['availableDays'] is List) {
      daysList = (json['availableDays'] as List)
          .map((e) => e.toString().toLowerCase())
          .toList();
    } else {
      daysList = [
        'monday',
        'tuesday',
        'wednesday',
        'thursday',
        'friday',
        'saturday',
        'sunday',
      ];
    }

    final catId = json['categoryId']?.toString();
    final catNameExplicit = json['categoryName']?.toString();
    final subCat = json['subCategory']?.toString();

    String? catName;
    final rawCat =
        json['category'] ?? json['categoryName'] ?? json['categoryId'];
    if (rawCat is Map) {
      catName =
          (rawCat['name'] ??
                  rawCat['category'] ??
                  rawCat['title'] ??
                  rawCat['_id'])
              ?.toString();
    } else if (rawCat != null) {
      catName = rawCat.toString();
    }
    catName = catNameExplicit ?? catName;

    List<String> tagsList = [];
    if (json['tags'] is List) {
      for (var t in json['tags'] as List) {
        if (t != null && t.toString().isNotEmpty) {
          tagsList.add(t.toString());
        }
      }
    }

    final rawAddons =
        json['addOns'] ??
        json['addons'] ??
        json['extras'] ??
        json['subServices'];
    List<ServiceAddOnModel> addOnsList = [];
    if (rawAddons is List) {
      for (var a in rawAddons) {
        if (a is Map) {
          addOnsList.add(
            ServiceAddOnModel.fromJson(Map<String, dynamic>.from(a)),
          );
        }
      }
    }

    final dur = parseInt(
      json['durationMinutes'] ??
          json['duration'] ??
          json['timeMinutes'] ??
          json['duration_minutes'],
      30,
    );
    final buf = parseInt(
      json['bufferMinutes'] ?? json['buffer'] ?? json['buffer_minutes'],
      0,
    );

    // Variants
    bool hasVars = json['hasVariants'] == true;
    List<Map<String, dynamic>> variantsList = [];
    final rawVars = json['variants'];
    if (rawVars is List) {
      for (final v in rawVars) {
        if (v is Map) {
          variantsList.add(Map<String, dynamic>.from(v));
        }
      }
    }

    // Per-day custom slots
    List<Map<String, dynamic>> dailySlotsList = [];
    final rawSlots = json['dailyCustomSlots'];
    if (rawSlots is List) {
      for (final s in rawSlots) {
        if (s is Map) {
          dailySlotsList.add(Map<String, dynamic>.from(s));
        }
      }
    }

    final gstPct = parseDouble(
      json['gstPercent'] ?? json['gstRate'] ?? 5.0,
      5.0,
    ).clamp(0.0, 28.0);

    final parsedGstAmount = json['gstAmount'] != null
        ? parseDouble(json['gstAmount'] ?? json['totalGstAmount'])
        : (json['totalGstAmount'] != null
              ? parseDouble(json['totalGstAmount'])
              : null);

    final parsedPriceWithGst = json['priceWithGst'] != null
        ? parseDouble(
            json['priceWithGst'] ??
                json['totalWithGst'] ??
                json['gstAddedPrice'] ??
                json['taxInclusivePrice'],
          )
        : (json['gstAddedPrice'] != null
              ? parseDouble(json['gstAddedPrice'])
              : (json['totalWithGst'] != null
                    ? parseDouble(json['totalWithGst'])
                    : null));

    return ServiceModel(
      id: (json['_id'] ?? json['id'])?.toString(),
      partnerId: partnerIdStr,
      name: (json['name'] ?? json['title'] ?? json['serviceName'] ?? 'Service')
          .toString(),
      category: catName,
      categoryId: catId,
      categoryName: catNameExplicit ?? catName,
      subCategory: subCat,
      tags: tagsList,
      description: json['description']?.toString() ?? json['desc']?.toString(),
      originalPrice: origPrice,
      effectivePrice: effPrice,
      hasOffer: hasOff,
      offerType: json['offerType']?.toString(),
      offerValue: json['offerValue'] != null
          ? parseDouble(json['offerValue'])
          : null,
      offerPrice: offPrice,
      savings: json['savings'] != null
          ? parseDouble(json['savings'])
          : (origPrice > effPrice ? origPrice - effPrice : 0),
      durationMinutes: dur > 0 ? dur : 30,
      bufferMinutes: buf,
      totalTimeMinutes: parseInt(json['totalTimeMinutes'], dur + buf),
      bookingType: json['bookingType']?.toString() ?? 'appointment',
      durationMode: (json['durationMode'] ?? json['duration_mode'])
              ?.toString()
              .toLowerCase() ??
          'auto',
      maxConcurrentGuests: parseInt(
        json['maxConcurrentGuests'] ?? json['capacity'],
        1,
      ),
      spaceLabel: json['spaceLabel']?.toString() ?? 'Chairs',
      availableDays: daysList,
      hasCustomHours: json['hasCustomHours'] == true,
      customStartTime: json['customStartTime']?.toString(),
      customEndTime: json['customEndTime']?.toString(),
      images: imgList,
      addOns: addOnsList,
      partner: partnerModel,
      isActive: json['isActive'] != false,
      rating: parseDouble(json['rating'] ?? json['avgRating'] ?? 0, 0),
      reviewsCount: parseInt(json['reviewsCount'] ?? json['totalReviews'], 0),
      gstPercent: gstPct.toDouble(),
      gstAmount: parsedGstAmount,
      priceWithGst: parsedPriceWithGst,
      gstAddedOriginalPrice: json['gstAddedOriginalPrice'] != null
          ? parseDouble(json['gstAddedOriginalPrice'])
          : null,
      gstAddedOfferPrice: json['gstAddedOfferPrice'] != null
          ? parseDouble(json['gstAddedOfferPrice'])
          : null,
      hasVariants: hasVars,
      variants: variantsList,
      dailyCustomSlots: dailySlotsList,
      advancePaymentRequired: json['advancePaymentRequired'] == true,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      '_id': id,
      'partnerId': partnerId,
      'name': name,
      'category': category,
      'categoryId': categoryId,
      'categoryName': categoryName ?? category,
      'subCategory': subCategory,
      'tags': tags,
      'description': description,
      'price': originalPrice,
      'originalPrice': originalPrice,
      'effectivePrice': effectivePrice,
      'hasOffer': hasOffer,
      'offerType': offerType,
      'offerValue': offerValue,
      'offerPrice': offerPrice,
      'durationMinutes': durationMinutes,
      'bufferMinutes': bufferMinutes,
      'totalTimeMinutes': totalTimeMinutes,
      'bookingType': bookingType,
      'durationMode': durationMode,
      'maxConcurrentGuests': maxConcurrentGuests,
      'spaceLabel': spaceLabel,
      'availableDays': availableDays,
      'hasCustomHours': hasCustomHours,
      'customStartTime': customStartTime,
      'customEndTime': customEndTime,
      'images': images,
      'addOns': addOns.map((e) => e.toJson()).toList(),
      'isActive': isActive,
      'gstPercent': gstPercent,
      'gstAmount': totalGstAmount,
      'priceWithGst': payablePrice,
      'gstAddedOriginalPrice': originalPayablePrice,
      'hasVariants': hasVariants,
      'variants': variants,
      'dailyCustomSlots': dailyCustomSlots,
      'advancePaymentRequired': advancePaymentRequired,
    };
  }
}

/// Helper for calculating customer booking duration and parallel vs sequential modes,
/// matching backend `slotEngine.helper.js` (`resolveBookingDurationAndType`).
class BookingDurationHelper {
  static const List<String> foodKeywords = [
    'restaurant',
    'cafe',
    'café',
    'food',
    'dining',
    'dine',
    'bakery',
    'bistro',
    'eatery',
    'canteen',
    'beverage',
    'fast food',
    'hotel',
    'sweets',
    'juice',
    'kitchen',
    'catering',
    'mandi',
    'mandhi',
    'biriyani',
    'biryani',
    'beef',
    'chicken',
    'meat',
    'curry',
    'fry',
    'rice',
    'meal',
    'snack',
    'tea',
    'coffee',
    'shawarma',
    'burger',
    'pizza',
    'dessert',
    'non veg',
    'veg',
  ];

  /// Checks whether a booking with the given services represents a parallel session
  /// (e.g. food/dining items served together occupying 1 table slot) vs sequential
  /// (e.g. salon/spa back-to-back services).
  static bool isParallelSession({
    required List<ServiceModel> services,
    ServicePartnerModel? partner,
    String? categoryName,
    String? requestedBookingType,
  }) {
    if (services.isEmpty) return false;

    // 1. Explicit service-level durationMode override (configured in Service Form)
    final explicitModes = services
        .map((s) => s.durationMode.toLowerCase())
        .where((m) => m == 'parallel' || m == 'sequential')
        .toList();
    if (explicitModes.isNotEmpty) {
      if (explicitModes.every((m) => m == 'parallel')) return true;
      if (explicitModes.contains('sequential')) return false;
    }

    // 2. Explicit booking type
    if (requestedBookingType == 'table_booking') return true;
    if (services.any((s) => s.bookingType == 'table_booking')) return true;

    // 3. Category / Business Type keyword matching
    final pCat = (categoryName ?? partner?.category ?? '').toLowerCase();
    if (foodKeywords.any((kw) => pCat.contains(kw))) {
      return true;
    }

    // 4. Check services names and categories directly (e.g. Mandhi, Beef Fry, Biriyani)
    final hasFoodService = services.any((s) {
      final sName = s.name.toLowerCase();
      final sCat = (s.categoryName ?? s.category ?? '').toLowerCase();
      return foodKeywords.any((kw) => sName.contains(kw) || sCat.contains(kw));
    });
    if (hasFoodService) return true;

    return false;
  }

  /// Calculates total session duration in minutes.
  /// - If [serverDuration] is available (> 0), it is preferred as source of truth.
  /// - If parallel session (dining/restaurant): takes max(30, max(itemDurations)).
  /// - If sequential session (salon/spa): sums durations of all services.
  static int calculateDuration({
    required List<ServiceModel> services,
    ServicePartnerModel? partner,
    String? categoryName,
    String? requestedBookingType,
    int? serverDuration,
  }) {
    if (serverDuration != null && serverDuration > 0) {
      return serverDuration;
    }
    if (services.isEmpty) return 30;

    final isParallel = isParallelSession(
      services: services,
      partner: partner,
      categoryName: categoryName,
      requestedBookingType: requestedBookingType,
    );

    if (isParallel) {
      int maxDur = 30;
      for (final s in services) {
        final d = s.durationMinutes > 0 ? s.durationMinutes : 30;
        if (d > maxDur) maxDur = d;
      }
      return maxDur;
    } else {
      return services.fold<int>(0, (sum, s) => sum + s.totalTimeMinutes);
    }
  }
}

class TimeSlotModel {
  final String startTime;
  final String endTime;
  final bool available;
  final bool isPast;
  final bool isBlocked;
  final int remainingCapacity;
  final int totalCapacity;
  final String? reason;

  const TimeSlotModel({
    required this.startTime,
    required this.endTime,
    this.available = true,
    this.isPast = false,
    this.isBlocked = false,
    this.remainingCapacity = 1,
    this.totalCapacity = 1,
    this.reason,
  });

  /// Whether a customer can still book this slot.
  bool get isBookable => available && !isPast && !isBlocked;

  factory TimeSlotModel.fromJson(Map<String, dynamic> json) {
    final isPast = json['isPast'] as bool? ?? false;
    final isBlocked = json['isBlocked'] as bool? ?? false;
    final available = json['available'] as bool? ?? true;
    return TimeSlotModel(
      startTime: json['startTime']?.toString() ?? '',
      endTime: json['endTime']?.toString() ?? '',
      // Treat past/blocked as unavailable even if a stale payload flips `available`.
      available: available && !isPast && !isBlocked,
      isPast: isPast,
      isBlocked: isBlocked,
      remainingCapacity: (json['remainingCapacity'] as num?)?.toInt() ?? 1,
      totalCapacity: (json['totalCapacity'] as num?)?.toInt() ?? 1,
      reason: json['reason']?.toString(),
    );
  }
}

class SlotsResponseModel {
  final ServicePartnerModel? partner;
  final String date;
  final int requiredDurationMinutes;
  final bool isPartnerOpen;
  final int availableSlotsCount;
  final List<TimeSlotModel> slots;

  const SlotsResponseModel({
    this.partner,
    required this.date,
    this.requiredDurationMinutes = 30,
    this.isPartnerOpen = true,
    this.availableSlotsCount = 0,
    this.slots = const [],
  });

  factory SlotsResponseModel.fromJson(Map<String, dynamic> json) {
    return SlotsResponseModel(
      partner: json['partner'] != null
          ? ServicePartnerModel.fromJson(
              Map<String, dynamic>.from(json['partner']),
            )
          : null,
      date: json['date']?.toString() ?? '',
      requiredDurationMinutes:
          (json['requiredDurationMinutes'] as num?)?.toInt() ?? 30,
      isPartnerOpen: json['isPartnerOpen'] as bool? ?? true,
      availableSlotsCount: (json['availableSlotsCount'] as num?)?.toInt() ?? 0,
      slots: json['slots'] is List
          ? (json['slots'] as List)
                .map(
                  (e) => TimeSlotModel.fromJson(Map<String, dynamic>.from(e)),
                )
                .toList()
          : [],
    );
  }
}

class CustomerDetailsModel {
  final String name;
  final String phone;
  final String? notes;
  final String? email;
  final String? avatar;

  const CustomerDetailsModel({
    required this.name,
    required this.phone,
    this.notes,
    this.email,
    this.avatar,
  });

  factory CustomerDetailsModel.fromJson(Map<String, dynamic> json) {
    return CustomerDetailsModel(
      name: NameCase.toTitleCase(json['name']?.toString() ?? ''),
      phone: json['phone']?.toString() ?? '',
      notes: json['notes']?.toString(),
      email: json['email']?.toString(),
      avatar: (json['avatar'] ?? json['profilePicture'] ?? json['image'])
          ?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'phone': phone,
      if (notes != null) 'notes': notes,
      if (email != null) 'email': email,
      if (avatar != null) 'avatar': avatar,
    };
  }
}

class BookingModel {
  String get bookingDate => date;
  String get startTime => timeSlot;
  CustomerDetailsModel? get customerDetails => customer;
  List<String> get services => serviceNames.isNotEmpty
      ? serviceNames
      : (service != null ? [service!.name] : []);
  final String id;
  final String bookingNumber;
  final String tokenNumber;
  final String? partnerId;
  final String? customerId;
  final ServicePartnerModel? partner;
  final ServiceModel? service;
  final List<String> serviceNames;
  final List<ServiceAddOnModel> selectedAddOns;
  final String date;
  final String timeSlot;
  final String endTime;
  final int durationMinutes;
  final double totalAmount;
  final double basePrice;
  final double discountAmount;
  final double taxes;
  final String status;
  final String paymentStatus;
  final String paymentMethod;
  final bool canRedeem;
  final double redeemAmount;
  final String? redemptionId;
  final int pointsEarned;
  final CustomerDetailsModel? customer;
  final String? notes;
  final DateTime? createdAt;

  bool get isPayAtVenue =>
      paymentMethod.toLowerCase() == 'pay_at_venue' ||
      paymentStatus.toUpperCase() == 'PAY_AT_VENUE';

  const BookingModel({
    required this.id,
    this.bookingNumber = '',
    required this.tokenNumber,
    this.partnerId,
    this.customerId,
    this.partner,
    this.service,
    this.serviceNames = const [],
    this.selectedAddOns = const [],
    required this.date,
    required this.timeSlot,
    this.endTime = '',
    this.durationMinutes = 30,
    this.totalAmount = 0.0,
    this.basePrice = 0.0,
    this.discountAmount = 0.0,
    this.taxes = 0.0,
    this.status = 'PENDING',
    this.paymentStatus = 'PAY_AT_STORE',
    this.paymentMethod = 'online',
    this.canRedeem = false,
    this.redeemAmount = 0.0,
    this.redemptionId,
    this.pointsEarned = 0,
    this.customer,
    this.notes,
    this.createdAt,
  });

  factory BookingModel.fromJson(Map<String, dynamic> json) {
    ServiceModel? serviceObj;
    if (json['service'] is Map) {
      serviceObj = ServiceModel.fromJson(
        Map<String, dynamic>.from(json['service']),
      );
    }

    ServicePartnerModel? partnerObj;
    if (json['partner'] is Map) {
      partnerObj = ServicePartnerModel.fromJson(
        Map<String, dynamic>.from(json['partner']),
      );
    } else if (json['partnerId'] is Map) {
      partnerObj = ServicePartnerModel.fromJson(
        Map<String, dynamic>.from(json['partnerId']),
      );
    }

    Map<String, dynamic>? customerMap;
    if (json['customerDetails'] is Map) {
      customerMap = Map<String, dynamic>.from(json['customerDetails']);
    } else if (json['customer'] is Map) {
      customerMap = Map<String, dynamic>.from(json['customer']);
    }

    Map<String, dynamic>? userMap;
    if (json['userId'] is Map) {
      userMap = Map<String, dynamic>.from(json['userId']);
    } else if (json['user'] is Map) {
      userMap = Map<String, dynamic>.from(json['user']);
    }

    if (userMap != null) {
      customerMap = {
        'name': (customerMap?['name']?.toString().isNotEmpty == true)
            ? customerMap!['name']
            : userMap['name'],
        'phone': (customerMap?['phone']?.toString().isNotEmpty == true)
            ? customerMap!['phone']
            : userMap['phone'],
        'email': customerMap?['email'] ?? userMap['email'],
        'notes': customerMap?['notes'],
        'avatar': userMap['avatar'] ?? customerMap?['avatar'],
      };
    }

    CustomerDetailsModel? customerObj;
    if (customerMap != null) {
      customerObj = CustomerDetailsModel.fromJson(customerMap);
    }

    List<String> names = [];
    if (json['serviceNames'] is List) {
      names = (json['serviceNames'] as List).map((e) => e.toString()).toList();
    } else if (json['services'] is List) {
      for (final item in json['services'] as List) {
        if (item is Map && item['name'] != null) {
          names.add(item['name'].toString());
        } else if (item is String) {
          names.add(item);
        }
      }
    } else if (serviceObj != null) {
      names = [serviceObj.name];
    }

    List<ServiceAddOnModel> addOns = [];
    if (json['selectedAddOns'] is List) {
      addOns = (json['selectedAddOns'] as List)
          .whereType<Map>()
          .map((e) => ServiceAddOnModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }

    double parseDouble(dynamic v) {
      if (v == null) return 0.0;
      if (v is num) return v.toDouble();
      return double.tryParse(v.toString().replaceAll(RegExp(r'[^0-9.]'), '')) ??
          0.0;
    }

    int parseInt(dynamic v, [int def = 30]) {
      if (v == null) return def;
      if (v is num) return v.toInt();
      final m = RegExp(r'\d+').firstMatch(v.toString());
      return m != null ? int.tryParse(m.group(0)!) ?? def : def;
    }

    final idStr = (json['_id'] ?? json['id'] ?? '').toString();
    final token =
        (json['tokenNumber'] ??
                json['token'] ??
                (idStr.length >= 6
                    ? 'TK-${idStr.substring(idStr.length - 6).toUpperCase()}'
                    : 'TK-1001'))
            .toString();

    final notes =
        json['notes']?.toString() ?? customerMap?['notes']?.toString();

    return BookingModel(
      id: idStr,
      bookingNumber: (json['bookingNumber'] ?? json['booking_number'] ?? '')
          .toString(),
      tokenNumber: token,
      partnerId:
          (json['partnerId'] is Map
                  ? (json['partnerId']['_id'] ?? json['partnerId']['id'])
                  : (json['partnerId'] ?? json['partner_id']))
              ?.toString(),
      customerId:
          (json['userId'] is Map
                  ? (json['userId']['_id'] ?? json['userId']['id'])
                  : (json['userId'] ??
                        json['customerId'] ??
                        json['customer_id']))
              ?.toString(),
      partner: partnerObj,
      service: serviceObj,
      serviceNames: names,
      selectedAddOns: addOns,
      date: (json['bookingDate'] ?? json['date'] ?? '').toString(),
      timeSlot: (json['startTime'] ?? json['timeSlot'] ?? json['slot'] ?? '')
          .toString(),
      endTime: (json['endTime'] ?? '').toString(),
      durationMinutes: parseInt(
        json['totalDurationMinutes'] ??
            json['durationMinutes'] ??
            json['duration'],
        30,
      ),
      totalAmount: parseDouble(
        json['totalAmount'] ?? json['amount'] ?? json['price'],
      ),
      basePrice: parseDouble(json['basePrice']),
      discountAmount: parseDouble(json['discountAmount'] ?? json['discount']),
      taxes: parseDouble(json['taxes'] ?? json['tax']),
      status: (json['status']?.toString() ?? 'PENDING').toUpperCase(),
      paymentStatus: (json['paymentStatus']?.toString() ?? 'PAY_AT_VENUE')
          .toUpperCase(),
      paymentMethod: (json['paymentMethod'] ?? 'online').toString(),
      canRedeem: json['canRedeem'] == true,
      redeemAmount: parseDouble(
        json['redeemAmount'] ?? json['totalAmount'] ?? json['amount'] ?? 0,
      ),
      redemptionId: json['redemptionId']?.toString(),
      pointsEarned: parseInt(json['pointsEarned'], 0),
      customer: customerObj,
      notes: notes,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())
          : null,
    );
  }
}

class BlockedSlotModel {
  final String id;
  final String date;
  final String startTime;
  final String endTime;
  final String? reason;

  const BlockedSlotModel({
    required this.id,
    required this.date,
    required this.startTime,
    required this.endTime,
    this.reason,
  });

  factory BlockedSlotModel.fromJson(Map<String, dynamic> json) {
    return BlockedSlotModel(
      id: (json['_id'] ?? json['id'] ?? '').toString(),
      date: json['date']?.toString() ?? '',
      startTime: json['startTime']?.toString() ?? '',
      endTime: json['endTime']?.toString() ?? '',
      reason: json['reason']?.toString(),
    );
  }
}

class PartnerBookingDashboardModel {
  int get todayAppointmentsCount => confirmedBookings + completedBookings;
  int get inQueueCount =>
      totalBookings > (completedBookings + cancelledBookings)
      ? totalBookings - completedBookings - cancelledBookings
      : (confirmedBookings > 0 ? confirmedBookings : totalBookings);
  int get completedCount => completedBookings;
  final int totalBookings;
  final int confirmedBookings;
  final int completedBookings;
  final int cancelledBookings;
  final double totalRevenue;
  final List<BookingModel> recentBookings;

  const PartnerBookingDashboardModel({
    this.totalBookings = 0,
    this.confirmedBookings = 0,
    this.completedBookings = 0,
    this.cancelledBookings = 0,
    this.totalRevenue = 0.0,
    this.recentBookings = const [],
  });

  factory PartnerBookingDashboardModel.fromJson(Map<String, dynamic> json) {
    final rawRecent = json['recentBookings'] ?? json['bookings'] ?? [];
    List<BookingModel> recents = [];
    if (rawRecent is List) {
      recents = rawRecent
          .whereType<Map>()
          .map((e) => BookingModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }

    int parseInt(dynamic v) {
      if (v is num) return v.toInt();
      return int.tryParse(v?.toString() ?? '0') ?? 0;
    }

    double parseDouble(dynamic v) {
      if (v is num) return v.toDouble();
      return double.tryParse(v?.toString() ?? '0') ?? 0.0;
    }

    return PartnerBookingDashboardModel(
      totalBookings: parseInt(json['totalBookings'] ?? json['total']),
      confirmedBookings: parseInt(
        json['confirmedBookings'] ?? json['confirmed'],
      ),
      completedBookings: parseInt(
        json['completedBookings'] ?? json['completed'],
      ),
      cancelledBookings: parseInt(
        json['cancelledBookings'] ?? json['cancelled'],
      ),
      totalRevenue: parseDouble(json['totalRevenue'] ?? json['revenue']),
      recentBookings: recents,
    );
  }
}
