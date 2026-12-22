import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/storage/database.dart';
import '../../core/storage/repositories.dart';

typedef CheckItem = ({String text, bool done});
typedef NoteEntry = ({Note note, List<String> tags, List<CheckItem> items});

enum Folder { notes, archive, trash }

final noteStoreProvider = Provider(
  (ref) => NoteStore(ref.watch(databaseProvider)),
);
final libraryProvider = StreamProvider(
  (ref) => ref.watch(noteStoreProvider).watch(),
);
final layoutProvider = StreamProvider(
  (ref) => ref.watch(settingsProvider).watch(PreferenceKey.notesLayout),
);

String plainText(String title, String body, List<CheckItem> items) => [
  if (title.trim().isNotEmpty) title,
  if (body.trim().isNotEmpty) body,
  if (items.isNotEmpty)
    items.map((i) => '${i.done ? "[x]" : "[ ]"} ${i.text}').join('\n'),
].join('\n\n');

extension NoteDetails on NoteEntry {
  bool matches(Folder folder, String search) {
    final actual = note.deletedAt != null
        ? Folder.trash
        : note.archived
        ? Folder.archive
        : Folder.notes;
    if (folder != actual) return false;
    final query = search.toLowerCase().trim();
    return query.isEmpty ||
        [
          note.title,
          note.body,
          ...tags,
          ...items.map((i) => i.text),
        ].any((s) => s.toLowerCase().contains(query));
  }
}

class NoteStore {
  NoteStore(this.db);
  final AppDatabase db;
  Stream<List<NoteEntry>> watch() {
    final n = db.notes, j = db.noteTags, t = db.tags;
    final query =
        db.select(n).join([
          leftOuterJoin(j, j.noteId.equalsExp(n.id)),
          leftOuterJoin(t, t.id.equalsExp(j.tagId)),
        ])..orderBy([
          OrderingTerm.desc(n.pinned),
          OrderingTerm.desc(n.modifiedAt),
          OrderingTerm.desc(n.id),
          OrderingTerm.asc(t.name),
        ]);
    return query.watch().map((rows) {
      final result = <int, NoteEntry>{};
      for (final row in rows) {
        final note = row.readTable(n);
        final entry = result.putIfAbsent(
          note.id,
          () => (
            note: note,
            tags: <String>[],
            items: [
              for (final item in jsonDecode(note.checklist) as List)
                (text: item['text'] as String, done: item['done'] as bool),
            ],
          ),
        );
        final tag = row.readTableOrNull(t);
        if (tag != null) entry.tags.add(tag.name);
      }
      return result.values.toList();
    });
  }

  Future<int> save({
    int? id,
    required String title,
    required String body,
    required List<CheckItem> items,
    required String tags,
    required bool pinned,
    int? color,
  }) => db.transaction(() async {
    final row = NotesCompanion.insert(
      title: title.trim(),
      body: Value(body),
      checklist: Value(
        jsonEncode([
          for (final item in items) {'text': item.text, 'done': item.done},
        ]),
      ),
      pinned: Value(pinned),
      color: Value(color),
      modifiedAt: Value(DateTime.now()),
    );
    late final int noteId;
    if (id == null) {
      noteId = await db.into(db.notes).insert(row);
    } else {
      noteId = id;
      final changed = await (db.update(
        db.notes,
      )..where((n) => n.id.equals(noteId))).write(row);
      if (changed == 0) throw StateError('Missing note');
    }
    await (db.delete(db.noteTags)..where((j) => j.noteId.equals(noteId))).go();
    for (final name
        in tags
            .split(',')
            .map((s) => s.trim().toLowerCase())
            .where((s) => s.isNotEmpty)
            .toSet()) {
      final existing = await (db.select(
        db.tags,
      )..where((t) => t.name.equals(name))).getSingleOrNull();
      final tagId =
          existing?.id ??
          await db.into(db.tags).insert(TagsCompanion.insert(name: name));
      await db
          .into(db.noteTags)
          .insert(NoteTagsCompanion.insert(noteId: noteId, tagId: tagId));
    }
    await cleanTags();
    return noteId;
  });

  Future<void> cleanTags() => db.customStatement(
    'DELETE FROM tags WHERE id NOT IN (SELECT tag_id FROM note_tags)',
  );
  Future<void> erase(int id) => db.transaction(() async {
    await (db.delete(db.notes)..where((n) => n.id.equals(id))).go();
    await cleanTags();
  });
}
