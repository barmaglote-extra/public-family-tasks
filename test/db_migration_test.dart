import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tasks/main.dart';
import 'package:tasks/repository/sqllitedb.dart';
import 'package:tasks/services/comments_service.dart';
import 'package:tasks/services/recurring_tasks_service.dart';
import 'package:tasks/services/task_completions_service.dart';
import 'package:tasks/services/tasks_service.dart';
import 'package:tasks/services/update_provider.dart';
import 'package:tasks/utils/date_utils.dart';

/// Creates a database as the app had it at schema version 14 (single
/// `comments` column on tasks/subtasks, no task_comments table).
Future<void> _createV14Database(String path) async {
  final db = await databaseFactoryFfi.openDatabase(path,
      options: OpenDatabaseOptions(
        version: 14,
        onCreate: (db, _) async {
          await db.execute('CREATE TABLE collections (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, description TEXT)');
          await db.execute('''CREATE TABLE tasks (id INTEGER PRIMARY KEY AUTOINCREMENT, collection_id INTEGER,
              is_completed INTEGER DEFAULT 0, description TEXT, comments TEXT, urgency INTEGER DEFAULT 0,
              due_date INTEGER, name TEXT, task_type TEXT NOT NULL DEFAULT 'regular', recurrence_rule TEXT)''');
          await db.execute('''CREATE TABLE task_completions (id INTEGER PRIMARY KEY AUTOINCREMENT,
              task_id INTEGER NOT NULL, completion_date TEXT NOT NULL)''');
          await db.execute('''CREATE TABLE subtasks (id INTEGER PRIMARY KEY AUTOINCREMENT, task_id INTEGER,
              is_completed INTEGER DEFAULT 0, description TEXT, comments TEXT, urgency INTEGER DEFAULT 0,
              due_date INTEGER, name TEXT, order_index INTEGER DEFAULT 0)''');
          await db.execute('CREATE TABLE templates (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, '
              'description TEXT, created_at INTEGER NOT NULL)');
          await db.execute('CREATE TABLE template_subtasks (id INTEGER PRIMARY KEY AUTOINCREMENT, '
              'template_id INTEGER NOT NULL, name TEXT NOT NULL, description TEXT, urgency INTEGER DEFAULT 0, '
              'order_index INTEGER DEFAULT 0)');

          await db.insert('collections', {'id': 1, 'name': 'Home'});
          await db.insert('tasks', {'id': 1, 'collection_id': 1, 'name': 'With comment', 'comments': 'old note'});
          await db.insert('tasks', {'id': 2, 'collection_id': 1, 'name': 'No comment', 'comments': '  '});
          await db.insert('tasks', {
            'id': 3,
            'collection_id': 1,
            'name': 'Monthly',
            'task_type': 'recurrent',
            'recurrence_rule': 'monthly'
          });
          await db.insert('tasks', {
            'id': 4,
            'collection_id': 1,
            'name': 'Monthly 2',
            'task_type': 'recurrent',
            'recurrence_rule': 'monthly'
          });
          await db.insert('subtasks', {'id': 10, 'task_id': 1, 'name': 'Sub', 'comments': 'sub note'});
        },
      ));
  await db.close();
}

void main() {
  late SQLLiteDB sqlite;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

    final path = join(await getDatabasesPath(), SQLLiteDB.dbFileName);
    if (await File(path).exists()) await File(path).delete();
    await _createV14Database(path);

    locator.registerSingleton<UpdateProvider>(UpdateProvider());
    sqlite = SQLLiteDB();
    locator.registerSingleton<SQLLiteDB>(sqlite);
    locator.registerLazySingleton<TasksService>(() => TasksService());
    locator.registerLazySingleton<TaskCompletionsService>(() => TaskCompletionsService());
    locator.registerLazySingleton<RecurringTasksService>(() => RecurringTasksService());
    locator.registerLazySingleton<CommentsService>(() => CommentsService());
  });

  test('upgrade to v15 moves legacy comments into task_comments', () async {
    final db = await sqlite.database;
    expect(await db.getVersion(), SQLLiteDB.schemaVersion);

    final comments = locator<CommentsService>();
    final taskComments = await comments.getTaskComments(1);
    expect(taskComments.map((c) => c.text), ['old note']);
    expect(await comments.getTaskComments(2), isEmpty); // blank comment is not migrated

    final subComments = await comments.getSubtaskComments(10);
    expect(subComments.single.text, 'sub note');
    expect(subComments.single.taskId, 1);
  });

  test('multiple comments: add, edit, delete, count', () async {
    final comments = locator<CommentsService>();
    final id = await comments.addComment(taskId: 1, text: ' second ');
    await comments.addComment(taskId: 1, text: 'third');

    var list = await comments.getTaskComments(1);
    expect(list.length, 3);
    expect(list.first.text, 'third'); // newest first
    expect(await comments.countForTask(1), 3);

    await comments.updateComment(id, 'second (edited)');
    list = await comments.getTaskComments(1);
    expect(list.firstWhere((c) => c.id == id).text, 'second (edited)');
    expect(list.firstWhere((c) => c.id == id).updatedAt, isNotNull);

    await comments.deleteComment(id);
    expect(await comments.countForTask(1), 2);
  });

  test('deleting a task removes its comments and subtasks', () async {
    final tasks = locator<TasksService>();
    final comments = locator<CommentsService>();
    await tasks.deleteItemById(1);
    expect(await comments.getTaskComments(1), isEmpty);
    expect(await comments.getSubtaskComments(10), isEmpty);
    final db = await sqlite.database;
    expect(await db.query('subtasks', where: 'task_id = 1'), isEmpty);
  });

  test('current-period stats: 1 of 2 monthly tasks done this month', () async {
    final completions = locator<TaskCompletionsService>();
    final recurring = locator<RecurringTasksService>();

    // A completion in the current month (not on the 1st) counts for the month.
    final now = DateTime.now();
    await completions.markTaskAsCompleted(3, DateTime(now.year, now.month, now.day));
    // A completion last month does not.
    await completions.markTaskAsCompleted(4, DateTime(now.year, now.month - 1, 15));

    var stats = await recurring.getCurrentPeriodStatsByInterval();
    expect(stats['monthly'], (total: 2, completed: 1));
    expect(stats['daily'], (total: 0, completed: 0));

    // Un-completing for the current period removes it regardless of the day.
    await completions.setCompletedInCurrentPeriod(3, 'monthly', false);
    stats = await recurring.getCurrentPeriodStatsByInterval();
    expect(stats['monthly'], (total: 2, completed: 0));

    await completions.setCompletedInCurrentPeriod(4, 'monthly', true);
    final period = currentPeriod('monthly');
    final ids = await completions.getCompletedTaskIds(period.start, period.end);
    expect(ids, {4});
  });

  test('total completed counter comes from the database', () async {
    final tasks = locator<TasksService>();
    expect(await tasks.getTotalCompletedTasks(), 0);
    await tasks.markTaskAsCompleted(2);
    await tasks.markTaskAsCompleted(2); // idempotent
    expect(await tasks.getTotalCompletedTasks(), 1);
  });
}
