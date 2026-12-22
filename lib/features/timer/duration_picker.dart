import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'countdown.dart';

String timerText(int seconds) {
  String two(int n) => n.toString().padLeft(2, '0');
  final hours = seconds ~/ 3600;
  return [
    if (hours > 0) two(hours),
    two(seconds ~/ 60 % 60),
    two(seconds % 60),
  ].join(':');
}

class DurationPicker extends StatefulWidget {
  const DurationPicker({super.key, required this.seconds});
  final int seconds;
  @override
  State<DurationPicker> createState() => _PickerState();
}

class _PickerState extends State<DurationPicker> {
  late final fields = [
    for (final n in [
      widget.seconds ~/ 3600,
      widget.seconds ~/ 60 % 60,
      widget.seconds % 60,
    ])
      TextEditingController(text: n.toString().padLeft(2, '0')),
  ];
  String? error;
  @override
  void dispose() {
    for (final field in fields) {
      field.dispose();
    }
    super.dispose();
  }

  void submit() {
    final [h, m, s] = fields.map((c) => int.tryParse(c.text) ?? 0).toList();
    final seconds = h * 3600 + m * 60 + s;
    if (m >= 60 || s >= 60) {
      setState(() => error = 'Minutes and seconds must be below 60.');
    } else if (seconds < 1 || seconds > Countdown.maxSeconds) {
      setState(() => error = 'Choose between 1 second and 24 hours.');
    } else {
      Navigator.pop(context, seconds);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    title: const Text('Custom duration'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            for (final (index, label) in ['Hours', 'Min', 'Sec'].indexed)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: TextField(
                    controller: fields[index],
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    onTap: () => fields[index].selection = TextSelection(
                      baseOffset: 0,
                      extentOffset: fields[index].text.length,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(2),
                    ],
                    decoration: InputDecoration(
                      labelText: label,
                      border: const OutlineInputBorder(),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 14,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (error != null)
          Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!)),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: submit, child: const Text('Set duration')),
    ],
  );
}
