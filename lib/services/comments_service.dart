import 'package:tasks/main.dart';
import 'package:tasks/models/task_comment.dart';
import 'package:tasks/repository/sqllitedb.dart';
import 'package:tasks/services/update_provider.dart';

/// Comments of tasks and subtasks (`task_comments` table).
///
/// A task comment has `subtask_id = NULL`; a subtask comment stores both the
/// parent `task_id` and its `subtask_id`.
class CommentsService {
  static const String _entity = 'task_comments';
  late final SQLLiteDB _db;

  /// Cached "task id -> number of task comments" for list badges; dropped on
  /// every data change so all badges share a single query.
  Future<Map<int, int>>? _countsCache;
  Future<Map<int, int>>? _subtaskCountsCache;

  CommentsService() {
    _db = locator<SQLLiteDB>();
    locator<UpdateProvider>().addListener(_invalidate);
  }

  void _invalidate() {
    _countsCache = null;
    _subtaskCountsCache = null;
  }

  Future<List<TaskComment>> getTaskComments(int taskId) async {
    final rows = await _db.getItemsByFilter(
      _entity,
      where: 'task_id = ? AND subtask_id IS NULL',
      whereArgs: [taskId],
      orderBy: 'created_at DESC, id DESC',
    );
    return rows.map(TaskComment.fromMap).toList();
  }

  Future<List<TaskComment>> getSubtaskComments(int subtaskId) async {
    final rows = await _db.getItemsByFilter(
      _entity,
      where: 'subtask_id = ?',
      whereArgs: [subtaskId],
      orderBy: 'created_at DESC, id DESC',
    );
    return rows.map(TaskComment.fromMap).toList();
  }

  Future<int> addComment({required int taskId, int? subtaskId, required String text}) async {
    final id = await _db.addItem(_entity, {
      'task_id': taskId,
      'subtask_id': subtaskId,
      'text': text.trim(),
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
    _invalidate();
    return id;
  }

  Future<void> updateComment(int id, String text) {
    return _db.updateItemById(_entity, id, {
      'text': text.trim(),
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> deleteComment(int id) async {
    await _db.deleteItemById(_entity, id);
    _invalidate();
  }

  /// Number of comments of the task itself (not of its subtasks).
  Future<int> countForTask(int taskId) async {
    _countsCache ??= _loadCounts('task_id', 'subtask_id IS NULL');
    return (await _countsCache)![taskId] ?? 0;
  }

  Future<int> countForSubtask(int subtaskId) async {
    _subtaskCountsCache ??= _loadCounts('subtask_id', 'subtask_id IS NOT NULL');
    return (await _subtaskCountsCache)![subtaskId] ?? 0;
  }

  Future<Map<int, int>> _loadCounts(String column, String where) async {
    final rows = await _db.rawQuery('SELECT $column AS id, COUNT(*) AS cnt FROM $_entity WHERE $where GROUP BY $column');
    return {for (final r in rows) r['id'] as int: r['cnt'] as int};
  }
}
