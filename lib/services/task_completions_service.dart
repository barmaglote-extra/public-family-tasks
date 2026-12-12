import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:tasks/main.dart';
import 'package:tasks/repository/sqllitedb.dart';
import 'package:tasks/utils/date_utils.dart';

/// Completion history of recurring tasks (`task_completions` table).
///
/// A recurring task counts as done for a period (day / ISO week / month /
/// year) if there is at least one completion row dated inside that period.
class TaskCompletionsService {
  static final String _entity = 'task_completions';
  static final DateFormat _format = DateFormat('yyyy-MM-dd');
  late final SQLLiteDB _db;

  TaskCompletionsService() {
    _db = locator<SQLLiteDB>();
  }

  /// Removes the completion on [date]. When [recurrenceRule] is given, every
  /// completion inside the period that contains [date] is removed, so the task
  /// really becomes "not done" for that period regardless of which day inside
  /// the period it was ticked on.
  Future<void> markTaskAsNotCompleted(int taskId, DateTime date, {String? recurrenceRule}) async {
    if (recurrenceRule != null) {
      final period = periodFor(recurrenceRule, date);
      await _db.deleteRecords(
        _entity,
        'task_id = ? AND completion_date BETWEEN ? AND ?',
        [taskId, _format.format(period.start), _format.format(period.end)],
      );
      if (kDebugMode) {
        print('Deleted $recurrenceRule completions for task $taskId in ${period.start}..${period.end}');
      }
    } else {
      await _db.deleteRecords(_entity, 'task_id = ? AND completion_date = ?', [taskId, _format.format(date)]);
    }
  }

  Future<List<DateTime>> getTaskCompletions(int taskId, DateTime startDate, DateTime endDate, int limit) async {
    final result = await _db.getItemsByFilter(
      _entity,
      where: 'task_id = ? AND completion_date BETWEEN ? AND ?',
      whereArgs: [taskId, _format.format(startDate), _format.format(endDate)],
      orderBy: 'completion_date',
      limit: limit,
    );

    return result.map((map) {
      final parsedDate = DateTime.parse(map['completion_date'] as String);
      return DateTime(parsedDate.year, parsedDate.month, parsedDate.day);
    }).toList();
  }

  Future<void> markTaskAsCompleted(int taskId, DateTime date) async {
    final formattedDate = _format.format(date);
    final existing = await _db
        .getItemsByFilter(_entity, where: 'task_id = ? AND completion_date = ?', whereArgs: [taskId, formattedDate]);

    if (existing.isEmpty) {
      await _db.addItem(_entity, {'task_id': taskId, 'completion_date': formattedDate});
    }
  }

  /// Marks a recurring task as done / not done for the *current* period of
  /// its [recurrenceRule]. Completions are stored on the first day of the
  /// period (today for daily tasks).
  Future<void> setCompletedInCurrentPeriod(int taskId, String? recurrenceRule, bool completed) async {
    final rule = recurrenceRule ?? 'daily';
    final period = currentPeriod(rule);
    if (completed) {
      await markTaskAsCompleted(taskId, period.start);
    } else {
      await markTaskAsNotCompleted(taskId, period.start, recurrenceRule: rule);
    }
  }

  /// Ids of tasks that have at least one completion between [start] and [end].
  Future<Set<int>> getCompletedTaskIds(DateTime start, DateTime end) async {
    final rows = await _db.rawQuery(
      'SELECT DISTINCT task_id FROM $_entity WHERE completion_date BETWEEN ? AND ?',
      [_format.format(start), _format.format(end)],
    );
    return rows.map((r) => r['task_id'] as int).toSet();
  }
}
