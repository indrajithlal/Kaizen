import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/storage/database.dart';
import '../../core/storage/repositories.dart';
import '../../core/theme.dart';
import '../../shared/state_views.dart';
import '../habits/habit_store.dart';
import '../notes/note_store.dart';

class ArchivesPage extends ConsumerWidget {
  const ArchivesPage({super.key});

  Future<void> _run(BuildContext context, Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update archived items.')),
        );
      }
    }
  }

  Future<bool> _confirmDelete(
    BuildContext context,
    String title,
    String message,
    String actionLabel,
  ) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Nord.red),
              onPressed: () => Navigator.pop(context, true),
              child: Text(actionLabel),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entriesAsync = ref.watch(entriesProvider);
    final libraryAsync = ref.watch(libraryProvider);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Archives'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Habits'),
              Tab(text: 'Notes'),
            ],
          ),
        ),
        body: SafeArea(
          child: TabBarView(
            children: [
              entriesAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, _) => ErrorState(
                  message: 'Could not load archived habits.',
                  onRetry: () => ref.invalidate(entriesProvider),
                ),
                data: (entries) {
                  final archived = entries
                      .where((e) => e.habit.archived)
                      .toList();
                  if (archived.isEmpty) {
                    return const _EmptyArchive('No archived habits');
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: archived.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final h = archived[index].habit;
                      return _ArchiveCard(
                        title: h.name,
                        subtitle: h.description.isEmpty ? null : h.description,
                        actions: [
                          TextButton(
                            onPressed: () => _run(
                              context,
                              () => ref
                                  .read(habitsProvider)
                                  .update(
                                    h.id,
                                    const HabitsCompanion(
                                      archived: Value(false),
                                    ),
                                  ),
                            ),
                            child: const Text('Restore'),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: Nord.red,
                            ),
                            onPressed: () async {
                              final ok = await _confirmDelete(
                                context,
                                'Delete habit?',
                                '“${h.name}” and all its history will be permanently deleted.',
                                'Delete',
                              );
                              if (!ok || !context.mounted) return;
                              await _run(
                                context,
                                () => ref.read(habitsProvider).remove(h.id),
                              );
                            },
                            child: const Text('Delete'),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
              libraryAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, _) => ErrorState(
                  message: 'Could not load archived notes.',
                  onRetry: () => ref.invalidate(libraryProvider),
                ),
                data: (notes) {
                  final archived = notes
                      .where((e) => e.matches(Folder.archive, ''))
                      .toList();
                  if (archived.isEmpty) {
                    return const _EmptyArchive('No archived notes');
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: archived.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final n = archived[index].note;
                      final title = n.title.isEmpty ? 'Untitled' : n.title;
                      return _ArchiveCard(
                        title: title,
                        subtitle: n.body.isEmpty ? null : n.body,
                        actions: [
                          TextButton(
                            onPressed: () => _run(
                              context,
                              () => ref
                                  .read(notesProvider)
                                  .update(
                                    n.id,
                                    const NotesCompanion(
                                      archived: Value(false),
                                    ),
                                  ),
                            ),
                            child: const Text('Unarchive'),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: Nord.red,
                            ),
                            onPressed: () async {
                              final ok = await _confirmDelete(
                                context,
                                'Delete note?',
                                '“$title” will be permanently deleted.',
                                'Delete',
                              );
                              if (!ok || !context.mounted) return;
                              await _run(
                                context,
                                () => ref.read(noteStoreProvider).erase(n.id),
                              );
                            },
                            child: const Text('Delete'),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ArchiveCard extends StatelessWidget {
  const _ArchiveCard({
    required this.title,
    this.subtitle,
    required this.actions,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return Material(
      color: Nord.card,
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: type.titleLarge,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(
                subtitle!,
                style: type.bodySmall?.copyWith(color: Nord.muted),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 4),
            Wrap(spacing: 4, alignment: WrapAlignment.end, children: actions),
          ],
        ),
      ),
    );
  }
}

class _EmptyArchive extends StatelessWidget {
  const _EmptyArchive(this.message);
  final String message;

  @override
  Widget build(BuildContext context) =>
      EmptyState(icon: Icons.archive_outlined, title: message);
}
