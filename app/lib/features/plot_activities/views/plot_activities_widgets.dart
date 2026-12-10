part of 'plot_activities_view.dart';

/// widget ย่อยของหน้ากิจกรรมแปลง — การ์ดแปลง/skeleton/ปุ่มฟิลเตอร์/
/// ปุ่มเลือก/error state แยกออกจากไฟล์หลักให้ _BodyState อ่านสั้นลง

/// แท็บแปลงของฉัน / แปลงทั้งหมด — เลือกแล้วพื้นเขียวอ่อน + ✓
class _OwnershipTab extends StatelessWidget {
  const _OwnershipTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected ? const Color(0xFFDCEFDC) : Colors.white;
    final border = selected ? AppColors.green : const Color(0xFFDDDDDD);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border, width: selected ? 1.5 : 1),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (selected) ...[
                Icon(Icons.check, size: 20, color: AppColors.green),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: selected ? AppColors.green : Colors.black87,
                ),
              ),
            ],
          ),
        ),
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

/// การ์ดแปลงแนวนอนตาม ref ที่อนุมัติ:
/// [thumb 92×92] [รหัสเขียว / พื้นที่ไร่ / รหัสชาวไร่ / ชื่อชาวไร่] [เลือก]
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

  /// รหัสโชว์หัวการ์ด — เลขแปลง / รูท-ลำดับ / ชื่อ
  String get _plotCode {
    final seq = item.sequenceNo?.trim();
    if (seq != null && seq.isNotEmpty) return seq;
    final root = item.rootNo?.trim();
    if (root != null && root.isNotEmpty) return root;
    return item.name;
  }

  /// พื้นที่ทศนิยมไร่ แบบ ref (เช่น 20.80 ไร่)
  String get _areaRai {
    final sqm = item.areaSqm ?? 0;
    final rai = sqm / 1600.0;
    return '${rai.toStringAsFixed(2)} ไร่';
  }

  @override
  Widget build(BuildContext context) {
    final p = item;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Card(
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
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // รูปย่อซ้าย 92×92 — outline/ดาวเทียม
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SatelliteThumb(
                      points: p.points,
                      cacheKey: p.id,
                      loader: loader,
                      fallback: ParcelOutline(points: p.points),
                      width: 92,
                      height: 92,
                      radius: 0,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _plotCode,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.green,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _areaRai,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Colors.black87,
                          ),
                        ),
                        if (p.farmerCode != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            'รหัสชาวไร่: ${p.farmerCode}',
                            style: const TextStyle(
                              fontSize: 15,
                              color: Colors.black87,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                        if (p.farmerName != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            'ชื่อชาวไร่: ${p.farmerName}',
                            style: const TextStyle(
                              fontSize: 15,
                              color: Colors.black87,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _SelectButton(onPressed: onSelect),
                ],
              ),
            ),
          ),
        ),
        if (selected)
          Positioned(
            top: -10,
            right: -10,
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.gold,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2.5),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black38,
                    blurRadius: 5,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: const Icon(Icons.check, size: 30, color: Colors.white),
            ),
          ),
      ],
    );
  }
}

/// skeleton การ์ดแปลง — thumb 92×92 ซ้าย + ข้อความ + ปุ่มเลือกขวา
class _PlotCardSkeleton extends StatelessWidget {
  const _PlotCardSkeleton();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: const Color(0xFFF2F2F2),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE0E0E0)),
      ),
      child: const Padding(
        padding: EdgeInsets.all(10),
        child: Row(
          children: [
            SkelBox(width: 92, height: 92, radius: 10),
            SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkelLine(width: 160, height: 16),
                  SizedBox(height: 8),
                  SkelLine(width: 90),
                  SizedBox(height: 6),
                  SkelLine(width: 130),
                  SizedBox(height: 6),
                  SkelLine(width: 140),
                ],
              ),
            ),
            SizedBox(width: 8),
            SkelBox(width: 72, height: 44, radius: 12),
          ],
        ),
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
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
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
