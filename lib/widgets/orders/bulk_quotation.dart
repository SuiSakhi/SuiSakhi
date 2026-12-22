import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../services/workspace_callable.dart';

String _value(Object? value) => value?.toString() ?? '';
String _rupees(Object? value) => '₹${(value as num? ?? 0).toStringAsFixed(2)}';
Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

const _stageLabels = {
  'requested': 'Awaiting quotation',
  'quote_sent': 'Quotation ready',
  'accepted': 'Quotation accepted',
  'preparing': 'In preparation',
  'delivered': 'Delivered',
  'invoiced': 'Invoice issued',
};

class BulkRequestsList extends StatelessWidget {
  const BulkRequestsList({super.key, required this.filter, this.empty});
  final String filter;
  final Widget? empty;

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return empty ?? const SizedBox.shrink();
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('support_tickets')
          .where('customerUid', isEqualTo: uid)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Text(
            'Bulk requests could not be loaded. Refresh to retry.',
          );
        }
        if (!snapshot.hasData) return const SizedBox.shrink();
        final docs =
            snapshot.data!.docs.where((doc) {
              final data = doc.data();
              if (data['requestType'] != 'bulk_order') return false;
              final stage = _value(data['bulkStage']).isEmpty
                  ? 'requested'
                  : data['bulkStage'];
              return switch (filter) {
                'all' => true,
                'pending' => stage == 'requested' || stage == 'quote_sent',
                'active' => stage == 'accepted' || stage == 'preparing',
                'delivered' => stage == 'delivered' || stage == 'invoiced',
                _ => false,
              };
            }).toList()..sort((a, b) {
              final x = a.data()['createdAt'] as Timestamp?;
              final y = b.data()['createdAt'] as Timestamp?;
              return (y?.millisecondsSinceEpoch ?? 0).compareTo(
                x?.millisecondsSinceEpoch ?? 0,
              );
            });
        if (docs.isEmpty) return empty ?? const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Bulk orders',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            for (final doc in docs)
              BulkQuotationCard(ticketId: doc.id, data: doc.data()),
          ],
        );
      },
    );
  }
}

class BulkQuotationCard extends StatefulWidget {
  const BulkQuotationCard({
    super.key,
    required this.ticketId,
    required this.data,
    this.admin = false,
    this.closeOnSave = true,
  });
  final String ticketId;
  final Map<String, dynamic> data;
  final bool admin;
  final bool closeOnSave;

  @override
  State<BulkQuotationCard> createState() => _BulkQuotationCardState();
}

class _BulkQuotationCardState extends State<BulkQuotationCard> {
  bool _busy = false;
  String? _error;
  String get stage => _value(widget.data['bulkStage']).isEmpty
      ? 'requested'
      : _value(widget.data['bulkStage']);

  Future<void> _call(String operation, Map<String, dynamic> payload) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await WorkspaceCallable.call(operation, {
        'ticketId': widget.ticketId,
        ...payload,
      });
      if (mounted && widget.admin && widget.closeOnSave) {
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error =
              'Could not update the request. Please refresh and retry. $error',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editQuote() async {
    final existing = _map(widget.data['bulkQuote']);
    final request = _map(widget.data['requestDetails']);
    final fields = <String, TextEditingController>{
      for (final key in [
        'dressType',
        'eventName',
        'address',
        'placeOfSupply',
        'buyerGstin',
        'sac',
        'quantity',
        'unitPrice',
        'platformFee',
        'gstPercent',
        'notes',
      ])
        key: TextEditingController(
          text: _value(
            existing[key] ??
                switch (key) {
                  'dressType' =>
                    request['packageType'] ??
                        (widget.data['requestType'] == 'dress_rental'
                            ? 'Dress rental'
                            : null),
                  'eventName' =>
                    request['eventDetails'] ?? request['eventType'],
                  'address' => request['address'],
                  'quantity' => request['outfitCount'],
                  _ => null,
                },
          ),
        ),
    };
    String mode = _value(existing['gstMode']).isEmpty
        ? 'intra_state'
        : _value(existing['gstMode']);
    String? error;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Prepare quotation'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in fields.entries)
                    TextField(
                      controller: entry.value,
                      keyboardType:
                          const {
                            'quantity',
                            'unitPrice',
                            'platformFee',
                            'gstPercent',
                          }.contains(entry.key)
                          ? const TextInputType.numberWithOptions(decimal: true)
                          : TextInputType.text,
                      decoration: InputDecoration(
                        labelText: const {
                          'dressType': 'Dress type',
                          'eventName': 'Event name',
                          'address': 'Billing address',
                          'placeOfSupply': 'Place of supply',
                          'buyerGstin': 'Buyer GSTIN (optional)',
                          'sac': 'SAC / HSN code',
                          'quantity': 'Quantity',
                          'unitPrice': 'Unit price (₹)',
                          'platformFee': 'Platform fee (₹)',
                          'gstPercent': 'GST (%)',
                          'notes': 'Notes (optional)',
                        }[entry.key],
                      ),
                    ),
                  DropdownButtonFormField<String>(
                    initialValue: mode,
                    decoration: const InputDecoration(labelText: 'GST type'),
                    items: const [
                      DropdownMenuItem(
                        value: 'intra_state',
                        child: Text('In-state · CGST + SGST'),
                      ),
                      DropdownMenuItem(
                        value: 'inter_state',
                        child: Text('Inter-state · IGST'),
                      ),
                    ],
                    onChanged: (value) => setDialogState(() => mode = value!),
                  ),
                  if (error != null)
                    Text(error!, style: const TextStyle(color: Colors.red)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final values = {
                  for (final entry in fields.entries)
                    entry.key: entry.value.text.trim(),
                };
                if ([
                      'dressType',
                      'eventName',
                      'address',
                      'placeOfSupply',
                      'sac',
                    ].any((key) => values[key]!.isEmpty) ||
                    int.tryParse(values['quantity']!) == null ||
                    [
                      'unitPrice',
                      'platformFee',
                      'gstPercent',
                    ].any((key) => double.tryParse(values[key]!) == null)) {
                  setDialogState(
                    () => error = 'Complete the required details and prices.',
                  );
                  return;
                }
                Navigator.pop(context, <String, dynamic>{
                  ...values,
                  'quantity': int.parse(values['quantity']!),
                  for (final key in ['unitPrice', 'platformFee', 'gstPercent'])
                    key: double.parse(values[key]!),
                  'gstMode': mode,
                });
              },
              child: const Text('Share quotation'),
            ),
          ],
        ),
      ),
    );
    for (final controller in fields.values) {
      controller.dispose();
    }
    if (result != null && mounted) {
      await _call('manageBulkQuotation', {'action': 'share', 'quote': result});
    }
  }

  Future<void> _prepare() async {
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 1095)),
    );
    if (date == null || !mounted) return;
    final formatted =
        '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    await _call('manageBulkQuotation', {
      'action': 'prepare',
      'estimatedDate': formatted,
    });
  }

  Future<void> _requestPayment() async {
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _PaymentRequestDialog(
        url: _value(widget.data['specialPaymentUrl']),
        message: _value(widget.data['specialPaymentMessage']),
      ),
    );
    if (result != null && mounted) {
      await _call('manageBulkQuotation', {
        'action': 'request_payment',
        ...result,
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final quote = _map(widget.data['bulkQuote']);
    final invoice = _map(widget.data['bulkInvoice']);
    final request = _map(widget.data['requestDetails']);
    Widget line(String label, Object? value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Text('$label · ${_value(value)}'),
    );
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _stageLabels[stage] ?? stage,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
            ),
            SelectableText(
              '${widget.data['requestType'] == 'dress_rental'
                  ? 'Rental'
                  : widget.data['requestType'] == 'special_order'
                  ? 'Special'
                  : 'Bulk'} request no. ${widget.ticketId}',
            ),
            if (quote.isEmpty) ...[
              line('Event', request['eventDetails'] ?? request['eventType']),
              if (_value(request['packageType']).isNotEmpty)
                line('Package', request['packageType']),
              if (_value(request['rentalDuration']).isNotEmpty)
                line('Rental duration', request['rentalDuration']),
              line('Outfits', request['outfitCount']),
              line('Address', request['address']),
            ] else ...[
              const Divider(),
              Text(
                invoice.isEmpty ? 'Quotation' : 'Tax invoice',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (invoice.isNotEmpty) ...[
                line('Invoice no.', invoice['invoiceNumber']),
                if (invoice['issuedAt'] is Timestamp)
                  line(
                    'Issued',
                    (invoice['issuedAt'] as Timestamp)
                        .toDate()
                        .toLocal()
                        .toString()
                        .split(' ')
                        .first,
                  ),
                line('Supplier', invoice['supplierName']),
                line('Supplier address', invoice['supplierAddress']),
                line('GSTIN', invoice['supplierGstin']),
              ],
              line('Dress type', quote['dressType']),
              line('SAC / HSN', quote['sac']),
              line('Event', quote['eventName']),
              line('Bill to', widget.data['customerName']),
              line('Billing address', quote['address']),
              line('Place of supply', quote['placeOfSupply']),
              if (_value(quote['buyerGstin']).isNotEmpty)
                line('Buyer GSTIN', quote['buyerGstin']),
              line('Quantity', quote['quantity']),
              line('Unit price', _rupees(quote['unitPrice'])),
              line('Subtotal', _rupees(quote['subtotal'])),
              line('Platform fee', _rupees(quote['platformFee'])),
              line('GST rate', '${quote['gstPercent']}%'),
              if (quote['gstMode'] == 'intra_state') ...[
                line('CGST', _rupees(quote['cgst'])),
                line('SGST', _rupees(quote['sgst'])),
              ] else
                line('IGST', _rupees(quote['igst'])),
              line('Total', _rupees(quote['total'])),
              if (_value(quote['notes']).isNotEmpty)
                line('Notes', quote['notes']),
            ],
            if (_value(widget.data['bulkEstimatedDate']).isNotEmpty)
              line('Estimated delivery', widget.data['bulkEstimatedDate']),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.red)),
            if (_value(widget.data['specialPaymentMessage']).isNotEmpty)
              line('Payment request', widget.data['specialPaymentMessage']),
            if (_busy) const LinearProgressIndicator(),
            if (!_busy &&
                widget.admin &&
                (stage == 'requested' || stage == 'quote_sent'))
              TextButton(
                onPressed: _editQuote,
                child: Text(
                  stage == 'requested'
                      ? 'Prepare quotation'
                      : 'Edit and share quotation',
                ),
              ),
            if (!_busy && widget.admin && stage == 'accepted')
              TextButton(
                onPressed: _prepare,
                child: const Text('Start preparation · set delivery date'),
              ),
            if (!_busy && widget.admin && stage == 'preparing')
              TextButton(
                onPressed: () =>
                    _call('manageBulkQuotation', {'action': 'deliver'}),
                child: const Text('Mark delivered'),
              ),
            if (!_busy && widget.admin && stage == 'delivered')
              TextButton(
                onPressed: () =>
                    _call('manageBulkQuotation', {'action': 'invoice'}),
                child: const Text('Issue final invoice'),
              ),
            if (!_busy && widget.admin && stage == 'invoiced')
              TextButton.icon(
                onPressed: _requestPayment,
                icon: const Icon(Icons.payment),
                label: const Text('Request payment'),
              ),
            if (!_busy && !widget.admin && stage == 'quote_sent')
              FilledButton(
                onPressed: () => _call('respondToBulkQuotation', {
                  'revision': widget.data['bulkQuoteRevision'],
                }),
                child: const Text('Accept quotation'),
              ),
          ],
        ),
      ),
    );
  }
}

class _PaymentRequestDialog extends StatefulWidget {
  const _PaymentRequestDialog({required this.url, required this.message});
  final String url;
  final String message;

  @override
  State<_PaymentRequestDialog> createState() => _PaymentRequestDialogState();
}

class _PaymentRequestDialogState extends State<_PaymentRequestDialog> {
  late final _url = TextEditingController(text: widget.url);
  late final _message = TextEditingController(text: widget.message);
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Request payment'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _url,
            decoration: const InputDecoration(
              labelText: 'Payment link (HTTPS, optional)',
            ),
          ),
          TextField(
            controller: _message,
            maxLines: 3,
            maxLength: 1000,
            decoration: const InputDecoration(labelText: 'Message to customer'),
          ),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.red)),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final value = _url.text.trim();
          final uri = Uri.tryParse(value);
          if (value.isNotEmpty &&
              (uri == null ||
                  uri.scheme != 'https' ||
                  uri.host.isEmpty ||
                  uri.userInfo.isNotEmpty)) {
            setState(() => _error = 'Enter a valid HTTPS payment link.');
            return;
          }
          Navigator.pop(context, {
            'paymentUrl': value,
            'paymentMessage': _message.text.trim(),
          });
        },
        child: const Text('Send request'),
      ),
    ],
  );
}
