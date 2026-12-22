import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/workspace_callable.dart';

class SpecialOrderLinks extends StatelessWidget {
  const SpecialOrderLinks({super.key, required this.data});
  final Map<String, dynamic> data;

  Future<void> _open(BuildContext context, String value) async {
    final uri = Uri.tryParse(value);
    if (uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      return;
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open this link. Contact SuiSakhi support.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      for (final entry in const {
        'specialPaymentUrl': 'Open payment link',
        'specialInvoiceUrl': 'Open invoice link',
      }.entries)
        if ((data[entry.key]?.toString() ?? '').isNotEmpty)
          TextButton.icon(
            onPressed: () => _open(context, data[entry.key].toString()),
            icon: Icon(
              entry.key == 'specialPaymentUrl'
                  ? Icons.payment
                  : Icons.receipt_long,
            ),
            label: Text(entry.value),
          ),
    ],
  );
}

class SpecialOrderLinksEditor extends StatefulWidget {
  const SpecialOrderLinksEditor({
    super.key,
    required this.ticketId,
    required this.data,
  });
  final String ticketId;
  final Map<String, dynamic> data;

  @override
  State<SpecialOrderLinksEditor> createState() =>
      _SpecialOrderLinksEditorState();
}

class _SpecialOrderLinksEditorState extends State<SpecialOrderLinksEditor> {
  bool _saving = false;

  Future<void> _edit() async {
    final payment = TextEditingController(
      text: widget.data['specialPaymentUrl']?.toString() ?? '',
    );
    final invoice = TextEditingController(
      text: widget.data['specialInvoiceUrl']?.toString() ?? '',
    );
    String? error;
    bool valid(String value) {
      if (value.trim().isEmpty) return true;
      final uri = Uri.tryParse(value.trim());
      return uri != null &&
          uri.scheme == 'https' &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty;
    }

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Share links with customer'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: payment,
                decoration: const InputDecoration(
                  labelText: 'Payment link (HTTPS)',
                ),
              ),
              TextField(
                controller: invoice,
                decoration: const InputDecoration(
                  labelText: 'Invoice link (HTTPS)',
                ),
              ),
              if (error != null)
                Text(error!, style: const TextStyle(color: Colors.red)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (!valid(payment.text) || !valid(invoice.text)) {
                  setDialogState(
                    () => error = 'Enter valid HTTPS links or leave blank.',
                  );
                  return;
                }
                Navigator.pop(dialogContext, {
                  'paymentUrl': payment.text.trim(),
                  'invoiceUrl': invoice.text.trim(),
                });
              },
              child: const Text('Save links'),
            ),
          ],
        ),
      ),
    );
    // The dialog retains its controllers through the closing animation.
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      payment.dispose();
      invoice.dispose();
    });
    if (result == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await WorkspaceCallable.call('updateSpecialOrderLinks', {
        'ticketId': widget.ticketId,
        ...result,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Links shared with customer.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not save links. $error')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: _saving ? null : _edit,
    icon: const Icon(Icons.link),
    label: Text(_saving ? 'Saving links…' : 'Manage payment and invoice links'),
  );
}
