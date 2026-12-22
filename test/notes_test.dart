import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaizen/core/storage/database.dart';
import 'package:kaizen/core/storage/repositories.dart';
import 'package:kaizen/features/notes/note_store.dart';
import 'package:kaizen/features/notes/notes_page.dart';

void main() {
  test(
    'notes retain shared tags and delete cleanly with orphan tag cleanup',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = NoteStore(db);
      final id = await store.save(
        title: 'Books',
        body: '',
        items: [(text: 'Kaizen', done: true)],
        tags: ' READ,Read, plan',
        pinned: true,
      );
      await store.save(
        title: 'Second',
        body: '',
        items: [],
        tags: 'read',
        pinned: false,
      );
      final first = (await store.watch().first).first;
      expect(first.tags, ['plan', 'read']);
      expect(first.matches(Folder.notes, 'kaIZ'), true);
      expect(first.matches(Folder.notes, 'PLAN'), true);
      await Repository(
        db,
        db.notes,
      ).update(id, const NotesCompanion(archived: Value(true)));
      expect(
        (await store.watch().first).first.matches(Folder.archive, 'Books'),
        true,
      );
      await store.erase(id);
      expect((await db.select(db.tags).getSingle()).name, 'read');
      expect(await db.select(db.noteTags).get(), hasLength(1));
    },
  );

  testWidgets('autosave, sharing, search and restore on a compact phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = MethodChannel('kaizen/notes');
    String? shared;
    messenger.setMockMethodCallHandler(channel, (call) async {
      shared = call.arguments as String;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const MaterialApp(home: NotesPage()),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('Add note'));
    await tester.enterText(find.byType(TextFormField).first, 'Trip');
    await tester.enterText(find.byType(TextFormField).at(1), 'Bring maps');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect((await db.select(db.notes).getSingle()).body, 'Bring maps');
    await tap(find.byTooltip('Pin'));
    await tap(find.text('Add checklist item'));
    await tester.enterText(find.byType(TextFormField).at(2), 'Pack');
    await tap(find.byType(Checkbox));
    await tap(find.byTooltip('Share note'));
    expect(shared, 'Trip\n\nBring maps\n\n[x] Pack');
    await tester.enterText(find.byType(TextFormField).last, 'Summer');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Pinned'), findsOneWidget);
    expect((await db.select(db.notes).getSingle()).pinned, true);
    await tap(find.byTooltip('List view'));
    await tester.enterText(find.byType(TextField), 'missing');
    await tester.pumpAndSettle();
    expect(find.text('No matching notes'), findsOneWidget);
    await tap(find.byTooltip('Clear search'));
    await tap(find.byTooltip('Note options'));
    await tap(find.text('Move to trash'));
    await tap(find.byTooltip('Note folders'));
    await tap(find.text('Trash'));
    await tap(find.byTooltip('Note options'));
    await tap(find.text('Restore'));
    await tap(find.byTooltip('Note folders'));
    await tap(find.text('Notes'));
    expect(find.text('Trip'), findsOneWidget);
    expect(find.text('Pack'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });
}
