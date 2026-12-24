import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/bike_provider.dart';
import '../providers/entry_settings.dart';
import '../models/maintenance_entry.dart';
import '../utils/app_colors.dart';
import '../utils/entry_date.dart';
import '../utils/odometer_input.dart';
import 'entry_sheet_writer.dart';
import 'advance_entry_notice.dart';
import 'undo_delete.dart';

class AddMaintenanceSheet extends StatefulWidget {
  final MaintenanceEntry? entry;

  const AddMaintenanceSheet({super.key, this.entry});

  @override
  State<AddMaintenanceSheet> createState() => _AddMaintenanceSheetState();
}

class _AddMaintenanceSheetState extends State<AddMaintenanceSheet> with EntrySheetWriter {
  final _costController = TextEditingController();
  final _odometerController = TextEditingController();
  final _noteController = TextEditingController();
  final _reminderDaysController = TextEditingController();
  final _reminderKmController = TextEditingController();
  late DateTime _selectedDate;
  late TimeOfDay _selectedTime;
  late String _selectedCategory;
  String? _errorText;
  TextEditingController? _autocompleteController;
  bool _timeEdited = false;

  /// Odometer value last filled in automatically; still being in the field
  /// means the user has not typed their own.
  String _autoOdometer = '';

  bool get _isEditing => widget.entry != null;

  static const _categoryIcons = <String, IconData>{
    'General Service': Icons.build,
    'Oil Change': Icons.oil_barrel,
    'Air Checkup': Icons.tire_repair,
    'Washing': Icons.water,
    'Other': Icons.more_horiz,
  };

  static const _categoryColors = <String, Color>{
    'General Service': Color(0xFF1976D2),
    'Oil Change': Color(0xFF6D4C41),
    'Air Checkup': Color(0xFF00897B),
    'Washing': Color(0xFF0288D1),
    'Other': Color(0xFF757575),
  };

  @override
  void initState() {
    super.initState();
    if (_isEditing) {
      _costController.text = widget.entry!.cost.toString();
      _odometerController.text = widget.entry!.odometerReading?.toString() ?? '';
      _noteController.text = widget.entry!.note ?? '';
      _reminderDaysController.text = widget.entry!.reminderDays?.toString() ?? '';
      _reminderKmController.text = switch (widget.entry!.reminderKm) {
        final km? => decimalText(km),
        null => '',
      };
      _selectedDate = widget.entry!.date;
      _selectedTime = TimeOfDay.fromDateTime(widget.entry!.date);
      _selectedCategory = widget.entry!.category;
    } else {
      _selectedDate = DateTime.now();
      _selectedTime = TimeOfDay.now();
      _selectedCategory = MaintenanceCategory.general;
      _fillOdometer();
    }
  }

  @override
  void dispose() {
    _costController.dispose();
    _odometerController.dispose();
    _noteController.dispose();
    _reminderDaysController.dispose();
    _reminderKmController.dispose();
    super.dispose();
  }


  /// Seconds the entry is stored with. A hand-picked time means the user chose
  /// a whole minute; otherwise keep second-level precision.
  int get _entrySecond {
    if (_timeEdited) return 0;
    return _isEditing ? widget.entry!.date.second : DateTime.now().second;
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.read<BikeProvider>();

    return Container(
      padding: const EdgeInsets.only(left: 24, right: 24, top: 16, bottom: 24),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.9,
      ),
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
            // Title + Close
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF7B1FA2).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.build, color: AppColors.of(context).ink(const Color(0xFF7B1FA2))),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _isEditing ? 'Edit Maintenance' : 'Add Maintenance',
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
            const SizedBox(height: 24),

            // Date & Time
            Row(
              children: [
                Expanded(child: _buildDateTimePicker(
                  icon: Icons.calendar_today,
                  label: DateFormat('MMM dd, yyyy').format(_selectedDate),
                  onTap: _pickDate,
                )),
                const SizedBox(width: 12),
                Expanded(child: _buildDateTimePicker(
                  icon: Icons.access_time,
                  label: _selectedTime.format(context),
                  onTap: _pickTime,
                )),
              ],
            ),
            if (isAdvanceEntryDate(_selectedDate)) ...[
              const SizedBox(height: 12),
              AdvanceEntryNotice(date: _selectedDate),
            ],
            const SizedBox(height: 20),

            // Category
            Text(
              'Category',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.of(context).textPrimary),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: MaintenanceCategory.all.map((cat) {
                final isSelected = _selectedCategory == cat;
                final color = AppColors.of(context).ink(_categoryColors[cat] ?? Colors.grey);
                return GestureDetector(
                  onTap: () => setState(() => _selectedCategory = cat),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: isSelected ? color.withValues(alpha: 0.15) : AppColors.of(context).surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: isSelected ? color : AppColors.of(context).border,
                        width: isSelected ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _categoryIcons[cat] ?? Icons.more_horiz,
                          size: 16,
                          color: isSelected ? color : AppColors.of(context).textTertiary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          cat,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                            color: isSelected ? color : AppColors.of(context).textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 20),

            // Cost
            TextField(
              controller: _costController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]')), NumberLimit(7)],
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                labelText: 'Cost',
                labelStyle: TextStyle(fontSize: 14, color: AppColors.of(context).textTertiary),
                prefixText: '₹ ',
                prefixStyle: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppColors.of(context).ink(const Color(0xFFD32F2F))),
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
                  borderSide: const BorderSide(color: Color(0xFF7B1FA2), width: 2),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              ),
            ),
            const SizedBox(height: 14),

            // Odometer (optional)
            TextField(
              controller: _odometerController,
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]')), odometerLimit],
              decoration: InputDecoration(
                labelText: 'Odometer Reading (optional)',
                helperText: _odometerHelper,
                labelStyle: TextStyle(fontSize: 13, color: AppColors.of(context).textTertiary),
                suffixText: 'km',
                suffixStyle: TextStyle(fontSize: 14, color: AppColors.of(context).textTertiary),
                prefixIcon: Icon(Icons.speed, color: AppColors.of(context).textHint, size: 20),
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
                  borderSide: const BorderSide(color: Color(0xFF7B1FA2), width: 2),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
            ),
            const SizedBox(height: 20),

            // Reminder (optional)
            Text(
              'Remind me after (optional)',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.of(context).textPrimary),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _reminderDaysController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                    decoration: InputDecoration(
                      labelText: 'Days',
                      labelStyle: TextStyle(fontSize: 13, color: AppColors.of(context).textTertiary),
                      suffixText: 'days',
                      suffixStyle: TextStyle(fontSize: 13, color: AppColors.of(context).textTertiary),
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
                        borderSide: const BorderSide(color: Color(0xFF7B1FA2), width: 2),
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _reminderKmController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]')), NumberLimit(6)],
                    decoration: InputDecoration(
                      labelText: 'Distance',
                      labelStyle: TextStyle(fontSize: 13, color: AppColors.of(context).textTertiary),
                      suffixText: 'km',
                      suffixStyle: TextStyle(fontSize: 13, color: AppColors.of(context).textTertiary),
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
                        borderSide: const BorderSide(color: Color(0xFF7B1FA2), width: 2),
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Note with suggestions
            _buildNoteField(provider),

            // Error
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

            // Buttons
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
                        backgroundColor: const Color(0xFF7B1FA2),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        elevation: 0,
                      ),
                      child: Text(
                        _isEditing ? 'Update Maintenance' : 'Save Maintenance',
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
    final suggestions = provider.maintenanceNoteSuggestions;
    return Autocomplete<String>(
      optionsBuilder: (textEditingValue) {
        if (textEditingValue.text.isEmpty) return suggestions.take(5);
        return suggestions.where(
          (s) => s.toLowerCase().contains(textEditingValue.text.toLowerCase()),
        );
      },
      initialValue: TextEditingValue(text: _noteController.text),
      onSelected: (value) => _noteController.text = value,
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
              borderSide: const BorderSide(color: Color(0xFF7B1FA2), width: 2),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          ),
        );
      },
      optionsViewBuilder: (context, onSelected, options) {
        return Align(
          alignment: Alignment.topLeft,
          // The fill belongs on the Material, not on a DecoratedBox below it,
          // or the options' ink splashes are painted over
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

  DateTime get _entryDateTime => composeEntryDateTime(
        date: _selectedDate,
        time: _selectedTime,
        second: _entrySecond,
      );

  /// The full reading meant by the odometer field, which takes the last digits
  /// too. Null when blank; a value left alone while editing is kept as it is.
  double? get _odometer {
    final original = widget.entry?.odometerReading;
    if (original != null && _odometerController.text == original.toString()) return original;
    final known = context.read<BikeProvider>().odometerAsOf(_entryDateTime);
    return nearestOdometerReading(_odometerController.text, near: known > 0 ? known : original ?? 0);
  }

  /// Shows what the digits typed will be saved as, when that is not obvious.
  String? get _odometerHelper {
    final reading = _odometer;
    if (reading == null || reading == double.tryParse(_odometerController.text)) return null;
    return 'Full reading: ${NumberFormat('#,##0.0#').format(reading)} km';
  }

  /// Prefills the reading as of the entry's own date, so an advance entry
  /// isn't used for an earlier day. Leaves anything the user typed.
  void _fillOdometer() {
    if (_isEditing || _odometerController.text != _autoOdometer) return;
    final reading = context.read<BikeProvider>().odometerAsOf(_entryDateTime);
    _autoOdometer = reading > 0 ? decimalText(reading, atLeast: 1) : '';
    _odometerController.text = _autoOdometer;
  }

  Future<void> _pickDate() async {
    final settings = context.read<EntrySettings>();
    final date = await showEntryDatePicker(
      context,
      _selectedDate,
      daysOff: settings.daysOff,
      nextMonthFrom: settings.nextMonthFrom,
    );
    if (date == null) return;
    setState(() => _selectedDate = date);
    _fillOdometer();
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(context: context, initialTime: _selectedTime);
    if (time != null) {
      setState(() {
        _selectedTime = time;
        _timeEdited = true;
      });
      _fillOdometer();
    }
  }

  void _deleteEntry(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete Maintenance Entry'),
        content: const Text('Are you sure you want to delete this maintenance entry?'),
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
      () => provider.deleteMaintenanceEntry(widget.entry!.id!),
      failureMessage: kDeleteFailed,
      successMessage: 'Maintenance entry deleted',
      undo: () => provider.addMaintenanceEntry(widget.entry!),
      onError: (message) => setState(() => _errorText = message),
    );
  }

  Future<void> _save() async {
    final cost = double.tryParse(_costController.text);
    if (cost == null) {
      setState(() => _errorText = 'Please enter the cost (0 if it was free)');
      return;
    }

    final odometer = _odometer;
    if (odometer != null && odometer > kMaxOdometer) {
      setState(() => _errorText = kOdometerTooHigh);
      return;
    }
    final reminderDays = int.tryParse(_reminderDaysController.text);
    final reminderKm = double.tryParse(_reminderKmController.text);

    setState(() => _errorText = null);

    final dateTime = _entryDateTime;

    final entry = MaintenanceEntry(
      id: _isEditing ? widget.entry!.id : null,
      date: dateTime,
      category: _selectedCategory,
      cost: cost,
      odometerReading: odometer,
      note: _noteController.text.isNotEmpty ? _noteController.text : null,
      createdAt: _isEditing ? widget.entry!.createdAt : null,
      reminderDays: reminderDays,
      reminderKm: reminderKm,
    );

    final provider = context.read<BikeProvider>();
    Future<void> write() =>
        _isEditing ? provider.updateMaintenanceEntry(entry) : provider.addMaintenanceEntry(entry);

    await writeAndClose(
      write,
      failureMessage: "Couldn't save. Check that the phone has free space, then try again.",
      onError: (message) => setState(() => _errorText = message),
      successMessage: _isEditing
          ? 'Maintenance updated'
          : '$_selectedCategory saved: ₹${cost.toStringAsFixed(0)}',
    );
  }
}
