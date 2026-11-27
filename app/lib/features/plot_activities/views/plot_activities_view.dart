import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax/iconsax.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:provider/provider.dart';

import 'package:brr/app_di.dart';
import 'package:brr/core/services/app_route_observer.dart';
import 'package:brr/core/theme/app_theme.dart';
import 'package:brr/core/utils/fuzzy_search.dart';
import 'package:brr/core/widgets/result_dialog.dart';
import 'package:brr/core/widgets/skeleton.dart';
import 'package:brr/features/map/models/parcel.dart';
import 'package:brr/features/map/models/parcel_meta.dart';
import 'package:brr/features/map/models/sat_thumb.dart';
import 'package:brr/features/map/widgets/map_widgets.dart';
import 'package:brr/features/map/widgets/parcel_outline.dart';
import 'package:brr/features/map/widgets/satellite_thumb.dart';
import 'package:brr/features/map/viewmodels/plot_download_viewmodel.dart';
import 'package:brr/features/map/views/map_view.dart';
import 'package:brr/features/map/views/plot_download_view.dart';
import 'package:brr/features/map/views/web_map_kick_stub.dart'
    if (dart.library.js_interop) 'package:brr/features/map/views/web_map_kick_web.dart';
import 'package:brr/features/plot_activities/models/plot_list_item.dart';
import 'package:brr/features/plot_activities/viewmodels/plot_activities_viewmodel.dart';

/// กิจกรรมแปลง — แผนที่ย่อ 1/3 จอ + การ์ดรายละเอียดแปลงทีละ 30
/// + ฟิลเตอร์จาก backend (ปีการผลิต/เขต/ประเภทอ้อย/สถานะปลูก/กลุ่ม)
class PlotActivitiesView extends StatelessWidget {
  const PlotActivitiesView({super.key});

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
    // DI ผ่าน app_di — VM ไม่เห็น BuildContext
    create: createPlotActivitiesViewModel,
    child: const _Body(),
  );
}

class _Body extends StatefulWidget {
  const _Body();

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> with RouteAware {
  GoogleMapController? _mapCtrl;
  final _listCtrl = ScrollController();
  final _searchCtrl = TextEditingController();
  List<PlotListItem>? _fittedItems;
  String? _lastFocusedId;
  MapType _mapType = MapType.satellite;
  bool _locating = false;
  bool _downloading = false;

  /// ปุ่มข้างฟิลเตอร์ — push หน้าดาวน์โหลดข้อมูลแปลงเดิม
  /// (เลือกปีก่อนโหลด); โหลดเสร็จ pop กลับมา → รีเฟรชรายการ
  /// + จุดเสี่ยง แล้วแจ้งผลด้วย dialog กลางจอ
  Future<void> _openDownload(PlotActivitiesViewModel vm) async {
    final dvm = vm.createDownloadVm();
    final result = await Navigator.of(context).push<PlotDownloadResult>(
      MaterialPageRoute(builder: (_) => PlotDownloadView(viewModel: dvm)),
    );
    dvm.dispose();
    if (result == null || !mounted) return;
    setState(() => _downloading = true);
    final err = await vm.downloadFresh();
    if (!mounted) return;
    setState(() => _downloading = false);
    await showActionResult(
      context,
      err: err,
      okMsg: 'ดาวน์โหลดสำเร็จ',
      okDetail: 'ข้อมูลแปลงและจุดเสี่ยงเป็นของใหม่แล้ว',
      failTitle: 'ดาวน์โหลดไม่สำเร็จ',
    );
  }

  CameraPosition _miniCam = const CameraPosition(
    target: LatLng(15.2, 103.1),
    zoom: 10,
  );

  static const _mapTypes = {
    'แผนที่': MapType.normal,
    'ดาวเทียม': MapType.satellite,
  };
  static const _mapTypeAssets = {
    'แผนที่': 'assets/images/maptype_normal.png',
    'ดาวเทียม': 'assets/images/maptype_satellite.jpg',
  };

  Marker _plotMarker(PlotActivitiesViewModel vm, PlotListItem p) => Marker(
    markerId: MarkerId(p.id),
    position: LatLng(p.centerLat!, p.centerLng!),
    icon: vm.selectedId == p.id
        ? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueYellow)
        : BitmapDescriptor.defaultMarker,
    infoWindow: InfoWindow(title: p.name),
    onTap: () {
      // แตะหมุด = เลือกแปลงเหมือนแตะการ์ด —
      // reset guard ให้ซูมใหม่ได้แม้แปลงเดิม
      _lastFocusedId = null;
      vm.select(p.id);
    },
  );

  /// หมุดทุกแปลงแบบเดี่ยว — เคยลอง cluster แต่ผู้ใช้บอก
  /// ใช้ยาก คืนเป็นแสดงทุกหมุดเหมือนเดิม
  Set<Marker> _miniMarkers(PlotActivitiesViewModel vm) => {
    for (final p in vm.items)
      if (p.centerLat != null && p.centerLng != null) _plotMarker(vm, p),
  };

  void _resetNorth() => _mapCtrl?.animateCamera(
    CameraUpdate.newCameraPosition(
      CameraPosition(target: _miniCam.target, zoom: _miniCam.zoom),
    ),
  );

  /// sheet เลือกประเภทแผนที่ — สไตล์เดียวกับหน้าวัดพื้นที่
  void _pickMapType() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'ประเภทแผนที่',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final e in _mapTypes.entries)
                    MapTypeThumb(
                      label: e.key,
                      asset: _mapTypeAssets[e.key]!,
                      selected: _mapType == e.value,
                      onTap: () {
                        setState(() => _mapType = e.value);
                        Navigator.of(sheetContext).pop();
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// เลือกการ์ด → กล้องแผนที่ย่อบินไปหาแปลงนั้น — มี polygon
  /// ให้ fit bounds เห็นทั้งแปลง ไม่งั้นซูมเข้ากลางแปลง
  void _maybeFocusSelected(PlotActivitiesViewModel vm) {
    final sel = vm.selected;
    if (sel == null ||
        sel.centerLat == null ||
        sel.centerLng == null ||
        _lastFocusedId == sel.id) {
      return;
    }
    _lastFocusedId = sel.id;
    final ctrl = _mapCtrl;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (ctrl == null || !mounted) return;
      double minLat = 90, maxLat = -90, minLng = 180, maxLng = -180;
      for (final p in sel.points) {
        if (p.latitude < minLat) minLat = p.latitude;
        if (p.latitude > maxLat) maxLat = p.latitude;
        if (p.longitude < minLng) minLng = p.longitude;
        if (p.longitude > maxLng) maxLng = p.longitude;
      }
      if (sel.points.length >= 3) {
        ctrl.animateCamera(
          CameraUpdate.newLatLngBounds(
            LatLngBounds(
              southwest: LatLng(minLat, minLng),
              northeast: LatLng(maxLat, maxLng),
            ),
            48, // padding รอบ polygon (px)
          ),
        );
      } else {
        ctrl.animateCamera(
          CameraUpdate.newLatLngZoom(
            LatLng(sel.centerLat!, sel.centerLng!),
            17,
          ),
        );
      }
      // การ์ดแปลงที่เลือกถูกย้ายขึ้นอันแรก — เลื่อน list ขึ้นให้เห็น
      if (_listCtrl.hasClients && _listCtrl.offset > 0) {
        _listCtrl.animateTo(
          0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  /// Route khác (sheet/dialog/trang push) đangทับ mini-map — cắt
  /// pointer-events của platform view để DOM event khôngทะลุ xuống
  /// map div (web: kéo sheet thì bản đồ trượt theo).
  bool _routeCovered = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) appRouteObserver.subscribe(this, route);
  }

  @override
  void didPushNext() {
    _routeCovered = true;
    setMapPointerEvents(false);
  }

  @override
  void didPopNext() {
    _routeCovered = false;
    setMapPointerEvents(true);
  }

  @override
  void dispose() {
    appRouteObserver.unsubscribe(this);
    if (_routeCovered) setMapPointerEvents(true);
    _listCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  /// ปรับกล้องให้เห็นแปลงที่โหลดมาทั้งหมด — refit เมื่อชุด items เปลี่ยน
  void _maybeFit(PlotActivitiesViewModel vm) {
    if (_mapCtrl == null ||
        vm.items.isEmpty ||
        identical(_fittedItems, vm.items)) {
      return;
    }
    _fittedItems = vm.items;
    final ctrl = _mapCtrl;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (ctrl == null || !mounted) return;
      double minLat = 90, maxLat = -90, minLng = 180, maxLng = -180;
      var n = 0;
      for (final p in vm.items) {
        final lat = p.centerLat;
        final lng = p.centerLng;
        if (lat == null || lng == null) continue;
        n++;
        if (lat < minLat) minLat = lat;
        if (lat > maxLat) maxLat = lat;
        if (lng < minLng) minLng = lng;
        if (lng > maxLng) maxLng = lng;
      }
      if (n == 0) return;
      const pad = 0.005; // ~500 ม. กันจุดเดียว zoom ลึกเกิน
      ctrl.animateCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(
            southwest: LatLng(minLat - pad, minLng - pad),
            northeast: LatLng(maxLat + pad, maxLng + pad),
          ),
          30,
        ),
      );
    });
  }

  /// ปุ่มโฟกัส — บินกล้องไปตำแหน่งผู้ใช้ปัจจุบัน (GPS)
  Future<void> _locateMe(PlotActivitiesViewModel vm) async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final pos = await vm.currentPosition();
      if (!mounted) return;
      if (pos == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('ไม่พบตำแหน่งปัจจุบัน — เปิด GPS แล้วลองใหม่'),
          ),
        );
        return;
      }
      _mapCtrl?.animateCamera(
        CameraUpdate.newLatLngZoom(LatLng(pos.latitude, pos.longitude), 16),
      );
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  /// ปุ่ม "แสดงผลบนแผนที่" → MapView เต็มจอโหมดแผนที่แปลง
  /// (ไม่เด้งหน้าดาวน์โหลดซ้ำ; ฟิลเตอร์ปีส่งต่อให้ viewport fetch ด้วย)
  void _openFullMap(PlotActivitiesViewModel vm) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MapView(
          parcelBrowser: true,
          autoPromptDownload: false,
          createViewModel: () => createMapViewModel(
            context,
            canDrawManually: false,
            yearAllowlist: vm.years.isEmpty ? null : {...vm.years},
          ),
        ),
      ),
    );
  }

  /// ปุ่ม "เลือก" บนการ์ด — mark การ์ดไว้ + เด้งไปแผนที่เต็มจอบินไป
  /// แปลงนั้นและแสดง sheet ข้อมูลแปลงทันที (polygon แปลงถูก seed
  /// เข้าแผนที่ด้วย เห็นขอบแปลงแม้ยังไม่ได้ดาวน์โหลดชุดนั้น)
  void _openParcelMap(PlotListItem item, PlotActivitiesViewModel vm) {
    if (vm.selectedId != item.id) vm.select(item.id);
    final parcel = Parcel(
      id: item.id,
      name: item.name,
      owner: item.farmerName,
      productionYear: item.productionYear,
      points: item.points,
      centerOverride: item.centerLat != null && item.centerLng != null
          ? ll.LatLng(item.centerLat!, item.centerLng!)
          : null,
      meta: ParcelMeta({
        if (item.sequenceNo != null) 'sequenceNo': item.sequenceNo,
        if (item.rootNo != null) 'rootNo': item.rootNo,
        if (item.village != null) 'village': item.village,
        if (item.subdistrict != null) 'subdistrict': item.subdistrict,
        if (item.district != null) 'district': item.district,
        if (item.province != null) 'province': item.province,
        if (item.caneType != null) 'caneType': item.caneType,
        if (item.caneVariety != null) 'caneVariety': item.caneVariety,
        if (item.caneGroup != null) 'caneGroup': item.caneGroup,
        if (item.zone != null) 'zone': item.zone,
      }),
    );
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MapView(
          parcelBrowser: true,
          autoPromptDownload: false,
          focusParcel: parcel,
          createViewModel: () => createMapViewModel(
            context,
            canDrawManually: false,
            initialParcels: [parcel],
            yearAllowlist: vm.years.isEmpty ? null : {...vm.years},
          ),
        ),
      ),
    );
  }

  Future<void> _openFilters(PlotActivitiesViewModel vm) {
    // snapshot ค่าปัจจุบันเป็น Set — apply ทีเดียวตอนกด "ใช้ตัวกรอง"
    var years = {...vm.years};
    var zones = {...vm.zones};
    var caneTypes = {...vm.caneTypes};
    var planted = {...vm.planted};
    var groupKinds = {...vm.groupKinds};
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Iconsax.setting_4, color: AppColors.green),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'ตัวกรองแปลง',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setS(() {
                        years.clear();
                        zones.clear();
                        caneTypes.clear();
                        planted.clear();
                        groupKinds.clear();
                      }),
                      child: const Text(
                        'ล้างทั้งหมด',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // null = "ไม่มีปีการผลิต" — backend รองรับ nullYear
                // ทำให้หาแปลงที่ยังไม่ระบุปีได้ (เดิมเลือกไม่ได้เลย)
                _filterMulti<String?>(
                  label: 'ปีการผลิต',
                  icon: Icons.calendar_today,
                  selected: years,
                  options: {
                    null: 'ไม่มีปีการผลิต',
                    for (final y in vm.yearOptions) y: y,
                  },
                  onChanged: (s) => setS(() {}),
                ),
                const SizedBox(height: 12),
                _filterMulti<String>(
                  label: 'เขต',
                  icon: Iconsax.location,
                  selected: zones,
                  options: {for (final z in vm.zoneOptions) z: z},
                  onChanged: (s) => setS(() {}),
                ),
                const SizedBox(height: 12),
                _filterMulti<String>(
                  label: 'ประเภทของอ้อย',
                  icon: Iconsax.hierarchy,
                  selected: caneTypes,
                  options: {for (final t in vm.caneTypeOptions) t: t},
                  onChanged: (s) => setS(() {}),
                ),
                const SizedBox(height: 12),
                _filterMulti<bool>(
                  label: 'สถานะการปลูก',
                  icon: Iconsax.tree,
                  selected: planted,
                  options: const {true: 'ปลูกแล้ว', false: 'ยังไม่ปลูก'},
                  onChanged: (s) => setS(() {}),
                ),
                const SizedBox(height: 12),
                _filterMulti<String>(
                  label: 'กลุ่มงาน',
                  icon: Iconsax.people,
                  selected: groupKinds,
                  options: const {
                    'harvest': 'กลุ่มตัด',
                    'maintain': 'กลุ่มบำรุง',
                  },
                  onChanged: (s) => setS(() {}),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    vm.applyFilters(
                      years: years,
                      zones: zones,
                      caneTypes: caneTypes,
                      planted: planted,
                      groupKinds: groupKinds,
                    );
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.green,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text(
                    'ใช้ตัวกรอง',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// ช่องเลือกฟิลเตอร์ — สไตล์เดียวกับการ์ดฟิลด์ในหน้าบันทึกการวัด:
  /// การ์ดขาว (icon+label หัวการ์ด) + กล่องเทาด้านในแสดงค่า
  Widget _filterMulti<T>({
    required String label,
    required IconData icon,
    required Set<T> selected,
    required Map<T, String> options,
    required ValueChanged<Set<T>> onChanged,
  }) {
    final display = selected.isEmpty
        ? 'ทั้งหมด'
        : selected.length == 1
        ? (options[selected.first] ?? 'ทั้งหมด')
        : 'เลือกแล้ว ${selected.length}';
    final active = selected.isNotEmpty;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _pickMulti<T>(
        label: label,
        selected: selected,
        options: options,
        onChanged: onChanged,
      ),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? AppColors.green : Colors.black26,
            width: active ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 22, color: AppColors.green),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: Colors.black87,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.grey.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.black12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      display,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        color: active ? null : Colors.black45,
                      ),
                    ),
                  ),
                  Icon(
                    Iconsax.arrow_circle_down,
                    size: 28,
                    color: active ? AppColors.green : Colors.black87,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// ตัวเลือกเด้งเป็น popup กลางจอ — เลือกได้หลายค่า (toggle)
  /// "ทั้งหมด" = ล้าง selection; กด "เสร็จ" หรือแตะพื้นหลังเพื่อปิด
  void _pickMulti<T>({
    required String label,
    required Set<T> selected,
    required Map<T, String> options,
    required ValueChanged<Set<T>> onChanged,
  }) {
    showDialog(
      context: context,
      builder: (ctx) {
        // query อยู่นอก StatefulBuilder — ไม่งั้นโดน reset ทุก rebuild
        var query = '';
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            // ตรงก่อน — ไม่เจอค่อยหาคำใกล้เคียง (helper กลาง)
            final filtered = fuzzySearch(
              options.entries,
              query,
              (e) => e.value,
            );
            void toggle(T key) {
              setSheet(() {
                if (selected.contains(key)) {
                  selected.remove(key);
                } else {
                  selected.add(key);
                }
              });
              onChanged(selected); // อัปเดตข้อความบนช่องใน filter sheet
            }

            Widget tile(String text, bool on, VoidCallback onTap) => Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onTap, // toggle เฉยๆ ไม่ปิด dialog
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: on ? const Color(0xFFE8F5E9) : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: on ? AppColors.green : const Color(0xFFDDDDDD),
                      width: on ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          text,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: on ? FontWeight.w700 : FontWeight.w400,
                            color: on ? AppColors.green : Colors.black87,
                          ),
                        ),
                      ),
                      if (on)
                        const Icon(
                          Iconsax.tick_circle,
                          color: AppColors.green,
                          size: 24,
                        ),
                    ],
                  ),
                ),
              ),
            );
            return Dialog(
              backgroundColor: Colors.white,
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 24,
                vertical: 24,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 480),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 8, 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              label,
                              style: const TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: const Text(
                              'เสร็จ',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
                      child: TextField(
                        textAlign: TextAlign.start,
                        style: const TextStyle(fontSize: 18),
                        onChanged: (q) => setSheet(() => query = q),
                        decoration: InputDecoration(
                          hintText: 'ค้นหา',
                          hintStyle: const TextStyle(fontSize: 17),
                          prefixIcon: const Icon(Iconsax.search_normal),
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.only(top: 12),
                        children: [
                          tile('ทั้งหมด', selected.isEmpty, () {
                            setSheet(() => selected.clear());
                            onChanged(selected);
                          }),
                          for (final e in filtered)
                            tile(
                              e.value,
                              selected.contains(e.key),
                              () => toggle(e.key),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<PlotActivitiesViewModel>();
    _maybeFit(vm);
    _maybeFocusSelected(vm);
    // ไม่มี AppBar เขียว — แผนที่ย่อขึ้นไปชิดขอบบนของจอทับ status bar
    // เหมือนหน้าวัดพื้นที่ ปุ่ม back/เข็มทิศ/ประเภทแผนที่/ซูม ลอยอยู่บนแผนที่
    final topPad = MediaQuery.of(context).padding.top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        body: Column(
          children: [
            SizedBox(
              height: MediaQuery.sizeOf(context).height / 3 + topPad,
              child: Stack(
                children: [
                  GoogleMap(
                    initialCameraPosition: const CameraPosition(
                      target: LatLng(15.2, 103.1),
                      zoom: 10,
                    ),
                    // แผนที่ถนน — ภาพดาวเทียมพื้นที่ไร่อ้อยเขียวล้วน
                    // ดูเหมือนพื้นสีเขียวเปล่าๆ ไม่ใช่แผนที่
                    mapType: _mapType,
                    markers: _miniMarkers(vm),
                    // polygon แปลงที่วัดจริง — เห็นขอบแปลงตอนซูม
                    // แปลงที่เลือกเขียวหนา แปลงอื่นเส้นบางจางๆ
                    polygons: {
                      for (final p in vm.items)
                        if (p.points.length >= 3)
                          Polygon(
                            polygonId: PolygonId(p.id),
                            points: [
                              for (final pt in p.points)
                                LatLng(pt.latitude, pt.longitude),
                            ],
                            strokeColor: vm.selectedId == p.id
                                ? AppColors.gold
                                : const Color(0x66FFFFFF),
                            strokeWidth: vm.selectedId == p.id ? 3 : 1,
                            fillColor: vm.selectedId == p.id
                                ? AppColors.gold.withValues(alpha: 0.3)
                                : const Color(0x22FFFFFF),
                          ),
                    },
                    // เลื่อนดู + ซูม + หมุนได้ตามปกติ — บน web wheel
                    // ไม่ซูม (cooperative) ต้อง Ctrl+wheel กัน scroll
                    // หน้า list แล้วแผนที่โดนซูมตาม
                    scrollGesturesEnabled: true,
                    zoomGesturesEnabled: true,
                    webGestureHandling: WebGestureHandling.cooperative,
                    rotateGesturesEnabled: true,
                    tiltGesturesEnabled: false,
                    myLocationButtonEnabled: false,
                    zoomControlsEnabled: false,
                    compassEnabled: false,
                    mapToolbarEnabled: false,
                    onMapCreated: (c) {
                      _mapCtrl = c;
                      _fittedItems = null;
                      _maybeFit(vm);
                      // remount khi đang bị route khácทับ — element mới
                      // mặc định pointer-events:auto, phải chặn lại
                      if (_routeCovered) setMapPointerEvents(false);
                    },
                    onCameraMove: (pos) {
                      // rebuild เฉพาะตอนหมุน — เข็มทิศต้องขึ้น/หมุนตาม
                      final rotated =
                          (pos.bearing - _miniCam.bearing).abs() > 0.5;
                      _miniCam = pos;
                      if (rotated) setState(() {});
                    },
                  ),
                  // ปุ่ม back ลอยมุมซ้ายบน — แทน AppBar เดิม
                  // PointerInterceptor กัน tap ทะลุลงแผนที่บน web
                  Positioned(
                    top: topPad + 12,
                    left: 16,
                    child: PointerInterceptor(
                      child: GestureDetector(
                        onTap: () => Navigator.of(context).pop(),
                        child: const MapButton(
                          icon: Iconsax.arrow_left,
                          loading: false,
                        ),
                      ),
                    ),
                  ),
                  // controls ขวาบน — เข็มทิศ / ประเภทแผนที่ / ซูม +-
                  // PointerInterceptor ครอบทีละปุ่ม — ช่องว่างระหว่าง
                  // ปุ่มยังกดแผนที่ได้ ไม่กลายเป็น dead zone
                  Positioned(
                    top: topPad + 12,
                    right: 16,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_miniCam.bearing.abs() > 0.5)
                          PointerInterceptor(
                            child: GestureDetector(
                              onTap: _resetNorth,
                              child: CompassButton(bearing: _miniCam.bearing),
                            ),
                          ),
                        if (_miniCam.bearing.abs() > 0.5)
                          const SizedBox(height: 10),
                        // โฟกัสตำแหน่งผู้ใช้ — เหนือปุ่มประเภทแผนที่
                        PointerInterceptor(
                          child: GestureDetector(
                            onTap: () => _locateMe(vm),
                            child: MapButton(
                              icon: Iconsax.gps,
                              loading: _locating,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        PointerInterceptor(
                          child: GestureDetector(
                            onTap: _pickMapType,
                            child: const MapButton(
                              icon: Iconsax.layer,
                              loading: false,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        PointerInterceptor(
                          child: GestureDetector(
                            onTap: () =>
                                _mapCtrl?.animateCamera(CameraUpdate.zoomIn()),
                            child: const MapButton(
                              icon: Iconsax.add,
                              loading: false,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        PointerInterceptor(
                          child: GestureDetector(
                            onTap: () =>
                                _mapCtrl?.animateCamera(CameraUpdate.zoomOut()),
                            child: const MapButton(
                              icon: Iconsax.minus,
                              loading: false,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      textAlign: TextAlign.start,
                      onChanged: (v) {
                        vm.setSearch(v);
                        // rebuild ให้ปุ่ม × โผล่/หายตามข้อความ
                        setState(() {});
                      },
                      onSubmitted: (_) => vm.submitSearch(),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: 'ค้นหาจาก ชื่อ, รหัสพื้นที่, รหัสชาวไร่',
                        hintStyle: const TextStyle(
                          fontSize: 14,
                          color: Colors.black38,
                        ),
                        // แว่นขยายกดได้ — ค้นหาทันทีเหมือนกดค้นบนคีย์บอร์ด
                        prefixIcon: GestureDetector(
                          onTap: vm.submitSearch,
                          child: const Icon(
                            Iconsax.search_normal_1,
                            size: 24,
                            color: AppColors.green,
                          ),
                        ),
                        // ปุ่ม × ล้างข้อความ — โผล่เฉพาะตอนมีข้อความ
                        suffixIcon: _searchCtrl.text.isEmpty
                            ? null
                            : GestureDetector(
                                onTap: () {
                                  _searchCtrl.clear();
                                  vm.setSearch('');
                                  vm.submitSearch();
                                },
                                child: const Icon(
                                  Iconsax.close_circle,
                                  size: 24,
                                  color: Colors.black54,
                                ),
                              ),
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: Color(0xFFDDDDDD),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: Color(0xFFDDDDDD),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // ดาวน์โหลดข้อมูลแปลง+จุดเสี่ยงใหม่ — กรอบเขียว
                  // ชุดเดียวกับปุ่มฟิลเตอร์
                  SizedBox(
                    height: 46,
                    width: 46,
                    child: ElevatedButton(
                      onPressed: _downloading ? null : () => _openDownload(vm),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFE8E8E8),
                        elevation: 2,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: EdgeInsets.zero,
                      ),
                      child: _downloading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Image.asset(
                              'assets/icons/download_3580085.png',
                              width: 30,
                              height: 30,
                              fit: BoxFit.contain,
                            ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _FilterButton(
                    count: vm.activeFilterCount,
                    onPressed: () => _openFilters(vm),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => _openFullMap(vm),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.green,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: Text(
                    'แสดงผลบนแผนที่ จำนวน [${vm.total}] รายการ',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(child: _listBody(vm)),
          ],
        ),
      ),
    );
  }

  Widget _listBody(PlotActivitiesViewModel vm) {
    if (vm.loading) {
      // skeleton รูปการ์ดจริง — thumb ซ้าย + ข้อความ + ปุ่ม
      // เลือกขวา ตำแหน่งเดียวกับ _PlotCard
      return SkeletonPulse(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          itemCount: 4,
          itemBuilder: (_, _) => const _PlotCardSkeleton(),
        ),
      );
    }
    if (vm.items.isEmpty) {
      if (vm.error != null) {
        return _ErrorState(message: vm.error!, onRetry: vm.refresh);
      }
      return const Center(
        child: Text('ไม่พบแปลงตามเงื่อนไข', style: TextStyle(fontSize: 16)),
      );
    }
    // แปลงที่เลือกขึ้นการ์ดแรกของ list — เรียงเฉพาะชั้นแสดงผล
    // (ไม่ยุ่งลำดับ items จริงที่ backend ใช้ cursor แบ่งหน้า)
    final selIdx = vm.selectedId == null
        ? -1
        : vm.items.indexWhere((p) => p.id == vm.selectedId);
    int displayIndex(int i) {
      if (selIdx <= 0) return i;
      if (i == 0) return selIdx;
      return i <= selIdx ? i - 1 : i;
    }

    return RefreshIndicator(
      onRefresh: vm.refresh,
      child: ListView.builder(
        controller: _listCtrl,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        itemCount: vm.items.length + 1,
        itemBuilder: (ctx, i) {
          if (i == vm.items.length) {
            if (vm.loadingMore) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (!vm.hasMore) {
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: Text(
                    'แสดงครบ ${vm.items.length} แปลงแล้ว',
                    style: const TextStyle(color: Colors.black45, fontSize: 14),
                  ),
                ),
              );
            }
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: vm.loadMore,
                  icon: const Icon(Iconsax.arrow_down, size: 24),
                  label: const Text(
                    'โหลดเพิ่ม',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.green,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            );
          }
          final item = vm.items[displayIndex(i)];
          return _PlotCard(
            item: item,
            loader: vm.satThumb,
            selected: vm.selectedId == item.id,
            onSelect: () => _openParcelMap(item, vm),
            onTap: () {
              // แตะการ์ดเดิมซ้ำก็ซูมใหม่ — reset guard ก่อน select
              _lastFocusedId = null;
              vm.select(item.id);
            },
          );
        },
      ),
    );
  }
}

/// ปุ่มฟิลเตอร์ข้างแถบแผนที่ — ขอบเขียว + badge นับฟิลเตอร์ที่ใช้
class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.count, required this.onPressed});

  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      SizedBox(
        height: 46,
        width: 46,
        child: ElevatedButton(
          onPressed: onPressed,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFE8E8E8),
            elevation: 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            padding: EdgeInsets.zero,
          ),
          child: const Icon(Iconsax.setting_4, size: 28, color: Colors.black87),
        ),
      ),
      if (count > 0)
        Positioned(
          top: -2,
          right: -2,
          child: CircleAvatar(
            radius: 9,
            backgroundColor: AppColors.gold,
            child: Text(
              '$count',
              style: const TextStyle(
                fontSize: 11,
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
    ],
  );
}

class _PlotCard extends StatelessWidget {
  const _PlotCard({
    required this.item,
    required this.loader,
    required this.selected,
    required this.onSelect,
    required this.onTap,
  });

  final SatThumbLoader loader;
  final PlotListItem item;
  final bool selected;
  final VoidCallback onSelect;

  /// แตะตัวการ์ด — เลือกแปลงให้แผนที่ย่อซูมไปหา
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = item;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      color: const Color(0xFFF2F2F2),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? AppColors.gold : const Color(0xFFE0E0E0),
          width: selected ? 3 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // รูปแปลงดาวเทียมแบนเนอร์เต็มกว้าง (แบบเดียวกับการ์ด
            // หน้าสถานะแปลง) — width ต้องเป็นตัวเลขจริงเพราะ loader
            // เอาไป round() ขอ tile
            Stack(
              children: [
                LayoutBuilder(
                  builder: (context, c) => SatelliteThumb(
                    points: p.points,
                    cacheKey: p.id,
                    loader: loader,
                    fallback: ParcelOutline(points: p.points),
                    width: c.maxWidth,
                    height: 120,
                    radius: 0,
                  ),
                ),
                // ป้ายติ๊กทองมุมขวาบนรูป — บอกว่าเลือกอยู่
                if (selected)
                  const Positioned(
                    top: 8,
                    right: 8,
                    child: CircleAvatar(
                      radius: 14,
                      backgroundColor: AppColors.gold,
                      child: Icon(
                        Iconsax.tick_circle,
                        size: 20,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              // ปุ่มเลือกชิดขวาบนสุด ระดับเดียวกับชื่อแปลง
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 5),
                        if (p.sequenceNo != null)
                          Text(
                            'เลขแปลง ${p.sequenceNo}',
                            style: const TextStyle(
                              color: Colors.black54,
                              fontSize: 17,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        if (p.farmerName != null)
                          Text(
                            'ชื่อชาวไร่ ${p.farmerName}',
                            style: const TextStyle(
                              color: Colors.black54,
                              fontSize: 17,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        if (p.farmerCode != null)
                          Text(
                            'รหัสชาวไร่ ${p.farmerCode}',
                            style: const TextStyle(
                              color: Colors.black54,
                              fontSize: 17,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        const SizedBox(height: 8),
                        // พื้นที่เขียวหนาชิดซ้าย — ปุ่มเลือกอยู่นอก
                        // column กึ่งกลางขวาของบล็อกทั้งหมด
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'พื้นที่ ${p.areaThai}',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: AppColors.green,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  _SelectButton(onPressed: onSelect),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// skeleton การ์ดแปลง — รูปทรง/ตำแหน่งเดียวกับ _PlotCard จริง:
/// thumb 92×92 ซ้าย / ชื่อ + 3 บรรทัดข้อมูล + พื้นที่ชิดขวา /
/// ปุ่มเลือกกึ่งกลางขวา
class _PlotCardSkeleton extends StatelessWidget {
  const _PlotCardSkeleton();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE0E0E0)),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkelBox(width: double.infinity, height: 120, radius: 0),
          Padding(
            padding: EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkelLine(width: 140, height: 16),
                SizedBox(height: 9),
                SkelLine(width: 90),
                SizedBox(height: 6),
                SkelLine(width: 110),
                SizedBox(height: 6),
                SkelLine(width: 140),
                SizedBox(height: 12),
                Row(
                  children: [
                    SkelLine(width: 110),
                    Spacer(),
                    SkelBox(width: 62, height: 38, radius: 19),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// ปุ่มเลือก — นิ่งเดิมตลอด (ไม่มี animation) เขียวทึบ "เลือก"
/// กดแล้วเด้งไปแผนที่เต็มจอแสดงข้อมูลแปลงนั้น
class _SelectButton extends StatelessWidget {
  const _SelectButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.green,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      child: const Text('เลือก'),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Iconsax.warning_2, size: 56, color: Colors.black38),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onRetry,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.green,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: const Text('ลองอีกครั้ง', style: TextStyle(fontSize: 18)),
            ),
          ),
        ],
      ),
    ),
  );
}
