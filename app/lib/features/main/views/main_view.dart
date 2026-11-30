import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import 'package:brr/core/theme/app_theme.dart';
import 'package:brr/core/widgets/result_dialog.dart';
import 'package:brr/features/home/views/home_view.dart';
import 'package:brr/features/map/viewmodels/failed_edits_viewmodel.dart';
import 'package:brr/features/menu/views/menu_view.dart';
import 'package:brr/features/parcel_status/views/parcel_status_view.dart';

/// Root scaffold after sign-in — swaps the body between three tabs
/// with a single-pill bottom nav (selected item expands, green +
/// gold border; unselected stays compact).
class MainView extends StatefulWidget {
  const MainView({super.key});

  @override
  State<MainView> createState() => _MainViewState();
}

class _MainViewState extends State<MainView> {
  int _index = 0;
  int _prevFailed = 0;

  @override
  void initState() {
    super.initState();
    FailedEditsViewModel.countListenable.addListener(_onFailedEdits);
  }

  @override
  void dispose() {
    FailedEditsViewModel.countListenable.removeListener(_onFailedEdits);
    super.dispose();
  }

  /// เตือนทันทีที่มี PATCH โดน server ปฏิเสธ — เดิมผู้ใช้ต้อง
  /// เปิดเมนูเองถึงจะเห็น badge; เตือนเฉพาะตอนจำนวนเพิ่ม
  /// (retry/discard ลดลงไม่ต้องแจ้ง)
  void _onFailedEdits() {
    final n = FailedEditsViewModel.countListenable.value;
    if (n > _prevFailed && mounted) {
      showResultDialog(
        context,
        success: false,
        title: 'มีการแก้ไขที่ส่งไม่สำเร็จ',
        message: 'ตรวจสอบได้ในเมนู',
      );
    }
    _prevFailed = n;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          const HomeView(),
          const ParcelStatusView(),
          const MenuView(),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 8)],
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.black12),
              ),
              child: Row(
                children: [
                  _navItem(0, Iconsax.home, 'หน้าหลัก'),
                  _navItem(1, Iconsax.document_text, 'สถานะแปลง'),
                  _navItem(2, Iconsax.element_3, 'เมนู'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _navItem(int index, IconData icon, String label) {
    final selected = _index == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _index = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          transform: Matrix4.translationValues(0, selected ? -10 : 0, 0),
          padding: EdgeInsets.symmetric(vertical: selected ? 16 : 10),
          decoration: BoxDecoration(
            color: selected ? AppColors.green : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? AppColors.gold : Colors.transparent,
              width: 2,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: AppColors.gold.withValues(alpha: 0.55),
                      blurRadius: 14,
                      spreadRadius: 1,
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: selected ? 28 : 26,
                color: selected ? AppColors.goldLight : Colors.black54,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: selected ? 17 : 16,
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  color: selected ? Colors.white : Colors.black54,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
