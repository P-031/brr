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
        ),
        // ติ๊กถูกปักมุมขวาบนล้นออกนอกการ์ด — บอกว่าเลือกอยู่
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
              child: const Icon(
                Icons.check,
                size: 30,
                color: Colors.white,
              ),
            ),
          ),
      ],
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
