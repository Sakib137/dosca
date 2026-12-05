import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../data/models/medicine.dart';
import '../../data/models/profile.dart';
import '../constants/reminder_defaults.dart';

/// 7-day dose adherence counts for a single family profile.
class AdherenceSummary {
  const AdherenceSummary({
    required this.takenCount,
    required this.skippedCount,
    required this.startDate,
    required this.endDate,
  });

  final int takenCount;
  final int skippedCount;
  final DateTime startDate;
  final DateTime endDate;

  int get totalLogged => takenCount + skippedCount;

  int? get adherencePercent {
    if (totalLogged == 0) return null;
    return ((takenCount / totalLogged) * 100).round();
  }
}

/// Generates a clean 1-page A4 Medication Summary PDF for doctors or emergencies,
/// saved offline to the system temporary directory for immediate sharing.
class PdfSummaryService {
  PdfSummaryService({
    Future<Directory> Function()? temporaryDirectoryProvider,
  }) : _temporaryDirectoryProvider =
           temporaryDirectoryProvider ?? getTemporaryDirectory;

  final Future<Directory> Function() _temporaryDirectoryProvider;

  /// Builds the A4 PDF document bytes for [profile], [activeMedicines], and
  /// [adherenceSummary].
  Future<List<int>> buildSummaryPdfBytes({
    required Profile profile,
    required List<Medicine> activeMedicines,
    required AdherenceSummary adherenceSummary,
    DateTime? generatedAt,
  }) async {
    final now = generatedAt ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final doc = pw.Document(
      title: 'Medication Summary - ${_pdfSafeText(profile.name)}',
      author: 'Dosca Offline Reminder App',
    );

    final tealPrimary = PdfColor.fromHex('#0F766E');
    final tealSoft = PdfColor.fromHex('#CCFBF1');
    final borderGrey = PdfColor.fromHex('#CBD5E1');
    final headerBg = PdfColor.fromHex('#F1F5F9');
    final mutedText = PdfColor.fromHex('#475569');
    final amberText = PdfColor.fromHex('#B45309');

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) {
          final percent = adherenceSummary.adherencePercent;
          final adherenceDetail = percent == null
              ? 'No doses logged in the last 7 days.'
              : '$percent% adherence across ${adherenceSummary.totalLogged} logged doses.';

          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Header banner
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(14),
                decoration: pw.BoxDecoration(
                  color: tealPrimary,
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'MEDICATION SUMMARY',
                          style: pw.TextStyle(
                            color: tealSoft,
                            fontSize: 9,
                            fontWeight: pw.FontWeight.bold,
                            letterSpacing: 1.1,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          _pdfSafeText(profile.name, fallback: 'Profile'),
                          style: pw.TextStyle(
                            color: PdfColors.white,
                            fontSize: 18,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'Relation: ${_pdfSafeText(profile.relation, fallback: 'Self')}',
                          style: pw.TextStyle(
                            color: tealSoft,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text(
                          'Date',
                          style: pw.TextStyle(
                            color: tealSoft,
                            fontSize: 9,
                          ),
                        ),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          ReminderDefaults.formatDisplayDate(today),
                          style: pw.TextStyle(
                            color: PdfColors.white,
                            fontSize: 11,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 16),

              // Active medicines heading
              pw.Text(
                'Active Medicines (${activeMedicines.length})',
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.black,
                ),
              ),
              pw.SizedBox(height: 8),

              if (activeMedicines.isEmpty)
                pw.Container(
                  width: double.infinity,
                  padding: const pw.EdgeInsets.all(14),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: borderGrey),
                    borderRadius: pw.BorderRadius.circular(6),
                  ),
                  child: pw.Text(
                    'No active medicines currently recorded for this profile.',
                    style: pw.TextStyle(fontSize: 10.5, color: mutedText),
                  ),
                )
              else
                pw.Table(
                  border: pw.TableBorder.all(color: borderGrey, width: 0.7),
                  columnWidths: const {
                    0: pw.FlexColumnWidth(2.4),
                    1: pw.FlexColumnWidth(1.1),
                    2: pw.FlexColumnWidth(1.4),
                    3: pw.FlexColumnWidth(1.2),
                    4: pw.FlexColumnWidth(1.3),
                    5: pw.FlexColumnWidth(2.2),
                  },
                  children: [
                    pw.TableRow(
                      decoration: pw.BoxDecoration(color: headerBg),
                      children: [
                        _tableHeaderCell('Medicine Name'),
                        _tableHeaderCell('Dosage'),
                        _tableHeaderCell('Meal Timing'),
                        _tableHeaderCell('Duration'),
                        _tableHeaderCell('Stock'),
                        _tableHeaderCell('Notes'),
                      ],
                    ),
                    for (final med in activeMedicines)
                      pw.TableRow(
                        children: [
                          _tableBodyCell(
                            _pdfSafeText(med.name, fallback: 'Medicine'),
                            bold: true,
                          ),
                          _tableBodyCell(med.dosagePattern),
                          _tableBodyCell(med.mealRelation.label),
                          _tableBodyCell(_formatDurationForPdf(med, today)),
                          _tableBodyCell(
                            _formatStockForPdf(med),
                            textColor: med.isLowStock ? amberText : null,
                            bold: med.isLowStock,
                          ),
                          _tableBodyCell(
                            _pdfSafeText(med.notes, fallback: '-'),
                          ),
                        ],
                      ),
                  ],
                ),

              pw.SizedBox(height: 18),

              // 7-day adherence summary box
              pw.Text(
                'Last 7 Days Dose Adherence',
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.black,
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: headerBg,
                  border: pw.Border.all(color: borderGrey),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Row(
                      children: [
                        _adherenceStat(
                          label: 'Taken',
                          value: '${adherenceSummary.takenCount}',
                          valueColor: PdfColor.fromHex('#15803D'),
                        ),
                        pw.SizedBox(width: 28),
                        _adherenceStat(
                          label: 'Skipped',
                          value: '${adherenceSummary.skippedCount}',
                          valueColor: amberText,
                        ),
                        pw.SizedBox(width: 28),
                        _adherenceStat(
                          label: 'Period',
                          value:
                              '${ReminderDefaults.formatDateKey(adherenceSummary.startDate)} to ${ReminderDefaults.formatDateKey(adherenceSummary.endDate)}',
                          valueColor: PdfColors.black,
                        ),
                      ],
                    ),
                    pw.SizedBox(height: 6),
                    pw.Text(
                      adherenceDetail,
                      style: pw.TextStyle(fontSize: 9.5, color: mutedText),
                    ),
                  ],
                ),
              ),

              pw.Spacer(),
              pw.Divider(color: borderGrey),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'Generated offline by Dosca - verify doses with original prescription.',
                    style: pw.TextStyle(fontSize: 8.5, color: mutedText),
                  ),
                  pw.Text(
                    'Dosage key: Morning + Afternoon + Night',
                    style: pw.TextStyle(fontSize: 8.5, color: mutedText),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  /// Generates the 1-page A4 summary PDF, writes it into `getTemporaryDirectory()`,
  /// and returns the saved file path.
  Future<String> generateProfileSummaryPdf({
    required Profile profile,
    required List<Medicine> activeMedicines,
    required AdherenceSummary adherenceSummary,
    DateTime? generatedAt,
  }) async {
    final now = generatedAt ?? DateTime.now();
    final bytes = await buildSummaryPdfBytes(
      profile: profile,
      activeMedicines: activeMedicines,
      adherenceSummary: adherenceSummary,
      generatedAt: now,
    );

    final tempDir = await _temporaryDirectoryProvider();
    final safeName = profile.name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final slug = safeName.isEmpty ? 'profile' : safeName;
    final dateSlug = ReminderDefaults.formatDateKey(now).replaceAll('-', '');
    final filePath = p.join(
      tempDir.path,
      'dosca_medication_summary_${slug}_$dateSlug.pdf',
    );

    final file = File(filePath);
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  static pw.Widget _tableHeaderCell(String text) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontSize: 9,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.black,
        ),
      ),
    );
  }

  static pw.Widget _tableBodyCell(
    String text, {
    bool bold = false,
    PdfColor? textColor,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontSize: 8.8,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: textColor ?? PdfColors.black,
        ),
      ),
    );
  }

  static pw.Widget _adherenceStat({
    required String label,
    required String value,
    required PdfColor valueColor,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          label,
          style: pw.TextStyle(
            fontSize: 8.5,
            color: PdfColor.fromHex('#64748B'),
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          value,
          style: pw.TextStyle(
            fontSize: 12,
            fontWeight: pw.FontWeight.bold,
            color: valueColor,
          ),
        ),
      ],
    );
  }

  static String _formatDurationForPdf(Medicine med, DateTime today) {
    if (med.isOngoing) return 'Ongoing';
    final remaining = med.remainingDaysFrom(today);
    if (remaining == null) return '${med.durationDays}d';
    return '${med.durationDays}d ($remaining left)';
  }

  static String _formatStockForPdf(Medicine med) {
    if (med.stockCount <= 0) return 'Untracked';
    if (med.isLowStock) return '${med.stockCount} left (Low)';
    return '${med.stockCount} left';
  }

  /// Ensures text renders cleanly with the built-in Helvetica PDF font by
  /// stripping characters outside Latin-1 (e.g., Bangla script in notes) while
  /// keeping readable fallback text.
  static String _pdfSafeText(String input, {String fallback = ''}) {
    final normalized = input
        .replaceAll('চলবে', 'Ongoing')
        .replaceAll('—', '-')
        .replaceAll('•', '-')
        .replaceAll(RegExp(r'[^\x20-\x7E\xA0-\xFF]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (normalized.isEmpty) return fallback;
    return normalized;
  }
}
