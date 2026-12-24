import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/odometer_entry.dart';
import '../providers/bike_provider.dart';
import '../providers/entry_settings.dart';
import '../utils/entry_date.dart';
import '../utils/note_suggestion.dart';

/// Button for before a break: adds the first reading for the day the user is
/// back, which is further ahead than the entry form allows. Hidden once a
/// return is planned; [PlannedReturn] then shows it.
class GoingAwayButton extends StatelessWidget {
  const GoingAwayButton({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<BikeProvider>();
    final settings = context.watch<EntrySettings>();
    if (!settings.offerBreak ||
        provider.odometerAsOf(DateTime.now()) <= 0 ||
        provider.plannedReturn(settings.latestDate) != null) {
      return const SizedBox();
    }
    return IconButton(
      onPressed: () => _planReturn(context),
      tooltip: 'Going away',
      icon: const Icon(Icons.luggage, color: Colors.white, size: 20),
      style: IconButton.styleFrom(
        backgroundColor: Colors.white.withValues(alpha: 0.25),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        padding: const EdgeInsets.all(8),
        minimumSize: const Size(36, 36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }

  Future<void> _planReturn(BuildContext context) async {
    final provider = context.read<BikeProvider>();
    final settings = context.read<EntrySettings>();
    final messenger = ScaffoldMessenger.of(context);

    // Days that already have a reading do not need one to start from
    var initial = settings.latestDate;
    while (provider.hasOdometerEntryOn(initial)) {
      initial = DateUtils.addDaysToDate(initial, 1);
    }
    final day = await showDatePicker(
      context: context,
      helpText: 'When will you ride again?',
      initialDate: initial,
      firstDate: DateUtils.addDaysToDate(todayStart(), 1),
      lastDate: kLastReturnDate,
      selectableDayPredicate: (day) => !provider.hasOdometerEntryOn(day),
    );
    if (day == null) return;

    final date = composeEntryDateTime(date: day, time: settings.advanceTime(TimeOfDay.now()));
    String message;
    try {
      await provider.addOdometerEntry(OdometerEntry(
        date: date,
        reading: provider.odometerAsOf(DateTime.now()),
        note: suggestedOdometerNote(
          entries: provider.odometerEntries,
          now: date,
          rules: settings.noteRules,
        ),
      ));
      message = 'Entry added for ${formatAdvanceDate(date)}';
    } catch (e) {
      debugPrint('Could not add the entry for the return day: $e');
      message = "Couldn't save. Check that the phone has free space, then try again.";
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }
}

/// The planned return day, for the odometer card. [onEdit] opens its entry to
/// change or delete it.
class PlannedReturn extends StatelessWidget {
  final ValueChanged<OdometerEntry> onEdit;

  const PlannedReturn({super.key, required this.onEdit});

  @override
  Widget build(BuildContext context) {
    final planned =
        context.watch<BikeProvider>().plannedReturn(context.watch<EntrySettings>().latestDate);
    if (planned == null) return const SizedBox();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onEdit(planned),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                const Icon(Icons.luggage, color: Colors.white, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Back on ${formatAdvanceDate(planned.date)}',
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                const Icon(Icons.edit_outlined, color: Colors.white, size: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
