part of 'plot_activities_view.dart';

/// bottom sheet ตัวกรองแปลง (multi-select ทุกตัว) + popup เลือกค่า —
/// แยกจากไฟล์หลักเพราะ UI sheet ยาว ~370 บรรทัด; ยังเป็น method
/// ของ _BodyState ใช้ context/vm เหมือนเดิม
extension _PlotActivitiesFilters on _BodyState {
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
}
