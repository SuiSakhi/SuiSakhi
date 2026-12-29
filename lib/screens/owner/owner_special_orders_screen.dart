import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../widgets/orders/bulk_quotation.dart';
import '../../widgets/orders/special_order_links.dart';

class OwnerSpecialOrdersScreen extends StatefulWidget {
  const OwnerSpecialOrdersScreen({super.key});

  @override
  State<OwnerSpecialOrdersScreen> createState() =>
      _OwnerSpecialOrdersScreenState();
}

class _OwnerSpecialOrdersScreenState extends State<OwnerSpecialOrdersScreen> {
  String _type = 'all';
  String _stage = 'all';
  String _search = '';
  late final _requests = FirebaseFirestore.instance
      .collection('support_tickets')
      .where(
        'requestType',
        whereIn: ['bulk_order', 'special_order', 'dress_rental'],
      )
      .snapshots();

  static const _types = {
    'all': 'All types',
    'bulk_order': 'Bulk / event',
    'special_order': 'Special orders',
    'dress_rental': 'Dress rental',
  };
  static const _stages = {
    'all': 'All stages',
    'requested': 'Awaiting quotation',
    'quote_sent': 'Quotation sent',
    'accepted': 'Accepted',
    'preparing': 'In preparation',
    'delivered': 'Delivered',
    'invoiced': 'Invoiced',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Special Order Management')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  labelText: 'Search reference, customer or event',
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) =>
                    setState(() => _search = value.trim().toLowerCase()),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: _type,
                      items: [
                        for (final item in _types.entries)
                          DropdownMenuItem(
                            value: item.key,
                            child: Text(item.value),
                          ),
                      ],
                      onChanged: (value) =>
                          setState(() => _type = value ?? 'all'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: _stage,
                      items: [
                        for (final item in _stages.entries)
                          DropdownMenuItem(
                            value: item.key,
                            child: Text(item.value),
                          ),
                      ],
                      onChanged: (value) =>
                          setState(() => _stage = value ?? 'all'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _requests,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(
                  child: Text(
                    'Could not load special orders. Check Admin access and retry.',
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final docs =
                  snapshot.data!.docs.where((doc) {
                    final data = doc.data();
                    final stage = data['bulkStage']?.toString() ?? 'requested';
                    final details = data['requestDetails'];
                    final searchable = [
                      doc.id,
                      data['customerName'],
                      data['subject'],
                      if (details is Map) ...details.values,
                    ].join(' ').toLowerCase();
                    return (_type == 'all' || data['requestType'] == _type) &&
                        (_stage == 'all' || stage == _stage) &&
                        searchable.contains(_search);
                  }).toList()..sort((a, b) {
                    final x = a.data()['createdAt'] as Timestamp?;
                    final y = b.data()['createdAt'] as Timestamp?;
                    return (y?.millisecondsSinceEpoch ?? 0).compareTo(
                      x?.millisecondsSinceEpoch ?? 0,
                    );
                  });
              if (docs.isEmpty) {
                return const Center(child: Text('No matching special orders.'));
              }
              return ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: docs.length,
                itemBuilder: (context, index) {
                  final doc = docs[index];
                  final data = doc.data();
                  return Card(
                    key: ValueKey(doc.id),
                    child: ExpansionTile(
                      title: Text(
                        data['subject']?.toString() ?? 'Special order',
                      ),
                      subtitle: Text(
                        '${_types[data['requestType']] ?? 'Special order'} · '
                        '${data['customerName'] ?? 'Customer'} · '
                        '${_stages[data['bulkStage'] ?? 'requested'] ?? 'Awaiting quotation'}',
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: SelectableText(
                            data['message']?.toString() ?? '',
                          ),
                        ),
                        BulkQuotationCard(
                          ticketId: doc.id,
                          data: data,
                          admin: true,
                          closeOnSave: false,
                        ),
                        SpecialOrderLinks(data: data),
                        SpecialOrderLinksEditor(ticketId: doc.id, data: data),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}
