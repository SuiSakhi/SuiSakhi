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
        id: '${measurement.number} / UM${measurement.number.toString().padLeft(3, '0')}',
        label: measurement.label,
        note: 'Optional',
      ),
    );
  }
  for (final measurement in template.orderSpecificMeasurements) {
    rows.add(
      _PrintRow(
        id: measurement.id,
        label: measurement.label,
        note: measurement.condition == 'always'
            ? 'Candidate - optional'
            : 'Candidate - check design',
      ),
    );
  }

  pdf.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(24, 20, 24, 18),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                'SuiSakhi - Measurement Sheet',
                style: pw.TextStyle(
                  fontSize: 15,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Text(
                '${_safePdfText(template.category.label)} - ${template.version}',
                style: const pw.TextStyle(fontSize: 7),
              ),
            ],
          ),
          pw.SizedBox(height: 5),
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.symmetric(vertical: 4),
            decoration: const pw.BoxDecoration(
              border: pw.Border(top: pw.BorderSide(width: .8)),
            ),
            child: pw.Text(
              'Order ${_safePdfText(template.context.orderTrackingId)}    Garment: ${_safePdfText(template.context.dressType)}',
              style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
            ),
          ),
          pw.Text(
            'Design: ${_safePdfText(template.context.designTitle.isEmpty ? 'Not recorded' : template.context.designTitle)} - ${template.context.designSourceLabel}    Wearer: ${_safePdfText(template.context.wearerName.isEmpty ? template.context.wearerId : template.context.wearerName)}',
            style: const pw.TextStyle(fontSize: 8),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'Write clearly in inches. Use one value per row. Rows marked Candidate are optional draft items; confirm them with the Tailor before use.',
            style: const pw.TextStyle(fontSize: 7),
          ),
          pw.SizedBox(height: 5),
          pw.Table(
            border: pw.TableBorder(
              horizontalInside: const pw.BorderSide(
                width: .45,
                color: PdfColors.grey600,
              ),
              bottom: const pw.BorderSide(width: .7),
              top: const pw.BorderSide(width: .7),
            ),
            columnWidths: const {
              0: pw.FixedColumnWidth(76),
              1: pw.FlexColumnWidth(4),
              2: pw.FixedColumnWidth(80),
              3: pw.FixedColumnWidth(106),
            },
            children: [_tableHeader(), for (final row in rows) _tableRow(row)],
          ),
          pw.Spacer(),
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.only(top: 4),
            decoration: const pw.BoxDecoration(
              border: pw.Border(top: pw.BorderSide(width: .6)),
            ),
            child: pw.Text(
              'Draft measurement aid - retain the handwritten photo. The Tailor approves final measurements.',
              style: const pw.TextStyle(fontSize: 7),
            ),
          ),
        ],
      ),
    ),
  );
  return Uint8List.fromList(await pdf.save());
}

pw.TableRow _tableHeader() => pw.TableRow(
  decoration: const pw.BoxDecoration(color: PdfColors.grey200),
  children: [
    for (final title in ['ID / No.', 'Measurement', 'Status', 'Value (in)'])
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 4),
        child: pw.Text(
          title,
          style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
        ),
      ),
  ],
);

pw.TableRow _tableRow(_PrintRow row) => pw.TableRow(
  children: [
    _cell(row.id),
    _cell(row.label),
    _cell(row.note, small: true),
    pw.Container(
      height: 20,
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(width: .5)),
      ),
    ),
  ],
);

pw.Widget _cell(String text, {bool centered = false, bool small = false}) =>
    pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 3, horizontal: 4),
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
  const _PrintRow({required this.id, required this.label, required this.note});

  final String id;
  final String label;
  final String note;
}
