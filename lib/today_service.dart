import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'db_helper.dart';

/// Keeps the "Coffees today" home-screen widget in sync with the database.
///
/// Values are stored as strings together with the day they belong to, so the
/// widget can show 0 after midnight even if the app hasn't been opened.
class TodayService {
  static const androidWidget = 'CoffeeTodayWidget';

  /// Notifies listeners (e.g. the Today tab) whenever coffees change.
  static final changes = ValueNotifier<int>(0);

  /// Call after logging or deleting a coffee, and on app start/resume.
  static Future<void> refresh() async {
    changes.value++;
    try {
      final days = await DatabaseHelper.instance.getDailyCoffeeCounts(7);
      final today = days.last;
      final week = days.fold<int>(0, (s, d) => s + d.home + d.out);
      final key = today.day.toIso8601String().substring(0, 10);
      await HomeWidget.saveWidgetData<String>('today_date', key);
      await HomeWidget.saveWidgetData<String>(
          'today_total', '${today.home + today.out}');
      await HomeWidget.saveWidgetData<String>('today_home', '${today.home}');
      await HomeWidget.saveWidgetData<String>('today_out', '${today.out}');
      await HomeWidget.saveWidgetData<String>('week_total', '$week');
      await HomeWidget.updateWidget(androidName: androidWidget);
    } catch (e) {
      // Widget sync must never break logging a coffee.
      debugPrint('Home widget update failed: $e');
    }
  }
}
