import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/storage/database.dart';
import '../../core/storage/repositories.dart';
import '../../core/theme.dart';
import '../../shared/state_views.dart';
import '../settings/settings_page.dart';
import 'note_editor.dart';
import 'note_store.dart';

class NotesPage extends ConsumerStatefulWidget {
  const NotesPage({super.key});
  @override
  ConsumerState<NotesPage> createState() => _NotesState();
}

class _NotesState extends ConsumerState<NotesPage> {
  Folder folder = Folder.notes;
  final search = TextEditingController();
  String? tag;
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void edit([NoteEntry? entry]) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(builder: (_) => NoteEditor(original: entry)),
    );
  }

  Future<void> run(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update notes. Try again.')),
        );
      }
    }
  }

  Future<void> action(Note n, String option) async {
    if (option == 'Delete forever') {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Delete forever?'),
          content: const Text('This note cannot be recovered.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Nord.red),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete forever'),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
      await run(() => ref.read(noteStoreProvider).erase(n.id));
      return;
    }
    final update = switch (option) {
      'Pin' || 'Unpin' => NotesCompanion(pinned: Value(!n.pinned)),
      'Archive' || 'Unarchive' => NotesCompanion(archived: Value(!n.archived)),
      'Restore' => const NotesCompanion(
        deletedAt: Value(null),
        archived: Value(false),
      ),
      _ => NotesCompanion(deletedAt: Value(DateTime.now())),
    };
    await run(() async {
      await ref.read(notesProvider).update(n.id, update);
    });
  }

  Widget card(NoteEntry e) {
    final n = e.note;
    final type = Theme.of(context).textTheme;
    final trash = folder == Folder.trash;
    final date = n.deletedAt ?? n.modifiedAt;
    return Material(
      key: ValueKey(n.id),
      color: paper(n.color),
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: trash ? null : () => edit(e),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 10, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (n.pinned)
                    const Padding(
                      padding: EdgeInsets.only(right: 4),
                      child: Icon(
                        Icons.push_pin_rounded,
                        size: 15,
                        color: Nord.muted,
                      ),
                    ),
                  Expanded(
                    child: Text(
                      n.title.isEmpty ? 'Untitled' : n.title,
                      style: type.titleLarge,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Note options',
                    padding: EdgeInsets.zero,
                    icon: const Icon(Icons.more_horiz),
                    onSelected: (v) => action(n, v),
                    itemBuilder: (_) => [
                      for (final option
                          in trash
                              ? ['Restore', 'Delete forever']
                              : [
                                  n.pinned ? 'Unpin' : 'Pin',
                                  n.archived ? 'Unarchive' : 'Archive',
                                  'Move to trash',
                                ])
                        PopupMenuItem(value: option, child: Text(option)),
                    ],
                  ),
                ],
              ),
              if (n.body.isNotEmpty)
                Text(n.body, maxLines: 4, overflow: TextOverflow.ellipsis),
              for (final item in e.items.take(3))
                Row(
                  children: [
                    Icon(
                      item.done
                          ? Icons.check_box_outlined
                          : Icons.check_box_outline_blank,
                      size: 16,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        item.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          decoration: item.done
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    ),
                  ],
                ),
              if (e.items.length > 3)
                Text('+${e.items.length - 3} more', style: type.bodySmall),
              if (e.tags.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    e.tags.map((s) => '#$s').join('  '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type.bodySmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              Text(
                MaterialLocalizations.of(context).formatMediumDate(date),
                style: type.bodySmall?.copyWith(color: Nord.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final grid = ref.watch(layoutProvider).value != 'list';
    final type = Theme.of(context).textTheme;
    return Scaffold(
      floatingActionButton: folder == Folder.notes
          ? FloatingActionButton(
              heroTag: 'newNote',
              tooltip: 'Add note',
              onPressed: () => edit(),
              child: const Icon(Icons.add, size: 30),
            )
          : null,
      body: SafeArea(
        bottom: false,
        child: ref
            .watch(libraryProvider)
            .when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => ErrorState(
                message: 'Could not load notes.',
                onRetry: () => ref.invalidate(libraryProvider),
              ),
              data: (all) {
                final entries = all
                    .where((e) => e.matches(folder, ''))
                    .toList();
                final tags = entries.expand((e) => e.tags).toSet().toList()
                  ..sort();
                final shown = entries
                    .where(
                      (e) =>
                          e.matches(folder, search.text) &&
                          (!tags.contains(tag) || e.tags.contains(tag)),
                    )
                    .toList();
                final columns = grid ? 2 : 1;
                return CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 30, 12, 16),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    folder == Folder.notes
                                        ? 'Notes'
                                        : folder == Folder.archive
                                        ? 'Archive'
                                        : 'Trash',
                                    style: type.headlineLarge,
                                  ),
                                ),
                                IconButton(
                                  tooltip: grid ? 'List view' : 'Grid view',
                                  onPressed: () => run(
                                    () => ref
                                        .read(settingsProvider)
                                        .set(
                                          PreferenceKey.notesLayout,
                                          grid ? 'list' : 'grid',
                                        ),
                                  ),
                                  icon: Icon(
                                    grid
                                        ? Icons.view_agenda_outlined
                                        : Icons.grid_view_rounded,
                                  ),
                                ),
                                PopupMenuButton<Folder>(
                                  tooltip: 'Note folders',
                                  icon: const Icon(Icons.folder_outlined),
                                  onSelected: (v) => setState(() {
                                    folder = v;
                                    tag = null;
                                    search.clear();
                                  }),
                                  itemBuilder: (_) => [
                                    for (final f in Folder.values)
                                      PopupMenuItem(
                                        value: f,
                                        child: Text(
                                          f.name[0].toUpperCase() +
                                              f.name.substring(1),
                                        ),
                                      ),
                                  ],
                                ),
                                const SettingsButton(),
                              ],
                            ),
                            const SizedBox(height: 16),
                            TextField(
                              controller: search,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                hintText: 'Search notes',
                                prefixIcon: const Icon(Icons.search),
                                filled: true,
                                fillColor: Nord.card,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(24),
                                  borderSide: BorderSide.none,
                                ),
                                suffixIcon: search.text.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: 'Clear search',
                                        onPressed: () => setState(search.clear),
                                        icon: const Icon(Icons.close),
                                      ),
                              ),
                            ),
                            if (tags.isNotEmpty)
                              SizedBox(
                                height: 54,
                                child: ListView(
                                  scrollDirection: Axis.horizontal,
                                  children: [
                                    for (final name in tags)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          right: 6,
                                        ),
                                        child: FilterChip(
                                          label: Text('#$name'),
                                          selected: name == tag,
                                          onSelected: (v) => setState(
                                            () => tag = v ? name : null,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (shown.isEmpty)
                      SliverToBoxAdapter(
                        child: EmptyState(
                          icon: search.text.isNotEmpty || entries.isNotEmpty
                              ? Icons.search_off_rounded
                              : folder == Folder.notes
                              ? Icons.note_add_outlined
                              : folder == Folder.archive
                              ? Icons.archive_outlined
                              : Icons.delete_outline,
                          title: search.text.isNotEmpty || entries.isNotEmpty
                              ? 'No matching notes'
                              : folder == Folder.notes
                              ? 'No notes yet'
                              : folder == Folder.archive
                              ? 'No archived notes'
                              : 'Trash is empty',
                          subtitle: search.text.isNotEmpty || entries.isNotEmpty
                              ? 'Try a different search or tag.'
                              : folder == Folder.notes
                              ? 'Tap + to write your first note.'
                              : null,
                        ),
                      ),
                    for (final pinned in [true, false])
                      if (shown.any((e) => e.note.pinned == pinned))
                        ...section(
                          shown.where((e) => e.note.pinned == pinned).toList(),
                          pinned,
                          columns,
                        ),
                    const SliverToBoxAdapter(child: SizedBox(height: 100)),
                  ],
                );
              },
            ),
      ),
    );
  }

  List<Widget> section(List<NoteEntry> entries, bool pinned, int columns) => [
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 16, 10),
        child: Text(
          pinned ? 'Pinned' : 'Notes',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
    ),
    SliverList.builder(
      itemCount: (entries.length / columns).ceil(),
      itemBuilder: (_, i) => Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (int c = 0; c < columns; c++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: i * columns + c < entries.length
                      ? card(entries[i * columns + c])
                      : null,
                ),
              ),
          ],
        ),
      ),
    ),
  ];
}
