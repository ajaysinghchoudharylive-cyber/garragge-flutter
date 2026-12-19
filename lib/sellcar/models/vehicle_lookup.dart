/// Response of POST cars/vehicle-lookup (same contract as the Android VehicleLookupResult).
///
/// The raw RC fields are kept for display; [matched] holds the values the backend already
/// matched to our catalog (VehicleLookupDecoder), so the app never decodes the RC itself.
class VehicleLookupResult {
  /// Raw RC manufacturer, e.g. "MAHINDRA MAHINDRA LIMITED".
  final String? brand;

  /// Raw RC model, e.g. "SCORPIO-N D AT 4WD Z8L 7S". It already names the variant.
  final String? model;

  /// Plate the RC details belong to, used to drop a result for a different number.
  final String? licensePlate;

  /// Null when the backend is older than the decoder.
  final VehicleLookupMatch? matched;

  const VehicleLookupResult({this.brand, this.model, this.licensePlate, this.matched});

  factory VehicleLookupResult.fromJson(Map<String, dynamic> json) {
    final matched = json['matched'];
    return VehicleLookupResult(
      brand: _text(json['brand_name']),
      model: _text(json['brand_model']),
      licensePlate: _text(json['license_plate']),
      matched: matched is Map
          ? VehicleLookupMatch.fromJson(Map<String, dynamic>.from(matched))
          : null,
    );
  }
}

/// Mirrors the backend VehicleLookupDecoder output. Every field is optional.
class VehicleLookupMatch {
  final int? brandId;
  final String? brandName;
  final int? modelId;
  final String? modelName;
  final int? variantId;
  final String? variantName;
  final int? registrationYear;
  final String? fuelType;
  final String? transmission;
  final String? seatingCapacity;
  final String? owner;
  final String? color;

  const VehicleLookupMatch({
    this.brandId,
    this.brandName,
    this.modelId,
    this.modelName,
    this.variantId,
    this.variantName,
    this.registrationYear,
    this.fuelType,
    this.transmission,
    this.seatingCapacity,
    this.owner,
    this.color,
  });

  factory VehicleLookupMatch.fromJson(Map<String, dynamic> json) => VehicleLookupMatch(
        brandId: _int(json['brand_id']),
        brandName: _text(json['brand_name']),
        modelId: _int(json['model_id']),
        modelName: _text(json['model_name']),
        variantId: _int(json['variant_id']),
        variantName: _text(json['variant_name']),
        registrationYear: _int(json['registration_year']),
        fuelType: _text(json['fuel_type']),
        transmission: _text(json['transmission']),
        seatingCapacity: _text(json['seating_capacity']),
        owner: _text(json['owner']),
        color: _text(json['color']),
      );
}

/// Thrown by the lookup call. [statusCode] is null for network errors.
class VehicleLookupException implements Exception {
  final int? statusCode;
  const VehicleLookupException(this.statusCode);
}

/// Client-side format check for Indian plates, so an obvious typo never costs a paid lookup.
class VehicleNumber {
  VehicleNumber._();

  static const int maxLength = 11;
  static const String invalidMessage = 'Enter a valid vehicle number, e.g. RJ14AB1234';

  // State (2 letters) + RTO (1-2 digits) + series (0-3 letters) + number (1-4 digits),
  // e.g. RJ14UJ4021, DL3CAB1234. BH series: 22BH1234AB.
  static final RegExp _standard = RegExp(r'^[A-Z]{2}[0-9]{1,2}[A-Z]{0,3}[0-9]{1,4}$');
  static final RegExp _bh = RegExp(r'^[0-9]{2}BH[0-9]{4}[A-Z]{1,2}$');

  /// Uppercase, letters and digits only.
  static String clean(String raw) =>
      raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  static bool isValid(String raw) {
    final value = clean(raw);
    return _standard.hasMatch(value) || _bh.hasMatch(value);
  }
}

String? _text(dynamic value) {
  if (value == null) return null;
  final s = value.toString().trim();
  return s.isEmpty || s == 'null' ? null : s;
}

int? _int(dynamic value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}
