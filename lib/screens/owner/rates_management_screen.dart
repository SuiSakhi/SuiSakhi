import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_state.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_text_styles.dart';
import '../../core/metadata/stitching_catalog_metadata.dart';
import '../../models/stitching_rate.dart';
import '../../services/stitching_pricing_service.dart';
import '../../widgets/common/pricing_input_decoration.dart';

class _DressFabricPremium {
  _DressFabricPremium({
    required this.dressTypeCode,
    required this.fabricCode,
    required this.type,
    required double value,
  }) : value = TextEditingController(text: value.toString());

  final String dressTypeCode;
  final String fabricCode;
  String type;
  final TextEditingController value;
}

class RatesManagementScreen extends StatefulWidget {
  const RatesManagementScreen({super.key});

  @override
  State<RatesManagementScreen> createState() => _RatesManagementScreenState();
}

class _RatesManagementScreenState extends State<RatesManagementScreen> {
  final _platform = TextEditingController(text: '15');
  final _delivery = TextEditingController(text: '0');
  final _measurement = TextEditingController(text: '0');
  final _other = TextEditingController(text: '0');
  final _tax = TextEditingController(text: '6');
  final Map<String, TextEditingController> _partner = {};
  final Map<String, TextEditingController> _customer = {};
  final Map<String, TextEditingController> _occasionPremiumValues = {};
  final Map<String, TextEditingController> _fabricPremiumValues = {};
  final Map<String, String> _occasionPremiumTypes = {};
  final Map<String, String> _fabricPremiumTypes = {};
  final Map<String, _DressFabricPremium> _dressFabricPremiums = {};
  final Set<String> _manualCustomerPrices = {};
  bool _loading = true;
  bool _saving = false;
  bool _hydrating = false;
  String? _loadError;
  String? _version;

  String _normalizedRateName(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  bool _isOtherRate(StitchingRate rate) =>
      _normalizedRateName(rate.dressType) == 'other';

  /// The Firestore rate rows are the shared dropdown master. Only keep the
  /// required catch-all visible when it has not been configured yet.
  List<StitchingRate> get _editableRates {
    final storedRates = AppState.instance.rates;
    final rates = StitchingPricingService.canonicalRates(
      storedRates,
    );
    // Keep the legacy row visible in Admin while it exists, so the owner can
    // remove only the duplicate and retain the canonical Blouse rate. Customer
    // dropdowns still collapse both labels to a single Blouse option.
    for (final legacyRate in storedRates.where(
      (rate) => _normalizedRateName(rate.dressType) == 'sareeblouse',
    )) {
      if (!rates.any((rate) => rate.dressType == legacyRate.dressType)) {
        rates.add(legacyRate);
      }
    }
    if (!rates.any((rate) => _isOtherRate(rate))) {
      rates.add(
        StitchingRate(
          dressType: 'Other',
          basePrice: 0,
          customerPrice: 0,
          notes: 'Standard fallback for unlisted garment types',
        ),
      );
    }
    return rates;
  }

  @override
  void initState() {
    super.initState();
    _platform.addListener(_recalculateAll);
    _delivery.addListener(_recalculateAll);
    _measurement.addListener(_recalculateAll);
    _other.addListener(_recalculateAll);
    _tax.addListener(_recalculateAll);
    for (final occasion in StitchingCatalogMetadata.occasions) {
      final code = StitchingCatalogMetadata.occasionCode(occasion.name);
      _occasionPremiumValues[code] = TextEditingController(text: '0');
      _occasionPremiumTypes[code] = 'fixed';
    }
    for (final fabric in StitchingCatalogMetadata.fabrics) {
      final code = StitchingCatalogMetadata.fabricCode(fabric);
      _fabricPremiumValues[code] = TextEditingController(text: '0');
      _fabricPremiumTypes[code] = 'fixed';
    }
    unawaited(_load());
  }

  @override
  void dispose() {
    _platform.dispose();
    _delivery.dispose();
    _measurement.dispose();
    _other.dispose();
    _tax.dispose();
    for (final controller in _partner.values) {
      controller.dispose();
    }
    for (final controller in _customer.values) {
      controller.dispose();
    }
    for (final controller in _occasionPremiumValues.values) {
      controller.dispose();
    }
    for (final controller in _fabricPremiumValues.values) {
      controller.dispose();
    }
    for (final premium in _dressFabricPremiums.values) {
      premium.value.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      var ratesUnavailable = false;
      try {
        await AppState.instance.loadRates(throwOnError: true);
      } catch (_) {
        // Keep the cached values visible, but do not publish stale/default
        // values if Firestore could not be read.
        ratesUnavailable = true;
      }
      final policy = await StitchingPricingService.loadPolicy();
      _hydrating = true;
      _platform.text = _format(
        (policy['platformPercent'] as num?)?.toDouble() ?? 15,
      );
      _delivery.text = _format(
        (policy['deliveryFee'] as num?)?.toDouble() ?? 0,
      );
      _measurement.text = _format(
        (policy['measurementFee'] as num?)?.toDouble() ?? 0,
      );
      _other.text = _format((policy['otherFee'] as num?)?.toDouble() ?? 0);
      _tax.text = _format((policy['taxPercent'] as num?)?.toDouble() ?? 6);
      _loadAdjustments(
        policy['occasionPremiums'],
        _occasionPremiumValues,
        _occasionPremiumTypes,
      );
      _loadAdjustments(
        policy['fabricPremiums'],
        _fabricPremiumValues,
        _fabricPremiumTypes,
      );
      _loadDressFabricPremiums(policy['dressFabricPremiums']);
      _version = policy['versionId']?.toString();
      _manualCustomerPrices.clear();
      for (final controller in _partner.values) {
        controller.dispose();
      }
      for (final controller in _customer.values) {
        controller.dispose();
      }
      _partner.clear();
      _customer.clear();
      for (final rate in _editableRates) {
        _partner[rate.dressType] = TextEditingController(
          text: _format(rate.basePrice),
        );
        final initialCustomer = rate.customerPriceOverride
            ? (rate.customerPrice ?? _calculate(rate.basePrice))
            : rate.basePrice > 0
            ? _calculate(rate.basePrice)
            : (rate.customerPrice ?? 0);
        _customer[rate.dressType] = TextEditingController(
          text: _format(initialCustomer),
        );
        if (rate.customerPriceOverride) {
          _manualCustomerPrices.add(rate.dressType);
        }
      }
      _hydrating = false;
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = ratesUnavailable
              ? 'Could not load saved stitching rates. Check Firestore access before editing or publishing.'
              : null;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'Could not load stitching rates. Please retry.';
      });
    }
  }

  double _number(TextEditingController controller, double fallback) =>
      double.tryParse(controller.text.trim().replaceAll(',', '.')) ?? fallback;

  double _calculate(double partnerRate) =>
      StitchingPricingService.customerPrice(
        partnerRate: partnerRate,
        platformPercent: _number(_platform, 15),
        deliveryFee: _number(_delivery, 0),
        measurementFee: _number(_measurement, 0),
        otherFee: _number(_other, 0),
        taxPercent: _number(_tax, 6),
      );

  String _format(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(2);

  void _loadAdjustments(
    dynamic raw,
    Map<String, TextEditingController> values,
    Map<String, String> types,
  ) {
    if (raw is! Map) return;
    for (final entry in values.entries) {
      final adjustment = raw[entry.key];
      if (adjustment is! Map) continue;
      final value = adjustment['value'];
      if (value is num) entry.value.text = _format(value.toDouble());
      types[entry.key] = adjustment['type'] == 'percent' ? 'percent' : 'fixed';
    }
  }

  Map<String, dynamic> _encodeAdjustments(
    Map<String, TextEditingController> values,
    Map<String, String> types,
  ) => {
    for (final entry in values.entries)
      entry.key: {
        'type': types[entry.key] ?? 'fixed',
        'value': double.tryParse(entry.value.text.trim()) ?? 0,
        'active': (double.tryParse(entry.value.text.trim()) ?? 0) > 0,
      },
  };

  void _loadDressFabricPremiums(dynamic raw) {
    if (raw is! Map) return;
    for (final entry in raw.entries) {
      if (entry.key is! String || entry.value is! Map) continue;
      final key = entry.key as String;
      final data = Map<String, dynamic>.from(entry.value as Map);
      final parts = key.split('__');
      if (parts.length != 2) continue;
      final dressCode = (data['dressTypeCode'] ?? parts.first).toString();
      final fabricCode = (data['fabricCode'] ?? parts.last).toString();
      final value = data['value'];
      if (value is! num) continue;
      _dressFabricPremiums[key] = _DressFabricPremium(
        dressTypeCode: dressCode,
        fabricCode: fabricCode,
        type: data['type'] == 'percent' ? 'percent' : 'fixed',
        value: value.toDouble(),
      );
    }
  }

  Map<String, dynamic> _encodeDressFabricPremiums() => {
    for (final entry in _dressFabricPremiums.entries)
      entry.key: {
        'dressTypeCode': entry.value.dressTypeCode,
        'fabricCode': entry.value.fabricCode,
        'type': entry.value.type,
        'value': double.tryParse(entry.value.value.text.trim()) ?? 0,
        'active': (double.tryParse(entry.value.value.text.trim()) ?? 0) > 0,
      },
  };

  void _recalculateAll() {
    if (_hydrating) return;
    for (final name in _partner.keys) {
      _recalculate(name);
    }
  }

  void _recalculate(String name) {
    if (_hydrating || _manualCustomerPrices.contains(name)) return;
    final partner = double.tryParse(_partner[name]?.text.trim() ?? '');
    if (partner == null) return;
    final next = _format(_calculate(partner));
    if (_customer[name]?.text == next) return;
    _hydrating = true;
    _customer[name]?.text = next;
    _hydrating = false;
  }

  Future<void> _publish() async {
    if (_saving) return;
    if (_loadError != null) {
      _message('Saved rates could not be loaded. Refresh before publishing.');
      return;
    }
    final platform = double.tryParse(_platform.text.trim());
    final delivery = double.tryParse(_delivery.text.trim());
    final measurement = double.tryParse(_measurement.text.trim());
    final other = double.tryParse(_other.text.trim());
    final tax = double.tryParse(_tax.text.trim());
    if (platform == null ||
        delivery == null ||
        measurement == null ||
        other == null ||
        tax == null) {
      _message(
        'Enter valid percentages (0–100) and non-negative delivery, measurement and other fees.',
      );
      return;
    }
    if (platform < 0 ||
        platform > 100 ||
        delivery < 0 ||
        measurement < 0 ||
        other < 0 ||
        tax < 0 ||
        tax > 100) {
      _message(
        'Enter valid percentages (0–100) and non-negative delivery, measurement and other fees.',
      );
      return;
    }
    for (final group in [
      (_occasionPremiumValues, _occasionPremiumTypes),
      (_fabricPremiumValues, _fabricPremiumTypes),
    ]) {
      for (final entry in group.$1.entries) {
        final value = double.tryParse(entry.value.text.trim());
        final type = group.$2[entry.key];
        if (value == null || value < 0 || (type == 'percent' && value > 100)) {
          _message('Premiums must be non-negative; percentages must be 0–100.');
          return;
        }
      }
    }
    for (final premium in _dressFabricPremiums.values) {
      final value = double.tryParse(premium.value.text.trim());
      if (value == null ||
          value < 0 ||
          (premium.type == 'percent' && value > 100)) {
        _message('Premiums must be non-negative; percentages must be 0–100.');
        return;
      }
    }

    final rates = <StitchingRate>[];
    for (final existing in _editableRates) {
      final partner = double.tryParse(
        _partner[existing.dressType]?.text.trim() ?? '',
      );
      final customer = double.tryParse(
        _customer[existing.dressType]?.text.trim() ?? '',
      );
      if (partner == null ||
          customer == null ||
          partner < 0 ||
          customer < partner) {
        _message(
          'Check the partner and customer prices for ${existing.dressType}.',
        );
        return;
      }
      rates.add(
        StitchingRate(
          dressType: existing.dressType,
          basePrice: partner,
          customerPrice: customer,
          customerPriceOverride: _manualCustomerPrices.contains(
            existing.dressType,
          ),
          notes: existing.notes,
        ),
      );
    }

    final otherRate = rates.firstWhere(_isOtherRate);
    if (otherRate.basePrice <= 0 || (otherRate.customerPrice ?? 0) <= 0) {
      _message(
        'Set a positive partner and customer rate for Other before publishing. It is the standard fallback for unlisted dress types.',
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await StitchingPricingService.publish(
        rates: rates,
        platformPercent: platform,
        deliveryFee: delivery,
        measurementFee: measurement,
        otherFee: other,
        taxPercent: tax,
        occasionPremiums: _encodeAdjustments(
          _occasionPremiumValues,
          _occasionPremiumTypes,
        ),
        fabricPremiums: _encodeAdjustments(
          _fabricPremiumValues,
          _fabricPremiumTypes,
        ),
        dressFabricPremiums: _encodeDressFabricPremiums(),
      );
      try {
        await AppState.instance.loadRates(throwOnError: true);
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _saving = false;
          _loadError =
              'The rate card was published, but Firestore could not reload it for confirmation. Check access before making another change.';
        });
        _message('Published, but could not reload rates to confirm the saved values.');
        return;
      }
      if (!mounted) return;
      setState(() {
        _saving = false;
        _version = DateTime.now().microsecondsSinceEpoch.toString();
      });
      _message('Stitching pricing published. Customer rates are now active.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      _message('Could not publish stitching pricing. Please retry.');
    }
  }

  Future<void> _addRate() async {
    if (_loadError != null) {
      _message('Saved rates could not be loaded. Refresh before adding a rate.');
      return;
    }
    final name = TextEditingController();
    final partner = TextEditingController();
    final notes = TextEditingController();
    final result = await showDialog<(String, double, String?)>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add stitching rate'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Dress type'),
            ),
            TextField(
              controller: partner,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'Partner rate (₹)'),
            ),
            TextField(
              controller: notes,
              decoration: const InputDecoration(labelText: 'Notes (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final parsed = double.tryParse(partner.text.trim());
              if (name.text.trim().isEmpty || parsed == null || parsed < 0) {
                return;
              }
              Navigator.pop(dialogContext, (
                name.text.trim(),
                parsed,
                notes.text.trim().isEmpty ? null : notes.text.trim(),
              ));
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
    name.dispose();
    partner.dispose();
    notes.dispose();
    if (result == null) return;
    final duplicate = _editableRates.any(
      (rate) =>
          StitchingCatalogMetadata.dressTypeCode(rate.dressType) ==
          StitchingCatalogMetadata.dressTypeCode(result.$1),
    );
    if (duplicate) {
      _message('A rate for ${result.$1} already exists. Edit its row instead.');
      return;
    }
    final customer = _calculate(result.$2);
    await AppState.instance.updateRate(
      result.$1,
      result.$2,
      customerPrice: customer,
      notes: result.$3,
    );
    if (!mounted) return;
    setState(() {
      _partner[result.$1] = TextEditingController(text: _format(result.$2));
      _customer[result.$1] = TextEditingController(text: _format(customer));
    });
  }

  Future<void> _deleteRate(String name) async {
    if (_loadError != null) {
      _message('Saved rates could not be loaded. Refresh before deleting a rate.');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete "$name"?'),
        content: const Text(
          'This removes the rate from the active stitching list.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (_isOtherRate(StitchingRate(dressType: name, basePrice: 0))) {
      _message('Other is required as the standard rate for unlisted garments.');
      return;
    }
    try {
      final canonicalLabel = StitchingCatalogMetadata.dressTypeLabel(name);
      await AppState.instance.deleteRate(
        name,
        includeEquivalentNames: canonicalLabel == null ||
            canonicalLabel == name,
      );
      if (!mounted) return;
      setState(() => _manualCustomerPrices.remove(name));
      // Let Flutter detach the row's TextFields before disposing their
      // controllers. Disposing them while still attached triggers an
      // _dependents.isEmpty assertion on the next frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _partner.remove(name)?.dispose();
        _customer.remove(name)?.dispose();
      });
    } catch (_) {
      _message('Could not delete $name. Please retry.');
    }
  }

  void _message(String value) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(value)));

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(
      title: const Text(
        'Stitching Rates Pricing',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_ios_rounded),
        onPressed: () => context.pop(),
      ),
      actions: [
        IconButton(
          tooltip: 'Add rate',
          icon: const Icon(Icons.add_rounded),
          onPressed: _loading ? null : _addRate,
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
            children: [
              if (_loadError != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_loadError!),
                  ),
                ),
              _infoCard(),
              if (_version != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 4),
                  child: Text(
                    'Active pricing version: $_version',
                    style: AppTextStyles.bodySmall,
                  ),
                ),
              const SizedBox(height: 8),
              _feeCard(),
              const SizedBox(height: 6),
              _premiumCard(),
              const SizedBox(height: 6),
              for (final rate in _editableRates) _rateCard(rate),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _saving ? null : _publish,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.publish_rounded),
                label: Text(_saving ? 'Publishing…' : 'Publish rate card'),
              ),
            ],
          ),
  );

  Widget _infoCard() => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: AppColors.primary.withValues(alpha: 0.07),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
    ),
    child: const Text(
      'Tailors see partner rates; customers see total rates only. Unlisted dress types use the Other standard rate. Configure Other before publishing.',
      style: TextStyle(fontSize: 13),
    ),
  );

  Widget _feeCard() => Card(
    color: AppColors.surface,
    child: Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Customer fee policy', style: AppTextStyles.headlineSmall),
          const SizedBox(height: 4),
          Text(
            'Customer price = partner rate + platform fee + tax + fixed delivery, measurement and other fees. Percentages apply to the partner rate; fixed fees are added as entered.',
            style: AppTextStyles.bodySmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _setting(_platform, 'Platform %'),
              _setting(_delivery, 'Delivery ₹'),
              _setting(_measurement, 'Measurement ₹'),
              _setting(_other, 'Other fee ₹'),
              _setting(_tax, 'Taxes %'),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _setting(TextEditingController controller, String label) => SizedBox(
    width: 132,
    child: TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: pricingInputDecoration(
        labelText: label,
        verticalPadding: 6,
        compact: true,
      ),
      style: const TextStyle(fontSize: 13),
    ),
  );

  Widget _premiumCard() => Card(
    color: AppColors.surface,
    child: ExpansionTile(
      title: Text(
        'Occasion & fabric premiums',
        style: AppTextStyles.headlineSmall,
      ),
      subtitle: Text(
        'Optional fixed or percentage additions; percentage is based on partner base rate.',
        style: AppTextStyles.bodySmall,
      ),
      children: [
        ExpansionTile(
          title: const Text('Occasion master'),
          children: [
            for (final occasion in StitchingCatalogMetadata.occasions)
              _premiumRow(
                StitchingCatalogMetadata.occasionLabel(occasion.name) ??
                    occasion.name,
                StitchingCatalogMetadata.occasionCode(occasion.name),
                _occasionPremiumValues,
                _occasionPremiumTypes,
              ),
          ],
        ),
        ExpansionTile(
          title: const Text('Fabric type master'),
          children: [
            for (final fabric in StitchingCatalogMetadata.fabrics)
              _premiumRow(
                fabric,
                StitchingCatalogMetadata.fabricCode(fabric),
                _fabricPremiumValues,
                _fabricPremiumTypes,
              ),
          ],
        ),
        ExpansionTile(
          title: const Text('Dress and fabric overrides'),
          subtitle: const Text(
            'Optional · a specific pair replaces the general fabric premium',
          ),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: OutlinedButton.icon(
                onPressed: _addDressFabricPremium,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add dress/fabric rate adjustment'),
              ),
            ),
            if (_dressFabricPremiums.isEmpty)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text('No dress/fabric overrides configured.'),
              ),
            for (final entry in _dressFabricPremiums.entries)
              _dressFabricPremiumRow(entry.key, entry.value),
          ],
        ),
      ],
    ),
  );

  Future<void> _addDressFabricPremium() async {
    var dressType = StitchingCatalogMetadata.dressTypes.first;
    var fabric = StitchingCatalogMetadata.fabrics.first;
    var type = 'fixed';
    final amount = TextEditingController(text: '0');
    final result =
        await showDialog<
          ({String dressCode, String fabricCode, String type, double amount})?
        >(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              title: const Text('Dress/fabric premium'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButton<String>(
                    isExpanded: true,
                    value: dressType,
                    items: StitchingCatalogMetadata.dressTypes
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(value),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => dressType = value);
                      }
                    },
                  ),
                  DropdownButton<String>(
                    isExpanded: true,
                    value: fabric,
                    items: StitchingCatalogMetadata.fabrics
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(value),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) setDialogState(() => fabric = value);
                    },
                  ),
                  DropdownButton<String>(
                    value: type,
                    items: const [
                      DropdownMenuItem(value: 'fixed', child: Text('Fixed ₹')),
                      DropdownMenuItem(
                        value: 'percent',
                        child: Text('Percent %'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) setDialogState(() => type = value);
                    },
                  ),
                  TextField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Premium value',
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    final value = double.tryParse(amount.text.trim());
                    if (value == null ||
                        value < 0 ||
                        (type == 'percent' && value > 100)) {
                      return;
                    }
                    Navigator.pop(dialogContext, (
                      dressCode: StitchingCatalogMetadata.dressTypeCode(
                        dressType,
                      ),
                      fabricCode: StitchingCatalogMetadata.fabricCode(fabric),
                      type: type,
                      amount: value,
                    ));
                  },
                  child: const Text('Add'),
                ),
              ],
            ),
          ),
        );
    amount.dispose();
    if (result == null) return;
    final key = '${result.dressCode}__${result.fabricCode}';
    if (_dressFabricPremiums.containsKey(key)) {
      _message('An adjustment already exists for this dress/fabric pair.');
      return;
    }
    setState(() {
      _dressFabricPremiums[key] = _DressFabricPremium(
        dressTypeCode: result.dressCode,
        fabricCode: result.fabricCode,
        type: result.type,
        value: result.amount,
      );
    });
  }

  Widget _dressFabricPremiumRow(
    String key,
    _DressFabricPremium premium,
  ) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(
            '${StitchingCatalogMetadata.dressTypeLabel(premium.dressTypeCode) ?? premium.dressTypeCode} · ${StitchingCatalogMetadata.fabricLabel(premium.fabricCode) ?? premium.fabricCode}',
            style: AppTextStyles.bodySmall,
          ),
        ),
        DropdownButton<String>(
          value: premium.type,
          items: const [
            DropdownMenuItem(value: 'fixed', child: Text('₹')),
            DropdownMenuItem(value: 'percent', child: Text('%')),
          ],
          onChanged: (value) {
            if (value != null) setState(() => premium.type = value);
          },
        ),
        SizedBox(
          width: 88,
          child: TextField(
            controller: premium.value,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: pricingInputDecoration(
              labelText: premium.type == 'percent' ? '%' : '₹',
              compact: true,
              verticalPadding: 5,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Remove adjustment',
          onPressed: () => setState(() {
            _dressFabricPremiums.remove(key)?.value.dispose();
          }),
          icon: const Icon(Icons.delete_outline_rounded),
        ),
      ],
    ),
  );

  Widget _premiumRow(
    String label,
    String code,
    Map<String, TextEditingController> values,
    Map<String, String> types,
  ) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
    child: Row(
      children: [
        Expanded(child: Text(label, style: AppTextStyles.bodySmall)),
        DropdownButton<String>(
          value: types[code] ?? 'fixed',
          items: const [
            DropdownMenuItem(value: 'fixed', child: Text('₹')),
            DropdownMenuItem(value: 'percent', child: Text('%')),
          ],
          onChanged: (value) {
            if (value == null) return;
            setState(() => types[code] = value);
          },
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 108,
          child: TextField(
            controller: values[code],
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: pricingInputDecoration(
              labelText: types[code] == 'percent' ? '%' : '₹',
              compact: true,
              verticalPadding: 5,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _rateCard(StitchingRate rate) => Card(
    color: AppColors.surface,
    margin: const EdgeInsets.only(bottom: 5),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 6, 8),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.checkroom_rounded, color: AppColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  StitchingCatalogMetadata.dressTypeLabel(rate.dressType) ??
                      rate.dressType,
                  style: AppTextStyles.headlineSmall,
                ),
              ),
              PopupMenuButton<String>(
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                onSelected: (value) {
                  if (value == 'delete') unawaited(_deleteRate(rate.dressType));
                  if (value == 'notes') unawaited(_editNotes(rate));
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'notes', child: Text('Edit notes')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
          if (rate.notes?.isNotEmpty == true)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text(rate.notes!, style: AppTextStyles.bodySmall),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: _rateInput(_partner[rate.dressType]!, 'Partner ₹'),
              ),
              const SizedBox(width: 8),
              Expanded(child: _customerInput(rate.dressType)),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _rateInput(TextEditingController controller, String label) =>
      TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: pricingInputDecoration(
          labelText: label,
          prefixText: '₹ ',
          verticalPadding: 6,
          compact: true,
        ),
        style: const TextStyle(fontSize: 13),
        onChanged: (_) => _recalculateAll(),
      );

  Widget _customerInput(String name) => TextField(
    controller: _customer[name],
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: pricingInputDecoration(
      labelText:
          'Customer ₹${_manualCustomerPrices.contains(name) ? ' · edited' : ''}',
      prefixText: '₹ ',
      verticalPadding: 6,
      compact: true,
    ),
    style: const TextStyle(fontSize: 13),
    onChanged: (value) {
      if (_hydrating) return;
      final partner = double.tryParse(_partner[name]?.text.trim() ?? '');
      final customer = double.tryParse(value.trim());
      if (partner == null || customer == null) return;
      if ((customer - _calculate(partner)).abs() < 0.01) {
        _manualCustomerPrices.remove(name);
      } else {
        _manualCustomerPrices.add(name);
      }
      setState(() {});
    },
  );

  Future<void> _editNotes(StitchingRate rate) async {
    if (_loadError != null) {
      _message('Saved rates could not be loaded. Refresh before editing notes.');
      return;
    }
    final notes = TextEditingController(text: rate.notes ?? '');
    final value = await showDialog<String?>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${rate.dressType} notes'),
        content: TextField(
          controller: notes,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Notes (optional)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, notes.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    notes.dispose();
    if (value == null) return;
    await AppState.instance.updateRate(
      rate.dressType,
      double.tryParse(_partner[rate.dressType]?.text ?? '') ?? rate.basePrice,
      customerPrice:
          double.tryParse(_customer[rate.dressType]?.text ?? '') ??
          rate.customerPrice,
      customerPriceOverride: _manualCustomerPrices.contains(rate.dressType),
      notes: value.isEmpty ? null : value,
    );
    if (mounted) setState(() {});
  }
}
