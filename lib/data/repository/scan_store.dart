part of '../repository.dart';

/// The saved photos and readings behind each record.
mixin _ScanStore on _RepositoryBase {
  // ---------- Scans ----------

  Future<int> saveScan({
    required String docType,
    required String ocrText,
    String? ocrJson,
    String? imagePath,
  }) =>
      db.insert('document_scans', {
        'doc_type': docType,
        'ocr_text': ocrText,
        'ocr_json': ocrJson,
        'image_path': imagePath,
        'created_at': _now(),
      });

  Future<Map<String, Object?>?> scan(int id) async {
    final rows = await db.query('document_scans', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : rows.first;
  }
}
