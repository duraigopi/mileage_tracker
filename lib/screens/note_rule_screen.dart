import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/bike_provider.dart';
import '../utils/app_colors.dart';
import '../utils/note_suggestion.dart';
import '../widgets/tile_card.dart';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _ordinals = ['1st', '2nd', '3rd', '4th', '5th'];

String _formatTime(BuildContext context, int minutes) =>
    TimeOfDay(hour: minutes ~/ 60 % 24, minute: minutes % 60).format(context);

/// One-line summary, e.g. "2nd entry • Mon, Tue • 6:00 AM – 5:00 PM".
String describeNoteRule(BuildContext context, NoteRule rule) => [
      rule.entryNumber == null ? 'Any entry' : '${_ordinals[rule.entryNumber! - 1]} entry',
      rule.days.length == 7
          ? 'Every day'
          : [for (var d = 1; d <= 7; d++) if (rule.days.contains(d)) _weekdays[d - 1]].join(', '),
      rule.from == 0 && rule.until == kDayMinutes
          ? 'All day'
          : '${_formatTime(context, rule.from)} – ${_formatTime(context, rule.until)}',
    ].join(' • ');

/// Row showing a time of day in minutes after midnight; tapping changes it.
Widget timeTile(BuildContext context, String title, int minutes, ValueChanged<int> onChanged) => ListTile(
      title: Text(title),
      trailing: Text(
        _formatTime(context, minutes),
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.of(context).accent),
      ),
      onTap: () async {
        final picked = await showTimePicker(
          context: context,
          initialTime: TimeOfDay(hour: minutes ~/ 60 % 24, minute: minutes % 60),
        );
        if (picked != null) onChanged(picked.hour * 60 + picked.minute);
      },
    );

/// Chips for choosing any number of weekdays (1 = Monday).
class WeekdayChips extends StatelessWidget {
  final Set<int> selected;
  final ValueChanged<Set<int>> onChanged;

  const WeekdayChips({super.key, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (var day = 1; day <= 7; day++)
            FilterChip(
              label: Text(_weekdays[day - 1]),
              showCheckmark: false,
              selected: selected.contains(day),
              onSelected: (on) => onChanged(on ? {...selected, day} : ({...selected}..remove(day))),
            ),
        ],
      );
}

/// Adds or edits one automatic note. Pops with the [NoteRule] when saved.
class NoteRuleScreen extends StatefulWidget {
  final NoteRule? rule;

  const NoteRuleScreen({super.key, this.rule});

  @override
  State<NoteRuleScreen> createState() => _NoteRuleScreenState();
}

class _NoteRuleScreenState extends State<NoteRuleScreen> {
  late String? _note = widget.rule?.note;
  late int? _entryNumber = widget.rule?.entryNumber;
  late Set<int> _days = widget.rule?.days ?? const {1, 2, 3, 4, 5, 6, 7};
  late int _from = widget.rule?.from ?? 0;
  late int _until = widget.rule?.until ?? kDayMinutes;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    // Keeps the rule's own note listed even if no entry uses it any more
    final notes = {...context.watch<BikeProvider>().odometerNoteSuggestions, ?widget.rule?.note};
    final canSave = _note != null && _days.isNotEmpty && _from != _until;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.rule == null ? 'Add a Note' : 'Edit Note'),
        actions: [
          TextButton(
            onPressed: canSave
                ? () => Navigator.pop(
                      context,
                      NoteRule(note: _note!, entryNumber: _entryNumber, days: _days, from: _from, until: _until),
                    )
                : null,
            child: const Text('Save'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _title(c, 'Your notes'),
          TileCard(
            child: Column(
              children: [
                if (notes.isEmpty)
                  const ListTile(title: Text('No notes yet. Save an odometer entry with a note first.')),
                for (final note in notes)
                  ListTile(
                    title: Text(note),
                    selected: note == _note,
                    selectedColor: c.accent,
                    trailing: note == _note ? Icon(Icons.check, color: c.accent) : null,
                    onTap: () => setState(() => _note = note),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          _title(c, 'Entry of the day'),
          _chips([
            for (final number in [null, for (var n = 1; n <= NoteRule.maxEntryNumber; n++) n])
              ChoiceChip(
                label: Text(number == null ? 'Any' : _ordinals[number - 1]),
                showCheckmark: false,
                selected: _entryNumber == number,
                onSelected: (_) => setState(() => _entryNumber = number),
              ),
          ]),
          const SizedBox(height: 24),
          _title(c, 'Days'),
          WeekdayChips(selected: _days, onChanged: (v) => setState(() => _days = v)),
          const SizedBox(height: 24),
          _title(c, 'Time'),
          TileCard(
            child: Column(
              children: [
                timeTile(context, 'From', _from, (v) => setState(() => _from = v)),
                // Midnight as the end means the end of the day
                timeTile(context, 'Until', _until, (v) => setState(() => _until = v == 0 ? kDayMinutes : v)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _title(AppColors c, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.textTertiary)),
      );

  Widget _chips(List<Widget> chips) => Wrap(spacing: 6, runSpacing: 4, children: chips);
}
