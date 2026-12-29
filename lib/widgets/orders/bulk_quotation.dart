import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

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

class _QuoteControllerScope extends StatefulWidget {
  const _QuoteControllerScope({required this.controllers, required this.child});

  final Iterable<TextEditingController> controllers;
  final Widget child;

  @override
  State<_QuoteControllerScope> createState() => _QuoteControllerScopeState();
}

class _QuoteControllerScopeState extends State<_QuoteControllerScope> {
  @override
  void dispose() {
    for (final controller in widget.controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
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

  Future<void> _editQuote({bool forInvoice = false}) async {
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
                  'platformFee' => forInvoice ? 0 : null,
                  _ => null,
                },
          ),
        ),
    };
    String mode = _value(existing['gstMode']);
    String photoPath = _value(existing['photoPath']);
    Uint8List? photoBytes;
    String? error;
    bool uploading = false;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _QuoteControllerScope(
        controllers: fields.values,
        child: StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            Future<void> pick(ImageSource source) async {
              try {
                final image = await ImagePicker().pickImage(
                  source: source,
                  maxWidth: 1800,
                  maxHeight: 2200,
                  imageQuality: 82,
                );
                if (image == null) return;
                final bytes = await image.readAsBytes();
                if (!dialogContext.mounted) return;
                setDialogState(() {
                  if (bytes.isEmpty || bytes.length > 4 * 1024 * 1024) {
                    error = 'Choose a photo up to 4 MB.';
                  } else {
                    photoBytes = bytes;
                    photoPath = '';
                    error = null;
                  }
                });
              } catch (_) {
                if (dialogContext.mounted) {
                  setDialogState(
                    () => error = 'Could not open the photo. Please retry.',
                  );
                }
              }
            }

            Future<void> submit() async {
              final values = {
                for (final entry in fields.entries)
                  entry.key: entry.value.text.trim(),
              };
              final quantity = int.tryParse(values['quantity']!);
              final numbers = <String, double?>{
                for (final key in ['unitPrice', 'platformFee', 'gstPercent'])
                  key: double.tryParse(values[key]!),
              };
              if (forInvoice &&
                  ([
                        'dressType',
                        'eventName',
                        'address',
                        'placeOfSupply',
                        'sac',
                      ].any((key) => values[key]!.isEmpty) ||
                      quantity == null ||
                      numbers.values.any((value) => value == null) ||
                      mode.isEmpty)) {
                setDialogState(
                  () => error =
                      'Complete the billing details and prices to issue the invoice.',
                );
                return;
              }
              if ((values['quantity']!.isNotEmpty &&
                      (quantity == null || quantity < 1)) ||
                  numbers.entries.any(
                    (entry) =>
                        values[entry.key]!.isNotEmpty &&
                        (entry.value == null ||
                            !entry.value!.isFinite ||
                            entry.value! < 0),
                  ) ||
                  (numbers['gstPercent'] != null &&
                      numbers['gstPercent']! > 100)) {
                setDialogState(() => error = 'Check the numbers you entered.');
                return;
              }
              if (!forInvoice &&
                  photoBytes == null &&
                  photoPath.isEmpty &&
                  values.values.every((value) => value.isEmpty)) {
                setDialogState(
                  () => error = 'Add details, a note, or a photo.',
                );
                return;
              }
              if (photoBytes != null && !forInvoice) {
                setDialogState(() {
                  uploading = true;
                  error = null;
                });
                try {
                  final response = await WorkspaceCallable.call(
                    'uploadSpecialQuotationPhoto',
                    {
                      'ticketId': widget.ticketId,
                      'photoBase64': base64Encode(photoBytes!),
                    },
                  );
                  photoPath =
                      (response.data as Map)['photoPath']?.toString() ?? '';
                  if (photoPath.isEmpty) {
                    throw StateError('Photo upload failed.');
                  }
                } catch (_) {
                  if (dialogContext.mounted) {
                    setDialogState(() {
                      uploading = false;
                      error = 'Could not upload the photo. Please retry.';
                    });
                  }
                  return;
                }
              }
              if (!dialogContext.mounted) return;
              Navigator.pop(dialogContext, <String, dynamic>{
                ...values,
                'quantity': quantity,
                ...numbers,
                'gstMode': mode,
                if (photoPath.isNotEmpty) 'photoPath': photoPath,
              });
            }

            return AlertDialog(
              title: Text(
                forInvoice ? 'Review final invoice' : 'Prepare quotation',
              ),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!forInvoice)
                        const Text(
                          'Share a photo, enter details, or use both. Fields are optional.',
                        ),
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
                              ? const TextInputType.numberWithOptions(
                                  decimal: true,
                                )
                              : TextInputType.text,
                          decoration: InputDecoration(
                            labelText: const {
                              'dressType': 'Dress type',
                              'eventName': 'Event name',
                              'address': 'Billing address',
                              'placeOfSupply': 'Place of supply',
                              'buyerGstin': 'Buyer GSTIN',
                              'sac': 'SAC / HSN code',
                              'quantity': 'Quantity',
                              'unitPrice': 'Unit price (₹)',
                              'platformFee': 'Platform fee (₹)',
                              'gstPercent': 'GST (%)',
                              'notes': 'Notes',
                            }[entry.key],
                          ),
                        ),
                      DropdownButtonFormField<String>(
                        initialValue: mode,
                        decoration: const InputDecoration(
                          labelText: 'GST type',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: '',
                            child: Text('Not specified'),
                          ),
                          DropdownMenuItem(
                            value: 'intra_state',
                            child: Text('In-state · CGST + SGST'),
                          ),
                          DropdownMenuItem(
                            value: 'inter_state',
                            child: Text('Inter-state · IGST'),
                          ),
                        ],
                        onChanged: (value) =>
                            setDialogState(() => mode = value ?? ''),
                      ),
                      if (!forInvoice) ...[
                        const SizedBox(height: 12),
                        if (photoBytes != null)
                          Image.memory(
                            photoBytes!,
                            height: 120,
                            fit: BoxFit.contain,
                          ),
                        if (photoPath.isNotEmpty)
                          const Text('Quotation photo attached'),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton.icon(
                              onPressed: uploading
                                  ? null
                                  : () => pick(ImageSource.camera),
                              icon: const Icon(Icons.camera_alt_outlined),
                              label: const Text('Capture photo'),
                            ),
                            TextButton.icon(
                              onPressed: uploading
                                  ? null
                                  : () => pick(ImageSource.gallery),
                              icon: const Icon(Icons.photo_library_outlined),
                              label: const Text('Upload photo'),
                            ),
                            if (photoBytes != null || photoPath.isNotEmpty)
                              TextButton(
                                onPressed: uploading
                                    ? null
                                    : () => setDialogState(() {
                                        photoBytes = null;
                                        photoPath = '';
                                      }),
                                child: const Text('Remove photo'),
                              ),
                          ],
                        ),
                      ],
                      if (error != null)
                        Text(error!, style: const TextStyle(color: Colors.red)),
                      if (uploading) const LinearProgressIndicator(),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: uploading
                      ? null
                      : () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: uploading ? null : submit,
                  child: Text(
                    forInvoice ? 'Issue final invoice' : 'Share quotation',
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    if (result != null && mounted) {
      await _call(
        'manageBulkQuotation',
        forInvoice
            ? {'action': 'invoice', 'invoiceQuote': result}
            : {'action': 'share', 'quote': result},
      );
    }
  }

  Future<void> _viewPhoto() async {
    final future = WorkspaceCallable.call('getSpecialQuotationPhoto', {
      'ticketId': widget.ticketId,
    });
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Quotation photo'),
        content: SizedBox(
          width: 400,
          height: MediaQuery.sizeOf(context).height * 0.55,
          child: FutureBuilder(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Text('Could not load the photo. Please retry.');
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final data = snapshot.data!.data as Map;
              final encoded = data['photoBase64']?.toString() ?? '';
              try {
                return Image.memory(base64Decode(encoded), fit: BoxFit.contain);
              } catch (_) {
                return const Text('Could not display the photo.');
              }
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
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
    final invoice = _map(widget.data['bulkInvoice']);
    final sharedQuote = _map(widget.data['bulkQuote']);
    final invoiceQuote = _map(invoice['quote']);
    final quote = invoiceQuote.isNotEmpty ? invoiceQuote : sharedQuote;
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
              if (_value(quote['dressType']).isNotEmpty)
                line('Dress type', quote['dressType']),
              if (_value(quote['sac']).isNotEmpty)
                line('SAC / HSN', quote['sac']),
              if (_value(quote['eventName']).isNotEmpty)
                line('Event', quote['eventName']),
              line('Bill to', widget.data['customerName']),
              if (_value(quote['address']).isNotEmpty)
                line('Billing address', quote['address']),
              if (_value(quote['placeOfSupply']).isNotEmpty)
                line('Place of supply', quote['placeOfSupply']),
              if (_value(quote['buyerGstin']).isNotEmpty)
                line('Buyer GSTIN', quote['buyerGstin']),
              if (quote['quantity'] != null)
                line('Quantity', quote['quantity']),
              if (quote['unitPrice'] != null)
                line('Unit price', _rupees(quote['unitPrice'])),
              if (quote['subtotal'] != null)
                line('Subtotal', _rupees(quote['subtotal'])),
              if (quote['platformFee'] != null)
                line('Platform fee', _rupees(quote['platformFee'])),
              if (quote['gstPercent'] != null)
                line('GST rate', '${quote['gstPercent']}%'),
              if (quote['gstMode'] == 'intra_state' &&
                  quote['cgst'] != null) ...[
                line('CGST', _rupees(quote['cgst'])),
                line('SGST', _rupees(quote['sgst'])),
              ] else if (quote['gstMode'] == 'inter_state' &&
                  quote['igst'] != null)
                line('IGST', _rupees(quote['igst'])),
              if (quote['total'] != null)
                line('Total', _rupees(quote['total'])),
              if (_value(quote['notes']).isNotEmpty)
                line('Notes', quote['notes']),
            ],
            if (_value(sharedQuote['photoPath']).isNotEmpty)
              TextButton.icon(
                onPressed: _viewPhoto,
                icon: const Icon(Icons.image_outlined),
                label: const Text('View quotation photo'),
              ),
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
                onPressed: () => _editQuote(),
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
                onPressed: () => _editQuote(forInvoice: true),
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
