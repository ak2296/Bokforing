part of '../models.dart';

enum RecordSource { ocr, manual, ai }

extension RecordSourceText on RecordSource {
  String get label => switch (this) {
        RecordSource.ocr => 'Skannad',
        RecordSource.manual => 'Manuell',
        RecordSource.ai => 'Skannad (förbättrad analys)',
      };
}

/// Traceability data kept on every accounting record.
class RecordMeta {
  final RecordSource source;
  final bool manuallyEdited;
  final bool confirmed;
  final int? scanId;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const RecordMeta({
    required this.source,
    this.manuallyEdited = false,
    this.confirmed = false,
    this.scanId,
    this.createdAt,
    this.updatedAt,
  });

  bool get fromOcr => source != RecordSource.manual;

  RecordMeta copyWith({bool? manuallyEdited, bool? confirmed, int? scanId}) => RecordMeta(
        source: source,
        manuallyEdited: manuallyEdited ?? this.manuallyEdited,
        confirmed: confirmed ?? this.confirmed,
        scanId: scanId ?? this.scanId,
        createdAt: createdAt,
        updatedAt: updatedAt,
      );
}
