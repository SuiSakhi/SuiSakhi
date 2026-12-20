import 'package:flutter/material.dart';

/// Accepts comma, space or semicolon separated Indian PINs, or ANY alone.
List<String> parseServiceAreaPincodes(String input) {
  final values = <String>{};
  for (final item in input.split(RegExp(r'[\s,;]+'))) {
    final value = item.trim().toUpperCase();
    if (value.isEmpty) continue;
    values.add(value == '[ANY]' ? 'ANY' : value);
  }
  return values.toList(growable: false);
}

class ServiceAreaPincodeField extends StatelessWidget {
  const ServiceAreaPincodeField({
    required this.controller,
    required this.anyDescription,
    required this.emptyDescription,
    required this.readOnly,
    super.key,
  });

  final TextEditingController controller;
  final String anyDescription;
  final String emptyDescription;
  final bool readOnly;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextFormField(
        controller: controller,
        readOnly: readOnly,
        keyboardType: TextInputType.text,
        decoration: const InputDecoration(
          labelText: 'Service-area pincodes',
          hintText: '411057, 411058',
          prefixIcon: Icon(Icons.route_outlined),
          border: OutlineInputBorder(),
        ),
        validator: (input) {
          final values = parseServiceAreaPincodes(input ?? '');
          if (values.length == 1 && values.single == 'ANY') return null;
          if (values.any(
            (value) =>
                !RegExp(r'^[1-9]\d{5}$').hasMatch(value) || value == '999999',
          )) {
            return 'Enter 6-digit PINs or ANY on its own.';
          }
          return null;
        },
      ),
      const SizedBox(height: 6),
      const Text('Example: 411057, 411058, 411059'),
      Text(anyDescription),
      Text(emptyDescription),
      const Text(
        'Enter your own PIN too if it is in your service area. Use ANY instead of 999999 for the coverage described above.',
      ),

      if (!readOnly)
        TextButton.icon(
          onPressed: () {
            controller.text = 'ANY';
            controller.selection = const TextSelection.collapsed(offset: 3);
          },
          icon: const Icon(Icons.public),
          label: const Text('Use ANY'),
        ),
    ],
  );
}
