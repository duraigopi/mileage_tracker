# RideLog - Bike Tracker App

A Flutter app to track daily bike odometer readings, fuel entries, and maintenance costs with automatic mileage calculation and detailed analytics.

## Features

### Core Tracking
- **Odometer Readings** - Add daily readings with auto-prefix calculation (enter last 4 digits, prefix auto-detected from current odometer)
- **Fuel Entries** - Enter amount paid + petrol rate, liters auto-calculated. Rate remembers last used value. Mark full tanks for accurate mileage
- **Maintenance Logging** - Track service costs with categories (General Service, Oil Change, Air Checkup, Washing, Other)
- **Edit & Delete** - Tap any entry to edit, swipe left to delete with confirmation, and undo a delete

### Home Dashboard
- Current odometer with today's distance
- Distance stats: Today, Week, Month, Total
- Fuel efficiency: This Month + Overall (km/l)
- Fuel cost summary with fuel cost per km
- Maintenance cost breakdown by category
- Service due reminders, using the days and/or km set on each maintenance entry
- Monthly spending chart (last 6 months)
- Recent entries with "View All" link

### Analytics
- **Period Selector** - Week/Month toggle with navigation arrows
- **Distance Tab** - Daily bar chart, ride summary, comparison with previous period (% change)
- **Fuel Tab** - Mileage display (measured from fill-up to fill-up), fuel summary, fill-up history
- **Expenses Tab** - Pie chart (Fuel vs Maintenance), expense summary, all-time totals
- **Insights** - Best day, ride streak, longest streak, avg fuel price

### History
- Filter tabs: All / Odometer / Fuel / Service (with count badges)
- Entries grouped by date with daily distance totals
- Swipe to delete, tap to edit
- Search notes and service categories in every month
- Each entry shows time, reading, notes

### Other Features
- **Dark Mode** - Follows the system theme, or set light/dark in Settings
- **CSV Backup** - Export all entries and settings to a CSV file, and import it by merging or replacing (settings are optional; the fingerprint lock is never changed)
- **App Lock** - Optional fingerprint / device PIN lock
- **Notifications** - Service-due alerts when the app is opened, with a mute toggle
- **Note Suggestions** - Autocomplete from previous notes, filled in automatically by your own rules (entry of the day, weekday, time)
- **Advance Entries** - Record the next day's start (Monday from Friday), optionally together with the evening entry; going away for longer, use the "Going away" button on the Home odometer card to add the entry for your return day
- **Entries & Notes Settings** - Turn each automatic step on or off and set its note and time
- **Duplicate Warning** - Alerts if same reading exists for the same day
- **Auto-fill** - First entry of the day pre-fills previous day's last reading, which can also be added as the day's start automatically
- **Success Feedback** - Green snackbar on every save/update
- **Help Tooltip** - Explains the auto-prefix logic for odometer input

## Mileage Calculation

```
Two or more full tanks marked:
  km between the first and last full tank / liters filled after the first one
Otherwise (estimate):
  km between the first and last fill-up / liters filled before the last one
A month or week counts from the last fill-up before it.
```

## Tech Stack

- **Flutter** (Dart)
- **SQLite** (sqflite) - Local database
- **Provider** - State management
- **fl_chart** - Charts and graphs
- **file_picker** - Saving and opening CSV backups
- **flutter_local_notifications** - Service reminders
- **local_auth** - App lock

## Project Structure

```
lib/
  main.dart                        # App entry, theme, navigation, FAB
  models/
    odometer_entry.dart            # Odometer reading model
    fuel_entry.dart                # Fuel entry model
    maintenance_entry.dart         # Maintenance entry model + categories
  services/
    database_service.dart          # SQLite CRUD operations
    csv_service.dart               # Backup file format (export + import)
    notification_service.dart      # Local notifications
    service_reminder_tracker.dart  # Notifies once per overdue service
  providers/
    bike_provider.dart             # State management + computed analytics
    theme_provider.dart            # Light/dark/system preference
  screens/
    home_screen.dart               # Dashboard
    analytics_screen.dart          # Charts + reports
    history_screen.dart            # Entry list with filters
    settings_screen.dart           # Theme, lock, notifications, backup
  widgets/
    add_odometer_sheet.dart        # Odometer entry form
    add_fuel_sheet.dart            # Fuel entry form
    add_maintenance_sheet.dart     # Maintenance entry form
    advance_entry_notice.dart      # Badge + banner for advance entries
    animated_number.dart           # Count-up number
    scroll_animated.dart           # Animate in on scroll
    tile_card.dart                 # Card for list tiles
    undo_delete.dart               # Offer to undo a delete
  utils/
    app_colors.dart                # Theme-aware color system
    entry_date.dart                # Entry date limits, advance entries
    mileage.dart                   # Mileage from fill-up to fill-up
    note_suggestion.dart           # Note pre-fill rules
    ride_distance.dart             # Distance per entry and per period
    ride_streak.dart               # Current ride streak
```

## Build

```bash
# Debug
flutter run

# Release APK
flutter build apk --release
# Output: build/app/outputs/flutter-apk/app-release.apk

# Install on connected device
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

### Release signing

Release builds use the debug key until `android/key.properties` exists. It is
git-ignored, as is the keystore; keep a private backup of both.

```properties
storeFile=C:/path/to/ridelog.jks
storePassword=...
keyAlias=ridelog
keyPassword=...
```

Android refuses to update an installed app with a build signed by a different
key. Before switching, export a CSV backup, uninstall, install the new build,
then import the backup.

## Version History

| Version | Description |
|---------|-------------|
| v1.0.0  | Initial release with CSV data import |
| v1.1.0  | Removed import logic, production ready |
| v2.1.0  | Automatic entries and notes, settings in backups, full-tank mileage, undo for deletes, notifications when the app opens |
