/// เทียบข้อความแบบทนช่องว่าง — "แปลง บ้าน" เจอ "แปลงบ้านสะเดา"
/// (ตัดช่องว่างทั้งสองข้างก่อนเทียบ); พิมพ์หลายคำได้ ทุกคำต้อง
/// ปรากฏในข้อมูลไม่สนลำดับ ("ดาว สะเดา" เจอ "ดาวดาว บ้านสะเดา")
/// ใช้ร่วมกันทุกช่องค้นหา — แผนที่/option popup/picker sheet
bool looseContains(String haystack, String query) {
  final hay = haystack.toLowerCase();
  final q = query.toLowerCase();
  final compactQ = q.replaceAll(RegExp(r'\s+'), '');
  if (compactQ.isEmpty) return true;
  if (hay.replaceAll(RegExp(r'\s+'), '').contains(compactQ)) return true;
  return q
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .every((t) => hay.contains(t));
}

/// ค้นหารายการแบบใช้ร่วมทั้งแอป — ตรงก่อน (`contains`) ถ้าไม่เจอ
/// เลยค่อยหา "คำใกล้เคียง" ด้วย LCS similarity ≥ [threshold]
/// (เช่น "อ้อยตน" เจอ "อ้อยต้นฝน", พิมพ์เกิน/ตก 1-2 ตัวก็ยังเจอ)
///
/// คืน: รายการที่ตรง หรือใกล้เคียงเรียงมาก→น้อย (สูงสุด [limit] รายการ)
List<T> fuzzySearch<T>(
  Iterable<T> items,
  String query,
  String Function(T) labelOf, {
  double threshold = 0.6,
  int limit = 10,
}) {
  if (query.isEmpty) return items.toList();
  // เทียบตัวพิมพ์เล็ก + ทนช่องว่าง — ชื่ออังกฤษพิมพ์เล็ก/ใหญ่
  // ต่างกันก็เจอ พิมพ์เว้นวรรคไม่ตรงข้อมูลก็เจอ
  final q = query.toLowerCase();
  final direct = [for (final i in items) if (looseContains(labelOf(i), q)) i];
  if (direct.isNotEmpty) return direct;
  final scored = [
    for (final i in items)
      (item: i, score: _lcsRatio(q, labelOf(i).toLowerCase())),
  ]..sort((a, b) => b.score.compareTo(a.score));
  return [
    for (final s in scored)
      if (s.score >= threshold) s.item,
  ].take(limit).toList();
}

/// สัดส่วนตัวอักษรของ [query] ที่เรียงลำดับตรงกันใน [target]
/// (longest common subsequence / ความยาว query)
double _lcsRatio(String query, String target) {
  final n = target.length;
  var prev = List<int>.filled(n + 1, 0);
  for (var i = 1; i <= query.length; i++) {
    final cur = List<int>.filled(n + 1, 0);
    for (var j = 1; j <= n; j++) {
      cur[j] = query[i - 1] == target[j - 1]
          ? prev[j - 1] + 1
          : (prev[j] > cur[j - 1] ? prev[j] : cur[j - 1]);
    }
    prev = cur;
  }
  return prev[n] / query.length;
}
