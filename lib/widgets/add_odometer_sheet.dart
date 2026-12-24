import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/bike_provider.dart';
import '../providers/entry_settings.dart';
import '../models/odometer_entry.dart';
import '../utils/app_colors.dart';
import '../utils/entry_date.dart';
import '../utils/note_suggestion.dart';
import '../utils/odometer_input.dart';
import '../utils/ride_distance.dart';
import 'entry_sheet_writer.dart';
import 'advance_entry_notice.dart';
import 'undo_delete.dart';

class AddOdometerSheet extends StatefulWidget {
  final OdometerEntry? entry;

  const AddOdometerSheet({super.key, this.entry});

  @override
  State<AddOdometerSheet> createState() => _AddOdometerSheetState();
}

/// A gap this long between two readings is more likely a typo: last digits
/// just below the current reading roll over to the next thousand.
const double _unlikelyJumpKm = 500;

class _AddOdometerSheetState extends State<AddOdometerSheet> with EntrySheetWriter {
  final _readingController = TextEditingController();
  final _noteController = TextEditingController();
  late DateTime _selectedDate;
  late TimeOfDay _selectedTime;
  String? _errorText;
  TextEditingController? _autocompleteController;
  final _readingFocusNode = FocusNode();
  bool _timeEdited = false;

  /// Values last filled in automatically; one still in its field has not been
  /// changed by the user and may be replaced.
  String _autoReading = '';
  String _autoNote = '';

  /// The user's choice for the "also add the next entry" switch, if made.
  bool? _addAdvanceChoice;

  bool get _isEditing => widget.entry != null;

  @override
  void initState() {
    super.initState();
    if (_isEditing) {
      // Show only last 3+decimal digits for editing
      _readingController.text = lastDigitsText(widget.entry!.reading);
      _noteController.text = widget.entry!.note ?? '';
      _selectedDate = widget.entry!.date;
      _selectedTime = TimeOfDay.fromDateTime(widget.entry!.date);
    } else {
      _selectedDate = DateTime.now();
      _selectedTime = TimeOfDay.now();
      _fillReading();
      _fillNote();
    }

    _readingFocusNode.addListener(() {
      if (!_readingFocusNode.hasFocus) {
        _autoFormatReading();
      }
    });
  }

  @override
  void dispose() {
    _readingFocusNode.dispose();
    _readingController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  /// Prefills the last known reading for a day without entries. An advance
  /// entry is only an estimate, so another one is not built on it.
  void _fillReading() {
    if (_isEditing || _readingController.text != _autoReading) return;
    final provider = context.read<BikeProvider>();
    final baseline = _baselineReading(provider);
    final skip = provider.hasOdometerEntryOn(_selectedDate) ||
        isAdvanceEntryDate(_selectedDate) &&
            provider.odometerEntries.any((e) => isAdvanceEntryDate(e.date));
    _autoReading = skip || baseline <= 0 ? '' : lastDigitsText(baseline);
    _readingController.text = _autoReading;
  }

  String? _suggestNote(List<OdometerEntry> entries, DateTime date, {bool startAdded = false}) =>
      suggestedOdometerNote(
        entries: entries,
        now: date,
        rules: context.read<EntrySettings>().noteRules,
        startAdded: startAdded,
      );

  void _fillNote() {
    if (_isEditing || _noteController.text != _autoNote) return;
    final entries = context.read<BikeProvider>().odometerEntries;
    _autoNote = _suggestNote(entries, _entryDateTime, startAdded: _dayStartEntry() != null) ?? '';
    _noteController.text = _autoNote;
    // The visible field is Autocomplete's own controller, which only syncs
    // the other way
    _autocompleteController?.text = _autoNote;
  }

  /// The previous day's last reading, to be added as the first entry of a day
  /// that has none yet — or null if that does not apply to what is typed.
  OdometerEntry? _dayStartEntry() {
    if (_isEditing || context.read<EntrySettings>().dayStart != DayStartMode.onAdd) return null;
    final provider = context.read<BikeProvider>();
    final date = _entryDateTime;
    final midnight = DateUtils.dateOnly(date);
    if (isAdvanceEntryDate(date) || date == midnight || provider.hasOdometerEntryOn(date)) return null;

    final previous = provider.odometerAsOf(midnight);
    final reading = _getFullReading(provider);
    if (previous <= 0 || reading == null || !_isInputComplete || reading <= previous) return null;

    final start = context.read<EntrySettings>().dayStartFor(date);
    return OdometerEntry(
      date: start,
      reading: previous,
      note: _suggestNote(provider.odometerEntries, start),
    );
  }

  /// Day an advance entry can be added for along with this one: offered for
  /// today's evening entries while that day is still empty.
  DateTime? get _advanceDay {
    final settings = context.read<EntrySettings>();
    if (_isEditing || !DateUtils.isSameDay(_selectedDate, DateTime.now())) return null;
    if (_selectedTime.hour * 60 + _selectedTime.minute < settings.advanceOfferFrom) return null;
    final day = settings.latestDate;
    final provider = context.read<BikeProvider>();
    // Not needed while away: the entry for the return day is already there
    if (provider.hasOdometerEntryOn(day) || provider.plannedReturn(day) != null) return null;
    return day;
  }

  bool get _addAdvance => _addAdvanceChoice ?? context.read<EntrySettings>().autoAdvance;

  /// Shows the implied decimal once four digits are entered, e.g. "4200" →
  /// "420.0". A first reading is left alone: there is nothing to complete it
  /// from, so it is taken as typed.
  void _autoFormatReading() {
    final text = _readingController.text.trim();
    final hasReference = _isEditing || _baselineReading(context.read<BikeProvider>()) > 0;
    if (!hasReference || text.contains('.') || text.length < 4 || isFullOdometerInput(text)) return;

    _readingController.text = '${text.substring(0, text.length - 1)}.${text[text.length - 1]}';
    setState(() {});
  }

  /// Seconds the entry is stored with. A hand-picked time means the user chose
  /// a whole minute; otherwise keep second-level precision.
  int get _entrySecond {
    if (_timeEdited) return 0;
    return _isEditing ? widget.entry!.date.second : DateTime.now().second;
  }

  DateTime get _entryDateTime => composeEntryDateTime(
        date: _selectedDate,
        time: _selectedTime,
        second: _entrySecond,
      );

  List<OdometerEntry> _otherEntries(BikeProvider provider) =>
      provider.odometerEntries.where((e) => e.id == null || e.id != widget.entry?.id).toList();

  /// Reading to build on — the latest one recorded at or before the selected
  /// date, so an advance entry doesn't skew an entry added for an earlier day.
  double _baselineReading(BikeProvider provider) =>
      highestReadingAsOf(_otherEntries(provider), _entryDateTime);

  /// The full reading meant by what has been typed so far.
  double? _getFullReading(BikeProvider provider) => resolveOdometerInput(
        _readingController.text,
        previous: _baselineReading(provider),
        original: widget.entry?.reading,
        next: _isEditing
            ? lowestEntryAfterIn(_otherEntries(provider), _entryDateTime)?.reading
            : null,
      );

  bool get _isInputComplete {
    final text = _readingController.text.trim();
    return text.contains('.') || text.length >= 4;
  }

  String _getPrefix(BikeProvider provider) {
    final reference = widget.entry?.reading ?? _baselineReading(provider);
    // Only recalculate the prefix once the input is complete
    final full = _isInputComplete ? _getFullReading(provider) : null;
    return ((full ?? reference) / 1000).floor().toString();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.read<BikeProvider>();
    final lastReading = _baselineReading(provider);
    final fullReading = _getFullReading(provider);
    final dayStart = _dayStartEntry();

    return Container(
      padding: const EdgeInsets.only(left: 24, right: 24, top: 16, bottom: 24),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2196F3).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.speed, color: AppColors.of(context).ink(const Color(0xFF2196F3))),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _isEditing ? 'Edit Odometer Reading' : 'Add Odometer Reading',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close, color: AppColors.of(context).closeButtonIcon),
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.of(context).closeButtonBg,
                    padding: const EdgeInsets.all(6),
                    minimumSize: const Size(32, 32),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (!_isEditing && lastReading > 0)
              Text(
                'Last reading: ${NumberFormat('#,##0.0#').format(lastReading)} km',
                style: TextStyle(fontSize: 13, color: AppColors.of(context).textTertiary),
              ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: _buildDateTimePicker(
                    icon: Icons.calendar_today,
                    label: DateFormat('MMM dd, yyyy').format(_selectedDate),
                    onTap: _pickDate,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildDateTimePicker(
                    icon: Icons.access_time,
                    label: _selectedTime.format(context),
                    onTap: _pickTime,
                  ),
                ),
              ],
            ),
            if (isAdvanceEntryDate(_selectedDate)) ...[
              const SizedBox(height: 12),
              AdvanceEntryNotice(date: _selectedDate),
            ],
            const SizedBox(height: 20),

            // Odometer input with auto-prefix
            Row(
              children: [
                Flexible(
                  child: Text(
                    lastReading > 0 || _isEditing
                        ? 'Enter last 4 digits (with decimal)'
                        : 'Enter the full reading on your meter',
                    style: TextStyle(fontSize: 13, color: AppColors.of(context).textTertiary),
                  ),
                ),
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: () {
                    showDialog(
                      context: context,
                      builder: (_) => AlertDialog(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        title: Row(
                          children: [
                            Icon(Icons.help_outline, color: AppColors.of(context).ink(const Color(0xFF2196F3)), size: 22),
                            SizedBox(width: 8),
                            Text('How it works', style: TextStyle(fontSize: 16)),
                          ],
                        ),
                        content: const Text(
                          'Just enter the last digits you see on your bike meter (e.g., 406.0), or the full reading.\n\n'
                          'The prefix number is auto-calculated from your current odometer reading.\n\n'
                          'If the digits are less than current, it automatically detects the rollover.',
                          style: TextStyle(fontSize: 14, height: 1.5),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Got it'),
                          ),
                        ],
                      ),
                    );
                  },
                  child: Icon(Icons.help_outline, size: 18, color: AppColors.of(context).textHint),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Auto prefix
                if (lastReading > 0 || _isEditing)
                  // Faded once a full reading is typed, as it no longer applies
                  Opacity(
                    opacity: isFullOdometerInput(_readingController.text) ? 0.3 : 1,
                    child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2196F3).withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF2196F3).withValues(alpha: 0.2)),
                    ),
                    // Shrinks rather than pushing the field off the screen
                    constraints: const BoxConstraints(maxWidth: 120),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _getPrefix(provider),
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                          color: AppColors.of(context).ink(const Color(0xFF2196F3)),
                        ),
                      ),
                    ),
                    ),
                  ),
                if (lastReading > 0 || _isEditing)
                  const SizedBox(width: 8),
                // User input (last digits)
                Expanded(
                  child: TextField(
                    controller: _readingController,
                    focusNode: _readingFocusNode,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]')), odometerLimit],
                    style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                    onChanged: (_) => setState(_fillNote),
                    decoration: InputDecoration(
                      hintText: '000.0',
                      hintStyle: TextStyle(color: AppColors.of(context).border, fontSize: 28, fontWeight: FontWeight.bold),
                      suffixText: 'km',
                      suffixStyle: TextStyle(fontSize: 16, color: AppColors.of(context).textTertiary, fontWeight: FontWeight.w500),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: AppColors.of(context).border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: AppColors.of(context).border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(color: Color(0xFF2196F3), width: 2),
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                    ),
                    autofocus: false,
                  ),
                ),
              ],
            ),

            // Calculated full reading display
            if (fullReading != null && (_isInputComplete || lastReading <= 0)) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: AppColors.of(context).successBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.of(context).successBorder),
                ),
                child: Row(
                  children: [
                    Icon(Icons.check_circle_outline, size: 18, color: AppColors.of(context).ink(const Color(0xFF388E3C))),
                    const SizedBox(width: 8),
                    Text('Full reading: ', style: TextStyle(fontSize: 13, color: AppColors.of(context).textSecondary)),
                    Flexible(
                      child: Text(
                        '${NumberFormat('#,##0.0#').format(fullReading)} km',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.of(context).ink(const Color(0xFF388E3C))),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 16),
            _buildNoteField(provider),
            if (dayStart != null) ...[
              const SizedBox(height: 12),
              Text(
                "Also adds the day's start: ${NumberFormat('#,##0.0#').format(dayStart.reading)} km "
                'at ${DateFormat('h:mm a').format(dayStart.date)}',
                style: TextStyle(fontSize: 12, color: AppColors.of(context).textTertiary),
              ),
            ],
            if (_advanceDay case final day?)
              Material(
                type: MaterialType.transparency,
                child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Also add entry for ${DateFormat('EEE, MMM dd').format(day)}',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'Same reading, as the start of that day',
                  style: TextStyle(fontSize: 12, color: AppColors.of(context).textTertiary),
                ),
                value: _addAdvance,
                onChanged: (v) => setState(() => _addAdvanceChoice = v),
                ),
              ),
            if (_errorText != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.of(context).errorBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.of(context).errorBorder),
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, size: 18, color: AppColors.of(context).ink(Colors.red)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorText!,
                        style: TextStyle(fontSize: 13, color: AppColors.of(context).ink(Colors.red)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 24),
            Row(
              children: [
                if (_isEditing) ...[
                  SizedBox(
                    height: 52,
                    child: OutlinedButton.icon(
                      onPressed: () => _deleteEntry(context),
                      icon: const Icon(Icons.delete_outline, size: 20),
                      label: const Text('Delete'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.of(context).ink(Colors.red),
                        side: BorderSide(color: AppColors.of(context).ink(Colors.red)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: ElevatedButton(
                      onPressed: _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1B5E20),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        elevation: 0,
                      ),
                      child: Text(
                        _isEditing ? 'Update Reading' : 'Save Reading',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoteField(BikeProvider provider) {
    final suggestions = provider.odometerNoteSuggestions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Autocomplete<String>(
          optionsBuilder: (textEditingValue) {
            if (textEditingValue.text.isEmpty) {
              return suggestions.take(5);
            }
            return suggestions.where(
              (s) => s.toLowerCase().contains(textEditingValue.text.toLowerCase()),
            );
          },
          onSelected: (value) {
            _noteController.text = value;
          },
          initialValue: TextEditingValue(text: _noteController.text),
          fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
            if (_autocompleteController != controller) {
              _autocompleteController = controller;
              controller.addListener(() => _noteController.text = controller.text);
            }
            return TextField(
              controller: controller,
              focusNode: focusNode,
              decoration: InputDecoration(
                hintText: 'Add a note (optional)',
                hintStyle: TextStyle(color: AppColors.of(context).textHint),
                prefixIcon: Icon(Icons.note, color: AppColors.of(context).textHint, size: 20),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: AppColors.of(context).border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: AppColors.of(context).border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: Color(0xFF2196F3), width: 2),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
            );
          },
          optionsViewBuilder: (context, onSelected, options) {
            return Align(
              alignment: Alignment.topLeft,
              // The fill belongs on the Material, not on a DecoratedBox below
              // it, or the options' ink splashes are painted over
              child: Material(
                elevation: 4,
                color: AppColors.of(context).card,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: Container(
                  constraints: const BoxConstraints(maxHeight: 180),
                  width: MediaQuery.of(context).size.width - 48,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    shrinkWrap: true,
                    itemCount: options.length,
                    separatorBuilder: (_, __) => Divider(height: 1, color: AppColors.of(context).divider),
                    itemBuilder: (context, index) {
                      final option = options.elementAt(index);
                      return ListTile(
                        dense: true,
                        leading: Icon(Icons.history, size: 18, color: AppColors.of(context).textHint),
                        title: Text(option, style: const TextStyle(fontSize: 14)),
                        onTap: () => onSelected(option),
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildDateTimePicker({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.of(context).border),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.of(context).textTertiary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(label, style: TextStyle(fontSize: 13, color: AppColors.of(context).textPrimary)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickDate() async {
    final settings = context.read<EntrySettings>();
    final date = await showEntryDatePicker(
      context,
      _selectedDate,
      daysOff: settings.daysOff,
      nextMonthFrom: settings.nextMonthFrom,
      // The entry for a return day can be moved if plans change
      anyFutureDay: _isEditing && DateUtils.dateOnly(widget.entry!.date).isAfter(settings.latestDate),
    );
    if (date == null) return;

    setState(() {
      _selectedDate = date;
      // Advance entries move to the morning, unless a time was picked by hand
      if (!_isEditing && !_timeEdited) {
        final now = TimeOfDay.now();
        _selectedTime = isAdvanceEntryDate(date) ? settings.advanceTime(now) : now;
      }
      _fillReading();
      _fillNote();
    });
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(context: context, initialTime: _selectedTime);
    if (time != null) {
      setState(() {
        _selectedTime = time;
        _timeEdited = true;
        _fillReading();
        _fillNote();
      });
    }
  }

  void _deleteEntry(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete Odometer Reading'),
        content: const Text('Are you sure you want to delete this reading?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.of(context).ink(Colors.red)),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final provider = context.read<BikeProvider>();
    await writeAndClose(
      () => provider.deleteOdometerEntry(widget.entry!.id!),
      failureMessage: kDeleteFailed,
      successMessage: 'Odometer reading deleted',
      undo: () => provider.addOdometerEntry(widget.entry!),
      onError: (message) => setState(() => _errorText = message),
    );
  }

  /// Asks before saving a reading that is out of order with another entry or
  /// an unlikely jump from it. Returns true to go ahead.
  Future<bool> _confirmUnusual({
    required String title,
    required String message,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(title),
        content: Text(message, style: const TextStyle(fontSize: 14, height: 1.5)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save anyway'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _save() async {
    _autoFormatReading();
    final provider = context.read<BikeProvider>();
    final fullReading = _getFullReading(provider);

    if (fullReading == null || fullReading <= 0) {
      setState(() => _errorText = 'Please enter a valid reading');
      return;
    }

    if (fullReading > kMaxOdometer) {
      setState(() => _errorText = kOdometerTooHigh);
      return;
    }

    final baseline = _baselineReading(provider);
    if (!_isEditing && fullReading < baseline) {
      setState(() => _errorText = 'Reading ${decimalText(fullReading, atLeast: 1)} must be > current (${decimalText(baseline, atLeast: 1)} km)');
      return;
    }

    // A later entry reading lower than this one is impossible for an odometer,
    // but the later entry is usually an advance estimate while this is the
    // actual meter reading — so confirm rather than refuse.
    // Edits that leave the reading and time alone are not asked about.
    final positionChanged = !_isEditing ||
        fullReading != widget.entry!.reading ||
        _entryDateTime != widget.entry!.date;
    var others = _otherEntries(provider);
    var later = lowestEntryAfterIn(others, _entryDateTime);
    // Advance entries that just repeat the last reading follow it, instead of
    // ending up below the new one
    final advanceCopies = <OdometerEntry>[];
    while (later != null &&
        isAdvanceEntryDate(later.date) &&
        !isAdvanceEntryDate(_selectedDate) &&
        later.reading == (_isEditing ? widget.entry!.reading : baseline) &&
        later.reading != fullReading) {
      final copy = later.copyWith(reading: fullReading);
      advanceCopies.add(copy);
      others = others.where((e) => e.id != copy.id).toList();
      later = lowestEntryAfterIn(others, _entryDateTime);
    }
    if (positionChanged && later != null && fullReading > later.reading) {
      final proceed = await _confirmUnusual(
        title: 'Higher than a later entry',
        message: 'The entry dated ${DateFormat('MMM dd').format(later.date)} already reads '
            '${decimalText(later.reading, atLeast: 1)} km.\n\n'
            'Saving ${decimalText(fullReading, atLeast: 1)} km here leaves that later entry below '
            'this one. If it was recorded in advance, edit it afterwards so the '
            'readings stay in order.',
      );
      if (!proceed || !mounted) return;
    } else if (positionChanged && baseline > 0 && fullReading - baseline > _unlikelyJumpKm) {
      final proceed = await _confirmUnusual(
        title: 'Is this reading right?',
        message: '${decimalText(fullReading, atLeast: 1)} km is '
            '${decimalText((fullReading - baseline), atLeast: 1)} km more than the reading '
            'before it (${decimalText(baseline, atLeast: 1)} km).',
      );
      if (!proceed || !mounted) return;
    }
    if (_isEditing && positionChanged && fullReading < baseline) {
      final proceed = await _confirmUnusual(
        title: 'Lower than an earlier entry',
        message: 'An earlier entry already reads ${decimalText(baseline, atLeast: 1)} km, '
            'so ${decimalText(fullReading, atLeast: 1)} km would be out of order.',
      );
      if (!proceed || !mounted) return;
    }

    if (!_isEditing && provider.isDuplicateReadingForDate(fullReading, _selectedDate)) {
      setState(() => _errorText = 'Reading ${decimalText(fullReading, atLeast: 1)} already exists for this day');
      return;
    }

    setState(() => _errorText = null);

    final entry = OdometerEntry(
      id: widget.entry?.id,
      date: _entryDateTime,
      reading: fullReading,
      note: _noteController.text.isNotEmpty ? _noteController.text : null,
      createdAt: widget.entry?.createdAt,
    );
    final start = _dayStartEntry();
    final advanceDay = _addAdvance ? _advanceDay : null;
    OdometerEntry? advance;
    if (advanceDay != null) {
      final date = composeEntryDateTime(
        date: advanceDay,
        time: context.read<EntrySettings>().advanceTime(_selectedTime),
      );
      advance = OdometerEntry(
        date: date,
        reading: fullReading,
        note: _suggestNote([...provider.odometerEntries, ?start, entry], date),
      );
    }

    await writeAndClose(
      () => provider.saveOdometerEntries(
        [?start, if (!_isEditing) entry, ?advance],
        update: [if (_isEditing) entry, ...advanceCopies],
      ),
      failureMessage: "Couldn't save. Check that the phone has free space, then try again.",
      onError: (message) => setState(() => _errorText = message),
      successMessage: [
        _isEditing ? 'Reading updated' : 'Reading saved: ${decimalText(fullReading, atLeast: 1)} km',
        if (start != null) "day's start added",
        if (advance != null) 'entry added for ${formatAdvanceDate(advance.date)}',
        if (advanceCopies.isNotEmpty)
          advanceCopies.length == 1 ? 'advance entry updated to match' : 'advance entries updated to match',
      ].join(' • '),
    );
  }
}
