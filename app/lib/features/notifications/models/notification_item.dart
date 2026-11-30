import 'package:brr/core/utils/thai_date.dart';

/// รายการแจ้งเตือนหนึ่งแถว — parse จาก `GET /notifications`
/// item `{id,title,body,createdAt ISO,read}`; `time` คือ
/// createdAt ที่ฟอร์แมตเป็นไทยแล้วสำหรับแสดง
class NotificationItem {
  const NotificationItem({
    required this.title,
    required this.body,
    required this.time,
    this.unread = false,
    this.requestId,
  });

  /// parse จาก wire item — wire format อยู่ชั้น model ไม่ให้
  /// VM/view index map ดิบ
  factory NotificationItem.fromJson(Map<String, dynamic> j) => NotificationItem(
    title: '${j['title'] ?? ''}',
    body: '${j['body'] ?? ''}',
    time: _fmtTime(j['createdAt']),
    unread: j['read'] != true,
    requestId: '${j['requestId'] ?? ''}'.trim().isEmpty
        ? null
        : '${j['requestId']}',
  );

  static String _fmtTime(Object? iso) {
    final d = DateTime.tryParse('$iso')?.toLocal();
    return d == null ? '' : formatThaiDateTime(d);
  }

  final String title;
  final String body;
  final String time;
  final bool unread;

  /// id คำขอแปลงที่แจ้งเตือนอ้างถึง — มีเฉพาะแจ้งเตือนเรื่องคำขอ
  /// (มีคำขอใหม่/อนุมัติ/ไม่ผ่าน); กดการ์ดเปิดหน้าคำขอได้
  final String? requestId;
}
