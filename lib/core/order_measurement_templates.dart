import 'dart:convert';

import 'package:flutter/services.dart';

import 'garment_measurement_catalog.dart';

const bool orderMeasurementTemplatePreviewEnabled = bool.fromEnvironment(
  'SUI_ORDER_MEASUREMENT_TEMPLATE_PREVIEW',
  defaultValue: false,
);

const bool orderSpecificMeasurementCaptureEnabled = bool.fromEnvironment(
  'SUI_ORDER_SPECIFIC_MEASUREMENT_CAPTURE',
  defaultValue: false,
);

class OrderMeasurementTemplateContext {
  const OrderMeasurementTemplateContext({
    required this.orderId,
    required this.orderTrackingId,
    required this.dressType,
    required this.designTitle,
    required this.designSource,
    required this.wearerId,
    required this.wearerName,
    required this.measurementPartnerProfileId,
  });

  final String orderId;
  final String orderTrackingId;
  final String dressType;
  final String designTitle;
  final String designSource;
  final String wearerId;
  final String wearerName;
  final String measurementPartnerProfileId;

  String get designSourceLabel {
    final source = designSource.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    if (source.contains('own') || source.contains('upload')) return 'Own';
    if (source.contains('paid') || source.contains('premium')) return 'Paid';
    if (source.contains('free') || source.contains('catalog')) return 'Free';
    return 'Not recorded';
  }
}

class OrderSpecificMeasurementDefinition {
  const OrderSpecificMeasurementDefinition({
    required this.id,
    required this.label,
    required this.basis,
    required this.method,
    required this.condition,
    required this.colorHex,
  });

  final String id;
  final String label;
  final String basis;
  final String method;
  final String condition;
  final String colorHex;

  factory OrderSpecificMeasurementDefinition.fromJson(
    Map<String, dynamic> json,
  ) => OrderSpecificMeasurementDefinition(
    id: json['id'] as String,
    label: json['label'] as String,
    basis: json['basis'] as String,
    method: json['method'] as String,
    condition: json['condition'] as String,
    colorHex: json['colorHex'] as String,
  );
}

class OrderMeasurementCategoryTemplate {
  const OrderMeasurementCategoryTemplate({
    required this.key,
    required this.label,
    required this.aliases,
    required this.universalNumbers,
    required this.orderSpecificIds,
  });

  final String key;
  final String label;
  final List<String> aliases;
  final List<int> universalNumbers;
  final List<String> orderSpecificIds;

  factory OrderMeasurementCategoryTemplate.fromJson(
    Map<String, dynamic> json,
  ) => OrderMeasurementCategoryTemplate(
    key: json['key'] as String,
    label: json['label'] as String,
    aliases: (json['aliases'] as List).cast<String>(),
    universalNumbers: (json['universalNumbers'] as List).cast<int>(),
    orderSpecificIds: (json['orderSpecificIds'] as List).cast<String>(),
  );
}

class ResolvedOrderMeasurementTemplate {
  const ResolvedOrderMeasurementTemplate({
    required this.version,
    required this.approvalStatus,
    required this.category,
    required this.context,
    required this.universalMeasurements,
    required this.orderSpecificMeasurements,
  });

  final String version;
  final String approvalStatus;
  final OrderMeasurementCategoryTemplate category;
  final OrderMeasurementTemplateContext context;
  final List<GarmentMeasurementSpec> universalMeasurements;
  final List<OrderSpecificMeasurementDefinition> orderSpecificMeasurements;

  bool get measurementsApproved => approvalStatus == 'tailor_approved';

  Map<String, dynamic> toSnapshotMap() => {
    'templateVersion': version,
    'approvalStatus': approvalStatus,
    'categoryKey': category.key,
    'categoryLabel': category.label,
    'orderId': context.orderId,
    'orderTrackingId': context.orderTrackingId,
    'designTitle': context.designTitle,
    'designSource': context.designSourceLabel,
    'wearerId': context.wearerId,
    'wearerName': context.wearerName,
    'measurementPartnerProfileId': context.measurementPartnerProfileId,
    'universalMeasurementNumbers': universalMeasurements
        .map((measurement) => measurement.number)
        .toList(growable: false),
    'orderSpecificMeasurementIds': orderSpecificMeasurements
        .map((measurement) => measurement.id)
        .toList(growable: false),
  };
}

class OrderMeasurementTemplateCatalog {
  OrderMeasurementTemplateCatalog._({
    required this.version,
    required this.approvalStatus,
    required this.categories,
    required this.definitions,
  });

  static const assetPath =
      'firebase/functions/order_measurement_templates_v1.json';
  static Future<OrderMeasurementTemplateCatalog>? _loaded;

  final String version;
  final String approvalStatus;
  final List<OrderMeasurementCategoryTemplate> categories;
  final Map<String, OrderSpecificMeasurementDefinition> definitions;

  static Future<OrderMeasurementTemplateCatalog> load() =>
      _loaded ??= rootBundle.loadString(assetPath).then(fromJsonString);

  static OrderMeasurementTemplateCatalog fromJsonString(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    final categories = (json['categories'] as List)
        .map(
          (value) => OrderMeasurementCategoryTemplate.fromJson(
            Map<String, dynamic>.from(value as Map),
          ),
        )
        .toList(growable: false);
    final definitions = <String, OrderSpecificMeasurementDefinition>{};
    for (final value in json['definitions'] as List) {
      final definition = OrderSpecificMeasurementDefinition.fromJson(
        Map<String, dynamic>.from(value as Map),
      );
      if (definitions.containsKey(definition.id)) {
        throw FormatException(
          'Duplicate order measurement ID ${definition.id}.',
        );
      }
      definitions[definition.id] = definition;
    }
    for (final category in categories) {
      for (final number in category.universalNumbers) {
        if (number < 1 || number > GarmentMeasurementCatalog.all.length) {
          throw FormatException(
            'Unknown universal measurement number $number in ${category.key}.',
          );
        }
      }
      for (final id in category.orderSpecificIds) {
        if (!definitions.containsKey(id)) {
          throw FormatException('Unknown order measurement ID $id.');
        }
      }
    }
    return OrderMeasurementTemplateCatalog._(
      version: json['templateVersion'] as String,
      approvalStatus: json['approvalStatus'] as String,
      categories: categories,
      definitions: definitions,
    );
  }

  ResolvedOrderMeasurementTemplate resolve(
    OrderMeasurementTemplateContext context,
  ) {
    final normalized = context.dressType.toLowerCase();
    final matches =
        categories.where((category) {
          return category.aliases.any(normalized.contains);
        }).toList()..sort((a, b) {
          final aAlias = a.aliases
              .where(normalized.contains)
              .fold<int>(
                0,
                (length, alias) =>
                    alias.length > length ? alias.length : length,
              );
          final bAlias = b.aliases
              .where(normalized.contains)
              .fold<int>(
                0,
                (length, alias) =>
                    alias.length > length ? alias.length : length,
              );
          return bAlias.compareTo(aAlias);
        });
    if (matches.isEmpty) {
      throw ArgumentError(
        'No measurement template matches ${context.dressType}.',
      );
    }
    final category = matches.first;
    return ResolvedOrderMeasurementTemplate(
      version: version,
      approvalStatus: approvalStatus,
      category: category,
      context: context,
      universalMeasurements: category.universalNumbers
          .map((number) => GarmentMeasurementCatalog.all[number - 1])
          .toList(growable: false),
      orderSpecificMeasurements: category.orderSpecificIds
          .map((id) => definitions[id]!)
          .toList(growable: false),
    );
  }
}

class ExactMeasurementInput {
  const ExactMeasurementInput({
    required this.rawInput,
    required this.numerator,
    required this.denominator,
  });

  final String rawInput;
  final int numerator;
  final int denominator;

  double get inches => numerator / denominator;

  Map<String, Object> toMap() => {
    'rawInput': rawInput,
    'numerator': numerator,
    'denominator': denominator,
    'valueInches': inches,
  };

  static ExactMeasurementInput? tryParse(String input) {
    final raw = input.trim();
    if (raw.isEmpty) return null;
    final normalized = raw
        .replaceAll('½', ' 1/2')
        .replaceAll('¼', ' 1/4')
        .replaceAll('¾', ' 3/4')
        .replaceAll('⅛', ' 1/8')
        .replaceAll('⅜', ' 3/8')
        .replaceAll('⅝', ' 5/8')
        .replaceAll('⅞', ' 7/8')
        .replaceAll('″', '')
        .replaceAll('"', '')
        .trim();
    final mixed = RegExp(r'^(\d+)\s+(\d+)\s*/\s*(\d+)$').firstMatch(normalized);
    if (mixed != null) {
      return _fraction(
        raw,
        int.parse(mixed.group(1)!),
        int.parse(mixed.group(2)!),
        int.parse(mixed.group(3)!),
      );
    }
    final fraction = RegExp(r'^(\d+)\s*/\s*(\d+)$').firstMatch(normalized);
    if (fraction != null) {
      return _fraction(
        raw,
        0,
        int.parse(fraction.group(1)!),
        int.parse(fraction.group(2)!),
      );
    }
    final decimal = RegExp(r'^\d+(?:\.\d{1,6})?$').firstMatch(normalized);
    if (decimal == null) return null;
    final parts = normalized.split('.');
    final denominator = parts.length == 1 ? 1 : _powerOfTen(parts[1].length);
    final whole = int.parse(parts[0]);
    final numerator = parts.length == 1 ? 0 : int.parse(parts[1]);
    return _fraction(raw, whole, numerator, denominator);
  }

  static ExactMeasurementInput? _fraction(
    String raw,
    int whole,
    int numerator,
    int denominator,
  ) {
    if (denominator <= 0 || numerator < 0 || numerator >= denominator) {
      return null;
    }
    final top = whole * denominator + numerator;
    if (top <= 0 || top / denominator > 200) return null;
    final divisor = _gcd(top, denominator);
    return ExactMeasurementInput(
      rawInput: raw,
      numerator: top ~/ divisor,
      denominator: denominator ~/ divisor,
    );
  }

  static int _powerOfTen(int exponent) {
    var value = 1;
    for (var i = 0; i < exponent; i++) {
      value *= 10;
    }
    return value;
  }

  static int _gcd(int a, int b) {
    var left = a;
    var right = b;
    while (right != 0) {
      final remainder = left % right;
      left = right;
      right = remainder;
    }
    return left;
  }
}
