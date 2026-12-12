import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/metadata/stitching_catalog_metadata.dart';
import '../models/stitching_rate.dart';

/// Shared stitching rate-card policy. The partner rate remains in `rates` so
/// existing tailor screens continue to use the same source of truth.
class StitchingPricingService {
  StitchingPricingService._();

  static final FirebaseFirestore _db = FirebaseFirestore.instance;
  static const _policyPath = 'config/stitchingPricing';

  /// Deduplicates legacy rate labels and returns the shared dropdown labels.
  /// Unknown, non-dropdown rate rows are preserved after the canonical rows.
  static List<StitchingRate> canonicalRates(Iterable<StitchingRate> rates) {
    final byCode = <String, StitchingRate>{};
    for (final rate in rates) {
      final code = StitchingCatalogMetadata.dressTypeCode(rate.dressType);
      if (code.isEmpty) continue;
      final current = byCode[code];
      final rateLabel = StitchingCatalogMetadata.dressTypeLabel(rate.dressType);
      final currentLabel = current == null
          ? null
          : StitchingCatalogMetadata.dressTypeLabel(current.dressType);
      final rateConfigured = _isConfigured(rate);
      final currentConfigured = current != null && _isConfigured(current);
      if (current == null ||
          (rateConfigured && !currentConfigured) ||
          (rateConfigured == currentConfigured &&
              rateLabel == rate.dressType &&
              currentLabel != current.dressType)) {
        byCode[code] = rate;
      }
    }

    final result = <StitchingRate>[];
    final orderedCodes = <String>{};
    for (final label in StitchingCatalogMetadata.dressTypes) {
      final code = StitchingCatalogMetadata.dressTypeCode(label);
      orderedCodes.add(code);
      final rate = byCode[code];
      if (rate != null) result.add(_withDressType(rate, label));
    }
    final extraRates =
        byCode.entries
            .where((entry) => !orderedCodes.contains(entry.key))
            .map((entry) => entry.value)
            .toList()
          ..sort(
            (a, b) =>
                a.dressType.toLowerCase().compareTo(b.dressType.toLowerCase()),
          );
    result.addAll(extraRates);
    return result;
  }

  static StitchingRate _withDressType(StitchingRate rate, String dressType) =>
      StitchingRate(
        dressType: dressType,
        basePrice: rate.basePrice,
        customerPrice: rate.customerPrice,
        customerPriceOverride: rate.customerPriceOverride,
        notes: rate.notes,
      );

  static bool _isConfigured(StitchingRate? rate) =>
      rate != null &&
      rate.basePrice > 0 &&
      (!rate.customerPriceOverride ||
          (rate.customerPrice != null && rate.customerPrice! > 0));

  /// Resolves a customer-facing dress type to a configured rate row.
  ///
  /// Explicit rates win. Only clear naming equivalents are aliased; other
  /// unmatched dropdown values use the Admin-configured `Other` standard rate.
  /// That fallback is deliberately not assigned a hard-coded amount.
  static StitchingRate? rateForDressType({
    required String dressType,
    required Iterable<StitchingRate> rates,
  }) {
    final rateList = canonicalRates(rates);

    StitchingRate? findExact(String name) {
      final normalizedName = _normalizeDressType(name);
      for (final rate in rateList) {
        if (_normalizeDressType(rate.dressType) == normalizedName) {
          return rate;
        }
      }
      return null;
    }

    StitchingRate? findByCode(String name) {
      final code = StitchingCatalogMetadata.dressTypeCode(name);
      for (final rate in rateList) {
        if (StitchingCatalogMetadata.dressTypeCode(rate.dressType) == code) {
          return rate;
        }
      }
      return null;
    }

    final exact = findExact(dressType);
    if (_isConfigured(exact)) return exact;

    final mapped = findByCode(dressType);
    if (_isConfigured(mapped)) return mapped;

    final fallback = findByCode('Other');
    return _isConfigured(fallback) ? fallback : null;
  }

  static String _normalizeDressType(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  static Map<String, dynamic> defaultPolicy() => <String, dynamic>{
    'platformPercent': 15,
    'deliveryFee': 0,
    'measurementFee': 0,
    'otherFee': 0,
    'taxPercent': 6,
    'occasionPremiums': <String, dynamic>{},
    'fabricPremiums': <String, dynamic>{},
    'dressFabricPremiums': <String, dynamic>{},
  };

  static Future<Map<String, dynamic>> loadPolicy() async {
    try {
      final snapshot = await _db.doc(_policyPath).get();
      return snapshot.data() ?? defaultPolicy();
    } catch (_) {
      return defaultPolicy();
    }
  }

  static double customerPrice({
    required double partnerRate,
    required double platformPercent,
    required double deliveryFee,
    required double measurementFee,
    required double otherFee,
    required double taxPercent,
  }) {
    final percentTotal = partnerRate * (platformPercent + taxPercent) / 100;
    return ((partnerRate +
                    percentTotal +
                    deliveryFee +
                    measurementFee +
                    otherFee) *
                100)
            .round() /
        100;
  }

  /// Applies optional Admin-configured occasion/fabric premiums to the
  /// partner base, then applies the existing customer fee policy.
  static double customerPriceForSelection({
    required StitchingRate rate,
    required String dressType,
    required String? occasion,
    required String? fabric,
    required Map<String, dynamic> policy,
  }) {
    final occasionCode = StitchingCatalogMetadata.occasionCode(occasion ?? '');
    final fabricCode = StitchingCatalogMetadata.fabricCode(fabric ?? '');
    final occasionPremium = _premiumAmount(
      policy['occasionPremiums'],
      occasionCode,
      rate.basePrice,
    );
    final fabricPremium = _premiumAmount(
      policy['fabricPremiums'],
      fabricCode,
      rate.basePrice,
    );
    final dressFabricKey =
        '${StitchingCatalogMetadata.dressTypeCode(dressType)}__$fabricCode';
    final rawCombinationPremiums = policy['dressFabricPremiums'];
    final combinationConfigured =
        rawCombinationPremiums is Map &&
        rawCombinationPremiums[dressFabricKey] is Map &&
        (rawCombinationPremiums[dressFabricKey] as Map)['active'] != false;
    final selectedFabricPremium = combinationConfigured
        ? _premiumAmount(rawCombinationPremiums, dressFabricKey, rate.basePrice)
        : fabricPremium;
    final combinedPremium = occasionPremium + selectedFabricPremium;

    if (!rate.customerPriceOverride &&
        combinedPremium == 0 &&
        rate.customerPrice != null &&
        rate.customerPrice! > 0) {
      return (rate.customerPrice! * 100).round() / 100;
    }

    if (rate.customerPriceOverride) {
      final configuredTotal = rate.customerPrice;
      if (configuredTotal == null || configuredTotal <= 0) return 0;
      final total = configuredTotal + combinedPremium;
      return (total * 100).round() / 100;
    }

    return customerPrice(
      partnerRate: rate.basePrice + combinedPremium,
      platformPercent: (policy['platformPercent'] as num?)?.toDouble() ?? 15,
      deliveryFee: (policy['deliveryFee'] as num?)?.toDouble() ?? 0,
      measurementFee: (policy['measurementFee'] as num?)?.toDouble() ?? 0,
      otherFee: (policy['otherFee'] as num?)?.toDouble() ?? 0,
      taxPercent: (policy['taxPercent'] as num?)?.toDouble() ?? 6,
    );
  }

  static double _premiumAmount(dynamic rawPremiums, String code, double base) {
    if (code.isEmpty || rawPremiums is! Map) return 0;
    final raw = rawPremiums[code];
    if (raw is! Map || raw['active'] == false) return 0;
    final amount = raw['value'];
    if (amount is! num || amount <= 0) return 0;
    return raw['type'] == 'percent'
        ? base * amount.toDouble() / 100
        : amount.toDouble();
  }

  static Future<void> publish({
    required List<StitchingRate> rates,
    required double platformPercent,
    required double deliveryFee,
    required double measurementFee,
    required double otherFee,
    required double taxPercent,
    Map<String, dynamic> occasionPremiums = const {},
    Map<String, dynamic> fabricPremiums = const {},
    Map<String, dynamic> dressFabricPremiums = const {},
  }) async {
    final batch = _db.batch();
    batch.set(_db.doc(_policyPath), {
      'platformPercent': platformPercent,
      'deliveryPercent': FieldValue.delete(),
      'deliveryFee': deliveryFee,
      'measurementFee': measurementFee,
      'otherFee': otherFee,
      'taxPercent': taxPercent,
      'occasionPremiums': occasionPremiums,
      'fabricPremiums': fabricPremiums,
      'dressFabricPremiums': dressFabricPremiums,
      'updatedAt': FieldValue.serverTimestamp(),
      'versionId': DateTime.now().microsecondsSinceEpoch.toString(),
    }, SetOptions(merge: true));
    for (final rate in rates) {
      final id = rate.dressType.replaceAll('/', '_');
      batch.set(_db.collection('rates').doc(id), {
        'dressType': rate.dressType,
        'basePrice': rate.basePrice,
        'customerPrice': rate.customerPrice,
        'customerPriceOverride': rate.customerPriceOverride,
        'notes': rate.notes,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
    await batch.commit();
  }
}
