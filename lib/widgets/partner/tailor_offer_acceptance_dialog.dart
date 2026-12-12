import 'package:flutter/material.dart';

import '../../core/constants/app_text_styles.dart';

class TailorOfferAcceptanceDialog extends StatefulWidget {
  const TailorOfferAcceptanceDialog({
    super.key,
    required this.currentEstimate,
    required this.firstDate,
    required this.lastDate,
    required this.initialExpectedReadyAt,
  });

  final double currentEstimate;
  final DateTime firstDate;
  final DateTime lastDate;
  final DateTime initialExpectedReadyAt;

  @override
  State<TailorOfferAcceptanceDialog> createState() =>
      _TailorOfferAcceptanceDialogState();
}

class _TailorOfferAcceptanceDialogState
    extends State<TailorOfferAcceptanceDialog> {
  final _additionalAmountController = TextEditingController(text: '0');
  final _additionalRemarksController = TextEditingController();
  late DateTime _expectedReadyAt;
  String? _validationMessage;

  @override
  void initState() {
    super.initState();
    _expectedReadyAt = widget.initialExpectedReadyAt;
  }

  @override
  void dispose() {
    _additionalAmountController.dispose();
    _additionalRemarksController.dispose();
    super.dispose();
  }

  Future<void> _selectExpectedDate() async {
    final selectedDate = await showDatePicker(
      context: context,
      initialDate: _expectedReadyAt,
      firstDate: widget.firstDate,
      lastDate: widget.lastDate,
      helpText: 'Expected order completion',
    );
    if (selectedDate == null || !mounted) return;
    setState(() => _expectedReadyAt = selectedDate);
  }

  void _submit() {
    final additionalAmount = double.tryParse(
      _additionalAmountController.text.trim().replaceAll(',', '.'),
    );
    final remarks = _additionalRemarksController.text.trim();
    if (additionalAmount == null || additionalAmount < 0) {
      setState(() => _validationMessage = 'Enter a valid non-negative charge.');
      return;
    }
    if (additionalAmount > 1000000) {
      setState(() => _validationMessage = 'The additional charge is too high.');
      return;
    }
    if (additionalAmount > 0 && remarks.isEmpty) {
      setState(
        () => _validationMessage =
            'Add a short reason for the additional charge.',
      );
      return;
    }
    Navigator.pop<Map<String, dynamic>>(context, {
      'expectedReadyAt': _expectedReadyAt,
      'tailorAdditionalAmount': additionalAmount,
      'tailorAdditionalRemarks': remarks,
    });
  }

  double get _additionalAmount =>
      double.tryParse(
        _additionalAmountController.text.trim().replaceAll(',', '.'),
      ) ??
      0;

  String _formatAmount(double amount) => amount == amount.roundToDouble()
      ? amount.toStringAsFixed(0)
      : amount.toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Confirm stitching estimate'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Customer rate-card price · ₹${_formatAmount(widget.currentEstimate)}',
              style: AppTextStyles.bodyMedium.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _additionalAmountController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Additional Tailor charge (optional)',
                prefixText: '₹ ',
              ),
              onChanged: (_) => setState(() => _validationMessage = null),
            ),
            if (_additionalAmount > 0) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _additionalRemarksController,
                maxLength: 500,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Reason for additional charge',
                ),
                onChanged: (_) => setState(() => _validationMessage = null),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              'Customer estimate · ₹${_formatAmount(widget.currentEstimate + _additionalAmount)}',
              style: AppTextStyles.bodyMedium.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (_validationMessage != null) ...[
              const SizedBox(height: 6),
              Text(
                _validationMessage!,
                style: AppTextStyles.bodySmall.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _selectExpectedDate,
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(
                'Expected completion · ${MaterialLocalizations.of(context).formatMediumDate(_expectedReadyAt)}',
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'The customer will review the updated estimate and any additional charge before paying the 50% advance.',
              style: AppTextStyles.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Send estimate')),
      ],
    );
  }
}
