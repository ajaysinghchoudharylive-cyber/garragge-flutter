class VehicleLookup {
  final String? brand;
  final String? model;
  final String? registrationDate;
  final String? fuel;
  final String? seats;
  final String? ownerCount;

  const VehicleLookup({
    this.brand,
    this.model,
    this.registrationDate,
    this.fuel,
    this.seats,
    this.ownerCount,
  });

  factory VehicleLookup.fromJson(Map<String, dynamic> json) {
    String? value(String key) {
      final raw = json[key];
      if (raw == null) return null;
      final text = raw.toString().trim();
      return text.isEmpty ? null : text;
    }

    return VehicleLookup(
      brand: value('brand_name'),
      model: value('brand_model'),
      registrationDate: value('registration_date'),
      fuel: value('fuel_type'),
      seats: value('seating_capacity'),
      ownerCount: value('owner_count'),
    );
  }
}
