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

  test('unknown variant still requires sale details in lookup flow', () {
    final flow = SellCarFlow();
    flow.startLookup(const VehicleLookup());
    flow.selectBrand('Example');
    flow.selectOtherModel('Unlisted');
    expect(flow.form.requiresRc, isTrue);
    expect(flow.form.isReadyToPost, isFalse);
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
}
