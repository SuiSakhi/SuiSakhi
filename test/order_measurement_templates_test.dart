import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/core/garment_measurement_catalog.dart';
import 'package:suisakhi/core/handwritten_measurement_parser.dart';
import 'package:suisakhi/core/order_measurement_templates.dart';
import 'package:suisakhi/screens/partner/order_measurement_template_preview_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late OrderMeasurementTemplateCatalog catalog;

  setUpAll(() async {
    catalog = OrderMeasurementTemplateCatalog.fromJsonString(
      await rootBundle.loadString(OrderMeasurementTemplateCatalog.assetPath),
    );
  });

  test('keeps the existing universal 22 IDs and sleeveLength alias intact', () {
    expect(GarmentMeasurementCatalog.all, hasLength(22));
    expect(GarmentMeasurementCatalog.forAnyKey('sleeveLength')?.number, 10);
    expect(catalog.definitions.keys, everyElement(startsWith('OM')));
  });

  test('resolves each requested garment category with separate add-on IDs', () {
    final cases = <String, String>{
      'Blouse / Choli': 'blouse_choli',
      'Kurti / Kameez': 'kurti_kameez',
      'Salwar / Churidar / Palazzo / Pants': 'bottoms',
      'Lehenga / Skirt': 'lehenga_skirt',
      'Gown / Dress': 'gown_dress',
      'Shirt / Jacket / Western Wear': 'shirt_jacket_western',
    };
    for (final entry in cases.entries) {
      final resolved = catalog.resolve(_context(entry.key));
      expect(resolved.category.key, entry.value);
      expect(resolved.universalMeasurements, isNotEmpty);
      expect(resolved.orderSpecificMeasurements, isNotEmpty);
      expect(
        resolved.orderSpecificMeasurements.every(
          (definition) => definition.id.startsWith('OM'),
        ),
        isTrue,
      );
    }
  });

  test('maps the garment sleeve length to an independent OM ID', () {
    final blouse = catalog.resolve(_context('Blouse'));
    final legacySleeveAlias = GarmentMeasurementCatalog.forAnyKey(
      'sleeveLength',
    );
    final garmentSleeve = blouse.orderSpecificMeasurements.singleWhere(
      (measurement) => measurement.id == 'OM001',
    );
    expect(legacySleeveAlias?.number, 10);
    expect(legacySleeveAlias?.label, contains('Arm Length'));
    expect(garmentSleeve.label, 'Finished garment sleeve length');
    expect(legacySleeveAlias?.key, isNot(garmentSleeve.id));
  });

  test(
    'keeps provisional definitions visibly unapproved and rows optional',
    () {
      final template = catalog.resolve(_context('Gown'));
      expect(template.approvalStatus, 'draft_pending_tailor_approval');
      expect(template.measurementsApproved, isFalse);
      expect(
        template.orderSpecificMeasurements.every(
          (measurement) => measurement.condition.isNotEmpty,
        ),
        isTrue,
      );
    },
  );

  test(
    'normalizes Free, Paid, and Own design sources for template snapshots',
    () {
      expect(
        _context('Blouse', source: 'free_catalogue').designSourceLabel,
        'Free',
      );
      expect(_context('Blouse', source: 'paid').designSourceLabel, 'Paid');
      expect(_context('Blouse', source: 'own_upload').designSourceLabel, 'Own');
      expect(
        catalog
            .resolve(_context('Blouse', source: 'own_upload'))
            .toSnapshotMap()['designSource'],
        'Own',
      );
    },
  );

  group('handwritten measurement OCR suggestions', () {
    test(
      'reads numbered chart rows with labels and values on the same line',
      () {
        final parsed = HandwrittenMeasurementParser.parse('''
1 Neck (circumference) 20 cm / in
2 Over Bust (upper bust) 31 cm / in
3 Bust (full bust) 32 cm / in
5 Waist 32 cm / in
15 Wrist 5 cm / in
20 Upper Back 20 cm / in
21 Mid Back (under bust line) 22 cm / in
22 Waist Back 25 cm / in
''');

        expect(parsed, {
          1: 20,
          2: 31,
          3: 32,
          5: 32,
          15: 5,
          20: 20,
          21: 22,
          22: 25,
        });
      },
    );

    test('reads values on a separate line and labels without row numbers', () {
      final parsed = HandwrittenMeasurementParser.parse('''
1. Neck (circumference)
20
Over Bust (upper bust): 31
Waist Back 25
''');

      expect(parsed, {1: 20, 2: 31, 22: 25});
    });

    test('keeps mixed fractional inch values exact', () {
      final parsed = HandwrittenMeasurementParser.parse(
        '10 Arm Length (shoulder to wrist) 12 1/2 in',
      );

      expect(parsed[10], 12.5);
    });
  });

  test('generates an A4 PDF preview for all six categories', () async {
    for (final category in catalog.categories) {
      final pdf = await buildOrderMeasurementTemplatePdf(
        catalog.resolve(_context(category.aliases.first)),
      );
      expect(pdf, isNotEmpty, reason: category.key);
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-', reason: category.key);
      final pageCount = RegExp(
        r'/Type\s*/Page\b',
      ).allMatches(latin1.decode(pdf)).length;
      expect(pageCount, 1, reason: '${category.key} should fit one A4 page');
    }
  });

  group('exact fractional inches', () {
    test('accepts mixed fractions and unicode fraction glyphs exactly', () {
      expect(ExactMeasurementInput.tryParse('10 1/2')?.inches, 10.5);
      expect(ExactMeasurementInput.tryParse('10½')?.inches, 10.5);
      expect(ExactMeasurementInput.tryParse('3/8')?.inches, 0.375);
      expect(ExactMeasurementInput.tryParse('12.375')?.inches, 12.375);
    });

    test('retains the entered token and reduced rational representation', () {
      final value = ExactMeasurementInput.tryParse('10 2/4')!;
      expect(value.rawInput, '10 2/4');
      expect(value.numerator, 21);
      expect(value.denominator, 2);
      expect(value.toMap()['valueInches'], 10.5);
    });

    test(
      'rejects zero, invalid denominators, negative values, and over-limit inputs',
      () {
        for (final value in ['0', '1/0', '10 4/2', '-1', '201', '10abc']) {
          expect(ExactMeasurementInput.tryParse(value), isNull, reason: value);
        }
      },
    );
  });
}

OrderMeasurementTemplateContext _context(
  String dressType, {
  String source = 'free',
}) => OrderMeasurementTemplateContext(
  orderId: 'order-1',
  orderTrackingId: '411057000001',
  dressType: dressType,
  designTitle: 'Selected design',
  designSource: source,
  wearerId: 'wearer-1',
  wearerName: 'Wearer',
  measurementPartnerProfileId: 'measurement-partner-1',
);
