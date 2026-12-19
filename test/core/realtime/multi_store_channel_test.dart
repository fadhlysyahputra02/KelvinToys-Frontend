import 'package:flutter_test/flutter_test.dart';
import 'package:kelvin_toys/core/realtime/reverb_client.dart';
import 'package:kelvin_toys/features/auth/domain/user_account.dart';

void main() {
  test('channel realtime bersifat per toko', () {
    expect(
      ReverbClient.inventoryUpdatesChannel(7),
      'private-store.7.inventory.updates',
    );
    expect(
      ReverbClient.productChannel(7, 42),
      'private-store.7.inventory.product.42',
    );
    expect(
      ReverbClient.inventoryUpdatesChannel(7),
      isNot(ReverbClient.inventoryUpdatesChannel(8)),
    );
  });

  test('UserAccount membaca toko dari payload auth', () {
    final user = UserAccount.fromJson({
      'id': 3,
      'name': 'Admin Cabang',
      'username': 'admin_cabang',
      'role': 'administrator',
      'is_active': true,
      'store_id': 7,
      'store': {'id': 7, 'name': 'Toko Cabang', 'is_active': true},
    });

    expect(user.storeId, 7);
    expect(user.storeName, 'Toko Cabang');
  });

  test('UserAccount tanpa toko tetap valid (backend lama)', () {
    final user = UserAccount.fromJson({
      'id': 1,
      'name': 'Admin',
      'username': 'admin',
      'role': 'administrator',
      'is_active': true,
    });

    expect(user.storeId, isNull);
    expect(user.storeName, isNull);
  });
}
