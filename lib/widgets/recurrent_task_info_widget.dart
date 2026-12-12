import 'package:flutter/material.dart';
import 'package:tasks/main.dart';
import 'package:tasks/services/task_completions_service.dart';
import 'package:tasks/services/update_provider.dart';
import 'package:intl/intl.dart';
import 'package:tasks/utils/date_utils.dart';

class RecurrentTaskInfoWidget extends StatefulWidget {
  final int taskId;
  final String? recurrenceRule;
  final _taskCompletionsService = locator<TaskCompletionsService>();

  RecurrentTaskInfoWidget({
    super.key,
    required this.taskId,
    required this.recurrenceRule,
  });

  @override
  State<RecurrentTaskInfoWidget> createState() => _RecurrentTaskInfoWidgetState();
}

class _RecurrentTaskInfoWidgetState extends State<RecurrentTaskInfoWidget> {
  List<bool> _completionStatus = [];
  Map<int, int> _daysInMonth = {};
  int _totalUnits = 0;

  /// First day of every period (cell) of the selected year.
  List<DateTime> _units = [];
  late DateTime _startOfYear;
  final DateTime _currentYear = DateTime.now();
  final _updateProvider = locator<UpdateProvider>();
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _startOfYear = DateTime(_currentYear.year, 1, 1);
    _loadCompletionData();
    _updateProvider.addListener(_loadCompletionData);
  }

  @override
  void dispose() {
    _updateProvider.removeListener(_loadCompletionData);
    super.dispose();
  }

  Future<void> _toggleTaskCompletion(DateTime date, int index) async {
    if (index >= _completionStatus.length) return;
    final newStatus = !_completionStatus[index];

    setState(() {
      _completionStatus[index] = newStatus;
    });

    if (newStatus) {
      await widget._taskCompletionsService.markTaskAsCompleted(widget.taskId, date);
    } else {
      await widget._taskCompletionsService
          .markTaskAsNotCompleted(widget.taskId, date, recurrenceRule: widget.recurrenceRule ?? 'daily');
    }
  }

  /// Period starts shown for [year]; weeks are ISO weeks of that ISO year
  /// (52 or 53 of them, the first may start in late December).
  List<DateTime> _buildUnits(int year) {
    switch (widget.recurrenceRule) {
      case 'daily':
        return [for (var d = DateTime(year, 1, 1); d.year == year; d = addDays(d, 1)) d];
      case 'weekly':
        final result = <DateTime>[];
        final nextYearStart = startOfIsoWeek(DateTime(year + 1, 1, 4));
        for (var monday = startOfIsoWeek(DateTime(year, 1, 4)); monday.isBefore(nextYearStart); monday = addDays(monday, 7)) {
          result.add(monday);
        }
        return result;
      case 'monthly':
        return [for (int m = 1; m <= 12; m++) DateTime(year, m, 1)];
      case 'yearly':
        return [DateTime(year, 1, 1)];
      default:
        return [];
    }
  }

  Future<void> _loadCompletionData() async {
    final generation = ++_loadGeneration;
    final year = _startOfYear.year;
    final units = _buildUnits(year);
    final rule = widget.recurrenceRule ?? 'daily';

    _daysInMonth = {for (int month = 1; month <= 12; month++) month: DateTime(year, month + 1, 0).day};

    final statusList = List.generate(units.length, (_) => false);
    if (units.isNotEmpty) {
      final from = periodFor(rule, units.first).start;
      final to = periodFor(rule, units.last).end;
      final completions = await widget._taskCompletionsService.getTaskCompletions(widget.taskId, from, to, 1000);

      for (int i = 0; i < units.length; i++) {
        final period = periodFor(rule, units[i]);
        statusList[i] = completions.any((c) => !c.isBefore(period.start) && !c.isAfter(period.end));
      }
    }

    if (!mounted || generation != _loadGeneration) return;
    setState(() {
      _units = units;
      _totalUnits = units.length;
      _completionStatus = statusList;
    });
  }

  bool _isCurrentPeriod(DateTime date, int index) {
    final rule = widget.recurrenceRule;
    if (rule == null) return false;
    return periodFor(rule, date).start == currentPeriod(rule).start;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildYearSelector(),
        widget.recurrenceRule == 'daily'
            ? _buildDailyView()
            : widget.recurrenceRule == 'weekly'
                ? _buildWeeklyView()
                : widget.recurrenceRule == 'monthly'
                    ? _buildMonthlyView()
                    : widget.recurrenceRule == 'yearly'
                        ? _buildYearlyView()
                        : const Center(child: Text('Unsupported recurrence rule')),
      ],
    );
  }

  void _changeYear(int delta) {
    setState(() {
      _startOfYear = DateTime(_startOfYear.year + delta, 1, 1);
    });
    _loadCompletionData();
  }

  Widget _buildYearSelector() {
    bool isFutureDisabled = _startOfYear.year >= _currentYear.year;

    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_left),
            onPressed: () => _changeYear(-1),
          ),
          Text(
            '${_startOfYear.year}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          IconButton(
            icon: const Icon(Icons.arrow_right),
            onPressed: isFutureDisabled ? null : () => _changeYear(1),
            color: isFutureDisabled ? Colors.grey : null,
          ),
        ],
      ),
    );
  }

  Widget _buildDailyView() {
    int total = 0;

    return Padding(
      padding: const EdgeInsets.all(0.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: List.generate(12, (month) {
          int days = _daysInMonth[month + 1] ?? 0;
          Widget monthHeader = Padding(
            padding: const EdgeInsets.only(bottom: 4.0, top: 4.0),
            child: Text(
              DateFormat('MMMM').format(DateTime(_startOfYear.year, month + 1)),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          );

          Widget daysWidget = Padding(
            padding: const EdgeInsets.only(bottom: 5.0),
            child: Wrap(
              spacing: 5,
              runSpacing: 5,
              children: List.generate(days, (day) {
                int dayOfYear = total + day;
                // Calendar arithmetic (not Duration) so DST changes don't shift days.
                DateTime currentDate = DateTime(_startOfYear.year, month + 1, day + 1);
                bool isCompleted = (dayOfYear < _completionStatus.length) && _completionStatus[dayOfYear];
                bool isCurrent = _isCurrentPeriod(currentDate, dayOfYear);

                return GestureDetector(
                  onTap: () => _toggleTaskCompletion(currentDate, dayOfYear),
                  child: Tooltip(
                    message: DateFormat('d MMM').format(currentDate),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          width: isCurrent ? 27 : 25,
                          height: isCurrent ? 27 : 25,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isCompleted ? Colors.green : Colors.grey.shade300,
                            border: isCurrent
                                ? Border.all(color: Colors.red, width: 2)
                                : Border.all(color: Colors.grey.shade400, width: 0.5),
                          ),
                          child: Center(
                            child: Text(
                              '${day + 1}',
                              style: TextStyle(
                                color: isCompleted ? Colors.white : Colors.black54,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ),
          );

          total += days;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [monthHeader, daysWidget],
          );
        }),
      ),
    );
  }

  Widget _buildWeeklyView() {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(_totalUnits, (index) {
              DateTime weekStart = _units[index];
              DateTime weekEnd = addDays(weekStart, 6);
              String dateRange = '${DateFormat('d MMM').format(weekStart)} - ${DateFormat('d MMM').format(weekEnd)}';
              bool isCompleted = index < _completionStatus.length && _completionStatus[index];
              bool isCurrent = _isCurrentPeriod(weekStart, index);

              return GestureDetector(
                onTap: () => _toggleTaskCompletion(weekStart, index),
                child: Tooltip(
                  message: dateRange,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: isCurrent ? 32 : 30,
                        height: isCurrent ? 32 : 30,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isCompleted ? Colors.green : Colors.grey.shade300,
                          border: isCurrent
                              ? Border.all(color: Colors.red, width: 2)
                              : Border.all(color: Colors.grey.shade400, width: 0.5),
                        ),
                        child: Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '${getISOWeekNumber(weekStart)}',
                                style: TextStyle(
                                  color: isCompleted ? Colors.white : Colors.black54,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                DateFormat('d.MM').format(weekStart),
                                style: TextStyle(
                                  color: isCompleted ? Colors.white : Colors.black54,
                                  fontSize: 6,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthlyView() {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: List.generate(_totalUnits, (index) {
              DateTime monthDate = DateTime(_startOfYear.year, index + 1, 1);
              bool isCompleted = index < _completionStatus.length && _completionStatus[index];
              bool isCurrent = _isCurrentPeriod(monthDate, index);

              return GestureDetector(
                onTap: () => _toggleTaskCompletion(monthDate, index),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: isCurrent ? 42 : 40,
                      height: isCurrent ? 42 : 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isCompleted ? Colors.green : Colors.grey.shade300,
                        border: isCurrent
                            ? Border.all(color: Colors.red, width: 2)
                            : Border.all(color: Colors.grey.shade400, width: 0.5),
                      ),
                      child: Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              DateFormat('MMM').format(monthDate),
                              style: TextStyle(
                                color: isCompleted ? Colors.white : Colors.black54,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              '${index + 1}',
                              style: TextStyle(
                                color: isCompleted ? Colors.white70 : Colors.black38,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildYearlyView() {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: List.generate(_totalUnits, (index) {
              DateTime yearDate = DateTime(_startOfYear.year, 1, 1);
              bool isCompleted = index < _completionStatus.length && _completionStatus[index];
              bool isCurrent = _isCurrentPeriod(yearDate, index);

              return GestureDetector(
                onTap: () => _toggleTaskCompletion(yearDate, index),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: isCurrent ? 52 : 50,
                      height: isCurrent ? 52 : 50,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isCompleted ? Colors.green : Colors.grey.shade300,
                        border: isCurrent
                            ? Border.all(color: Colors.red, width: 2)
                            : Border.all(color: Colors.grey.shade400, width: 0.5),
                      ),
                      child: Center(
                        child: Text(
                          DateFormat('yyyy').format(yearDate),
                          style: TextStyle(
                            color: isCompleted ? Colors.white : Colors.black54,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}
