// Data models for LaundryQ.
//
// These mirror the Firestore collection schema described in the project
// report (Section 3.5 Data Design) 1:1, so this layer can be swapped from
// the in-memory DataService to real `cloud_firestore` documents later
// without changing any screen code.
//
// Each model also carries toMap()/fromMap() so DataService can read and
// write Firestore documents directly (DateTime <-> Firestore Timestamp).

import 'package:cloud_firestore/cloud_firestore.dart';

DateTime? _ts(dynamic v) => v == null ? null : (v as Timestamp).toDate();
dynamic _dt(DateTime? v) => v == null ? null : Timestamp.fromDate(v);

enum UserRole { user, laundryManager, administrator }

enum AccountStatus { pending, approved, rejected }

enum MachineType { washer, dryer }

enum MachineStatus { available, reserved, inUse, disabled }

enum QueueStatus { waiting, active }

enum TurnResponse { none, yes, skip, noResponse }

enum ReportStatus { pending, resolved, rejected }

enum AlarmSound { bell, chime, melody }

String enumName(Object e) => e.toString().split('.').last;

/// Collection: users
class AppUser {
  final String id;
  String name;
  String email;
  UserRole role;
  final DateTime createdAt;

  AppUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toMap() => {
        'name': name,
        'email': email,
        'role': enumName(role),
        'createdAt': _dt(createdAt),
      };

  factory AppUser.fromMap(String id, Map<String, dynamic> map) => AppUser(
        id: id,
        name: map['name'] ?? '',
        email: map['email'] ?? '',
        role: UserRole.values.firstWhere((e) => enumName(e) == map['role'],
            orElse: () => UserRole.user),
        createdAt: _ts(map['createdAt']) ?? DateTime.now(),
      );
}

/// Collection: laundryManagers
class LaundryManagerProfile {
  final String managerId;
  final String userId;
  String contactNumber;
  String supportingDocument;
  AccountStatus accountStatus;

  LaundryManagerProfile({
    required this.managerId,
    required this.userId,
    required this.contactNumber,
    required this.supportingDocument,
    this.accountStatus = AccountStatus.pending,
  });

  Map<String, dynamic> toMap() => {
        'userId': userId,
        'contactNumber': contactNumber,
        'supportingDocument': supportingDocument,
        'accountStatus': enumName(accountStatus),
      };

  factory LaundryManagerProfile.fromMap(String id, Map<String, dynamic> map) =>
      LaundryManagerProfile(
        managerId: id,
        userId: map['userId'] ?? '',
        contactNumber: map['contactNumber'] ?? '',
        supportingDocument: map['supportingDocument'] ?? '',
        accountStatus: AccountStatus.values.firstWhere(
            (e) => enumName(e) == map['accountStatus'],
            orElse: () => AccountStatus.pending),
      );
}

/// Collection: laundromats
class Laundromat {
  final String id;
  final String managerId;
  String name;
  String address;
  double latitude;
  double longitude;
  AccountStatus registrationStatus;
  final DateTime createdAt;

  /// The manager's own cycle lengths (seconds). Users choose from these PLUS
  /// the built-in short ones ([kBuiltInCycleSeconds]); see effectiveCycleOptions.
  List<int> cycleOptionsSeconds;
  int defaultCycleSeconds;

  /// False after the admin decides (approve/reject) until the manager clears
  /// the matching alert. Older documents without the field count as cleared.
  bool statusAcknowledged;

  Laundromat({
    required this.id,
    required this.managerId,
    required this.name,
    required this.address,
    this.latitude = 0,
    this.longitude = 0,
    this.registrationStatus = AccountStatus.pending,
    DateTime? createdAt,
    List<int>? cycleOptionsSeconds,
    int? defaultCycleSeconds,
    this.statusAcknowledged = true,
  })  : createdAt = createdAt ?? DateTime.now(),
        cycleOptionsSeconds =
            List<int>.from(cycleOptionsSeconds ?? kDefaultCycleOptionsSeconds),
        defaultCycleSeconds = defaultCycleSeconds ?? kDefaultCycleSeconds;

  Map<String, dynamic> toMap() => {
        'cycleOptionsSeconds': cycleOptionsSeconds,
        'defaultCycleSeconds': defaultCycleSeconds,
        'statusAcknowledged': statusAcknowledged,
        'managerId': managerId,
        'name': name,
        'address': address,
        'latitude': latitude,
        'longitude': longitude,
        'registrationStatus': enumName(registrationStatus),
        'createdAt': _dt(createdAt),
      };

  factory Laundromat.fromMap(String id, Map<String, dynamic> map) => Laundromat(
        id: id,
        managerId: map['managerId'] ?? '',
        name: map['name'] ?? '',
        address: map['address'] ?? '',
        latitude: (map['latitude'] ?? 0).toDouble(),
        longitude: (map['longitude'] ?? 0).toDouble(),
        registrationStatus: AccountStatus.values.firstWhere(
            (e) => enumName(e) == map['registrationStatus'],
            orElse: () => AccountStatus.pending),
        createdAt: _ts(map['createdAt']) ?? DateTime.now(),
        cycleOptionsSeconds: (map['cycleOptionsSeconds'] as List?)
            ?.map((e) => (e as num).toInt())
            .toList(),
        defaultCycleSeconds: (map['defaultCycleSeconds'] as num?)?.toInt(),
        statusAcknowledged: map['statusAcknowledged'] ?? true,
      );
}

/// Collection: machines
class Machine {
  final String id;
  final String laundromatId;
  String label; // e.g. "Washer 1" - convenience field for UI, not in schema
  MachineType machineType;
  MachineStatus status;
  int defaultTime; // minutes
  final String qrCode;
  DateTime? lastUnlockedAt;

  // Runtime-only fields (would be derived from queues/telemetry in Firestore)
  DateTime? cycleStartedAt;
  // Minutes; may be fractional for sub-minute cycles (20 s = 0.333...).
  double? runningCycleMinutes;
  int flagCount;

  /// True while the running cycle was started with the "demo start" button
  /// (no real current sensor), so the app's own timer ends it.
  bool demoCycle;

  /// Optional per-machine cycle times (the manager's own list, seconds, on top
  /// of the built-ins) and default. Null = use the laundromat's.
  List<int>? cycleOptionsSeconds;
  int? defaultCycleSeconds;

  Machine({
    required this.id,
    required this.laundromatId,
    required this.label,
    required this.machineType,
    this.status = MachineStatus.available,
    this.defaultTime = 40,
    required this.qrCode,
    this.lastUnlockedAt,
    this.cycleStartedAt,
    this.runningCycleMinutes,
    this.flagCount = 0,
    this.demoCycle = false,
    this.cycleOptionsSeconds,
    this.defaultCycleSeconds,
  });

  Map<String, dynamic> toMap() => {
        'laundromatId': laundromatId,
        'label': label,
        'machineType': enumName(machineType),
        'status': enumName(status),
        'defaultTime': defaultTime,
        'qrCode': qrCode,
        'lastUnlockedAt': _dt(lastUnlockedAt),
        'cycleStartedAt': _dt(cycleStartedAt),
        'runningCycleMinutes': runningCycleMinutes,
        'flagCount': flagCount,
        'demoCycle': demoCycle,
        'cycleOptionsSeconds': cycleOptionsSeconds,
        'defaultCycleSeconds': defaultCycleSeconds,
      };

  factory Machine.fromMap(String id, Map<String, dynamic> map) => Machine(
        id: id,
        laundromatId: map['laundromatId'] ?? '',
        label: map['label'] ?? '',
        machineType: MachineType.values.firstWhere(
            (e) => enumName(e) == map['machineType'],
            orElse: () => MachineType.washer),
        status: MachineStatus.values.firstWhere(
            (e) => enumName(e) == map['status'],
            orElse: () => MachineStatus.available),
        defaultTime: map['defaultTime'] ?? 40,
        qrCode: map['qrCode'] ?? '',
        lastUnlockedAt: _ts(map['lastUnlockedAt']),
        cycleStartedAt: _ts(map['cycleStartedAt']),
        runningCycleMinutes: (map['runningCycleMinutes'] as num?)?.toDouble(),
        flagCount: map['flagCount'] ?? 0,
        demoCycle: map['demoCycle'] ?? false,
        cycleOptionsSeconds: (map['cycleOptionsSeconds'] as List?)
            ?.map((e) => (e as num).toInt())
            .toList(),
        defaultCycleSeconds: (map['defaultCycleSeconds'] as num?)?.toInt(),
      );

  /// Seconds remaining in the current cycle, based on ACS712 start timestamp.
  int get remainingSeconds {
    if (status != MachineStatus.inUse ||
        cycleStartedAt == null ||
        runningCycleMinutes == null) {
      return 0;
    }
    final elapsed = DateTime.now().difference(cycleStartedAt!).inSeconds;
    final remaining = (runningCycleMinutes! * 60).round() - elapsed;
    return remaining > 0 ? remaining : 0;
  }

  /// Whole minutes remaining (rounded up) — used for wait estimates/alarms.
  int get remainingMinutes => (remainingSeconds / 60).ceil();

  /// Display text: "45 s" under a minute, otherwise "12 min".
  String get remainingLabel {
    final s = remainingSeconds;
    return s < 60 ? '$s s' : '$remainingMinutes min';
  }
}

/// Collection: queues
class QueueEntry {
  final String id;
  final String machineId;
  final String userId;
  final String userName;
  final DateTime joinedAt;
  int position;
  QueueStatus status;
  // Minutes; may be fractional for sub-minute cycles (20 s = 0.333...).
  double selectedCycleTime;

  /// The same value in whole seconds.
  int get selectedCycleSeconds => (selectedCycleTime * 60).round();
  bool stepBackUsed;
  DateTime? notifiedAt;

  /// When the user pressed "Start Machine" (the 3-minute QR window starts).
  DateTime? startPressedAt;
  DateTime? scannedAt;
  TurnResponse turnResponse;

  /// True when this entry was created while the machine had no existing
  /// queue, so the user can go straight to the "Starting machine" screen
  /// (Figure 31) without a Yes/Skip turn-notification step (Figure 33).
  bool instantAccess;

  /// RLQ-021: whether the "N minutes before your turn" heads-up alarm has
  /// already fired for this entry, so it only fires once per wait.
  bool earlyTurnWarned;

  QueueEntry({
    required this.id,
    required this.machineId,
    required this.userId,
    required this.userName,
    required this.position,
    required this.selectedCycleTime,
    DateTime? joinedAt,
    this.status = QueueStatus.waiting,
    this.stepBackUsed = false,
    this.notifiedAt,
    this.startPressedAt,
    this.scannedAt,
    this.turnResponse = TurnResponse.none,
    this.instantAccess = false,
    this.earlyTurnWarned = false,
  }) : joinedAt = joinedAt ?? DateTime.now();

  Map<String, dynamic> toMap() => {
        'machineId': machineId,
        'userId': userId,
        'userName': userName,
        'joinedAt': _dt(joinedAt),
        'position': position,
        'status': enumName(status),
        'selectedCycleTime': selectedCycleTime,
        'stepBackUsed': stepBackUsed,
        'notifiedAt': _dt(notifiedAt),
        'startPressedAt': _dt(startPressedAt),
        'scannedAt': _dt(scannedAt),
        'turnResponse': enumName(turnResponse),
        'instantAccess': instantAccess,
        'earlyTurnWarned': earlyTurnWarned,
      };

  factory QueueEntry.fromMap(String id, Map<String, dynamic> map) => QueueEntry(
        id: id,
        machineId: map['machineId'] ?? '',
        userId: map['userId'] ?? '',
        userName: map['userName'] ?? '',
        position: map['position'] ?? 1,
        selectedCycleTime: ((map['selectedCycleTime'] ?? 40) as num).toDouble(),
        joinedAt: _ts(map['joinedAt']),
        status: QueueStatus.values.firstWhere(
            (e) => enumName(e) == map['status'],
            orElse: () => QueueStatus.waiting),
        stepBackUsed: map['stepBackUsed'] ?? false,
        notifiedAt: _ts(map['notifiedAt']),
        startPressedAt: _ts(map['startPressedAt']),
        scannedAt: _ts(map['scannedAt']),
        turnResponse: TurnResponse.values.firstWhere(
            (e) => enumName(e) == map['turnResponse'],
            orElse: () => TurnResponse.none),
        instantAccess: map['instantAccess'] ?? false,
        earlyTurnWarned: map['earlyTurnWarned'] ?? false,
      );
}

/// Collection: flagMachine
class FlagMachine {
  final String id;
  final String machineId;
  final String userId;
  final String userName;
  String comment;
  final DateTime createdAt;

  FlagMachine({
    required this.id,
    required this.machineId,
    required this.userId,
    required this.userName,
    this.comment = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toMap() => {
        'machineId': machineId,
        'userId': userId,
        'userName': userName,
        'comment': comment,
        'createdAt': _dt(createdAt),
      };

  factory FlagMachine.fromMap(String id, Map<String, dynamic> map) => FlagMachine(
        id: id,
        machineId: map['machineId'] ?? '',
        userId: map['userId'] ?? '',
        userName: map['userName'] ?? '',
        comment: map['comment'] ?? '',
        createdAt: _ts(map['createdAt']) ?? DateTime.now(),
      );
}

/// Collection: discrepancyReports
class DiscrepancyReport {
  final String id;
  final String userId;
  final String userName;
  final String laundromatId;
  String description;
  ReportStatus status;
  final DateTime createdAt;

  DiscrepancyReport({
    required this.id,
    required this.userId,
    required this.userName,
    required this.laundromatId,
    required this.description,
    this.status = ReportStatus.pending,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toMap() => {
        'userId': userId,
        'userName': userName,
        'laundromatId': laundromatId,
        'description': description,
        'status': enumName(status),
        'createdAt': _dt(createdAt),
      };

  factory DiscrepancyReport.fromMap(String id, Map<String, dynamic> map) =>
      DiscrepancyReport(
        id: id,
        userId: map['userId'] ?? '',
        userName: map['userName'] ?? '',
        laundromatId: map['laundromatId'] ?? '',
        description: map['description'] ?? '',
        status: ReportStatus.values.firstWhere(
            (e) => enumName(e) == map['status'],
            orElse: () => ReportStatus.pending),
        createdAt: _ts(map['createdAt']) ?? DateTime.now(),
      );
}

/// Collection: settings
class UserSettings {
  final String userId;
  bool alarmEnabled; // Turn Alarm
  bool cycleEndAlarmEnabled; // Cycle Ending Alarm (its own switch)
  AlarmSound soundType;
  int beforeTurnAlarm; // minutes
  int cycleEndAlarm; // minutes
  bool queueProgressNotif;

  UserSettings({
    required this.userId,
    this.alarmEnabled = true,
    this.cycleEndAlarmEnabled = true,
    this.soundType = AlarmSound.bell,
    this.beforeTurnAlarm = 3,
    this.cycleEndAlarm = 3,
    this.queueProgressNotif = false,
  });

  Map<String, dynamic> toMap() => {
        'alarmEnabled': alarmEnabled,
        'cycleEndAlarmEnabled': cycleEndAlarmEnabled,
        'soundType': enumName(soundType),
        'beforeTurnAlarm': beforeTurnAlarm,
        'cycleEndAlarm': cycleEndAlarm,
        'queueProgressNotif': queueProgressNotif,
      };

  factory UserSettings.fromMap(String userId, Map<String, dynamic> map) =>
      UserSettings(
        userId: userId,
        alarmEnabled: map['alarmEnabled'] ?? true,
        cycleEndAlarmEnabled:
            map['cycleEndAlarmEnabled'] ?? map['alarmEnabled'] ?? true,
        soundType: AlarmSound.values.firstWhere(
            (e) => enumName(e) == map['soundType'],
            orElse: () => AlarmSound.bell),
        beforeTurnAlarm: map['beforeTurnAlarm'] ?? 3,
        cycleEndAlarm: map['cycleEndAlarm'] ?? 3,
        queueProgressNotif: map['queueProgressNotif'] ?? false,
      );
}


// ---------------------------------------------------------------------
// Cycle-time choices (all values in SECONDS)
// ---------------------------------------------------------------------

/// Always offered at every laundromat (handy for demos and quick tests).
const List<int> kBuiltInCycleSeconds = [30, 60, 5 * 60];

/// The manager's own times a new laundromat starts with: 20, 25 and 30 min.
const List<int> kDefaultCycleOptionsSeconds = [20 * 60, 25 * 60, 30 * 60];
const int kDefaultCycleSeconds = 20 * 60;

/// Built-in times plus the manager's own, sorted and without duplicates.
List<int> effectiveCycleOptions(List<int> managerSeconds) =>
    {...kBuiltInCycleSeconds, ...managerSeconds}.toList()..sort();

/// "20 s", "1 min", "15 min", or "1 min 30 s".
String formatCycle(int seconds) {
  if (seconds < 60) return '$seconds s';
  final m = seconds ~/ 60, s = seconds % 60;
  return s == 0 ? '$m min' : '$m min $s s';
}