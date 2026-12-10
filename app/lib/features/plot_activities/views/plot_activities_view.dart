import 'package:flutter/foundation.dart' show kIsWeb;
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
import 'package:brr/core/utils/thai_date.dart';
import 'package:brr/core/widgets/result_dialog.dart';
import 'package:brr/core/widgets/skeleton.dart';
import 'package:brr/features/auth/viewmodels/auth_viewmodel.dart';
import 'package:brr/features/map/models/parcel.dart';
import 'package:brr/features/map/models/parcel_meta.dart';
import 'package:brr/features/map/models/sat_thumb.dart';
import 'package:brr/features/map/widgets/map_mount.dart';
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

part 'plot_activities_filters.dart';
part 'plot_activities_interactions.dart';
part 'plot_activities_widgets.dart';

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
  // จุดตำแหน่งผู้ใช้ + accuracy — เซ็ตหลังกดปุ่มโฟกัส GPS
  LatLng? _mePos;
  double? _meAcc;
  final _listCtrl = ScrollController();
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  List<PlotListItem>? _fittedItems;
  String? _lastFocusedId;
  MapType _mapType = MapType.satellite;
  bool _locating = false;
  bool _downloading = false;
  /// กันเรียก updateUser ซ้ำทุก rebuild ตอน accountId ยังเท่าเดิม
  String? _pushedAccountId;

  /// แผนที่ย่อสร้างหลัง transition จบ — สร้างระหว่างหน้าเลื่อน
  /// ทำให้กดเข้าหน้านี้แล้วเฟรมค้าง
  bool _mapReady = false;
  VoidCallback? _cancelMapMount;

  CameraPosition _miniCam = const CameraPosition(
    target: LatLng(15.2, 103.1),
    zoom: 10,
  );

  /// setState ผ่าน method ธรรมดา — part files เรียก setState ตรงๆ
  /// ไม่ได้ (protected member ข้าม extension boundary)
  void _rebuild(VoidCallback fn) => setState(fn);

  /// Route อื่น (sheet/dialog/หน้า push) กำลังทับ mini-map — ตัด
  /// pointer-events ของ platform view เพื่อ DOM event ไม่ทะลุลง
  /// map div (web: ลาก sheet แล้วแผนที่เลื่อนตาม)
  bool _routeCovered = false;

  @override
  void initState() {
    super.initState();
    // rebuild ให้ปุ่ม × โผล่ตอนโฟกัสช่องค้น (แม้ยังไม่พิมพ์)
    _searchFocus.addListener(() => setState(() {}));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) appRouteObserver.subscribe(this, route);
    _cancelMapMount ??= mountMapAfterTransition(context, () {
      if (mounted) setState(() => _mapReady = true);
    });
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
    _cancelMapMount?.call();
    if (_routeCovered) setMapPointerEvents(true);
    _listCtrl.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<PlotActivitiesViewModel>();
    // /me hydrate ได้ accountId ทีหลังสร้าง VM — watch Auth เพื่อ
    // รับค่าใหม่ แล้วส่งต่อให้กรองด้วย DB id (ไม่ใช่ Keycloak sub)
    final session = context.watch<AuthViewModel>().user;
    if (session?.accountId != _pushedAccountId ||
        session?.username != vm.user?.username) {
      _pushedAccountId = session?.accountId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) vm.updateUser(session);
      });
    }
    _maybeFit(vm);
    _maybeFocusSelected(vm);
    // ไม่มี AppBar เขียว — แผนที่ย่อขึ้นไปชิดขอบบนของจอทับ status bar
    // เหมือนหน้าวัดพื้นที่ ปุ่ม back/เข็มทิศ/ประเภทแผนที่/ซูม ลอยอยู่บนแผนที่
    final topPad = MediaQuery.of(context).padding.top;
    // คีย์บอร์ดเด้งตอนพิมพ์ค้นหา — หดแผนที่ย่อเหลือ ~10% ของพื้นที่ว่าง
    // การ์ดได้ ~90% (เดิมกิน 1/3 จอทิ้งไว้ การ์ดเหลือแค่เศษนิ้วมองไม่เห็นผล)
    final kb = MediaQuery.viewInsetsOf(context).bottom;
    final screenH = MediaQuery.sizeOf(context).height;
    final mapH = kb > 0
        ? (screenH - kb) * 0.1 + topPad
        : screenH / 3 + topPad;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        body: Stack(
          children: [
            Column(
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              child: SizedBox(
              height: mapH,
              child: Stack(
                children: [
                  if (_mapReady)
                  GoogleMap(
                    initialCameraPosition: const CameraPosition(
                      target: LatLng(15.2, 103.1),
                      zoom: 10,
                    ),
                    // แผนที่ถนน — ภาพดาวเทียมพื้นที่ไร่อ้อยเขียวล้วน
                    // ดูเหมือนพื้นสีเขียวเปล่าๆ ไม่ใช่แผนที่
                    mapType: _mapType,
                    markers: {
                      ..._miniMarkers(vm),
                      // หมุดแดงตำแหน่งผู้ใช้ — ขึ้นหลังกดโฟกัส GPS
                      if (_mePos != null)
                        Marker(
                          markerId: const MarkerId('me'),
                          position: _mePos!,
                          icon: BitmapDescriptor.defaultMarkerWithHue(
                            BitmapDescriptor.hueRed,
                          ),
                        ),
                    },
                    // วงกลม accuracy รอบจุดผู้ใช้ — น้ำเงินสดตัดกับ
                    // ภาพดาวเทียม (เขียว/น้ำตาล) และสี polygon ทุกสี
                    // min 50 ม. — GPS fix เล็กๆ (emulator ~0-5 ม.) ที่ z16
                    // เล็กกว่าสิบพิกเซลมองไม่เห็น; accuracy ไม่มี → default 50
                    circles: {
                      if (!kIsWeb && _mePos != null)
                        Circle(
                          circleId: const CircleId('me-acc'),
                          center: _mePos!,
                          radius: (_meAcc ?? 50.0)
                              .clamp(50.0, 500.0)
                              .toDouble(),
                          fillColor: const Color(
                            0xFF2979FF,
                          ).withValues(alpha: 0.15),
                          strokeColor: const Color(
                            0xFF2979FF,
                          ).withValues(alpha: 0.8),
                          strokeWidth: 2,
                        ),
                    },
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
                    // คีย์บอร์ดเด้ง → แผนที่เหลือแถบบาง ปิด gesture
                    // กันแตะ/ลากเผลอตอนพิมพ์ค้น (tap ทะลุไม่ให้แกว่งแผนที่)
                    scrollGesturesEnabled: kb <= 0,
                    zoomGesturesEnabled: kb <= 0,
                    webGestureHandling: WebGestureHandling.cooperative,
                    rotateGesturesEnabled: kb <= 0,
                    tiltGesturesEnabled: false,
                    myLocationButtonEnabled: false,
                    zoomControlsEnabled: false,
                    compassEnabled: false,
                    mapToolbarEnabled: false,
                    onMapCreated: (c) {
                      _mapCtrl = c;
                      _fittedItems = null;
                      _maybeFit(vm);
                      // remount ตอนถูก route อื่นทับ — element ใหม่
                      // เริ่ม pointer-events:auto ต้องปิดคืน
                      if (_routeCovered) setMapPointerEvents(false);
                    },
                    onCameraMove: (pos) {
                      // rebuild เฉพาะตอนหมุน — เข็มทิศต้องขึ้น/หมุนตาม
                      final rotated =
                          (pos.bearing - _miniCam.bearing).abs() > 0.5;
                      _miniCam = pos;
                      if (rotated) setState(() {});
                    },
                  )
                  else
                    const ColoredBox(color: Color(0xFFE0E0E0)),
                  // controls ขวาบน — เข็มทิศ / ประเภทแผนที่ / ซูม +-
                  // PointerInterceptor ครอบทีละปุ่ม — ช่องว่างระหว่าง
                  // ปุ่มยังกดแผนที่ได้ ไม่กลายเป็น dead zone
                  // ซ่อนตอนคีย์บอร์ดเด้ง — แผนที่เหลือแถบบาง ปุ่มถูก
                  // คลิปครึ่งๆ ดูรกและไม่มีประโยชน์ตอนค้นหา
                  if (kb <= 0)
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
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      focusNode: _searchFocus,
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
                        // ปุ่ม × — โผล่ตอนมีข้อความหรือโฟกัสอยู่
                        // (ช่องว่างแต่คีย์บอร์ดเด้งก็กดหุบคีย์บอร์ดได้)
                        suffixIcon: _searchCtrl.text.isEmpty &&
                                !_searchFocus.hasFocus
                            ? null
                            : GestureDetector(
                                onTap: () {
                                  _searchCtrl.clear();
                                  vm.setSearch('');
                                  vm.submitSearch();
                                  FocusScope.of(context).unfocus();
                                },
                                child: const Icon(
                                  Icons.close,
                                  size: 30,
                                  color: Colors.black87,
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
                          : Stack(
                              alignment: Alignment.center,
                              children: [
                                for (final d in const [
                                  Offset(0, 0),
                                  Offset(0.8, 0),
                                  Offset(-0.8, 0),
                                  Offset(0, 0.8),
                                  Offset(0, -0.8),
                                ])
                                  Transform.translate(
                                    offset: d,
                                    child: const Icon(
                                      Iconsax.import,
                                      size: 28,
                                      color: Colors.black87,
                                    ),
                                  ),
                              ],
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
            // แท็บแปลงของฉัน / แปลงทั้งหมด — ของฉันกรองด้วย
            // accountId หรือรหัสชาวไร่ (ห้ามเทียบ Keycloak sub)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: _OwnershipTab(
                      label: 'แปลงของฉัน',
                      selected: vm.scope == PlotOwnershipScope.mine,
                      onTap: () => vm.setScope(PlotOwnershipScope.mine),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _OwnershipTab(
                      label: 'แปลงทั้งหมด',
                      selected: vm.scope == PlotOwnershipScope.all,
                      onTap: () => vm.setScope(PlotOwnershipScope.all),
                    ),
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
            // ป้ายเวลาของข้อมูลที่แสดง — ของ cache เก่าแค่ไหนรู้ได้
            // ทันที กันงงตอน server มีข้อมูลใหม่แต่ list ยังของเก่า
            if (vm.dataAsOf != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'อัปเดตล่าสุด ${formatThaiDateTime(vm.dataAsOf!)}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.black45,
                    ),
                  ),
                ),
              ),
            Expanded(child: _listBody(vm)),
          ],
        ),
            // ปุ่ม back ลอยมุมซ้ายบนนอกแผนที่ — อยู่ตลอดแม้แผนที่
            // หด (เดิมอยู่ในแผนที่ หดตามแล้วหาย) แต่ซ่อนตอนคีย์บอร์ด
            // เด้งตาม feedback — ปุ่มลอยทั้งหมดอยู่ใต้การ์ด
            // ปุ่ม × ในช่องค้นเป็นทางกลับแทน
            // PointerInterceptor กัน tap ทะลุลงแผนที่บน web
            if (kb <= 0)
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
          ],
        ),
      ),
    );
  }

  Widget _listBody(PlotActivitiesViewModel vm) {
    // skeleton เฉพาะตอนยังไม่มีของโชว์ — ถ้า SWR cache เติม items
    // แล้วให้เห็น list เก่าระหว่าง fetch สด (loading ทับ cache ทิ้ง
    // ทำ SWR ไม่เคยแสดงผลเลย)
    if (vm.loading && vm.items.isEmpty) {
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
      // ข้อความเข้ม + ปุ่มรีลอง — เดิมตัวอักษรจาง ดูเหมือนจอว่าง
      // ทั้งที่มีตัวเลขบนปุ่มเขียว (user งงว่าไม่มีปุ่มเลือก)
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'ไม่พบแปลงตามเงื่อนไข',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: Colors.black87,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'ปุ่มเลือกอยู่บนการ์ดแปลงด้านล่างเมื่อมีรายการ',
                style: TextStyle(fontSize: 15, color: Colors.black87),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: vm.refresh,
                style: FilledButton.styleFrom(backgroundColor: AppColors.green),
                child: const Text('โหลดใหม่'),
              ),
            ],
          ),
        ),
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
