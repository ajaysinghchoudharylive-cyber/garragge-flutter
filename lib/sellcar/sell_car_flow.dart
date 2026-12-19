import 'package:carsbuzz/models/car_brand_model.dart';
import 'package:carsbuzz/sellcar/models/sell_car_form_data.dart';
import 'package:carsbuzz/sellcar/models/sell_car_models.dart';
import 'package:carsbuzz/sellcar/models/vehicle_lookup.dart';
import 'package:carsbuzz/sellcar/repository/sell_car_repository.dart';
import 'package:carsbuzz/services/location_service.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Route names of the sell screens, so a "Your Car Details" chip can pop back to the screen that
/// edits that value (Android: popBackStack(navigation_car_model) etc.).
class SellRoutes {
  SellRoutes._();
  static const String model = 'sell/model';
  static const String variant = 'sell/variant';
  static const String wizard = 'sell/wizard';
  static const String upload = 'sell/upload';
  static const String checklist = 'sell/checklist';
}

/// What a summary chip shows (Android SellCarWizardFragment.updateSummary types).
enum SummaryType { brand, model, variant, city, year, km, color, price, fuel, transmission, owner }

/// State shared by all sell screens for one ad (Android: the SelectDetailsPojoJava singleton +
/// SelectYourCarBrandViewModel). Created by the brand screen and passed down.
class SellCarFlow {
  final SellCarRepository repo = SellCarRepository();
  final SellCarFormData form = SellCarFormData();
  int? remoteDraftId;
  bool _creatingDraft = false;

  /// Set once the ad is posted; the brand screen then starts a fresh flow.
  bool posted = false;

  /// RC details from "Get Car Details". Null for a manually entered ad.
  VehicleLookupResult? lookup;

  VehicleLookupMatch? get lookupMatch => lookup?.matched;

  /// Resolve the catalog brand the same way as the Android lookup flow: prefer the server's
  /// matched id/name, then use an unambiguous whole-word match against the raw RC manufacturer.
  static CarBrandModel? findLookupBrand(
    VehicleLookupResult result,
    List<CarBrandModel> brands,
  ) {
    final match = result.matched;
    if (match?.brandId != null) {
      for (final brand in brands) {
        if (brand.id == match!.brandId) return brand;
      }
    }
    final matchedName = match?.brandName?.trim().toLowerCase();
    if (matchedName != null && matchedName.isNotEmpty) {
      for (final brand in brands) {
        if (brand.brandName.trim().toLowerCase() == matchedName) return brand;
      }
    }

    Set<String> words(String? value) => (value ?? '')
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((word) => word.isNotEmpty)
        .toSet();

    final rcWords = words(result.brand);
    if (rcWords.isEmpty) return null;
    final scored = <(CarBrandModel, int)>[];
    final seen = <String>{};
    for (final brand in brands) {
      final nameWords = words(brand.brandName);
      final first = nameWords.firstOrNull;
      if (first == null ||
          (first.length < 3 && nameWords.length != 1) ||
          !rcWords.contains(first)) {
        continue;
      }
      final key = brand.brandName.trim().toLowerCase();
      if (seen.add(key)) {
        scored.add((
          brand,
          nameWords.where(rcWords.contains).length * 100 + brand.brandName.length,
        ));
      }
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    if (scored.isEmpty || (scored.length > 1 && scored[0].$2 == scored[1].$2)) return null;
    return scored.first.$1;
  }

  /// Resolve a catalog model by matched id/name, then by the longest catalog name that prefixes
  /// the RC model text after its brand words (for example "TATA NEXON XM" -> "Nexon").
  static CarModelItem? findLookupModel(
    VehicleLookupResult result,
    String? catalogBrand,
    List<CarModelItem> models,
  ) {
    final match = result.matched;
    if (match?.modelId != null) {
      for (final model in models) {
        if (model.id == match!.modelId) return model;
      }
    }
    final matchedName = match?.modelName?.trim().toLowerCase();
    if (matchedName != null && matchedName.isNotEmpty) {
      for (final model in models) {
        if (model.name.trim().toLowerCase() == matchedName) return model;
      }
    }

    String key(String? value) =>
        (value ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final brandWords = '${catalogBrand ?? ''} ${result.brand ?? ''}'
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((word) => word.length >= 2)
        .toSet();
    final words =
        (result.model ?? '').trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final remaining = words.skipWhile((word) => brandWords.contains(key(word))).toList();
    final rcKey = key(remaining.join());
    if (rcKey.isEmpty) return null;

    final matches = <CarModelItem>[];
    final seen = <String>{};
    for (final model in models) {
      final modelKey = key(model.name);
      if (model.id > 0 &&
          modelKey.length >= 3 &&
          rcKey.startsWith(modelKey) &&
          seen.add(modelKey)) {
        matches.add(model);
      }
    }
    matches.sort((a, b) => key(b.name).length.compareTo(key(a.name).length));
    if (matches.isEmpty ||
        (matches.length > 1 && key(matches[0].name).length == key(matches[1].name).length)) {
      return null;
    }
    return matches.first;
  }

  /// Starts a fresh ad from a vehicle-number lookup.
  void startFromLookup(VehicleLookupResult result, String? brandName) {
    _resetAd();
    form.brandName = brandName;
    lookup = result;
    form.lookupFlow = true;
  }

  /// The RC's brand_model (e.g. "SCORPIO-N D AT 4WD Z8L 7S") already names the variant, so the
  /// variant screen is skipped: use the catalog variant the backend matched, else the RC text.
  /// Returns false when the lookup has neither.
  bool applyLookupVariant() {
    final rcVariant = lookupMatch?.variantName ?? lookup?.model;
    if (rcVariant == null || rcVariant.isEmpty) return false;
    form.variantName = rcVariant;
    form.variantId = lookupMatch?.variantId;
    form.otherVariant = false;
    return true;
  }

  /// Copies the backend-decoded RC values into the form. Only fills empty fields, so a later
  /// edit is never overwritten. Call after [selectModel], which clears the color.
  void applyLookup() {
    final m = lookupMatch;
    if (m == null) return;
    if ((form.registrationYear ?? 0) <= 0 && (m.registrationYear ?? 0) > 0) {
      form.registrationYear = m.registrationYear;
    }
    if ((form.owner ?? '').isEmpty && m.owner != null) {
      form.owner = m.owner;
    }
    final fuel = normalizeFuel(m.fuelType);
    if ((form.fuelType ?? '').isEmpty && fuel != null) form.fuelType = fuel;
    final transmission = normalizeTransmission(m.transmission);
    if ((form.transmission ?? '').isEmpty && transmission != null) {
      form.transmission = transmission;
    }
    if ((form.seatingCapacity ?? '').isEmpty && m.seatingCapacity != null) {
      form.seatingCapacity = m.seatingCapacity;
    }
    // The model's own color name when the backend matched one (e.g. "Stealth Black"), else a
    // plain color decoded from the RC paint code (e.g. "Black").
    if ((form.color ?? '').isEmpty && m.color != null) {
      final modelColor = form.availableColors
          .where((c) => c.name.toLowerCase() == m.color!.toLowerCase())
          .firstOrNull;
      form.color = modelColor?.name ?? m.color;
      form.otherColor = false;
    }
  }

  /// True when the summary item [type] still holds the value read from the RC. Those items are
  /// locked so the seller can't change what the RC says. Km and price never come from the RC.
  bool isLockedByLookup(SummaryType type) {
    final m = lookupMatch;
    if (m == null) return false;
    bool same(String? rc, String? current) =>
        rc != null && rc.isNotEmpty && rc.toLowerCase() == (current ?? '').trim().toLowerCase();
    switch (type) {
      case SummaryType.brand:
        return same(m.brandName, form.brandName);
      case SummaryType.model:
        return same(m.modelName, form.modelName);
      case SummaryType.variant:
        return same(m.variantName, form.variantName) || same(lookup?.model, form.variantName);
      case SummaryType.year:
        return m.registrationYear != null && m.registrationYear == form.registrationYear;
      case SummaryType.fuel:
        return same(normalizeFuel(m.fuelType), form.fuelType);
      case SummaryType.transmission:
        return same(normalizeTransmission(m.transmission), form.transmission);
      case SummaryType.owner:
        return same(m.owner, form.owner);
      case SummaryType.color:
        return same(m.color, form.color);
      case SummaryType.km:
      case SummaryType.price:
      case SummaryType.city:
        return false;
    }
  }

  /// Loads the logged-in seller's identity from the saved session.
  Future<void> loadUser() async {
    final prefs = await SharedPreferences.getInstance();
    form.userId = int.tryParse(prefs.getString('user_id') ?? '');
    form.phoneNumber = prefs.getString('phone_number');
    form.city = prefs.getString('city');
    form.state = prefs.getString('state');
    form.ownerName = prefs.getString('username');
  }

  /// Starts a fresh ad for [brand]. Picking a different brand clears everything after it.
  void selectBrand(String brand) {
    if (form.brandName != brand || form.rcShortcut) {
      final firstLookupBrand = form.brandName == null ? lookup : null;
      _resetAd();
      lookup = firstLookupBrand;
      form.lookupFlow = firstLookupBrand != null;
    }
    form.brandName = brand;
  }

  /// Clears the ad but keeps who is selling it.
  void _resetAd() {
    final userId = form.userId;
    final phone = form.phoneNumber;
    final city = form.city;
    final state = form.state;
    final name = form.ownerName;
    form.clear();
    form.userId = userId;
    form.phoneNumber = phone;
    form.city = city;
    form.state = state;
    form.ownerName = name;
    remoteDraftId = null;
    lookup = null;
  }

  /// "Upload RC & Continue": no car details, only photos + RC.
  void startRcShortcut(String rcPath) {
    _resetAd();
    form.rcShortcut = true;
    form.rcImagePath = rcPath;
  }

  void selectModel(CarModelItem model) {
    final isSameModel =
        !form.otherModel && form.modelName?.toLowerCase() == model.name.toLowerCase();
    if (!isSameModel) _clearModelDependents();
    form.modelName = model.name;
    form.modelId = model.id;
    form.otherModel = false;
    form.otherVariant = false;
    form.availableColors = model.colors;
    if (!isSameModel &&
        !model.colors.any((c) => c.name.toLowerCase() == (form.color ?? '').toLowerCase())) {
      form.color = null;
    }
    form.otherColor = false;
    form.bodyType = bodyCodeForLabel(model.carBody) ?? form.bodyType;
  }

  void selectOtherModel(String typedName) {
    if (!form.otherModel || form.modelName?.toLowerCase() != typedName.toLowerCase()) {
      _clearModelDependents();
    }
    form.modelName = typedName;
    form.modelId = null;
    form.otherModel = true;
    form.variantName = null;
    form.variantId = null;
    form.otherVariant = false;
    form.otherColor = false;
    form.availableColors = [];
  }

  void selectVariant(CarVariantItem variant) {
    final isSameVariant = form.variantId == variant.id;
    if (!isSameVariant) _clearVariantDependents();
    form.variantName = variant.name;
    form.variantId = variant.id;
    form.otherVariant = false;
    final transmission = normalizeTransmission(variant.resolvedTransmission);
    if (transmission != null) form.transmission = transmission;
    final fuel = normalizeFuel(variant.resolvedFuelType);
    if (fuel != null) form.fuelType = fuel;
    final seats = variant.seatingCapacity;
    if (seats != null && seats.trim().isNotEmpty) form.seatingCapacity = seats.trim();
    applyLookup();
  }

  void selectOtherVariant(String typedName) {
    if (!form.otherVariant || form.variantName != typedName) {
      _clearVariantDependents();
    }
    form.variantName = typedName;
    form.variantId = null;
    form.otherVariant = true;
  }

  void _clearModelDependents() {
    form.variantName = null;
    form.variantId = null;
    form.registrationYear = null;
    form.kmDriven = null;
    form.color = null;
    form.owner = null;
    form.ownersType = null;
    form.carPrice = null;
    form.fuelType = null;
    form.transmission = null;
    form.bodyType = null;
    form.otherColor = false;
  }

  void _clearVariantDependents() {
    form.registrationYear = null;
    form.kmDriven = null;
    form.color = null;
    form.owner = null;
    form.ownersType = null;
    form.carPrice = null;
    form.otherColor = false;
  }

  /// Best-effort draft sync (Android syncRemoteDraft). Never blocks the flow.
  Future<void> syncDraft() async {
    final userId = form.userId;
    if (userId == null || userId == 0 || form.brandName == null) return;
    if (remoteDraftId == null) {
      if (_creatingDraft) return;
      _creatingDraft = true;
      final id = await repo.createDraft(userId, form);
      _creatingDraft = false;
      if (id != null) remoteDraftId = id;
    } else {
      await repo.updateDraft(remoteDraftId!, userId, form);
    }
  }

  /// The server turns the coordinates into the city/state shown on the ad.
  Future<void> ensureLocation() async {
    if (form.latitude != null && form.longitude != null) return;
    final position = await LocationService.getCurrentPosition();
    if (position != null) {
      form.latitude = position.latitude;
      form.longitude = position.longitude;
      form.fullAddress = await LocationService.getAddressFromCoordinates(
              position.latitude, position.longitude) ??
          '';
      return;
    }
    final saved = await LocationService.getSavedCurrentLocation();
    if (saved != null) {
      form.latitude = (saved['latitude'] as num?)?.toDouble();
      form.longitude = (saved['longitude'] as num?)?.toDouble();
      form.fullAddress = saved['address']?.toString() ?? '';
    }
  }

  /// Ordered chips for "Your Car Details" (same order as Android).
  List<(String, SummaryType)> summary() {
    final f = form;
    final items = <(String?, SummaryType)>[
      (f.brandName, SummaryType.brand),
      (f.modelName, SummaryType.model),
      (f.variantName, SummaryType.variant),
      (f.city, SummaryType.city),
      ((f.registrationYear ?? 0) > 0 ? f.registrationYear.toString() : null, SummaryType.year),
      (f.kmDriven, SummaryType.km),
      (f.color, SummaryType.color),
      (f.carPrice, SummaryType.price),
      (f.fuelType, SummaryType.fuel),
      (f.transmission, SummaryType.transmission),
      (f.owner, SummaryType.owner),
    ];
    return [
      for (final (text, type) in items)
        if (text != null && text.trim().isNotEmpty && text != '0') (text, type),
    ];
  }

  /// Pops back to the screen named [route] (or to the first route = the Sell brand screen).
  static void popTo(BuildContext context, String? route) {
    Navigator.of(context).popUntil((r) => r.isFirst || (route != null && r.settings.name == route));
  }

  /// Variant values like "6-Speed AMT" mapped to the values the backend expects.
  static String? normalizeTransmission(String? raw) {
    final v = (raw ?? '').trim().toLowerCase();
    if (v.isEmpty) return null;
    if (v.contains('semi') || v.contains('amt') || v.contains('imt')) return 'Semi - Automatic';
    if (v.contains('manual') || v == 'mt' || v.contains(' mt')) return 'Manual';
    if (v.contains('auto') ||
        v.contains('cvt') ||
        v.contains('dct') ||
        v.contains('dsg') ||
        v.contains('torque') ||
        v == 'at' ||
        v.contains(' at')) {
      return 'Automatic';
    }
    return null;
  }

  static String? normalizeFuel(String? raw) {
    final v = (raw ?? '').trim().toLowerCase();
    if (v.isEmpty) return null;
    if (v.contains('hybrid')) return 'Hybrid';
    if (v.contains('electric') || v == 'ev') return 'Electric';
    if (v.contains('diesel')) return 'Diesel';
    if (v.contains('cng')) return 'CNG';
    if (v.contains('lpg')) return 'LPG';
    if (v.contains('petrol') || v.contains('gasoline')) return 'Petrol';
    return null;
  }
}
