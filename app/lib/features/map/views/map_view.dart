import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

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
import 'package:brr/core/widgets/error_retry_view.dart';
import 'package:brr/core/widgets/plot_filter_sheet.dart';
import 'package:brr/features/map/models/parcel.dart';
import 'package:brr/features/map/viewmodels/map_viewmodel.dart';
import 'package:brr/features/map/views/web_map_kick_stub.dart'
    if (dart.library.js_interop) 'package:brr/features/map/views/web_map_kick_web.dart';
import 'package:brr/features/map/viewmodels/plot_download_viewmodel.dart';
import 'package:brr/features/map/views/drafts_view.dart';
import 'package:brr/features/map/views/plot_download_view.dart';
import 'package:brr/features/map/widgets/map_bottom_bar.dart';
import 'package:brr/features/map/widgets/map_mount.dart';
import 'package:brr/features/map/widgets/map_skeleton.dart';
import 'package:brr/features/map/widgets/map_widgets.dart';
import 'package:brr/features/map/widgets/parcel_info_sheet.dart';
import 'package:brr/features/map/widgets/risk_point_sheet.dart';
part 'map_view_interactions.dart';
part 'map_view_sections.dart';

/// Area-measurement screen — plots parcel boundaries from the backend
/// as polygons + pins, and supports drafting a new parcel by tapping
/// points on the map (เพิ่มพิกัด / ย้อนกลับ / เสร็จสิ้น).
class MapView extends StatelessWidget {
  const MapView({
    super.key,
    this.createViewModel,
    this.parcelBrowser = false,
    this.autoPromptDownload = true,
    this.focusParcel,
  });

  /// Factory for the screen's ViewModel — the caller (usually a parent
  /// view) wires in an authenticated service when backend access is
  /// needed. The view itself never touches services directly.
  final MapViewModel Function()? createViewModel;

  /// โหมด "แผนที่แปลง" — มีปุ่มดาวน์โหลดข้อมูลแปลง + auto-open
  /// หน้าเลือกปีตอนแผนที่ว่าง. false = โหมดวัดพื้นที่ล้วน
  final bool parcelBrowser;

  /// auto-open หน้าเลือกปีตอนแผนว่าง — ปิดได้เวลาเข้าจากหน้าอื่น
  /// (เช่นกิจกรรมแปลง) ที่อยากให้เห็นแผนที่ทันที
  final bool autoPromptDownload;

  /// แปลงที่เลือกมาจากหน้าก่อนหน้า — เปิดแผนที่บินไปแปลงนั้นแล้ว
  /// เด้ง sheet ข้อมูลทันที (เช่น กด "เลือก" จากกิจกรรมแปลง)
  final Parcel? focusParcel;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => createViewModel?.call() ?? MapViewModel(),
      child: _MapBody(
        parcelBrowser: parcelBrowser,
        autoPromptDownload: autoPromptDownload,
        focusParcel: focusParcel,
      ),
    );
  }
}

class _MapBody extends StatefulWidget {
  const _MapBody({
    required this.parcelBrowser,
    this.autoPromptDownload = true,
    this.focusParcel,
  });

  final bool parcelBrowser;
  final bool autoPromptDownload;
  final Parcel? focusParcel;

  @override
  State<_MapBody> createState() => _MapBodyState();
}

class _MapBodyState extends State<_MapBody> with RouteAware {
  GoogleMapController? _controller;
  CameraPosition _camera = _initialCamera;
  bool _locating = false;
  bool _locationGranted = false;

  @override
  void initState() {
    super.initState();
    // รอ locate ครั้งแรก (เริ่มไว้ใน VM ตอน skeleton แสดงอยู่) —
    // mount GoogleMap หลังจบเท่านั้น กล้องจะเริ่มที่ตำแหน่งจริง
    // ทันที ไม่เด้งจากจุด fallback แล้วค่อย animate กลับ
    context.read<MapViewModel>().initialLocate.then((_) {
      if (mounted) setState(() => _locateReady = true);
    });
    // rebuild ตอนโฟกัสช่องค้นหาเปลี่ยน — dropdown แนะนำ
    // โชว์เฉพาะตอนโฟกัสอยู่ (เลือกแปลงแล้วหลุดโฟกัส = ซ่อน)
    _searchFocus.addListener(() {
      if (mounted) setState(() {});
    });
    // ประวัติค้นหาจากเครื่อง — dropdown โชว์ตอนช่องค้นหาว่าง
    unawaited(context.read<MapViewModel>().loadSearchHistory());
    // กล้องล่าสุดที่ผู้ใช้ดูอยู่ — mount แรกกลับจุดเดิมแทน
    // auto-locate (คนลงพื้นที่มักทำต่อจุดเดิม)
    _vm = context.read<MapViewModel>();
    // แผนที่แปลงเริ่มที่ซูมอำเภอ (z11) — เปิดโหมดภาพรวมทันที
    // ก่อน camera idle แรก ไม่งั้นเฟรมแรกวาด polygon พันตัวที่
    // มองไม่เห็นแล้วค่อยสลับเป็นจุด
    if (widget.parcelBrowser && widget.focusParcel == null) {
      _overviewMode = true;
    }
    unawaited(
      _vm.loadLastCamera().then((c) {
        if (c != null && mounted) {
          // cap zoom ที่จำ — กล้องเดิมอาจลึกถึง z21 ตอนกด
          // โฟกัส เข้าใหม่ให้ซูมออกกว้างเหมือนเดิม; _camera ต้อง
          // ใช้ค่า cap ด้วย ไม่งั้น remount หลังปิดฟอร์มจะวาปกลับ z21
          final zoom = math.min(c.zoom, 17.0);
          _savedCamera = (lat: c.lat, lng: c.lng, zoom: zoom);
          _camera = CameraPosition(target: LatLng(c.lat, c.lng), zoom: zoom);
          _overviewMode =
              widget.parcelBrowser && zoom < _MapBodyState._detailZoom;
          setState(() {});
        }
      }),
    );
    // Cap เวลารอ — GPS ไม่พร้อมภายใน 1.5วิ mount ไปก่อน
    // _initialLocate จะ animate ตำแหน่งตามมาเองเมื่อพร้อม
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (mounted && !_locateReady) {
        setState(() => _locateReady = true);
      }
    });
    // โหมดแผนที่แปลง + แผนที่ว่าง → เปิดหน้าเลือกปีทับทันที
    // flow เดิม: เลือกปี → ดาวน์โหลด → กลับมาเห็นแปลงบนแผนที่เดิม
    if (widget.parcelBrowser && widget.autoPromptDownload) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final v = context.read<MapViewModel>();
        if (v.parcels.isEmpty && !v.loading) {
          _openDownload(v, autoPrompt: true);
        }
      });
    }
  }

  /// Numbered green-pin bitmaps for draft points — สีเดียวกับเส้น
  /// polygon ที่กำลังวาด/ร่างไว้ (เขียว=ร่าง ฟ้า=บันทึกไม่มีสถานะ)
  final _pinIcons = <int, BitmapDescriptor>{};

  /// Gold-ringed variants shown while a pin is selected for moving.
  final _pinSelIcons = <int, BitmapDescriptor>{};

  /// Draft pin index currently armed for tap-to-move (0-based).
  int? _movingIndex;

  /// ฟอร์ม/route ทับแผนที่เต็มจอ — แผนที่ยัง mount อยู่แต่ถูกคลุม
  /// ด้วยพื้นทึบ (ไม่ unmount: สร้าง platform view ใหม่ขณะ
  /// transition แล้ว render ดำค้างบน emulator)
  bool _formOpen = false;

  /// info sheet ลากขึ้นทับเต็มจอ — คลุมแผนที่แบบเดียวกับ [_formOpen]
  /// แล้วเปิดออกตอน sheet หด/ปิด
  bool _infoSheetCovered = false;

  /// GPS auto-locate runs only on the first map creation — a
  /// remount after the form closes keeps the user's last camera.
  bool _didInitialLocate = false;

  /// transition ของหน้านี้จบแล้ว — ค่อย mount GoogleMap
  /// สร้าง platform view ระหว่างหน้าเลื่อนทำให้กดแล้วหน่วง
  bool _routeSettled = false;
  VoidCallback? _cancelMapMount;

  /// กล้องที่ผู้ใช้ดูค้างไว้รอบก่อน — โหลดจากเครื่องตอนเปิดหน้า;
  /// มีค่า = กลับจุดเดิมแทน auto-locate (ใช้เฉพาะ mount แรก)
  ({double lat, double lng, double zoom})? _savedCamera;

  /// VM ที่จับไว้ตอน initState — dispose ใช้จำกล้อง (อ่านผ่าน
  /// context ใน dispose ไม่ปลอดภัย)
  late final MapViewModel _vm;

  /// fit กล้องไปแล้วหรือยัง — auto-locate ใช้เช็กกันแย่งกล้อง
  /// (manual GPS ไม่สน flag นี้)
  bool _didFitCamera = false;

  /// กัน pump เฟรมซ้อนกันหลายรอบ (web repaint-stall workaround)
  bool _pumpRunning = false;
  Timer? _pumpTimer;

  /// ผู้ใช้ขยับกล้องเองแล้ว — auto-locate/fit ที่ resolve ช้าห้าม
  /// แย่งกล้องกลับ (สาเหตุแผนที่ "วาป" กลางลาก)
  bool _userMovedCamera = false;

  /// หน้าต่างเวลาที่ camera move ถือว่ามาจาก animateCamera ของเรา —
  /// onCameraMoveStarted ไม่บอก gesture vs programmatic เลยเช็ก
  /// เวลา: move ที่เริ่มหลังหน้าต่างนี้ = ผู้ใช้ลากเอง
  DateTime _programmaticMoveUntil = DateTime(0);

  /// เวลา camera move ล่าสุด — pump ข้าม resize-kick ช่วงลาก
  DateTime _lastCamMoveAt = DateTime(0);

  /// list แปลงครั้งก่อน — fetch สร้าง list ใหม่ทุกรอบ เปรียบ
  /// identity จับได้แม้จำนวนเท่าเดิม
  List<Parcel>? _lastParcels;

  /// มี route (sheet/dialog/หน้า push) ทับแผนที่อยู่ — ตอนนี้
  /// pointer-events ของ platform view ถูกตัด (setMapPointerEvents)
  /// กัน DOM event ทะลุ canvas ลงถึง map div: ลาก sheet แล้วแผนที่
  /// เลื่อนตาม / tap โดน polygon ใต้ dialog ใต้หน้าที่ push มา
  bool _routeCovered = false;

  /// เวลา pointer ลงบน widget ลอยล่าสุด — web: tap บนปุ่มทะลุลง
  /// map platform view (JS click ของ polygon เด้ง sheet ตาม);
  /// PointerInterceptor บน engine รุ่นใหม่อาจไม่บล็อกจริง เลยกรอง
  /// map-side tap ที่มาช้าตามอีกชั้น (click ต้อง down+up → มาหลัง
  /// pointerdown เสมอ)
  DateTime? _uiTapAt;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) appRouteObserver.subscribe(this, route);
    _cancelMapMount ??= mountMapAfterTransition(context, () {
      if (mounted) setState(() => _routeSettled = true);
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

  /// ครอบ widget ลอยเหนือแผนที่ — PointerInterceptor กัน DOM event
  /// + Listener จำเวลา pointerdown ให้ _uiTapRecent กรอง tap ที่
  /// ทะลุลงแผนที่ (fallback สองชั้น ชั้นไหนก็พอ)
  Widget _guardTap(Widget child) => PointerInterceptor(
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _uiTapAt = DateTime.now(),
      child: child,
    ),
  );

  /// true เมื่อเพิ่งมี pointer ลงบน widget ลอย — map tap ที่ตามมา
  /// ในช่วงสั้นๆ ถือว่าทะลุจากปุ่ม ไม่ใช่เจตนาแตะแผนที่
  bool _uiTapRecent() =>
      _uiTapAt != null &&
      DateTime.now().difference(_uiTapAt!).inMilliseconds < 400;

  /// web: platform view ไม่ composite เฟรมใหม่จนกว่าจะมี Flutter
  /// frame — เมาส์ขยับคือตัวที่ pump ให้เอง เลยดูเหมือน tile/
  /// polygon "โหลดช้า" ทั้งที่ข้อมูลมาแล้ว; pump เฟรมเองช่วงสั้น
  void _pumpWebFrames() {
    if (_pumpRunning) return;
    _pumpRunning = true;
    var tick = 0;
    _pumpTimer = Timer.periodic(const Duration(milliseconds: 250), (t) {
      if (!mounted || ++tick > 8) {
        _stopPump();
        return;
      }
      _set(() {});
      // ยิง resize ให้ JS map relayout polygon/tile ด้วย — pump
      // เฟรมอย่างเดียว composite ได้แต่ SDK ยังไม่ redraw ชั้นข้อมูล;
      // ข้ามตอนกล้องเพิ่งขยับ/กำลังบินแบบ programmatic —
      // resize กลาง animate ทำ SDK re-center (กล้องเด้งกลับ
      // จุดเดิมเหมือนไม่บิน — เจอตอนเลือกผลค้นหา);
      // _lastCamMoveAt เช็กอย่างเดียวไม่พอเพราะ programmatic
      // move บน web อาจไม่ยิง onCameraMove
      if (DateTime.now().isAfter(_programmaticMoveUntil) &&
          DateTime.now().difference(_lastCamMoveAt).inMilliseconds > 500) {
        kickMapsResize();
      }
    });
  }

  /// หยุด pump ทันที — resize-kick กลางตอนลากทำ Maps SDK
  /// re-center กล้อง (แผนที่วาป) + relayout ซ้ำ (กระพริบ)
  void _stopPump() {
    _pumpTimer?.cancel();
    _pumpTimer = null;
    _pumpRunning = false;
  }

  /// onCameraMoveStarted — หยุด pump + จำว่าผู้ใช้ขยับกล้องเอง
  /// (move นอกหน้าต่าง programmatic = ลากจริง)
  void _onCameraMoveStart() {
    _stopPump();
    if (DateTime.now().isAfter(_programmaticMoveUntil)) {
      _userMovedCamera = true;
      // ลากแผนที่เอง = ออกจากช่องค้นหา (เจตนาเล่นแผนที่ไม่ใช่พิมพ์)
      _searchFocus.unfocus();
    }
  }

  /// animateCamera พร้อมstamp หน้าต่าง programmatic — ~1.2s ครอบ
  /// animation ปกติ; move ที่เริ่มหลังหมดเขตถือว่าผู้ใช้ลากเอง
  Future<void> _animate(CameraUpdate u) {
    _programmaticMoveUntil = DateTime.now().add(
      const Duration(milliseconds: 1200),
    );
    return _controller?.animateCamera(u) ?? Future.value();
  }

  /// true เมื่อ locate ครั้งแรกจบแล้ว — GoogleMap mount หลังจาก
  /// นี้เท่านั้น เพื่อให้ initialCamera เป็นตำแหน่งจริงทันที
  /// (ไม่แสดงจุด fallback ก่อนแล้วค่อย animate กลับมา)
  bool _locateReady = false;

  /// ความสูงแถบล่างจริง — ปุ่มลอยขวาวางเหนือแถบเสมอไม่ว่า
  /// แถบจะโตแค่ไหน (panel เด้ง/โหมดวัด/คีย์บอร์ด)
  double _barHeight = 0;
  final _barKey = GlobalKey();

  void _syncBarHeight() {
    // notification มาระหว่าง layout — defer ไปหลังเฟรม
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final h = _barKey.currentContext?.size?.height ?? 0;
      if (h != _barHeight) setState(() => _barHeight = h);
    });
  }

  /// ช่องค้นหาแปลงบนแผนที่ + debounce กัน filter 30k ทุก keystroke
  /// focus node ใช้ซ่อน dropdown แนะนำตอนหลุดโฟกัส (เลือกแปลงแล้ว)
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  Timer? _searchDebounce;

  @override
  void dispose() {
    appRouteObserver.unsubscribe(this);
    _cancelMapMount?.call();
    // คืน pointer events เผื่อ platform view ถูก recycle — element
    // เก็บ inline style ไว้ ถ้าค้าง none แผนที่หน้าถัดไปจะกดไม่ได้
    if (_routeCovered) setMapPointerEvents(true);
    _stopPump();
    _searchDebounce?.cancel();
    // จำกล้องก่อนปิด — onCameraIdle อาจไม่ยิงบน web / ปิดหน้าค้าง
    // กล้องบินอยู่ (ใช้ _vm ที่จับตอน initState — context.read ใน
    // dispose ไม่ปลอดภัย)
    _vm.saveLastCamera(
      _camera.target.latitude,
      _camera.target.longitude,
      _camera.zoom,
    );
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// setState ผ่าน helper — method ใน part file เป็น extension
  /// บน state นี้ เรียก setState (@protected) ตรงๆ ไม่ได้
  void _set(VoidCallback fn) => setState(fn);

  /// Memoized saved-parcel polygons — rebuilt only when the
  /// renderable list instance changes (not on every GPS fix).
  List<Parcel>? _polySrc;
  Map<String, String>? _riskSrc;
  Set<Polygon> _polyCache = const {};

  /// ซูมต่ำกว่านี้ → โหมดภาพรวม: แปลงเล็กจนมองไม่เห็น polygon
  /// จึงวาดจุดกลางแปลงแทน (แตะได้) — ซูมเข้าค่อยโชว์ขอบจริง
  static const _detailZoom = 14.0;

  /// โหมดภาพรวมตามซูมปัจจุบัน — เปลี่ยนค่าแล้วต้อง rebuild
  /// markers/polygons (ตั้งตอน camera idle + ตอนข้ามเกณฑ์กลางลาก)
  bool _overviewMode = false;

  /// จุดกลางแปลงตอนซูมออก — cache ชุดเดียวกับ polygon
  List<Parcel>? _dotSrc;
  Map<String, String>? _dotRiskSrc;
  Set<Marker> _dotCache = const {};

  /// ไอคอนจุดสีตามสถานะแปลง (ม่วง/จุดเสี่ยง) — สร้างครั้งเดียวต่อสี
  final _dotIcons = <int, BitmapDescriptor>{};
  final _dotIconsLoading = <int>{};

  /// Renders a numbered green pin (ring + white bold index) as a
  /// marker bitmap — draft pins show their tap order like stakes.
  static Future<BitmapDescriptor> _numberedPin(
    int n, {
    ui.Color ring = Colors.white,
    ui.Color color = AppColors.gold,
  }) async {
    // Drawn at 3x then scaled down — crisp edges on hi-dpi screens.
    const ratio = 3.0;
    const size = 35.0 * ratio;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    const c = ui.Offset(size / 2, size / 2);
    canvas
      ..drawCircle(c, size / 2 - 2 * ratio, ui.Paint()..color = color)
      ..drawCircle(
        c,
        size / 2 - 2 * ratio,
        ui.Paint()
          ..color = ring
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = 3 * ratio,
      );
    final tp = TextPainter(
      text: TextSpan(
        text: '$n',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 16 * ratio,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      ui.Offset(size / 2 - tp.width / 2, size / 2 - tp.height / 2),
    );
    final pic = recorder.endRecording();
    // toImage/toByteData throw ได้ (เครื่องหน่วยความจำต่ำ/web)
    // — คืนหมุดเขียว fallback ตัวเดียวกับ marker แทนที่จะ throw
    // ทิ้งทั้งชุด pin
    try {
      final img = await pic.toImage(size.toInt(), size.toInt());
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) {
        return BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen);
      }
      return BitmapDescriptor.bytes(
        bytes.buffer.asUint8List(),
        imagePixelRatio: ratio,
      );
    } catch (_) {
      return BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen);
    }
  }

  /// Fallback camera — Surin area, matches the mock parcels' location.
  static const _initialCamera = CameraPosition(
    target: LatLng(14.995, 103.113),
    zoom: 17,
  );

  /// Map type — backend/config can drive the default later.
  static const _mapTypes = {
    'แผนที่': MapType.normal,
    'ดาวเทียม': MapType.satellite,
  };

  /// Real-map preview thumbnails for the type picker sheet.
  static const _mapTypeAssets = {
    'แผนที่': 'assets/images/maptype_normal.png',
    'ดาวเทียม': 'assets/images/maptype_satellite.jpg',
  };
  MapType _mapType = MapType.satellite;

  static LatLng _ll(ll.LatLng p) => LatLng(p.latitude, p.longitude);

  /// Last GPS fix the camera already followed (walk mode).
  ll.LatLng? _followedFix;

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<MapViewModel>();
    _ensurePinIcons(vm.draft.length);
    // วัดแถบล่างหลังทุกเฟรม — notification พลาด first
    // layout ได้ทำให้ _barHeight ค้าง 0 ปุ่มลอยจมใต้แถบ
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncBarHeight());
    // web: แปลงใหม่เข้ามา (viewport fetch/download) แต่ platform
    // view ไม่ repaint จนกว่าจะมี input — pump เฟรมให้ polygon
    // ชุดใหม่ขึ้นทันที ไม่ต้องเลื่อนจอกระตุก
    if (kIsWeb && !identical(vm.parcels, _lastParcels)) {
      _lastParcels = vm.parcels;
      _pumpWebFrames();
    }
    // Edge-to-edge map: transparent status bar, light icons for the
    // satellite imagery behind it.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        // skeleton ค้างไว้จนกว่า locate ครั้งแรกจะจบ (max 1.5วิ) —
        // GoogleMap mount ช้ากว่านิดแต่กล้องอยู่ตำแหน่งจริงตั้งแต่เฟรมแรก
        // + crossfade ให้เปลี่ยนผ่านนุ่ม ไม่ตัดจอทีเดียว
        body: AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          child: vm.loading || !_locateReady || !_routeSettled
              ? MapSkeleton(
                  key: const ValueKey('skel'),
                  parcelBrowser: widget.parcelBrowser,
                )
              : vm.error != null
              ? ErrorRetryView(vm.error!, onRetry: vm.load)
              : Stack(
                  children: [
                    // GoogleMap อยู่ใน tree ตลอด — ตอนฟอร์ม/sheet ทับ
                    // ให้คลุมด้วยพื้นทึบแทน unmount: การทำลาย platform
                    // view แล้วสร้างใหม่ขณะ transition ทำให้บน
                    // emulator/เครื่องบางรุ่น render ดำค้าง
                    // บน web ใช้ google_maps_flutter_web (JS SDK key ใน
                    // web/index.html) — gesture/tilt บางอย่างไม่รองรับ
                    // merge positionListenable — ตำแหน่งสด/จุดเดินวัด
                    // เปลี่ยนทุก fix (~1/วิ) rebuild เฉพาะ subtree นี้
                    // ไม่ลาก chrome รอบนอกตาม
                    ListenableBuilder(
                      listenable: Listenable.merge([
                        vm,
                        vm.positionListenable,
                      ]),
                      builder: (context, _) {
                        // Follow the walker — pan the camera onto
                        // each new GPS fix (ทำใน builder นี้เพราะ
                        // fix เปลี่ยนผ่าน positionListenable ไม่
                        // ผ่าน notify หลักแล้ว)
                        final fix = vm.lastFix;
                        if (!_formOpen &&
                            vm.walking &&
                            fix != null &&
                            fix != _followedFix) {
                          _followedFix = fix;
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            _animate(CameraUpdate.newLatLng(_ll(fix)));
                          });
                        }
                        // draft โตทีละจุดตาม fix ระหว่างเดินวัด —
                        // ensure ไอคอนหมุดใน builder นี้ด้วย (outer
                        // build ไม่ rebuild ตาม fix แล้ว)
                        _ensurePinIcons(vm.draft.length);
                        return GoogleMap(
                      // ตำแหน่งจริงเฉพาะ mount แรกที่ locate() เสร็จ
                      // แล้ว — remount หลังปิดฟอร์มใช้ _camera เดิม
                      // เพื่อไม่กระโดดกลับจุดผู้ใช้ทิ้งตำแหน่งที่เลื่อนไว้
                      initialCameraPosition:
                          widget.focusParcel != null && _focusCenter != null
                          ? CameraPosition(target: _ll(_focusCenter!), zoom: 15)
                          : (!_didInitialLocate && _savedCamera != null
                                ? CameraPosition(
                                    target: LatLng(
                                      _savedCamera!.lat,
                                      _savedCamera!.lng,
                                    ),
                                    zoom: _savedCamera!.zoom,
                                  )
                                : (!_didInitialLocate && vm.userPos != null
                                      ? CameraPosition(
                                          target: _ll(vm.userPos!),
                                          zoom: 17,
                                        )
                                      : _camera)),
                      onMapCreated: (c) {
                        _controller = c;
                        if (!_didInitialLocate) {
                          _didInitialLocate = true;
                          final v = context.read<MapViewModel>();
                          if (widget.focusParcel != null) {
                            _focusInitialParcel(v);
                          } else {
                            _initialLocate(v);
                          }
                        }
                        // web: pump เฟรมหลัง mount — tile ขึ้นทันที
                        // ไม่ต้องรอขยับเมาส์ (JS relayout = resize-kick
                        // ใน index.html ดูแล)
                        if (kIsWeb) _pumpWebFrames();
                        // remount ระหว่าง route khác đangทับ (sheet
                        // full-cover unmount) — element mới mặc định
                        // pointer-events:auto, phải chặn lại
                        if (_routeCovered) setMapPointerEvents(false);
                      },
                      onCameraMoveStarted: _onCameraMoveStart,
                      onCameraMove: (pos) {
                        _lastCamMoveAt = DateTime.now();
                        // rebuild เฉพาะตอนหมุนแผนที่ (bearing เปลี่ยน)
                        // เพื่อให้เข็มทิศหมุนตาม — หรือข้ามเกณฑ์ซูม
                        // ภาพรวม↔รายละเอียด (จุด↔polygon) — pan ปกติ
                        // ไม่ setState
                        final rotated =
                            (pos.bearing - _camera.bearing).abs() > 0.5;
                        final nextOverview =
                            widget.parcelBrowser &&
                            pos.zoom < _MapBodyState._detailZoom;
                        final zoomBand = nextOverview != _overviewMode;
                        _camera = pos;
                        if (rotated || zoomBand) {
                          _overviewMode = nextOverview;
                          setState(() {});
                        }
                      },
                      // เลื่อน/ซูมเสร็จ → โหลดแปลงเฉพาะกรอบที่เห็น
                      // ใหม่ (แถบโหลดบางๆ ขึ้นด้านบนขณะรอ) + จำกล้อง
                      // ล่าสุดไว้ เปิดรอบหน้ากลับจุดเดิม
                      onCameraIdle: () async {
                        context.read<MapViewModel>().saveLastCamera(
                          _camera.target.latitude,
                          _camera.target.longitude,
                          _camera.zoom,
                        );
                        // sync โหมดภาพรวมตอน idle ด้วย — programmatic
                        // move อาจไม่ยิง onCameraMove ทุกเฟรม
                        final nextOverview =
                            widget.parcelBrowser &&
                            _camera.zoom < _MapBodyState._detailZoom;
                        if (nextOverview != _overviewMode && mounted) {
                          setState(() => _overviewMode = nextOverview);
                        }
                        final r = await _safeVisibleRegion();
                        if (r == null || !context.mounted) return;
                        context.read<MapViewModel>().loadViewport(
                          r.southwest.longitude,
                          r.southwest.latitude,
                          r.northeast.longitude,
                          r.northeast.latitude,
                        );
                      },
                      onTap: (p) => _onMapTap(p, vm),
                      mapType: _mapType,
                      // satellite/hybrid ไม่รองรับ indoor แล้ว — ปิดไว้
                      // กัน deprecation warning จาก Maps SDK
                      indoorViewEnabled: false,
                      compassEnabled: true,
                      zoomControlsEnabled: false,
                      // web เท่านั้น: scroll wheel ไม่ซูมแผนที่ —
                      // ซูมด้วย Ctrl+wheel (โหมด cooperative ของ Maps JS)
                      webGestureHandling: WebGestureHandling.cooperative,
                      // ดันเนื้อแผนที่ขึ้นเหนือแถบวัดที่ลอยทับ —
                      // หมุด/draft ใกล้ขอบล่างไม่จมใต้แถบขาว
                      padding: EdgeInsets.only(
                        bottom: widget.parcelBrowser
                            ? 0
                            : vm.drawing
                            ? (vm.walking ? 210 : 160)
                            : 110,
                      ),
                      myLocationEnabled: _locationGranted && !_formOpen,
                      myLocationButtonEnabled: false,
                      polygons: _polygons(vm),
                      // วงกลมความคลาดเคลื่อน GPS รอบจุดตัวเอง —
                      // น้ำเงินสดตัดทั้งพื้นภาพดาวเทียม (เขียว/น้ำตาล)
                      // และสี polygon ทั้งหมด (ม่วง/ทอง/แดง/ส้ม/เหลือง)
                      // ให้เห็นว่าตำแหน่งแม่นแค่ไหนตอนลงจุดวัด
                      circles: {
                        // web: desktop geolocation เป็น IP/network
                        // accuracy เป็นหลักร้อยเมตร-กิโลไม่มีความหมาย
                        // จริง — ซ่อนวงกลมไม่ให้บังแผนที่
                        if (!kIsWeb &&
                            vm.userPos != null &&
                            vm.gpsAccuracy != null)
                          Circle(
                            circleId: const CircleId('me-acc'),
                            center: _ll(vm.userPos!),
                            radius: vm.gpsAccuracy!
                                .clamp(50.0, 500.0)
                                .toDouble(),
                            fillColor: const Color(0xFF2979FF)
                                .withValues(alpha: 0.15),
                            strokeColor: const Color(0xFF2979FF)
                                .withValues(alpha: 0.8),
                            strokeWidth: 2,
                          ),
                      },
                      markers: {
                        // โหมดภาพรวม (ซูมออก) — จุดกลางแปลงแทน polygon
                        // ที่เล็กเกินมองไม่เห็น; แตะจุด = เปิด info เหมือน
                        // แตะขอบแปลง
                        ..._parcelDots(vm),
                        // Red pin marks the user's live position —
                        // follows every GPS fix (เดินวัดก็แสดง —
                        // หมุด draft วางเฉพาะตอนกด "เพิ่มพิกัด" เลย
                        // ไม่ทับกันนาน)
                        if (vm.userPos != null)
                          Marker(
                            markerId: const MarkerId('me'),
                            position: _ll(vm.userPos!),
                            // ลอยเหนือหมุด draft (zIndex 2) — ตำแหน่ง
                            // สดสำคัญกว่า ห้ามถูกหมุดปักบัง
                            zIndexInt: 3,
                            icon: BitmapDescriptor.defaultMarkerWithHue(
                              BitmapDescriptor.hueRed,
                            ),
                          ),
                        for (var i = 0; i < vm.draft.length; i++)
                          Marker(
                            markerId: MarkerId('draft-$i'),
                            position: _ll(vm.draft[i]),
                            anchor: const Offset(0.5, 0.5),
                            zIndexInt: 2,
                            draggable: true,
                            consumeTapEvents: true,
                            onTap: () => _toggleMovePin(i),
                            onDragEnd: (pos) => vm.moveDraftPoint(
                              i,
                              ll.LatLng(pos.latitude, pos.longitude),
                            ),
                            icon:
                                (_movingIndex == i
                                    ? _pinSelIcons[i + 1] ?? _pinIcons[i + 1]
                                    : _pinIcons[i + 1]) ??
                                BitmapDescriptor.defaultMarkerWithHue(
                                  BitmapDescriptor.hueRose,
                                ),
                          ),
                      },
                          );
                      },
                    ),
                    // พื้นทึบคลุมแผนที่ตอนฟอร์ม/sheet ทับอยู่ — กันแตะ
                    // แผนที่รอดผ่าน + หน้าจอไม่ดำตอน remount
                    if (_formOpen || _infoSheetCovered)
                      Positioned.fill(
                        child: _guardTap(
                          AbsorbPointer(
                            child: ColoredBox(color: Color(0xFFE8E6E1)),
                          ),
                        ),
                      ),
                    // แถบโหลดบางๆ ขณะดึงแปลงของกรอบจอใหม่
                    if (vm.loadingViewport)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: const LinearProgressIndicator(
                          minHeight: 3,
                          color: AppColors.green,
                          backgroundColor: Colors.transparent,
                        ),
                      ),
                    // โหลดแปลงของกรอบจอไม่สำเร็จ — เดิมเงียบทำให้เหมือน
                    // ไม่มีแปลง; แจ้งเตือน + แตะเพื่อลองใหม่
                    if (vm.viewportError != null && !vm.loadingViewport)
                      _viewportErrorBar(vm),
                    // Back button floats over the map (no AppBar —
                    // the map runs edge-to-edge under the status bar).
                    _backButton(),
                    // แถวบน: ช่องค้นหาแปลง + ปุ่มฟิลเตอร์ปีการผลิต
                    // (ค้นหากรอง polygon ที่แสดง / ปีกรองเหมือนเดิม)
                    _searchBar(vm),
                    // ประเภทแผนที่ + เข็มทิศ + GPS — Google-Maps-style
                    // controls; structured so a backend-driven config
                    // can replace the local state later.
                    // โหมดวัดมีแถบล่างลอยทับ — ยกปุ่มขึ้นเหนือแถบ
                    _controlButtons(vm),
                    // dropdown แนะนำใต้ช่องค้นหา — แปลงที่ match
                    // สูงสุด 8 รายการ (เห็น ~5 แถว เลื่อนดูได้) แตะ =
                    // zoom ไปแปลงนั้น; วางหลังคอลัมน์ปุ่มลอยเพื่อให้
                    // ทับเหนือปุ่มเสมอ — ค้นเสร็จแล้วว่างก็โชว์แถว
                    // "ไม่พบ" กันเงียบเหมือนไม่ได้ค้น
                    if (_searchFocus.hasFocus &&
                        (vm.searchQuery.isNotEmpty ||
                            vm.searchHistory.isNotEmpty))
                      _searchSuggestions(vm),
                    // Overlay กันกดซ้ำระหว่าง POST /plots — ครอบทั้ง
                    // แผนที่จนกว่าบันทึกจะเสร็จ
                    if (vm.saving) _savingOverlay(),
                    // แถบวัดลอยทับขอบล่างแผนที่ — แผง GPS เลื่อนขึ้นมา
                    // ครอบบนแผนที่โดยไม่บีบ platform view (จุดหน่วง
                    // หลัก: resize GoogleMap ทุกเฟรมลาก)
                    if (!widget.parcelBrowser)
                      Positioned(
                        // key กัน element หลุดตอน sibling ก่อนหน้า
                        // โผล่/หาย (progress/error bar ตอนเลื่อนแผนที่)
                        // — ไม่งั้น MapBottomBar remount, panel หดกลับ
                        key: const ValueKey('map-bottom-bar'),
                        left: 0,
                        right: 0,
                        bottom: 0,
                        // แผง GPS/จุดเดินวัดอัปเดตทุก fix — merge
                        // positionListenable เหมือนฝั่งแผนที่
                        child: ListenableBuilder(
                          listenable: Listenable.merge([
                            vm,
                            vm.positionListenable,
                          ]),
                          builder: (context, _) =>
                              NotificationListener<SizeChangedLayoutNotification>(
                                onNotification: (_) {
                                  _syncBarHeight();
                                  return false;
                                },
                                child: SizeChangedLayoutNotifier(
                                  child: _guardTap(
                                    MapBottomBar(
                                      key: _barKey,
                                      vm: vm,
                                      movingIndex: _movingIndex,
                                      onFormOpen: (v) =>
                                          setState(() => _formOpen = v),
                                    ),
                                  ),
                                ),
                              ),
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}
