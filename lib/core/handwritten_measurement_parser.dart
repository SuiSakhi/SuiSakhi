import 'garment_measurement_catalog.dart';

/// Reads common OCR layouts of the numbered universal measurement sheet.
///
/// OCR may keep a row number, label, and value together, split the value onto
/// the next line, or omit the row number while retaining the printed label.
/// This parser only returns suggestions; the measurement partner still checks
/// every value against the attached source photo.
class HandwrittenMeasurementParser {
  HandwrittenMeasurementParser._();

  static Map<int, double> parse(String recognizedText) {
    final result = <int, double>{};
    int? pendingNumber;

    for (final rawLine in recognizedText.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      final explicitRow = RegExp(
        r'^\s*(\d{1,2})\s*(?:[.)·:\-]\s*|\s+)(.*)$',
      ).firstMatch(line);
      final leadingNumber = explicitRow == null
          ? null
          : int.tryParse(explicitRow.group(1) ?? '');
      final tail = explicitRow?.group(2)?.trim() ?? line;
      final labelNumber = _measurementNumber(tail);
      final number =
          labelNumber ??
          (leadingNumber != null && leadingNumber >= 1 && leadingNumber <= 22
              ? leadingNumber
              : null);

      final value = _valueOnLine(explicitRow == null ? line : tail);
      if (number != null && value != null) {
        result[number] = value;
        pendingNumber = null;
        continue;
      }
      if (number != null) {
        pendingNumber = number;
        continue;
      }

      // A lone OCR number after a recognized row label is usually the
      // handwritten value. Keep it as a suggestion for that row.
      final standalone = _standaloneValue(line);
      if (pendingNumber != null && standalone != null) {
        result[pendingNumber] = standalone;
        pendingNumber = null;
      }
    }

    return result;
  }

  static int? _measurementNumber(String text) {
    final normalized = text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (normalized.isEmpty || !RegExp(r'[a-z]').hasMatch(normalized)) {
      return null;
    }
    final matches =
        GarmentMeasurementCatalog.all
            .where((spec) {
              final label = spec.label.toLowerCase().replaceAll(
                RegExp(r'[^a-z0-9]'),
                '',
              );
              return normalized.contains(label);
            })
            .toList(growable: false)
          ..sort((a, b) => b.label.length.compareTo(a.label.length));
    if (matches.isNotEmpty) return matches.first.number;

    return GarmentMeasurementCatalog.forAnyKey(text)?.number;
  }

  static double? _valueOnLine(String line) {
    final matches = RegExp(
      r'(?<![A-Za-z0-9])(?:\d{1,3}\s+\d{1,2}/\d{1,2}|\d{1,3}/\d{1,2}|\d{1,3}(?:[.,]\d{1,3})?)(?![A-Za-z0-9])',
    ).allMatches(line).toList(growable: false);
    if (matches.isEmpty) return null;
    return _parseValue(matches.last.group(0)!);
  }

  static double? _standaloneValue(String line) {
    final match = RegExp(
      r'^\s*(\d{1,3}\s+\d{1,2}/\d{1,2}|\d{1,3}/\d{1,2}|\d{1,3}(?:[.,]\d{1,3})?)\s*$',
    ).firstMatch(line);
    if (match == null) return null;
    return _parseValue(match.group(1)!);
  }

  static double? _parseValue(String raw) {
    final mixed = RegExp(r'^(\d{1,3})\s+(\d{1,2})/(\d{1,2})$').firstMatch(raw);
    if (mixed != null) {
      final whole = int.parse(mixed.group(1)!);
      final numerator = int.parse(mixed.group(2)!);
      final denominator = int.parse(mixed.group(3)!);
      if (denominator == 0 || numerator >= denominator) return null;
      final value = whole + numerator / denominator;
      return value > 0 && value <= 200 ? value : null;
    }
    final fraction = RegExp(r'^(\d{1,3})/(\d{1,2})$').firstMatch(raw);
    if (fraction != null) {
      final numerator = int.parse(fraction.group(1)!);
      final denominator = int.parse(fraction.group(2)!);
      if (denominator == 0 || numerator >= denominator) return null;
      final value = numerator / denominator;
      return value > 0 && value <= 200 ? value : null;
    }
    final value = double.tryParse(raw.replaceAll(',', '.'));
    return value != null && value > 0 && value <= 200 ? value : null;
  }
}
