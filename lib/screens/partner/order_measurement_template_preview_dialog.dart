import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/order_measurement_templates.dart';

class OrderMeasurementTemplatePreviewDialog extends StatelessWidget {
  const OrderMeasurementTemplatePreviewDialog({
    super.key,
    required this.template,
  });

  final ResolvedOrderMeasurementTemplate template;

  String get _filename =>
      'SuiSakhi_${template.category.key}_${template.context.orderTrackingId}.pdf';

  Future<void> _downloadPdf(BuildContext context) async {
    try {
      final bytes = await buildOrderMeasurementTemplatePdf(template);
      await Printing.sharePdf(
        bytes: bytes,
        filename: _filename,
        subject: 'SuiSakhi measurement sheet',
      );
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save the measurement PDF.')),
        );
      }
    }
  }

  Future<void> _printPdf(BuildContext context) async {
    try {
      final bytes = await buildOrderMeasurementTemplatePdf(template);
      await Printing.layoutPdf(
        name: _filename,
        format: PdfPageFormat.a4,
        onLayout: (_) async => bytes,
      );
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not print the measurement PDF.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Measurement sheet · draft preview'),
    content: SizedBox(
      width: 720,
      height: (MediaQuery.sizeOf(context).height * .72).clamp(300.0, 610.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Candidate rows and measuring endpoints still need Tailor approval. Printing is optional and this preview does not change the order.',
          ),
          const SizedBox(height: 8),
          Expanded(
            child: PdfPreview(
              build: (_) => buildOrderMeasurementTemplatePdf(template),
              pdfFileName:
                  'SuiSakhi_${template.category.key}_${template.context.orderTrackingId}.pdf',
              canChangeOrientation: false,
              canChangePageFormat: false,
              initialPageFormat: PdfPageFormat.a4,
              allowPrinting: false,
              allowSharing: false,
              useActions: false,
              maxPageWidth: 600,
              loadingWidget: const Center(
                child: CircularProgressIndicator.adaptive(),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _downloadPdf(context),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Download PDF'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _printPdf(context),
                  icon: const Icon(Icons.print_outlined),
                  label: const Text('Print'),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Close'),
      ),
    ],
  );
}

Future<Uint8List> buildOrderMeasurementTemplatePdf(
  ResolvedOrderMeasurementTemplate template,
) async {
  final pdf = pw.Document();
  final rows = <_PrintRow>[];
  for (final measurement in template.universalMeasurements) {
    rows.add(
      _PrintRow(
        sequence: rows.length + 1,
        id: 'UM${measurement.number.toString().padLeft(3, '0')}',
        label: measurement.label,
        basis: 'Universal - existing 22-point chart',
        method: 'Use the approved universal chart landmark and method.',
        condition: 'Optional',
      ),
    );
  }
  for (final measurement in template.orderSpecificMeasurements) {
    rows.add(
      _PrintRow(
        sequence: rows.length + 1,
        id: measurement.id,
        label: measurement.label,
        basis: measurement.basis.replaceAll('_', ' '),
        method: measurement.method,
        condition: measurement.condition == 'always'
            ? 'Optional'
            : 'Conditional - confirm from selected design',
      ),
    );
  }

  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 26, 28, 25),
      header: (context) => pw.Container(
        padding: const pw.EdgeInsets.only(bottom: 8),
        decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(width: 1.1)),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Text(
              'SuiSakhi - Measurement Sheet',
              style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
            ),
            pw.Text(
              '${template.category.label} - ${template.version}',
              style: const pw.TextStyle(fontSize: 8),
            ),
          ],
        ),
      ),
      footer: (context) => pw.Container(
        padding: const pw.EdgeInsets.only(top: 8),
        decoration: const pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(width: .6)),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'Draft - tailor review required',
              style: const pw.TextStyle(fontSize: 8),
            ),
            pw.Text(
              'Page ${context.pageNumber} of ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 8),
            ),
          ],
        ),
      ),
      build: (context) => [
        pw.SizedBox(height: 8),
        pw.Text(
          'Order ${template.context.orderTrackingId}',
          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 4),
        pw.Text('Garment: ${_safePdfText(template.context.dressType)}'),
        pw.Text(
          'Selected design: ${_safePdfText(template.context.designTitle.isEmpty ? 'Not recorded' : template.context.designTitle)} - ${template.context.designSourceLabel}',
        ),
        if (template.context.wearerId.isNotEmpty)
          pw.Text(
            'Wearer reference: ${_safePdfText(template.context.wearerId)}',
          ),
        pw.Text(
          'Measurement Partner profile: ${_safePdfText(template.context.measurementPartnerProfileId)}',
        ),
        pw.SizedBox(height: 6),
        pw.Text(
          'Write measurements in inches. Check applicable rows against the selected design and keep this sheet with the original evidence.',
          style: const pw.TextStyle(fontSize: 7),
        ),
        pw.SizedBox(height: 6),
        pw.Table(
          border: pw.TableBorder(
            horizontalInside: const pw.BorderSide(
              width: .4,
              color: PdfColors.grey600,
            ),
            bottom: const pw.BorderSide(width: .7),
            top: const pw.BorderSide(width: .7),
          ),
          columnWidths: const {
            0: pw.FixedColumnWidth(24),
            1: pw.FixedColumnWidth(46),
            2: pw.FlexColumnWidth(3.1),
            3: pw.FlexColumnWidth(2.2),
            4: pw.FixedColumnWidth(76),
          },
          children: [_tableHeader(), for (final row in rows) _tableRow(row)],
        ),
        pw.SizedBox(height: 8),
        pw.Text(
          'Method text marked Candidate is a draft definition for review, not an approved instruction.',
          style: pw.TextStyle(fontSize: 8, fontStyle: pw.FontStyle.italic),
        ),
      ],
    ),
  );
  return Uint8List.fromList(await pdf.save());
}

pw.TableRow _tableHeader() => pw.TableRow(
  decoration: const pw.BoxDecoration(color: PdfColors.grey200),
  children: [
    for (final title in ['Row', 'ID', 'Measurement', 'Basis', 'Inches'])
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 3, horizontal: 3),
        child: pw.Text(
          title,
          style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
        ),
      ),
  ],
);

pw.TableRow _tableRow(_PrintRow row) => pw.TableRow(
  children: [
    _cell('${row.sequence}', centered: true),
    _cell(row.id),
    _cell(row.label),
    _cell('${row.basis} · ${row.condition}', small: true),
    pw.Container(
      height: 18,
      padding: const pw.EdgeInsets.all(2),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(width: .5)),
      ),
    ),
  ],
);

pw.Widget _cell(String text, {bool centered = false, bool small = false}) =>
    pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2, horizontal: 3),
      child: pw.Text(
        text,
        textAlign: centered ? pw.TextAlign.center : pw.TextAlign.left,
        style: pw.TextStyle(fontSize: small ? 7 : 8),
      ),
    );

String _safePdfText(String value) {
  final normalized = value
      .replaceAll('·', '-')
      .replaceAll('–', '-')
      .replaceAll('—', '-')
      .replaceAll('’', "'")
      .replaceAll('“', '"')
      .replaceAll('”', '"');
  return normalized.replaceAll(RegExp(r'[^\x20-\x7E]'), '?');
}

class _PrintRow {
  const _PrintRow({
    required this.sequence,
    required this.id,
    required this.label,
    required this.basis,
    required this.method,
    required this.condition,
  });

  final int sequence;
  final String id;
  final String label;
  final String basis;
  final String method;
  final String condition;
}
