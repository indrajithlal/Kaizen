import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import 'note_store.dart';

const colors = {
  'Snow': Nord.card,
  'Frost': Nord.cyan,
  'Green': Nord.green,
  'Yellow': Nord.yellow,
  'Purple': Nord.purple,
  'Red': Nord.red,
};
Color paper(int? color) =>
    color == null ? Nord.card : Color.lerp(Nord.snow, Color(color), 0.46)!;

class NoteEditor extends ConsumerStatefulWidget {
  const NoteEditor({super.key, this.original});
  final NoteEntry? original;
  @override
  ConsumerState<NoteEditor> createState() => _Editor();
}

class _Editor extends ConsumerState<NoteEditor> {
  late final old = widget.original;
  late int? id = old?.note.id;
  late int? color = old?.note.color;
  late bool pinned = old?.note.pinned ?? false;
  late String title = old?.note.title ?? '',
      body = old?.note.body ?? '',
      tags = old?.tags.join(', ') ?? '';
  late final items = <Key, CheckItem>{
    for (final item in old?.items ?? <CheckItem>[]) UniqueKey(): item,
  };
  late final AppLifecycleListener lifecycle;
  Timer? debounce;
  int revision = 0, saved = 0;
  bool failed = false, closing = false;
  Future<void>? pending;
  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onInactive: flush, onPause: flush);
  }

  @override
  void dispose() {
    debounce?.cancel();
    lifecycle.dispose();
    super.dispose();
  }

  void changed() {
    setState(() {
      revision++;
      failed = false;
    });
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 400), flush);
  }

  List<CheckItem> get valid =>
      items.values.where((s) => s.text.trim().isNotEmpty).toList();

  Future<void> flush() {
    debounce?.cancel();
    if (saved == revision) return Future.value();
    return pending ??= persist().whenComplete(() => pending = null);
  }

  Future<void> persist() async {
    // Serialize saves so a second edit cannot create another copy of a new note.
    while (mounted && saved != revision) {
      final version = revision;
      try {
        if (id != null ||
            title.trim().isNotEmpty ||
            body.trim().isNotEmpty ||
            valid.isNotEmpty) {
          id = await ref
              .read(noteStoreProvider)
              .save(
                id: id,
                title: title,
                body: body,
                tags: tags,
                items: valid,
                pinned: pinned,
                color: color,
              );
        }
        if (mounted) {
          setState(() {
            saved = version;
            failed = false;
          });
        }
      } catch (_) {
        if (mounted) setState(() => failed = true);
        break;
      }
    }
  }

  Future<void> leave() async {
    if (closing) return;
    closing = true;
    await flush();
    if (!mounted) return;
    closing = false;
    if (!failed) Navigator.of(context).pop();
  }

  Future<void> share() async {
    final text = plainText(title, body, valid);
    if (text.trim().isEmpty) return;
    try {
      await const MethodChannel(
        'kaizen/notes',
      ).invokeMethod<void>('share', text);
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open sharing.')),
        );
      }
    }
  }

  void addItem() {
    items[UniqueKey()] = (text: '', done: false);
    changed();
  }

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) leave();
      },
      child: Scaffold(
        backgroundColor: color == null ? Nord.snow : paper(color),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          leading: BackButton(onPressed: leave),
          title: failed
              ? TextButton(onPressed: flush, child: const Text('Retry save'))
              : Text(
                  saved != revision
                      ? 'Saving…'
                      : id == null
                      ? 'New note'
                      : 'Saved',
                  style: type.bodySmall,
                ),
          actions: [
            IconButton(
              tooltip: pinned ? 'Unpin' : 'Pin',
              icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
              onPressed: () {
                pinned = !pinned;
                changed();
              },
            ),
            IconButton(
              tooltip: 'Share note',
              icon: const Icon(Icons.share_outlined),
              onPressed: share,
            ),
            IconButton(
              tooltip: 'Done',
              icon: const Icon(Icons.check),
              onPressed: leave,
            ),
          ],
        ),
        body: SafeArea(
          child: Theme(
            data: Theme.of(context).copyWith(
              inputDecorationTheme: const InputDecorationTheme(
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
              ),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 64),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  initialValue: title,
                  style: type.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: null,
                  decoration: const InputDecoration(
                    hintText: 'Title',
                    border: InputBorder.none,
                  ),
                  onChanged: (v) {
                    title = v;
                    changed();
                  },
                ),
                TextFormField(
                  initialValue: body,
                  minLines: 5,
                  maxLines: null,
                  style: type.bodyLarge,
                  decoration: const InputDecoration(
                    hintText: 'Write a note…',
                    border: InputBorder.none,
                  ),
                  onChanged: (v) {
                    body = v;
                    changed();
                  },
                ),
                for (final e in items.entries)
                  Row(
                    key: e.key,
                    children: [
                      Checkbox(
                        value: e.value.done,
                        onChanged: (v) {
                          items[e.key] = (text: items[e.key]!.text, done: v!);
                          changed();
                        },
                      ),
                      Expanded(
                        child: TextFormField(
                          initialValue: e.value.text,
                          autofocus: e.value.text.isEmpty,
                          maxLines: null,
                          style: TextStyle(
                            decoration: e.value.done
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                          decoration: const InputDecoration(
                            hintText: 'List item',
                            border: InputBorder.none,
                          ),
                          onChanged: (v) {
                            items[e.key] = (text: v, done: items[e.key]!.done);
                            changed();
                          },
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove item',
                        onPressed: () {
                          items.remove(e.key);
                          changed();
                        },
                        icon: const Icon(Icons.close, size: 18),
                      ),
                    ],
                  ),
                TextButton.icon(
                  onPressed: addItem,
                  icon: const Icon(Icons.add_task),
                  label: const Text('Add checklist item'),
                ),
                Divider(
                  height: 32,
                  color: color == null ? null : Nord.ink.withValues(alpha: 0.14),
                ),
                TextFormField(
                  initialValue: tags,
                  decoration: const InputDecoration(
                    labelText: 'Tags',
                    helperText: 'Separate tags with commas',
                    prefixIcon: Icon(Icons.tag),
                  ),
                  onChanged: (v) {
                    tags = v;
                    changed();
                  },
                ),
                const SizedBox(height: 14),
                Wrap(
                  children: [
                    for (final e in colors.entries)
                      IconButton(
                        tooltip: e.key,
                        onPressed: () {
                          color = e.key == 'Snow' ? null : e.value.toARGB32();
                          changed();
                        },
                        icon: CircleAvatar(
                          radius: 16,
                          backgroundColor: e.value,
                          child:
                              (color ?? Nord.card.toARGB32()) ==
                                  e.value.toARGB32()
                              ? const Icon(
                                  Icons.check,
                                  color: Nord.ink,
                                  size: 18,
                                )
                              : null,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          ),
        ),
      ),
    );
  }
}
