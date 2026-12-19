import 'package:carsbuzz/models/car_brand_model.dart';
import 'package:carsbuzz/sellcar/models/sell_car_models.dart';
import 'package:carsbuzz/sellcar/models/vehicle_lookup.dart';
import 'package:carsbuzz/sellcar/sell_car_flow.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('lookup prefills known details while sale details remain required', () {
    final flow = SellCarFlow();
    flow.startLookup(VehicleLookup.fromJson({
      'registration_date': '2023-06-02',
      'fuel_type': 'DIESEL',
      'owner_count': '1',
      'seating_capacity': '7',
    }));
    flow.selectBrand('Example');
    flow.selectModel(const CarModelItem(id: 1, name: 'Model'));
    flow.selectVariant(const CarVariantItem(
        id: 2, name: 'Variant', engineType: 'Diesel', transmission: 'Automatic'));

    expect(flow.form.registrationYear, 2023);
    expect(flow.form.owner, '1st owner');
    expect(flow.form.fuelType, 'Diesel');
    expect(flow.form.seatingCapacity, '7');
    expect(flow.form.isReadyToPost, isFalse);
    flow.form.kmDriven = '0 Km - 10,000 Km';
    flow.form.carPrice = '1,00,000';
    expect(flow.form.isReadyToPost, isFalse);
    flow.form.ownersType = 'Dealer';
    flow.form.color = 'Black';
    expect(flow.form.isReadyToPost, isTrue);
    flow.applyLookup();
    expect(flow.form.ownersType, 'Dealer');
  });

  test('other model can be posted after completing sale details without an RC photo', () {
    final flow = SellCarFlow();
    flow.startLookup(const VehicleLookup());
    flow.selectBrand('Example');
    flow.selectOtherModel('Unlisted');
    expect(flow.form.otherModel, isTrue);
    expect(flow.form.isReadyToPost, isFalse);

    flow.form.registrationYear = 2022;
    flow.form.owner = '1st owner';
    flow.form.carPrice = '1,00,000';
    flow.form.kmDriven = '0 Km - 10,000 Km';
    flow.form.fuelType = 'Petrol';
    flow.form.transmission = 'Manual';
    flow.form.ownersType = 'Individual';
    flow.form.color = 'Black';
    expect(flow.form.isReadyToPost, isTrue);
  });

  test('switching a selected brand clears lookup details', () {
    final flow = SellCarFlow();
    flow.startLookup(const VehicleLookup(registrationDate: '2023-06-02'));
    flow.selectBrand('First');
    expect(flow.lookup, isNotNull);
    flow.selectBrand('Second');
    expect(flow.lookup, isNull);
    expect(flow.form.lookupFlow, isFalse);
  });

  test('lookup resolves catalog entries by name and RC model text', () {
    const result = VehicleLookupResult(
      brand: 'MARUTI SUZUKI INDIA LTD',
      model: 'MARUTI FRONX DELTA+',
      matched: VehicleLookupMatch(),
    );
    final brand = SellCarFlow.findLookupBrand(result, [
      CarBrandModel(id: 1, brandName: 'Maruti Suzuki'),
    ]);
    expect(brand?.id, 1);

    final model = SellCarFlow.findLookupModel(result, brand?.brandName, const [
      CarModelItem(id: 2, name: 'Fronx'),
      CarModelItem(id: 3, name: 'Fronx EV'),
    ]);
    expect(model?.name, 'Fronx');
  });

  test('switching models and variants clears dependent details', () {
    final flow = SellCarFlow();
    flow.selectModel(const CarModelItem(id: 1, name: 'First'));
    flow.form.registrationYear = 2020;
    flow.form.kmDriven = '10,000';
    flow.form.carPrice = '500,000';
    flow.form.color = 'Black';
    flow.form.owner = '1st owner';
    flow.selectModel(const CarModelItem(id: 2, name: 'Second'));

    expect(flow.form.registrationYear, isNull);
    expect(flow.form.kmDriven, isNull);
    expect(flow.form.carPrice, isNull);
    expect(flow.form.color, isNull);
    expect(flow.form.owner, isNull);

    flow.selectVariant(const CarVariantItem(id: 10, name: 'Base'));
    flow.form.registrationYear = 2022;
    flow.form.kmDriven = '20,000';
    flow.selectVariant(const CarVariantItem(id: 11, name: 'Top'));
    expect(flow.form.registrationYear, isNull);
    expect(flow.form.kmDriven, isNull);
  });

  test('reselecting the same model preserves the current car details', () {
    final flow = SellCarFlow();
    const model = CarModelItem(id: 1, name: 'Model');
    flow.selectModel(model);
    flow.selectVariant(const CarVariantItem(id: 10, name: 'Variant'));
    flow.form.registrationYear = 2022;
    flow.form.kmDriven = '20,000';
    flow.selectModel(model);

    expect(flow.form.variantName, 'Variant');
    expect(flow.form.registrationYear, 2022);
    expect(flow.form.kmDriven, '20,000');
  });

  test('lookup only locks a color while the RC color is still selected', () {
    final flow = SellCarFlow();
    flow.startFromLookup(
      const VehicleLookupResult(matched: VehicleLookupMatch(color: 'Black')),
      'Example',
    );
    flow.form.color = 'Black';
    expect(flow.isLockedByLookup(SummaryType.color), isTrue);
    flow.form.color = 'White';
    expect(flow.isLockedByLookup(SummaryType.color), isFalse);
  });
}
