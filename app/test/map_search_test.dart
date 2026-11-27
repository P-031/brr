import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:brr/features/map/data/location_service.dart';
import 'package:brr/features/map/data/parcel_service.dart';
import 'package:brr/features/map/models/parcel.dart';
import 'package:brr/features/map/viewmodels/map_viewmodel.dart';

/// GPS ปลอม — ไม่แตะ platform channel ใน test
class _NoLocation extends LocationService {
  @override
  Future<LatLng?> currentPosition() async => null;
}

Parcel _square() => const Parcel(
  id: 'p1',
  name: 'แปลง A',
  points: [
    LatLng(14.99, 103.11),
    LatLng(14.998, 103.11),
    LatLng(14.998, 103.12),
    LatLng(14.99, 103.12),
  ],
);

MapViewModel _vm({List<Parcel>? parcels}) => MapViewModel(
  service: ParcelService(null),
  location: _NoLocation(),
  initialParcels: parcels,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('Parcel.containsPoint', () {
    test('จุดในสี่เหลี่ยม = true, นอก = false', () {
      final p = _square();
      expect(p.containsPoint(const LatLng(14.994, 103.115)), isTrue);
      expect(p.containsPoint(const LatLng(15.5, 103.5)), isFalse);
      expect(p.containsPoint(const LatLng(14.98, 103.115)), isFalse);
      expect(p.containsPoint(const LatLng(14.994, 103.13)), isFalse);
    });

    test('polygon จุด < 3 = false เสมอ', () {
      const p = Parcel(id: 'x', name: '', points: [LatLng(1, 1)]);
      expect(p.containsPoint(const LatLng(1, 1)), isFalse);
    });
  });

  group('MapViewModel.coordQuery', () {
    test('parse "lat,lng" / "lat lng" ได้', () {
      final vm = _vm();
      vm.setSearchQuery('14.994, 103.115');
      expect(vm.coordQuery!.latitude, closeTo(14.994, 1e-9));
      expect(vm.coordQuery!.longitude, closeTo(103.115, 1e-9));
      vm.setSearchQuery('14.994 103.115');
      expect(vm.coordQuery, isNotNull);
      vm.dispose();
    });

    test('ข้อความธรรมดา/พิกัดเกินช่วง = null', () {
      final vm = _vm();
      vm.setSearchQuery('แปลง A');
      expect(vm.coordQuery, isNull);
      vm.setSearchQuery('200, 999');
      expect(vm.coordQuery, isNull);
      vm.setSearchQuery('');
      expect(vm.coordQuery, isNull);
      vm.dispose();
    });
  });

  group('MapViewModel.parcelAt', () {
    test('คืนแปลงที่ครอบจุด / null ถ้าไม่มี', () {
      final vm = _vm(parcels: [_square()]);
      expect(vm.parcelAt(const LatLng(14.994, 103.115))?.id, 'p1');
      expect(vm.parcelAt(const LatLng(15.5, 103.5)), isNull);
      vm.dispose();
    });
  });

  group('search history', () {
    test('recordSearch — คำใหม่ขึ้นหัว, dedupe, cap 8', () async {
      final vm = _vm();
      for (var i = 0; i < 10; i++) {
        vm.recordSearch('คำค้น $i');
      }
      vm.recordSearch('คำค้น 9'); // dedupe — ขึ้นหัวไม่ซ้ำ
      expect(vm.searchHistory.length, 8);
      expect(vm.searchHistory.first, 'คำค้น 9');
      expect(vm.searchHistory.toSet().length, 8);
      vm.dispose();
    });

    test('removeSearchHistoryItem ลบออก + persist รอบหน้า', () async {
      final vm = _vm();
      vm.recordSearch('ทดสอบลบ');
      vm.removeSearchHistoryItem('ทดสอบลบ');
      expect(vm.searchHistory, isNot(contains('ทดสอบลบ')));
      vm.dispose();
      // push/remove เป็น fire-and-forget ผ่าน write queue — รอ
      // queue drain ก่อน instance ใหม่อ่าน (mock prefs เร็วมาก)
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final vm2 = _vm();
      await vm2.loadSearchHistory();
      expect(vm2.searchHistory, isNot(contains('ทดสอบลบ')));
      vm2.dispose();
    });
  });
}
