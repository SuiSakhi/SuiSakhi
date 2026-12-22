import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../widgets/orders/bulk_quotation.dart';
import '../../widgets/orders/special_order_links.dart';

class SpecialOrdersScreen extends StatelessWidget {
  const SpecialOrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return Scaffold(
      appBar: AppBar(title: const Text('Special Orders')),
      body: uid == null
          ? const Center(child: Text('Sign in to view your requests.'))
          : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('support_tickets')
                  .where('customerUid', isEqualTo: uid)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Center(
                    child: Text('Could not load special orders. Please retry.'),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final docs =
                    snapshot.data!.docs
                        .where(
                          (doc) => const {
                            'bulk_order',
                            'dress_rental',
                          }.contains(doc.data()['requestType']),
                        )
                        .toList()
                      ..sort((a, b) {
                        final x = a.data()['createdAt'] as Timestamp?;
                        final y = b.data()['createdAt'] as Timestamp?;
                        return (y?.millisecondsSinceEpoch ?? 0).compareTo(
                          x?.millisecondsSinceEpoch ?? 0,
                        );
                      });
                if (docs.isEmpty) {
                  return const Center(child: Text('No special orders yet.'));
                }
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Text(
                      'Bulk, event and rental requests',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    for (final doc in docs)
                      if (doc.data()['requestType'] == 'bulk_order')
                        Column(
                          key: ValueKey(doc.id),
                          children: [
                            BulkQuotationCard(
                              ticketId: doc.id,
                              data: doc.data(),
                            ),
                            SpecialOrderLinks(data: doc.data()),
                          ],
                        )
                      else
                        Card(
                          key: ValueKey(doc.id),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Dress rental',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 17,
                                  ),
                                ),
                                SelectableText('Request no. ${doc.id}'),
                                Text(
                                  'Status · ${doc.data()['status'] ?? 'Open'}',
                                ),
                                if ((doc.data()['response']?.toString() ?? '')
                                    .isNotEmpty)
                                  Text('SuiSakhi · ${doc.data()['response']}'),
                                SpecialOrderLinks(data: doc.data()),
                              ],
                            ),
                          ),
                        ),
                  ],
                );
              },
            ),
    );
  }
}
