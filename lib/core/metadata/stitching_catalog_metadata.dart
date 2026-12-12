import '../../models/prd_catalog.dart';
import 'garment_care_catalog_metadata.dart';

/// Canonical labels and codes shared by stitching order entry and rate setup.
class StitchingCatalogMetadata {
  StitchingCatalogMetadata._();

  static const dressTypes = <String>[
    'Kurti',
    'Kurta Set',
    'Salwar Suit',
    'Anarkali Suit',
    'Lehenga Choli',
    'Gown',
    'Blouse',
    'Top / Tunic',
    'Shirt',
    'Palazzo / Pant',
    'Skirt',
    'Other',
  ];
  static List<OccasionCategory> get occasions => OccasionCategory.values;
  static List<String> get fabrics => GarmentCareCatalogMetadata.materialTypes;

  static String _normalized(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  static String dressTypeCode(String label) {
    final normalized = _normalized(label);
    for (final type in dressTypes) {
      if (_normalized(type) == normalized) {
        return type
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
            .replaceAll(RegExp(r'^_|_$'), '');
      }
    }
    return switch (normalized) {
      // The legacy catalog treated Saree Blouse as a second rate row, but it
      // is the same customer selection as Blouse. Keep old orders/rate docs
      // readable while resolving both labels to the single canonical entry.
      'sareeblouse' => 'blouse',
      'lehenga' => 'lehenga_choli',
      'trouserpant' => 'palazzo_pant',
      'toptunic' => 'top_tunic',
      _ =>
        label
            .trim()
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
            .replaceAll(RegExp(r'^_|_$'), ''),
    };
  }

  static String? dressTypeLabel(String value) {
    final code = dressTypeCode(value);
    for (final type in dressTypes) {
      if (dressTypeCode(type) == code) return type;
    }
    return null;
  }

  static String occasionCode(String value) {
    final normalized = _normalized(value);
    for (final occasion in occasions) {
      if (_normalized(occasion.name) == normalized ||
          _normalized(occasion.displayName) == normalized) {
        return occasion.name;
      }
    }
    if (normalized == 'weddingbridal') return 'bridalHeavyOccasion';
    if (normalized.isEmpty) return '';
    return 'other';
  }

  static String? occasionLabel(String value) {
    final code = occasionCode(value);
    for (final occasion in occasions) {
      if (occasion.name == code) return occasion.displayName;
    }
    return null;
  }

  static String fabricCode(String value) {
    final normalized = _normalized(value);
    for (final fabric in fabrics) {
      if (_normalized(fabric) == normalized) {
        return fabric
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
            .replaceAll(RegExp(r'^_|_$'), '');
      }
    }
    if (normalized.isEmpty) return '';
    return 'other';
  }

  static String? fabricLabel(String value) {
    final code = fabricCode(value);
    for (final fabric in fabrics) {
      if (fabricCode(fabric) == code) return fabric;
    }
    return null;
  }
}
