import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/bike_provider.dart';
import '../models/odometer_entry.dart';
import '../models/fuel_entry.dart';
import '../models/maintenance_entry.dart';
import '../utils/app_colors.dart';
import '../widgets/tile_card.dart';
import 'settings_screen.dart';
import '../utils/entry_date.dart';
import '../utils/mileage.dart';
import '../widgets/scroll_animated.dart';
import '../widgets/animated_number.dart';
import '../widgets/going_away.dart';
import '../widgets/add_odometer_sheet.dart';
import '../widgets/add_fuel_sheet.dart';
import '../widgets/add_maintenance_sheet.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback? onViewAllHistory;
  const HomeScreen({super.key, this.onViewAllHistory});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _scrollAnimKeys = <GlobalKey<ScrollAnimatedState>>[];

  GlobalKey<ScrollAnimatedState> _getKey(int index) {
    while (_scrollAnimKeys.length <= index) {
      _scrollAnimKeys.add(GlobalKey<ScrollAnimatedState>());
    }
    return _scrollAnimKeys[index];
  }

  Widget _animated(int index, Widget child) {
    return ScrollAnimated(
      key: _getKey(index),
      delay: Duration(milliseconds: index * 80),
      child: child,
    );
  }

  void _onScroll() {
    for (final key in _scrollAnimKeys) {
      key.currentState?.checkVisibility();
    }
    // Trigger all animated widgets visibility checks
    void visitAll(Element element) {
      if (element is StatefulElement) {
        final state = element.state;
        if (state is AnimatedNumberState) {
          state.checkVisibility();
        } else if (state is _AnimatedProgressBarState) {
          state.checkVisibility();
        }
      }
      element.visitChildren(visitAll);
    }
    context.visitChildElements(visitAll);
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<BikeProvider>(
      builder: (context, provider, _) {
        if (provider.isLoading) {
          return const Center(child: CircularProgressIndicator());
        }

        if (provider.allEntriesSorted.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.two_wheeler, size: 72, color: AppColors.of(context).textHint),
                const SizedBox(height: 16),
                Text('Welcome to RideLog',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.of(context).textSecondary)),
                const SizedBox(height: 8),
                Text('Tap + to add your first odometer reading',
                    style: TextStyle(fontSize: 14, color: AppColors.of(context).textHint)),
              ],
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: () => provider.loadData(),
          color: AppColors.of(context).accent,
          child: NotificationListener<ScrollNotification>(
          onNotification: (_) { _onScroll(); return false; },
          child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          children: [
              // Current Odometer Card
              _animated(0, _buildOdometerCard(provider)),
              const SizedBox(height: 16),

              if (provider.shouldRemindBackup) ...[
                _buildBackupReminder(provider),
                const SizedBox(height: 16),
              ],

              // Service Reminders
              if (provider.dueReminders.isNotEmpty) ...[
                _animated(1, Column(
                  children: [
                    for (final reminder in provider.dueReminders) ...[
                      _buildServiceReminder(reminder),
                      const SizedBox(height: 8),
                    ],
                  ],
                )),
                const SizedBox(height: 8),
              ],

              // Today's Summary Card
              _animated(2, _buildTodaySummaryCard(provider)),

              // Distance Stats Grid
              _animated(3, Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSectionHeader('Ride Distance'),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _buildAnimatedStatCard('Today', provider.todayDistance, 'km', Icons.today, const Color(0xFF2196F3)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildAnimatedStatCard('This Week', provider.weekDistance, 'km', Icons.date_range, const Color(0xFF7C4DFF)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _buildAnimatedStatCard('This Month', provider.monthDistance, 'km', Icons.calendar_month, const Color(0xFF00897B)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildAnimatedStatCard('Total', provider.totalDistance, 'km', Icons.route, const Color(0xFFE65100),
                        ),
                      ),
                    ],
                  ),
                ],
              )),
              const SizedBox(height: 24),

              // Fuel Efficiency Section
              _animated(4, Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSectionHeader('Fuel Efficiency'),
                  const SizedBox(height: 12),
                  _buildFuelCard(provider),
                ],
              )),
              const SizedBox(height: 24),

              // Fuel Cost Summary
              _animated(5, Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSectionHeader('Fuel Costs'),
                  const SizedBox(height: 12),
                  _buildCostCard(provider),
                ],
              )),

              // Maintenance Summary
              if (provider.maintenanceEntries.isNotEmpty) ...[
                const SizedBox(height: 24),
                _animated(6, Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSectionHeader('Maintenance'),
                    const SizedBox(height: 12),
                    _buildMaintenanceCard(provider),
                  ],
                )),
              ],

              // Monthly Spending Chart
              const SizedBox(height: 24),
              _animated(7, Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSectionHeader('Monthly Spending'),
                  const SizedBox(height: 12),
                  _buildMonthlySpendingChart(provider),
                ],
              )),
              const SizedBox(height: 24),

              // Recent Entries
              if (provider.allEntriesSorted.isNotEmpty) ...[
                _animated(8, Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _buildSectionHeader('Recent Entries'),
                        if (widget.onViewAllHistory != null)
                          TextButton(
                            onPressed: widget.onViewAllHistory,
                            child: Text('View All', style: TextStyle(fontSize: 13, color: AppColors.of(context).accent)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _buildRecentEntries(provider),
                  ],
                )),
              ],
            ],
        ),
        ),
        );
      },
    );
  }

  Widget _buildTodaySummaryCard(BikeProvider provider) {
    final start = todayStart();
    final end = tomorrowStart();
    final todayEntries = provider.odometerEntries
        .where((e) => !e.date.isBefore(start) && e.date.isBefore(end))
        .toList();

    if (todayEntries.isEmpty) return const SizedBox();

    // Start is where the previous day left off, so this always agrees with
    // the Today distance
    final distance = provider.todayDistance;
    final endReading = todayEntries.map((e) => e.reading).reduce((a, b) => a > b ? a : b);
    final startReading = endReading - distance;

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.of(context).card,
            borderRadius: BorderRadius.circular(16),
            boxShadow: AppColors.of(context).cardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Today's Summary",
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.of(context).textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _buildTodayAnimStat('Start', startReading, Icons.play_arrow_rounded, const Color(0xFF2196F3)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildTodayAnimStat('End', endReading, Icons.stop_rounded, const Color(0xFFE65100)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildTodayAnimStat('Distance', distance, Icons.route, const Color(0xFF1B5E20)),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildTodayAnimStat(String label, double value, IconData icon, Color color) {
    color = AppColors.of(context).ink(color);
    return Column(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(height: 4),
        AnimatedNumber(
          value: value,
          suffix: ' km',
          decimals: 1,
          useCommas: true,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: color),
        ),
        Text(label, style: TextStyle(fontSize: 11, color: AppColors.of(context).textTertiary)),
      ],
    );
  }

  void _openOdometerSheet(BikeProvider provider) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ChangeNotifierProvider.value(
        value: provider,
        child: const AddOdometerSheet(),
      ),
    );
  }

  Widget _buildAnimatedStatCard(String title, double value, String unit, IconData icon, Color color) {
    color = AppColors.of(context).ink(color);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.of(context).card,
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppColors.of(context).cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(height: 12),
          AnimatedNumber(
            value: value,
            suffix: ' $unit',
            decimals: 1,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppColors.of(context).textPrimary),
          ),
          const SizedBox(height: 4),
          Text(title, style: TextStyle(fontSize: 13, color: AppColors.of(context).textTertiary, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: AppColors.of(context).textPrimary,
      ),
    );
  }

  Widget _buildOdometerCard(BikeProvider provider) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1B5E20), Color(0xFF2E7D32)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1B5E20).withValues(alpha: 0.3),
            blurRadius: 15,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.speed, color: Colors.white70, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Current Odometer',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(0xE6FFFFFF),
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  // An advance entry is not a reading taken yet
                  switch (provider.odometerEntries.where((e) => !isAdvanceEntryDate(e.date)).firstOrNull) {
                    final last? => DateFormat('MMM dd').format(last.date),
                    null => '--',
                  },
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: () => _openOdometerSheet(provider),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.add, color: Colors.white, size: 18),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              // Shrinks a reading too long for the card
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      AnimatedNumber(
                        value: provider.currentOdometer,
                        decimals: 1,
                        useCommas: true,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 36,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.only(bottom: 6, left: 4),
                        child: Text(
                          'km',
                          style: TextStyle(
                            color: Color(0xE6FFFFFF),
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const GoingAwayButton(),
            ],
          ),
          if (provider.todayDistance > 0) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.arrow_upward, color: Colors.greenAccent, size: 16),
                const SizedBox(width: 4),
                Flexible(
                  child: AnimatedNumber(
                    value: provider.todayDistance,
                    suffix: ' km today',
                    decimals: 1,
                    style: const TextStyle(color: Colors.greenAccent, fontSize: 13),
                  ),
                ),
              ],
            ),
          ],
          PlannedReturn(onEdit: _editOdometerEntry),
        ],
      ),
    );
  }

  Widget _buildFuelCard(BikeProvider provider) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.of(context).card,
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppColors.of(context).cardShadow,
      ),
      child: Column(
        children: [
          Row(
            children: [
              _buildAnimFuelStat('This Month', provider.currentMonthMileage?.kmPerLiter, ' km/l', Icons.local_gas_station, const Color(0xFFFF6D00)),
              const SizedBox(width: 20),
              _buildAnimFuelStat('Overall', provider.overallMileage?.kmPerLiter, ' km/l', Icons.analytics, const Color(0xFF2196F3)),
            ],
          ),
          const Divider(height: 32),
          () {
            final now = DateTime.now();
            final monthStart = DateTime(now.year, now.month, 1);
            final monthFuel = provider.getLitersForRange(monthStart, now);
            final monthFillUps = provider.getFuelCountForRange(monthStart, now).toDouble();
            return Column(
              children: [
                Row(
                  children: [
                    _buildAnimFuelStat('This Month', monthFuel, ' L', Icons.water_drop, const Color(0xFF00897B)),
                    const SizedBox(width: 20),
                    _buildAnimFuelStat('Total Fuel', provider.totalLiters, ' L', Icons.water_drop, const Color(0xFF0288D1)),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _buildAnimFuelStat('This Month', monthFillUps, ' fill-ups', Icons.ev_station, const Color(0xFF7C4DFF), decimals: 0),
                    const SizedBox(width: 20),
                    _buildAnimFuelStat('Total', provider.fuelEntries.length.toDouble(), ' fill-ups', Icons.ev_station, const Color(0xFF8D6E63), decimals: 0),
                  ],
                ),
              ],
            );
          }(),
          if (provider.fuelEntries.isNotEmpty) ...[
            const Divider(height: 24),
            Row(
              children: [
                Icon(Icons.info_outline, size: 14, color: AppColors.of(context).textHint),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    kMileageNote,
                    style: TextStyle(fontSize: 11, color: AppColors.of(context).textHint, fontStyle: FontStyle.italic),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// A [value] of null means there is not enough data for one.
  Widget _buildAnimFuelStat(String label, double? value, String suffix, IconData icon, Color color, {String prefix = '', int decimals = 1}) {
    color = AppColors.of(context).ink(color);
    return Expanded(
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (value == null)
                  Text('--', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.of(context).textPrimary))
                else
                  AnimatedNumber(
                    value: value,
                    prefix: prefix,
                    suffix: suffix,
                    decimals: decimals,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.of(context).textPrimary),
                  ),
                Text(label, style: TextStyle(fontSize: 11, color: AppColors.of(context).textTertiary)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCostCard(BikeProvider provider) {
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);
    final monthSpent = provider.getFuelSpentForRange(monthStart, now);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.of(context).card,
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppColors.of(context).cardShadow,
      ),
      child: Column(
        children: [
          _buildAnimatedCostRow('This Month', monthSpent, '₹', 0, const Color(0xFFFF6D00), Icons.calendar_month),
          const SizedBox(height: 16),
          _buildAnimatedCostRow('Total Fuel Spent', provider.totalFuelSpent, '₹', 0, const Color(0xFFD32F2F), Icons.account_balance_wallet),
          const SizedBox(height: 16),
          _buildAnimatedCostRow('Fuel cost per km', provider.costPerKm, '₹', 2, const Color(0xFFE65100), Icons.trending_up),
        ],
      ),
    );
  }

  Widget _buildAnimatedCostRow(String label, double? value, String prefix, int decimals, Color color, IconData icon) {
    color = AppColors.of(context).ink(color);
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(width: 14),
        Flexible(
          flex: 3,
          child: Text(label, style: TextStyle(fontSize: 14, color: AppColors.of(context).textSecondary, fontWeight: FontWeight.w500)),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: value == null
                ? Text('--', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color))
                : AnimatedNumber(
                    value: value,
                    prefix: prefix,
                    decimals: decimals,
                    useCommas: true,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildMaintenanceCard(BikeProvider provider) {
    final byCategory = provider.maintenanceCostByCategory;
    final sorted = byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    const categoryColors = <String, Color>{
      'General Service': Color(0xFF1976D2),
      'Oil Change': Color(0xFF6D4C41),
      'Air Checkup': Color(0xFF00897B),
      'Washing': Color(0xFF0288D1),
      'Other': Color(0xFF757575),
    };

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.of(context).card,
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppColors.of(context).cardShadow,
      ),
      child: Column(
        children: [
          _buildAnimatedCostRow('Total Maintenance', provider.totalMaintenanceCost, '₹', 0, const Color(0xFF7B1FA2), Icons.build),
          if (sorted.isNotEmpty) ...[
            const Divider(height: 20),
            ...sorted.map((e) {
              final color = AppColors.of(context).ink(categoryColors[e.key] ?? const Color(0xFF757575));
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 10),
                    Text(e.key, style: TextStyle(fontSize: 13, color: AppColors.of(context).textSecondary)),
                    const Spacer(),
                    AnimatedNumber(
                      value: e.value,
                      prefix: '₹',
                      decimals: 0,
                      useCommas: true,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color),
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildServiceReminder(DueServiceReminder reminder) {
    final days = reminder.daysSince;
    final km = reminder.kmSince;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.of(context).reminderBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.of(context).reminderBorder),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFF6D00).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.warning_amber_rounded, color: AppColors.of(context).reminderText, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${reminder.category} Due', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.of(context).reminderText)),
                const SizedBox(height: 4),
                Text(
                  [
                    'Last done ${daysAgoText(days)}',
                    if (km != null) '${km.toStringAsFixed(0)} km since then',
                  ].join(' • '),
                  style: TextStyle(fontSize: 12, color: AppColors.of(context).textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBackupReminder(BikeProvider provider) {
    return TileCard(
      child: ListTile(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
        leading: Icon(Icons.backup_outlined, color: AppColors.of(context).ink(const Color(0xFFFF6D00))),
        title: const Text('Back up your data', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        subtitle: Text(
          provider.lastBackupAt == null
              ? 'You have no backup yet. Export one from Settings.'
              : 'Your last backup was ${DateFormat('MMM dd, yyyy').format(provider.lastBackupAt!)}.',
          style: TextStyle(fontSize: 12, color: AppColors.of(context).textSecondary),
        ),
        trailing: IconButton(
          icon: const Icon(Icons.close, size: 18),
          tooltip: 'Not now',
          onPressed: provider.dismissBackupReminder,
        ),
      ),
    );
  }

  Widget _buildMonthlySpendingChart(BikeProvider provider) {
    final spending = provider.getMonthlySpending(months: 6);
    final maxVal = spending.values.isEmpty ? 0.0 : spending.values.reduce((a, b) => a > b ? a : b);

    if (maxVal == 0) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.of(context).card,
          borderRadius: BorderRadius.circular(16),
          boxShadow: AppColors.of(context).cardShadow,
        ),
        child: Center(child: Text('No expenses yet', style: TextStyle(color: AppColors.of(context).textHint))),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.of(context).card,
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppColors.of(context).cardShadow,
      ),
      child: Column(
        children: spending.entries.map((e) {
          final ratio = maxVal > 0 ? e.value / maxVal : 0.0;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                SizedBox(width: 36, child: Text(e.key, style: TextStyle(fontSize: 12, color: AppColors.of(context).textSecondary))),
                const SizedBox(width: 8),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: _AnimatedProgressBar(
                      ratio: ratio,
                      color: e.value > 0 ? const Color(0xFFFF6D00) : AppColors.of(context).border,
                      bgColor: AppColors.of(context).progressBg,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 65,
                  child: AnimatedNumber(
                    value: e.value,
                    prefix: '₹',
                    decimals: 0,
                    useCommas: true,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.of(context).textPrimary),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildRecentEntries(BikeProvider provider) {
    final recent = provider.allEntriesSorted.take(5).toList();
    return TileCard(
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: recent.length,
        separatorBuilder: (_, __) => Divider(height: 1, color: AppColors.of(context).divider),
        itemBuilder: (context, index) {
          final entry = recent[index];
          if (entry is OdometerEntry) {
            return _buildOdometerTile(entry);
          } else if (entry is FuelEntry) {
            return _buildFuelTile(entry);
          } else if (entry is MaintenanceEntry) {
            return _buildMaintenanceTile(entry);
          }
          return const SizedBox();
        },
      ),
    );
  }

  void _editOdometerEntry(OdometerEntry entry) {
    final provider = context.read<BikeProvider>();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ChangeNotifierProvider.value(value: provider, child: AddOdometerSheet(entry: entry)),
    );
  }

  void _editFuelEntry(FuelEntry entry) {
    final provider = context.read<BikeProvider>();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ChangeNotifierProvider.value(value: provider, child: AddFuelSheet(entry: entry)),
    );
  }

  void _editMaintenanceEntry(MaintenanceEntry entry) {
    final provider = context.read<BikeProvider>();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ChangeNotifierProvider.value(value: provider, child: AddMaintenanceSheet(entry: entry)),
    );
  }

  /// Date and time of an entry, on two lines when the text is large.
  Widget _entryTime(DateTime date) {
    final large = MediaQuery.textScalerOf(context).scale(10) > 13;
    return Text(
      DateFormat(large ? 'MMM dd\nhh:mm a' : 'MMM dd, hh:mm a').format(date),
      textAlign: TextAlign.end,
      style: TextStyle(fontSize: 11, color: AppColors.of(context).textHint),
    );
  }

  Widget _buildOdometerTile(OdometerEntry entry) {
    return ListTile(
      onTap: () => _editOdometerEntry(entry),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFF2196F3).withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(Icons.speed, color: AppColors.of(context).ink(const Color(0xFF2196F3)), size: 22),
      ),
      title: Text(
        '${NumberFormat('#,##0.0#').format(entry.reading)} km',
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
      subtitle: Text(
        entry.note ?? 'Odometer reading',
        style: TextStyle(fontSize: 12, color: AppColors.of(context).textTertiary),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _entryTime(entry.date),
          const SizedBox(width: 4),
          Icon(Icons.edit_outlined, size: 14, color: AppColors.of(context).textHint),
        ],
      ),
    );
  }

  Widget _buildFuelTile(FuelEntry entry) {
    // Find previous fuel entry for price comparison
    final provider = context.read<BikeProvider>();
    final fuelEntries = provider.fuelEntries; // sorted by date DESC
    final currentIndex = fuelEntries.indexWhere((e) => e.id == entry.id);
    Widget? priceArrow;
    if (currentIndex >= 0 && currentIndex < fuelEntries.length - 1) {
      final prevEntry = fuelEntries[currentIndex + 1];
      final diff = entry.pricePerLiter - prevEntry.pricePerLiter;
      if (diff.abs() > 0.01) {
        priceArrow = Icon(
          diff > 0 ? Icons.arrow_upward : Icons.arrow_downward,
          size: 12,
          color: diff > 0 ? Colors.red.shade400 : Colors.green.shade600,
        );
      }
    }

    return ListTile(
      onTap: () => _editFuelEntry(entry),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFFFF6D00).withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(Icons.local_gas_station, color: AppColors.of(context).ink(const Color(0xFFFF6D00)), size: 22),
      ),
      title: Text(
        '${entry.liters.toStringAsFixed(2)} L  •  ₹${entry.totalCost.toStringAsFixed(0)}',
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
      subtitle: Row(
        children: [
          Flexible(
            child: Text(
              'at ${NumberFormat('#,##0.0#').format(entry.odometerReading)} km',
              style: TextStyle(fontSize: 12, color: AppColors.of(context).textTertiary),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (priceArrow != null) ...[
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                '₹${entry.pricePerLiter.toStringAsFixed(1)}/L',
                style: TextStyle(fontSize: 11, color: AppColors.of(context).textHint),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 2),
            priceArrow,
          ],
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _entryTime(entry.date),
          const SizedBox(width: 4),
          Icon(Icons.edit_outlined, size: 14, color: AppColors.of(context).textHint),
        ],
      ),
    );
  }

  Widget _buildMaintenanceTile(MaintenanceEntry entry) {
    return ListTile(
      onTap: () => _editMaintenanceEntry(entry),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFF7B1FA2).withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(Icons.build, color: AppColors.of(context).ink(const Color(0xFF7B1FA2)), size: 22),
      ),
      title: Text(
        '${entry.category}  •  ₹${entry.cost.toStringAsFixed(0)}',
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
      subtitle: Text(
        entry.note ?? 'Maintenance',
        style: TextStyle(fontSize: 12, color: AppColors.of(context).textTertiary),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _entryTime(entry.date),
          const SizedBox(width: 4),
          Icon(Icons.edit_outlined, size: 14, color: AppColors.of(context).textHint),
        ],
      ),
    );
  }
}

class _AnimatedProgressBar extends StatefulWidget {
  final double ratio;
  final Color color;
  final Color bgColor;

  const _AnimatedProgressBar({
    required this.ratio,
    required this.color,
    required this.bgColor,
  });

  @override
  State<_AnimatedProgressBar> createState() => _AnimatedProgressBarState();
}

class _AnimatedProgressBarState extends State<_AnimatedProgressBar>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _animation = Tween<double>(begin: 0, end: widget.ratio)
        .animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    WidgetsBinding.instance.addPostFrameCallback((_) => checkVisibility());
  }

  @override
  void didUpdateWidget(_AnimatedProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ratio == widget.ratio) return;
    _animation = Tween<double>(begin: _animation.value, end: widget.ratio)
        .animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    if (_started) _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void checkVisibility() {
    if (_started || !mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return;
    final pos = box.localToGlobal(Offset.zero);
    final screen = MediaQuery.of(context).size.height;
    if (pos.dy < screen + 50) {
      _started = true;
      _controller.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (_, __) => LinearProgressIndicator(
        value: _animation.value,
        minHeight: 16,
        backgroundColor: widget.bgColor,
        valueColor: AlwaysStoppedAnimation(widget.color),
      ),
    );
  }
}
