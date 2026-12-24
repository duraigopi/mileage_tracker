import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/entry_settings.dart';
import '../utils/app_colors.dart';
import '../utils/note_suggestion.dart';
import '../widgets/tile_card.dart';
import 'note_rule_screen.dart';

/// Settings for what the odometer form fills in and adds by itself.
class EntrySettingsScreen extends StatelessWidget {
  const EntrySettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final settings = context.watch<EntrySettings>();

    return Scaffold(
      appBar: AppBar(title: const Text('Entries & Notes')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _section(context, 'Automatic notes', [
            for (final (i, rule) in settings.noteRules.indexed)
              ListTile(
                title: Text(rule.note, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(describeNoteRule(context, rule),
                    style: TextStyle(fontSize: 12, color: c.textTertiary)),
                trailing: IconButton(
                  icon: Icon(Icons.delete_outline, color: c.textHint),
                  tooltip: 'Delete',
                  onPressed: () => _removeRule(context, i),
                ),
                onTap: () => _editRule(context, i),
              ),
            ListTile(
              leading: Icon(Icons.add, color: c.accent),
              title: Text('Add a note', style: TextStyle(fontWeight: FontWeight.w600, color: c.accent)),
              onTap: () => _editRule(context, null),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Text(
                "The first row that matches is used. Otherwise the day's first entry repeats "
                "the first note of your last riding day.",
                style: TextStyle(fontSize: 12, color: c.textTertiary),
              ),
            ),
          ]),
          _section(context, 'Start of the day', [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Text(
                "Add the previous day's last reading as today's first entry",
                style: TextStyle(fontSize: 14, color: c.textPrimary),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<DayStartMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: DayStartMode.off, label: Text('Off')),
                    ButtonSegment(value: DayStartMode.onAdd, label: Text('New entry')),
                    ButtonSegment(value: DayStartMode.onOpen, label: Text('App open')),
                  ],
                  selected: {settings.dayStart},
                  onSelectionChanged: (v) => settings.dayStart = v.first,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Text(
                switch (settings.dayStart) {
                  DayStartMode.off => 'Nothing is added for you.',
                  DayStartMode.onAdd =>
                    "Added together with the day's first new reading, so days without a ride stay empty.",
                  DayStartMode.onOpen =>
                    'Added the first time you open the app each day, even if you do not ride.',
                },
                style: TextStyle(fontSize: 12, color: c.textTertiary),
              ),
            ),
            if (settings.dayStart == DayStartMode.onAdd) ...[
              _toggle(context, 'Use a fixed time', 'If it is before your new entry',
                  settings.dayStartFixed, (v) => settings.dayStartFixed = v),
              if (settings.dayStartFixed)
                timeTile(context, 'Time', settings.dayStartTime, (v) => settings.dayStartTime = v),
              _choice(settings.dayStartFixed ? 'Otherwise, before the entry' : 'Before the new entry',
                  settings.dayStartLead, EntrySettings.dayStartLeads, (m) => '$m min',
                  (v) => settings.dayStartLead = v),
            ],
          ]),
          _section(context, 'Advance entries', [
            _toggle(context, 'Create the next entry', 'The choice in the entry form starts switched on',
                settings.autoAdvance, (v) => settings.autoAdvance = v),
            timeTile(context, 'Offer it from', settings.advanceOfferFrom, (v) => settings.advanceOfferFrom = v),
            _toggle(context, 'Offer "Going away"', 'On the odometer card, to add the entry for the day you are back',
                settings.offerBreak, (v) => settings.offerBreak = v),
            const ListTile(
              title: Text('Days off', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('Skipped, so you can add the entry for the next riding day'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: WeekdayChips(selected: settings.daysOff, onChanged: (v) => settings.daysOff = v),
            ),
            _toggle(context, 'Move to the morning', 'Change the time of advance entries',
                settings.advanceTimeEnabled, (v) => settings.advanceTimeEnabled = v),
            if (settings.advanceTimeEnabled)
              timeTile(context, 'Before', settings.advanceTimeBefore, (v) => settings.advanceTimeBefore = v),
          ]),
          _section(context, 'Calendar', [
            _toggle(context, 'Show next month early', 'Open it before this month ends',
                settings.nextMonthEarly, (v) => settings.nextMonthEarly = v),
            if (settings.nextMonthEarly)
              _choice('From day', settings.nextMonthDay, [for (var d = 1; d <= 31; d++) d], (d) => '$d',
                  (v) => settings.nextMonthDay = v),
          ]),
        ],
      ),
    );
  }

  Widget _section(BuildContext context, String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.of(context).textTertiary)),
            const SizedBox(height: 8),
            TileCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
            ),
          ],
        ),
      );

  Widget _toggle(BuildContext context, String title, String subtitle, bool value, ValueChanged<bool> onChanged) =>
      SwitchListTile(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle, style: TextStyle(fontSize: 12, color: AppColors.of(context).textTertiary)),
        value: value,
        onChanged: onChanged,
      );

  Future<void> _editRule(BuildContext context, int? index) async {
    final settings = context.read<EntrySettings>();
    final rules = settings.noteRules;
    final edited = await Navigator.push<NoteRule>(
      context,
      MaterialPageRoute(builder: (_) => NoteRuleScreen(rule: index == null ? null : rules[index])),
    );
    if (edited == null) return;
    settings.noteRules = index == null ? [...rules, edited] : ([...rules]..[index] = edited);
  }

  Future<void> _removeRule(BuildContext context, int index) async {
    final settings = context.read<EntrySettings>();
    final rules = settings.noteRules;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete Automatic Note'),
        content: Text('Stop adding "${rules[index].note}" automatically? Your saved entries keep their notes.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.of(ctx).ink(Colors.red)),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) settings.noteRules = [...rules]..removeAt(index);
  }

  Widget _choice(String title, int value, List<int> options, String Function(int) label,
          ValueChanged<int> onChanged) =>
      ListTile(
        title: Text(title),
        trailing: DropdownButton<int>(
          value: value,
          underline: const SizedBox(),
          items: [for (final o in options) DropdownMenuItem(value: o, child: Text(label(o)))],
          onChanged: (v) => onChanged(v!),
        ),
      );
}
