import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import '../models/models.dart';
import 'alarm_service.dart';

/// Firebase-backed data layer for LaundryQ.
///
/// This is the real implementation of the architecture described in
/// Section 3.5 (Data Design) / 3.6 (System Architecture) of the report:
///
///   - Firestore collections  -> users, laundryManagers, laundromats,
///     machines, queues, flagMachine, discrepancyReports, settings
///   - Firebase Realtime Database -> the low-latency `/unlock/{machineId}`
///     node the ESP32 firmware would listen on to close its relay
///   - Firebase Authentication -> email/password sign-in and registration
///
/// Firestore is treated as the source of truth: each collection is mirrored
/// into a local cache list via a live `.snapshots()` listener, and every
/// mutation both updates that local cache immediately (so the UI reacts
/// instantly, matching the prototype's responsiveness) AND writes the same
/// change to Firestore (so it persists and syncs to other devices). Because
/// every screen only ever reads through the getters/methods below — never
/// through Firestore directly — none of the screens needed to change when
/// this replaced the in-memory mock in `data_service_mock.dart`.
///
/// IMPORTANT — before this compiles/runs you must have:
///   1. Created a Firebase project and enabled Authentication (Email/
///      Password), Firestore, and Realtime Database (see README.md).
///   2. Run `flutterfire configure` so `lib/firebase_options.dart` exists.
///   3. Called `Firebase.initializeApp(...)` in `main()` (already wired up
///      — see the comment block at the top of lib/main.dart).
///
/// The cycle-completion / 5-minute-no-response timeout logic in [_tick] is
/// simulated client-side here because there's no real ESP32 + Cloud
/// Function wired up in this project. In a production deployment that
/// logic belongs in a Cloud Function triggered by the ESP32's Realtime
/// Database writes, not in the Flutter app.
class DataService extends ChangeNotifier {
  /// Stage 1: "Are you coming?" must be answered within this (else = Skip).
  static const answerWindow = Duration(minutes: 2, seconds: 30);

  /// Stage 2: from the moment the turn notification arrives until the person
  /// presses Start Machine. One clock, so answering Yes doesn't restart it.
  static const turnResponseTimeout = Duration(minutes: 5);

  /// Stage 3: after pressing Start Machine, time to scan the machine's QR code.
  static const scanWindow = Duration(minutes: 3);

  /// Stage 4: after scanning, time to flip the machine's START switch.
  static const startWindow = Duration(minutes: 2);

  /// RLQ-015/016: whether a machine's "cycle finished" moment is decided
  /// by the app's own countdown (true — the default, for running/testing
  /// the app with no physical ESP32 connected), or purely by real ACS712
  /// current-sensor readings bridged in from Realtime Database (false).
  ///
  /// A user's selected cycle time is only ever a PLAN they picked when
  /// joining the queue — real washing machines run their own fixed
  /// program and can finish earlier, later, or pause partway through
  /// (e.g. between rinse and spin), so it must never be the thing that
  /// actually decides a machine is done. Once your ESP32 is built and
  /// flashed with firmware/laundryq_esp32/laundryq_esp32.ino, set this to
  /// false so only real sensor data (relayed through
  /// `machines/{id}/sensorOn` in Realtime Database — see that file's
  /// comments) ends a cycle; leave it true for demoing/testing the app on
  /// its own without any hardware.
  static const bool simulateHardware = false;

  final _authInstance = fb_auth.FirebaseAuth.instance;
  final _db = FirebaseFirestore.instance;
  final _rtdb = FirebaseDatabase.instance;

  CollectionReference<Map<String, dynamic>> get _usersCol => _db.collection('users');
  CollectionReference<Map<String, dynamic>> get _managersCol =>
      _db.collection('laundryManagers');
  CollectionReference<Map<String, dynamic>> get _laundromatsCol =>
      _db.collection('laundromats');
  CollectionReference<Map<String, dynamic>> get _machinesCol =>
      _db.collection('machines');
  CollectionReference<Map<String, dynamic>> get _queuesCol => _db.collection('queues');
  CollectionReference<Map<String, dynamic>> get _flagsCol =>
      _db.collection('flagMachine');
  CollectionReference<Map<String, dynamic>> get _reportsCol =>
      _db.collection('discrepancyReports');
  CollectionReference<Map<String, dynamic>> get _settingsCol =>
      _db.collection('settings');

  // ---------------------------------------------------------------------
  // Local cache, kept in sync with Firestore via the listeners below.
  // Every screen reads exclusively through these + the getters further
  // down, exactly like the in-memory mock.
  // ---------------------------------------------------------------------
  final List<AppUser> _users = [];
  final List<LaundryManagerProfile> _managers = [];
  final List<Laundromat> _laundromats = [];
  final List<Machine> _machines = [];
  final List<QueueEntry> _queues = [];
  final List<FlagMachine> _flags = [];
  final List<DiscrepancyReport> _reports = [];
  final Map<String, UserSettings> _settings = {};

  AppUser? currentUser;

  /// False until Firebase Auth has reported the first sign-in state, so the
  /// UI can show a spinner instead of flashing the landing page on reload.
  bool authResolved = false;
  /// In-app pop-up notifications, targeted per recipient (not broadcast to
  /// everyone). The User role's shell surfaces these as a SnackBar the
  /// instant they arrive, rather than a dedicated notifications screen.
  final List<_UserNotif> _inbox = [];

  Timer? _clock;
  final List<StreamSubscription> _subs = [];
  // Listeners that need a signed-in user (see _listenToSignedInCollections).
  final List<StreamSubscription> _authSubs = [];
  bool _ready = false;
  final _alarm = AlarmService();
  // Tracks which machines' "cycle ending soon" alarm has already fired for
  // the current cycle, so it only fires once — cleared whenever a new
  // cycle starts (see _startCycle).
  final Set<String> _cycleEndWarned = {};

  DataService() {
    _authInstance.authStateChanges().listen(_onAuthChanged);
    // Simulates the ESP32 -> Realtime DB -> Cloud Function loop that would
    // report cycle completion in a real deployment (see class doc above).
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _clock?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _cancelAuthSubs();
    _alarm.dispose();
    super.dispose();
  }

  /// Laundromats and machines. Attached after sign-in too, so the app works
  /// whether the deployed Firestore rules make these public or signed-in only.
  void _listenToPublicCollections() {
    _authSubs.add(_laundromatsCol.snapshots().listen((snap) {
      _laundromats
        ..clear()
        ..addAll(snap.docs.map((d) => Laundromat.fromMap(d.id, d.data())));
      notifyListeners();
    }, onError: _onListenError));
    _authSubs.add(_machinesCol.snapshots().listen((snap) {
      _machines
        ..clear()
        ..addAll(snap.docs.map((d) => Machine.fromMap(d.id, d.data())));
      notifyListeners();
    }, onError: _onListenError));

    _ready = true;
  }

  /// Collections whose rules require a signed-in user. Attached AFTER sign-in
  /// (and dropped on sign-out): a Firestore listener that gets
  /// permission-denied is terminated for good, so attaching these in the
  /// constructor (while still signed out) left them dead until a refresh.
  void _listenToSignedInCollections(String uid) {
    _cancelAuthSubs();
    _listenToPublicCollections();
    _authSubs.add(_usersCol.snapshots().listen((snap) {
      _users
        ..clear()
        ..addAll(snap.docs.map((d) => AppUser.fromMap(d.id, d.data())));
      notifyListeners();
    }, onError: _onListenError));
    _authSubs.add(_managersCol.snapshots().listen((snap) {
      _managers
        ..clear()
        ..addAll(
            snap.docs.map((d) => LaundryManagerProfile.fromMap(d.id, d.data())));
      notifyListeners();
    }, onError: _onListenError));
    if (!simulateHardware) {
      // Bridges real ACS712 sensor data into the app's Firestore-based
      // state. The ESP32 firmware only ever touches Realtime Database
      // (simple, robust, well-supported on ESP32) — it writes
      // `machines/{id}/sensorOn` (true while real current is detected,
      // false once it drops and stays low past its debounce window). This
      // app, which already has an authenticated Firestore session, is
      // what turns that into the actual Firestore status change and
      // queue cleanup, rather than asking the ESP32 to deal with
      // Firestore's more complex REST format directly.
      _authSubs.add(_rtdb.ref('machines').onValue.listen((event) {
        final raw = event.snapshot.value;
        if (raw is! Map) return;
        raw.forEach((key, value) {
          if (value is! Map) return;
          final sensorOn = value['sensorOn'] == true;
          final timedOut = value['unlockTimedOut'] == true;
          final machineId = key.toString();
          final m = _machines.where((mm) => mm.id == machineId).firstOrNull;
          if (m == null) {
            debugPrint('[sensor] RTDB machine "$machineId" does not match any '
                'Firestore machine id (check MACHINE_ID in secrets.h)');
            return;
          }
          debugPrint('[sensor] ${m.label}: sensorOn=$sensorOn '
              'status=${m.status.name} timedOut=$timedOut');

          if (sensorOn &&
              m.status != MachineStatus.inUse &&
              m.status != MachineStatus.disabled) {
            // RLQ-015: real current detected -> machine is now In Use and the
            // cycle timer starts from this moment (not from the QR scan).
            final entry = _queues
                .where((q) =>
                    q.machineId == m.id &&
                    q.status == QueueStatus.active &&
                    q.scannedAt != null)
                .firstOrNull;
            if (entry != null) {
              _startCycle(m, entry.selectedCycleSeconds);
              _machinesCol.doc(m.id).update({
                'status': enumName(m.status),
                'cycleStartedAt': Timestamp.fromDate(m.cycleStartedAt!),
                'runningCycleMinutes': m.runningCycleMinutes,
              });
              notifyListeners();
            }
          } else if (!sensorOn &&
              m.status == MachineStatus.inUse &&
              !m.demoCycle) {
            // RLQ-016: real current dropped -> cycle finished. This, not the
            // user's declared time, decides that the machine is done.
            m.status = MachineStatus.available;
            m.cycleStartedAt = null;
            m.runningCycleMinutes = null;
            _machinesCol.doc(machineId).update({
              'status': enumName(m.status),
              'cycleStartedAt': null,
              'runningCycleMinutes': null,
            });
            _cleanupFinishedCycle(m);
          }

          if (timedOut) _handleUnlockTimeout(m);
        });
      }, onError: _onListenError));
    }
    _authSubs.add(_queuesCol.snapshots().listen((snap) {
      _queues
        ..clear()
        ..addAll(snap.docs.map((d) => QueueEntry.fromMap(d.id, d.data())));
      notifyListeners();
    }, onError: _onListenError));
    _authSubs.add(_flagsCol.snapshots().listen((snap) {
      _flags
        ..clear()
        ..addAll(snap.docs.map((d) => FlagMachine.fromMap(d.id, d.data())));
      notifyListeners();
    }, onError: _onListenError));
    _authSubs.add(_reportsCol.snapshots().listen((snap) {
      _reports
        ..clear()
        ..addAll(snap.docs.map((d) => DiscrepancyReport.fromMap(d.id, d.data())));
      notifyListeners();
    }, onError: _onListenError));
    // settings: rules only allow reading your OWN doc, so a whole-collection
    // query would always be denied. Listen to just settings/{uid}.
    _authSubs.add(_settingsCol.doc(uid).snapshots().listen((d) {
      final data = d.data();
      if (d.exists && data != null) {
        _settings[d.id] = UserSettings.fromMap(d.id, data);
      }
      notifyListeners();
    }, onError: _onListenError));
  }

  void _cancelAuthSubs() {
    for (final s in _authSubs) {
      s.cancel();
    }
    _authSubs.clear();
  }

  void _onListenError(Object error, [StackTrace? stack]) {
    debugPrint('DataService listener error: $error');
  }

  Future<void> _onAuthChanged(fb_auth.User? fbUser) async {
    if (fbUser == null) {
      _cancelAuthSubs();
      _laundromats.clear();
      _machines.clear();
      _users.clear();
      _managers.clear();
      _queues.clear();
      _flags.clear();
      _reports.clear();
      _settings.clear();
      currentUser = null;
      authResolved = true;
      notifyListeners();
      return;
    }
    _listenToSignedInCollections(fbUser.uid);
    // Wait briefly for the users/{uid} doc to arrive via the snapshot
    // listener above (it may not have synced yet right after sign-in).
    AppUser? match = _users.where((u) => u.id == fbUser.uid).firstOrNull;
    if (match == null) {
      try {
        final doc = await _usersCol.doc(fbUser.uid).get();
        if (doc.exists) match = AppUser.fromMap(doc.id, doc.data()!);
      } catch (e) {
        debugPrint('Could not load user profile: $e');
      }
    }
    currentUser = match;
    authResolved = true;
    notifyListeners();
  }

  void _notify(String userId, String message) {
    _inbox.add(_UserNotif(userId: userId, message: message));
    if (_inbox.length > 200) _inbox.removeAt(0);
  }

  /// The message currently "ringing" on this device — non-null means the
  /// alarm sound is looping and a dismiss banner should be shown. Only
  /// ever set for the person actually signed into this device.
  String? ringingMessage;

  /// RLQ-021/022: plays the user's chosen alarm sound once (no repeat —
  /// see AlarmService), but only on the device that user is actually
  /// signed into, and only if they haven't turned alarms off in Settings.
  /// The dismiss banner itself stays up — independent of whether the
  /// audio is still playing — until [dismissAlarm] is called or the
  /// triggering event is resolved by the user's own action (scanning in,
  /// responding Yes/Skip).
  void _ring(String userId, String message, {bool cycleEnd = false}) {
    if (currentUser?.id != userId) return;
    final s = settingsFor(userId);
    ringingMessage = message;
    notifyListeners();
    // Turn Alarm and Cycle Ending Alarm have their own switches.
    if (cycleEnd ? s.cycleEndAlarmEnabled : s.alarmEnabled) {
      _alarm.play(s.soundType);
    }
  }

  /// Called by the "Dismiss" button on the ringing-alarm banner.
  void dismissAlarm() {
    ringingMessage = null;
    _alarm.stop();
    notifyListeners();
  }

  /// Stops the alarm if it was ringing for this user, without requiring
  /// them to tap Dismiss — used when their own action already resolves
  /// whatever the alarm was about (scanned in, responded Yes/Skip, ...).
  void _stopRingingFor(String userId) {
    if (currentUser?.id == userId && ringingMessage != null) {
      dismissAlarm();
    }
  }

  /// Pop-up notifications waiting for this user, oldest first. The caller
  /// (the User role's shell) should call [acknowledgeNotifications] right
  /// after showing them so they aren't shown twice.
  List<String> notificationsFor(String userId) =>
      _inbox.where((n) => n.userId == userId).map((n) => n.message).toList();

  void acknowledgeNotifications(String userId) {
    _inbox.removeWhere((n) => n.userId == userId);
  }

  String _newId(CollectionReference<Map<String, dynamic>> col) => col.doc().id;

  // ---------------------------------------------------------------------
  // 1. Manage Users — RLQ-001, RLQ-002, RLQ-003
  // ---------------------------------------------------------------------
  String? loginError;

  Future<bool> login(String email, String password) async {
    loginError = null;
    try {
      final cred = await _authInstance.signInWithEmailAndPassword(
          email: email.trim(), password: password);
      final uid = cred.user!.uid;

      var user = _users.where((u) => u.id == uid).firstOrNull;
      user ??= await _fetchUser(uid);
      if (user == null) {
        loginError = 'Account record not found. Contact support.';
        await _authInstance.signOut();
        return false;
      }

      if (user.role == UserRole.laundryManager) {
        final profile = _managers.where((m) => m.userId == uid).firstOrNull;
        if (profile != null && profile.accountStatus != AccountStatus.approved) {
          loginError =
              'Your Laundry Manager account is ${enumName(profile.accountStatus)}. '
              'Please wait for Administrator approval.';
          await _authInstance.signOut();
          return false;
        }
      }

      currentUser = user;
      notifyListeners();
      return true;
    } on fb_auth.FirebaseAuthException catch (e) {
      loginError = e.message ?? 'Login failed (${e.code}).';
      notifyListeners();
      return false;
    }
  }

  Future<AppUser?> _fetchUser(String uid) async {
    final doc = await _usersCol.doc(uid).get();
    return doc.exists ? AppUser.fromMap(doc.id, doc.data()!) : null;
  }

  Future<void> logout() async {
    await _authInstance.signOut();
    currentUser = null;
    notifyListeners();
  }

  /// RLQ-001: register as a normal user — immediate access.
  Future<AppUser?> registerUser({
    required String name,
    required String email,
    required String password,
  }) async {
    loginError = null;
    try {
      final cred = await _authInstance.createUserWithEmailAndPassword(
          email: email.trim(), password: password);
      final uid = cred.user!.uid;
      final user = AppUser(id: uid, name: name, email: email, role: UserRole.user);
      await _usersCol.doc(uid).set(user.toMap());
      await _settingsCol.doc(uid).set(UserSettings(userId: uid).toMap());
      _users.add(user);
      _settings[uid] = UserSettings(userId: uid);
      currentUser = user;
      notifyListeners();
      return user;
    } on fb_auth.FirebaseAuthException catch (e) {
      loginError = e.message ?? 'Registration failed (${e.code}).';
      notifyListeners();
      return null;
    }
  }

  /// RLQ-002 / RLQ-003: combined Laundry Manager + first laundromat
  /// registration. Both records are created together, "Pending Approval".
  Future<bool> registerManagerWithLaundromat({
    required String name,
    required String email,
    required String password,
    required String contactNumber,
    required String supportingDocument,
    Uint8List? documentBytes,
    String documentMime = 'application/pdf',
    required String laundromatName,
    required String address,
    required double latitude,
    required double longitude,
    required int washerCount,
    required int dryerCount,
    required int defaultCycleTime,
    List<int>? cycleOptionsSeconds,
    int? defaultCycleSeconds,
  }) async {
    loginError = null;
    try {
      final cred = await _authInstance.createUserWithEmailAndPassword(
          email: email.trim(), password: password);
      final uid = cred.user!.uid;

      final user =
          AppUser(id: uid, name: name, email: email, role: UserRole.laundryManager);
      final managerId = _newId(_managersCol);
      final profile = LaundryManagerProfile(
        managerId: managerId,
        userId: uid,
        contactNumber: contactNumber,
        supportingDocument: supportingDocument,
        accountStatus: AccountStatus.pending,
      );
      final laundromatId = _newId(_laundromatsCol);
      final laundromat = Laundromat(
        id: laundromatId,
        managerId: managerId,
        name: laundromatName,
        address: address,
        latitude: latitude,
        longitude: longitude,
        registrationStatus: AccountStatus.pending,
        cycleOptionsSeconds: cycleOptionsSeconds,
        defaultCycleSeconds: defaultCycleSeconds,
      );

      final batch = _db.batch();
      batch.set(_usersCol.doc(uid), user.toMap());
      batch.set(_managersCol.doc(managerId), profile.toMap());
      batch.set(_laundromatsCol.doc(laundromatId), laundromat.toMap());
      if (documentBytes != null) {
        // The image itself, kept in its own small document (Firestore limit
        // ~1 MB per document, so the sign-up form caps the file size).
        batch.set(_docsCol.doc(managerId), {
          'fileName': supportingDocument,
          'mimeType': documentMime,
          'sizeBytes': documentBytes.length,
          'data': base64Encode(documentBytes),
          'uploadedAt': Timestamp.now(),
        });
      }

      final newMachines = <Machine>[];
      for (var i = 1; i <= washerCount; i++) {
        final id = _newId(_machinesCol);
        final m = Machine(
          id: id,
          laundromatId: laundromatId,
          label: 'Washer $i',
          machineType: MachineType.washer,
          qrCode: 'QR-$laundromatId-W$i',
          defaultTime: defaultCycleTime,
          status: MachineStatus.disabled,
        );
        batch.set(_machinesCol.doc(id), m.toMap());
        newMachines.add(m);
      }
      for (var i = 1; i <= dryerCount; i++) {
        final id = _newId(_machinesCol);
        final m = Machine(
          id: id,
          laundromatId: laundromatId,
          label: 'Dryer $i',
          machineType: MachineType.dryer,
          qrCode: 'QR-$laundromatId-D$i',
          defaultTime: defaultCycleTime,
          status: MachineStatus.disabled,
        );
        batch.set(_machinesCol.doc(id), m.toMap());
        newMachines.add(m);
      }
      await batch.commit();
      await _authInstance.signOut();

      _users.add(user);
      _managers.add(profile);
      _laundromats.add(laundromat);
      _machines.addAll(newMachines);
      _notify(uid, 'Registration submitted for Administrator review.');
      notifyListeners();
      return true;
    } on fb_auth.FirebaseAuthException catch (e) {
      loginError = e.message ?? 'Registration failed (${e.code}).';
      notifyListeners();
      return false;
    }
  }

  /// Laundry Manager registers an *additional* laundromat after approval.
  Future<void> registerAdditionalLaundromat({
    required String managerId,
    required String laundromatName,
    required String address,
    required double latitude,
    required double longitude,
    required int washerCount,
    required int dryerCount,
    required int defaultCycleTime,
    List<int>? cycleOptionsSeconds,
    int? defaultCycleSeconds,
  }) async {
    final laundromatId = _newId(_laundromatsCol);
    final laundromat = Laundromat(
      id: laundromatId,
      managerId: managerId,
      name: laundromatName,
      address: address,
      latitude: latitude,
      longitude: longitude,
      registrationStatus: AccountStatus.pending,
      cycleOptionsSeconds: cycleOptionsSeconds,
      defaultCycleSeconds: defaultCycleSeconds,
    );
    final batch = _db.batch();
    batch.set(_laundromatsCol.doc(laundromatId), laundromat.toMap());

    final newMachines = <Machine>[];
    for (var i = 1; i <= washerCount; i++) {
      final id = _newId(_machinesCol);
      final m = Machine(
        id: id,
        laundromatId: laundromatId,
        label: 'Washer $i',
        machineType: MachineType.washer,
        qrCode: 'QR-$laundromatId-W$i',
        defaultTime: defaultCycleTime,
        status: MachineStatus.disabled,
      );
      batch.set(_machinesCol.doc(id), m.toMap());
      newMachines.add(m);
    }
    for (var i = 1; i <= dryerCount; i++) {
      final id = _newId(_machinesCol);
      final m = Machine(
        id: id,
        laundromatId: laundromatId,
        label: 'Dryer $i',
        machineType: MachineType.dryer,
        qrCode: 'QR-$laundromatId-D$i',
        defaultTime: defaultCycleTime,
        status: MachineStatus.disabled,
      );
      batch.set(_machinesCol.doc(id), m.toMap());
      newMachines.add(m);
    }
    await batch.commit();
    // No manual local add here: the live Firestore listeners already bring
    // the new laundromat and machines in. Adding them as well made every one
    // show up twice until the next login.
  }

  // ---------------------------------------------------------------------
  // 3. Administrator Approval System — RLQ-003, RLQ-005
  // ---------------------------------------------------------------------
  List<LaundryManagerProfile> get pendingManagers =>
      _managers.where((m) => m.accountStatus == AccountStatus.pending).toList();

  List<Laundromat> get pendingLaundromats => _laundromats
      .where((l) => l.registrationStatus == AccountStatus.pending)
      .toList();

  AppUser userFor(String userId) => _users.firstWhere(
        (u) => u.id == userId,
        orElse: () => AppUser(
          id: userId,
          name: '(loading…)',
          email: '',
          role: UserRole.user,
        ),
      );

  String managerIdForUser(String userId) => _managers
      .firstWhere((m) => m.userId == userId, orElse: () => LaundryManagerProfile(
            managerId: '',
            userId: userId,
            contactNumber: '',
            supportingDocument: '',
          ))
      .managerId;

  void decideManager(String managerId, bool approve) {
    final m = _managers.firstWhere((e) => e.managerId == managerId);
    m.accountStatus = approve ? AccountStatus.approved : AccountStatus.rejected;
    notifyListeners();
    _managersCol.doc(managerId).update({'accountStatus': enumName(m.accountStatus)});
  }

  void decideLaundromat(String laundromatId, bool approve) {
    final l = _laundromats.firstWhere((e) => e.id == laundromatId);
    l.registrationStatus = approve ? AccountStatus.approved : AccountStatus.rejected;
    l.statusAcknowledged = false; // the manager gets an alert until cleared
    final batch = _db.batch();
    batch.update(_laundromatsCol.doc(laundromatId), {
      'registrationStatus': enumName(l.registrationStatus),
      'statusAcknowledged': false,
    });
    if (approve) {
      for (final m in _machines.where((m) => m.laundromatId == laundromatId)) {
        m.status = MachineStatus.available;
        batch.update(_machinesCol.doc(m.id), {'status': enumName(m.status)});
      }
    }
    notifyListeners();
    batch.commit();
  }

  // ---------------------------------------------------------------------
  // 4/5. Laundromat search + real-time machine status — RLQ-006..RLQ-008
  // ---------------------------------------------------------------------
  List<Laundromat> searchLaundromats(String query) {
    final approved =
        _laundromats.where((l) => l.registrationStatus == AccountStatus.approved);
    if (query.trim().isEmpty) return approved.toList();
    final q = query.toLowerCase();
    return approved
        .where((l) =>
            l.name.toLowerCase().contains(q) || l.address.toLowerCase().contains(q))
        .toList();
  }

  /// Machines sorted numerically by the trailing number in their label
  /// ("Washer 2" before "Washer 10"), not raw/arbitrary Firestore order.
  List<Machine> machinesFor(String laundromatId) {
    final list = _machines.where((m) => m.laundromatId == laundromatId).toList();
    int numberOf(String label) =>
        int.tryParse(RegExp(r'\d+$').stringMatch(label) ?? '') ?? 0;
    list.sort((a, b) {
      final typeCompare = enumName(a.machineType).compareTo(enumName(b.machineType));
      if (typeCompare != 0) return typeCompare;
      return numberOf(a.label).compareTo(numberOf(b.label));
    });
    return list;
  }

  Machine machine(String machineId) => _machines.firstWhere((m) => m.id == machineId);

  /// Cycle times the manager allows at this machine's laundromat.
  bool _hasOwnTimes(Machine m) =>
      m.cycleOptionsSeconds != null && m.cycleOptionsSeconds!.isNotEmpty;

  Machine? _firstOfType(Machine m) => machinesFor(m.laundromatId)
      .where((x) => x.machineType == m.machineType)
      .firstOrNull;

  /// True for the first washer / first dryer of a laundromat: the one the
  /// other machines of that type copy their times from.
  bool isFirstOfType(String machineId) {
    final m = machine(machineId);
    return _firstOfType(m)?.id == m.id;
  }

  String firstOfTypeLabel(String machineId) =>
      _firstOfType(machine(machineId))?.label ?? '';

  /// Whose times does this machine use? Its own if it has any, otherwise the
  /// first machine of the same type (if that one has its own), otherwise
  /// itself (meaning: the starting times set at registration).
  Machine _timesSource(Machine m) {
    if (_hasOwnTimes(m)) return m;
    final first = _firstOfType(m);
    if (first != null && first.id != m.id && _hasOwnTimes(first)) return first;
    return m;
  }

  /// The manager's own times (without the built-ins) currently in effect.
  List<int> effectiveCustomFor(String machineId) {
    final m = machine(machineId);
    final src = _timesSource(m);
    final l = _laundromats.where((x) => x.id == m.laundromatId).firstOrNull;
    return _hasOwnTimes(src)
        ? src.cycleOptionsSeconds!
        : (l?.cycleOptionsSeconds ?? kDefaultCycleOptionsSeconds);
  }

  /// Cycle times offered on this machine (built-in 30 s / 1 min / 5 min are
  /// always included).
  List<int> cycleOptionsFor(String machineId) =>
      effectiveCycleOptions(effectiveCustomFor(machineId));

  int defaultCycleSecondsFor(String machineId) {
    final m = machine(machineId);
    final src = _timesSource(m);
    final l = _laundromats.where((x) => x.id == m.laundromatId).firstOrNull;
    final options = cycleOptionsFor(machineId);
    final d = (_hasOwnTimes(src) ? src.defaultCycleSeconds : l?.defaultCycleSeconds) ??
        kDefaultCycleSeconds;
    return options.contains(d) ? d : options.first;
  }

  /// One-line description for the manager's list.
  String machineTimesLabel(String machineId) {
    final m = machine(machineId);
    final src = _timesSource(m);
    final def = formatCycle(defaultCycleSecondsFor(machineId));
    if (_hasOwnTimes(m)) return 'Own times · default $def';
    if (src.id != m.id) return 'Same as ${src.label} · default $def';
    return 'Starting times · default $def';
  }

  /// Does this machine have its own times (true) or follow the first machine?
  bool machineHasOwnTimes(String machineId) => _hasOwnTimes(machine(machineId));

  /// Manager: give one machine its own cycle times, or pass null to make it
  /// follow the first machine of its type again.
  void updateMachineCycleOptions(
      String machineId, List<int>? managerSeconds, int? defaultSeconds) {
    final m = machine(machineId);
    if (managerSeconds == null) {
      m.cycleOptionsSeconds = null;
      m.defaultCycleSeconds = null;
    } else {
      final custom = managerSeconds
          .where((s) => s > 0 && !kBuiltInCycleSeconds.contains(s))
          .toSet()
          .toList()
        ..sort();
      final all = effectiveCycleOptions(custom);
      m.cycleOptionsSeconds = custom;
      m.defaultCycleSeconds = (defaultSeconds != null && all.contains(defaultSeconds))
          ? defaultSeconds
          : all.first;
    }
    notifyListeners();
    _machinesCol.doc(machineId).update({
      'cycleOptionsSeconds': m.cycleOptionsSeconds,
      'defaultCycleSeconds': m.defaultCycleSeconds,
    });
  }

  // ---- Supporting document (stored in Firestore, no Firebase Storage) ----
  CollectionReference<Map<String, dynamic>> get _docsCol =>
      _db.collection('supportingDocuments');

  /// Admin: load the PDF a manager uploaded at registration.
  Future<SupportingDocumentFile?> fetchSupportingDocument(String managerId) async {
    final snap = await _docsCol.doc(managerId).get();
    final data = snap.data();
    if (data == null || data['data'] == null) return null;
    return SupportingDocumentFile(
      fileName: data['fileName'] ?? 'document',
      mimeType: data['mimeType'] ?? 'application/pdf',
      bytes: base64Decode(data['data'] as String),
    );
  }

  /// Manager: set the laundromat's own cycle times (seconds; the built-in
  /// 30 s / 1 min / 5 min are always offered on top) and the pre-selected one.
  void updateCycleOptions(
      String laundromatId, List<int> managerSeconds, int defaultSeconds) {
    final l = _laundromats.firstWhere((x) => x.id == laundromatId);
    final custom = managerSeconds
        .where((s) => s > 0 && !kBuiltInCycleSeconds.contains(s))
        .toSet()
        .toList()
      ..sort();
    l.cycleOptionsSeconds = custom;
    final all = effectiveCycleOptions(custom);
    l.defaultCycleSeconds =
        all.contains(defaultSeconds) ? defaultSeconds : all.first;
    notifyListeners();
    _laundromatsCol.doc(laundromatId).update({
      'cycleOptionsSeconds': l.cycleOptionsSeconds,
      'defaultCycleSeconds': l.defaultCycleSeconds,
    });
  }

  Laundromat laundromatFor(String id) => _laundromats.firstWhere((l) => l.id == id);

  List<Laundromat> laundromatsForManager(String managerId) =>
      _laundromats.where((l) => l.managerId == managerId).toList();

  /// Only approved laundromats appear in a manager's home and pickers.
  List<Laundromat> approvedLaundromatsForManager(String managerId) =>
      _laundromats
          .where((l) =>
              l.managerId == managerId &&
              l.registrationStatus == AccountStatus.approved)
          .toList();

  /// Manager alerts about their registrations: still waiting for a decision,
  /// or decided and not cleared yet.
  List<Laundromat> registrationAlertsFor(String managerId) => _laundromats
      .where((l) =>
          l.managerId == managerId &&
          (l.registrationStatus == AccountStatus.pending ||
              !l.statusAcknowledged))
      .toList();

  void acknowledgeLaundromatStatus(String laundromatId) {
    final l = _laundromats.firstWhere((x) => x.id == laundromatId);
    l.statusAcknowledged = true;
    notifyListeners();
    _laundromatsCol.doc(laundromatId).update({'statusAcknowledged': true});
  }

  LaundryManagerProfile managerProfile(String managerId) =>
      _managers.firstWhere((m) => m.managerId == managerId);

  /// All of one user's machine reports / discrepancy reports (newest first).
  List<FlagMachine> myFlags(String userId) =>
      _flags.where((f) => f.userId == userId).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<DiscrepancyReport> reportsByUser(String userId) =>
      _reports.where((r) => r.userId == userId).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  int machineCount(String laundromatId, MachineType type) => _machines
      .where((m) => m.laundromatId == laundromatId && m.machineType == type)
      .length;

  static int _labelNumber(String label) =>
      int.tryParse(RegExp(r'\d+$').stringMatch(label) ?? '') ?? 0;

  /// Manager: add one more washer/dryer (e.g. after a discrepancy report says
  /// the app shows fewer machines than the laundromat really has).
  void addMachine(String laundromatId, MachineType type) {
    final l = _laundromats.firstWhere((x) => x.id == laundromatId);
    final same = _machines
        .where((m) => m.laundromatId == laundromatId && m.machineType == type);
    final next = same.fold<int>(0, (mx, m) {
          final n = _labelNumber(m.label);
          return n > mx ? n : mx;
        }) +
        1;
    final isWasher = type == MachineType.washer;
    final id = _newId(_machinesCol);
    final m = Machine(
      id: id,
      laundromatId: laundromatId,
      label: '${isWasher ? 'Washer' : 'Dryer'} $next',
      machineType: type,
      qrCode: 'QR-$laundromatId-${isWasher ? 'W' : 'D'}$next',
      // Pending laundromats keep their machines disabled until approval.
      status: l.registrationStatus == AccountStatus.approved
          ? MachineStatus.available
          : MachineStatus.disabled,
    );
    _machines.add(m);
    notifyListeners();
    _machinesCol.doc(id).set(m.toMap());
  }

  /// Manager: remove the highest-numbered washer/dryer. Returns an error
  /// message, or null on success. Refuses while it is being used or queued.
  String? removeLastMachine(String laundromatId, MachineType type) {
    final same = _machines
        .where((m) => m.laundromatId == laundromatId && m.machineType == type)
        .toList()
      ..sort((a, b) => _labelNumber(a.label).compareTo(_labelNumber(b.label)));
    if (same.isEmpty) return 'There are none to remove.';
    final m = same.last;
    if (m.status == MachineStatus.inUse ||
        m.status == MachineStatus.reserved ||
        queueFor(m.id).isNotEmpty) {
      return '${m.label} is busy. Try again when it is free.';
    }
    final flags = _flags.where((f) => f.machineId == m.id).toList();
    _machines.removeWhere((x) => x.id == m.id);
    _flags.removeWhere((f) => f.machineId == m.id);
    notifyListeners();
    final batch = _db.batch();
    batch.delete(_machinesCol.doc(m.id));
    for (final f in flags) {
      batch.delete(_flagsCol.doc(f.id));
    }
    batch.commit();
    _rtdb.ref('restrict/${m.id}').remove();
    return null;
  }

  // ---------------------------------------------------------------------
  // 6. Digital Queue Management — RLQ-009..RLQ-012, RLQ-017
  // ---------------------------------------------------------------------
  List<QueueEntry> queueFor(String machineId) {
    final list = _queues.where((q) => q.machineId == machineId).toList();
    list.sort((a, b) => a.position.compareTo(b.position));
    return list;
  }

  int activeQueueCountFor(String userId) =>
      _queues.where((q) => q.userId == userId).length;

  QueueEntry? myEntryFor(String machineId, String userId) => _queues
      .where((q) => q.machineId == machineId && q.userId == userId)
      .firstOrNull;

  int estimatedWaitMinutes(QueueEntry entry) =>
      (estimatedWaitSeconds(entry) / 60).ceil();

  /// Seconds until the machine is free for this entry's turn. Used for the
  /// "turn at" / "done at" clock times, so they don't drift or jump a minute.
  int estimatedWaitSeconds(QueueEntry entry) {
    final m = machine(entry.machineId);
    final running = m.status == MachineStatus.inUse;
    final ahead = queueFor(entry.machineId).where((q) =>
        q.position < entry.position &&
        // The person using the machine right now is already covered by the
        // time left on the running cycle; counting their whole cycle as well
        // was a double count (the estimate came out one cycle too late).
        !(running && q.scannedAt != null));
    var waitSeconds = running ? m.remainingSeconds : 0;
    for (final q in ahead) {
      waitSeconds += q.selectedCycleSeconds;
    }
    return waitSeconds;
  }

  String? queueError;

  /// RLQ-009 / RLQ-011: join a machine's FIFO queue (or start immediately if
  /// no queue exists, per Figure 30 "Machine with no queue"). `cycleSeconds`
  /// lets the user pick their intended duration up front (rather than only
  /// after reaching the front), so other users' wait estimates are accurate
  /// immediately.
  bool joinQueue(String machineId, {int? cycleSeconds}) {
    queueError = null;
    final user = currentUser!;
    final m = machine(machineId);

    if (m.status == MachineStatus.disabled) {
      queueError = 'This machine is disabled and cannot be used right now.';
      notifyListeners();
      return false;
    }
    if (myEntryFor(machineId, user.id) != null) {
      queueError = 'You are already queuing for this machine.';
      notifyListeners();
      return false;
    }
    if (activeQueueCountFor(user.id) >= 2) {
      queueError =
          'You can only hold 2 active queue entries at a time. Cancel one first.';
      notifyListeners();
      return false;
    }

    final existing = queueFor(machineId);
    // "Reserved" only ever means the short grace window where the machine
    // is free and waiting for a specific notified user to come start it.
    // Joining the queue of a machine that's currently InUse must NOT
    // overwrite that live status — the machine stays InUse (with its
    // remaining-time countdown visible to everyone) until its cycle ends.
    final instant = existing.isEmpty && m.status == MachineStatus.available;
    final id = _newId(_queuesCol);
    final entry = QueueEntry(
      id: id,
      machineId: machineId,
      userId: user.id,
      userName: user.name,
      position: existing.length + 1,
      selectedCycleTime: (cycleSeconds ?? defaultCycleSecondsFor(machineId)) / 60,
      status: existing.isEmpty ? QueueStatus.active : QueueStatus.waiting,
      instantAccess: instant,
    );
    if (instant) {
      // Pressing Start Machine on a free machine with nobody ahead: it is
      // Reserved for them straight away (so nobody else walks up and uses it)
      // and their 3-minute QR window starts now (see _tick / scanWindow). No
      // 5-minute "come to the machine" window: they are already here.
      entry.startPressedAt = DateTime.now();
      m.status = MachineStatus.reserved;
    }
    _queues.add(entry);
    _syncRestrict(machineId);
    notifyListeners();

    _queuesCol.doc(id).set(entry.toMap());
    // Only write the status when this join changed it (instant -> Reserved).
    // Writing it every time could overwrite a live In Use with stale data.
    if (instant) {
      _machinesCol.doc(m.id).update({'status': enumName(m.status)});
    }
    return true;
  }

  /// RLQ-012: cancel a queue position; remaining users shift up.
  void cancelQueue(String entryId) {
    final entry = _queues.firstWhere((q) => q.id == entryId);
    final machineId = entry.machineId;
    // Cancelled after scanning (machine unlocked but not started yet): tell
    // the ESP32 to re-lock, otherwise it stays unlocked until its timeout.
    final m = _machines.where((x) => x.id == machineId).firstOrNull;
    if (entry.scannedAt != null && m != null && m.status != MachineStatus.inUse) {
      _rtdb.ref('lock/$machineId').set(true);
    }
    _queues.removeWhere((q) => q.id == entryId);
    _resequence(machineId);
    _refreshMachineStatus(machineId);
    _promoteFront(machineId);
    notifyListeners();

    final batch = _db.batch();
    batch.delete(_queuesCol.doc(entryId));
    _persistQueueOrder(batch, machineId);
    _persistMachineStatus(batch, machineId);
    batch.commit();
  }

  /// RLQ-017: adjust cycle time before starting (Figure 31 +/- control).
  void setCycleTime(String entryId, int seconds) {
    final entry = _queues.firstWhere((q) => q.id == entryId);
    entry.selectedCycleTime = (seconds < 1 ? 1 : seconds) / 60;
    notifyListeners();
    _queuesCol.doc(entryId).update({'selectedCycleTime': entry.selectedCycleTime});
  }

  void _resequence(String machineId) {
    final list = queueFor(machineId);
    for (var i = 0; i < list.length; i++) {
      list[i].position = i + 1;
    }
  }

  void _persistQueueOrder(WriteBatch batch, String machineId) {
    for (final q in queueFor(machineId)) {
      batch.update(_queuesCol.doc(q.id), {
        'position': q.position,
        'notifiedAt': q.notifiedAt == null ? null : Timestamp.fromDate(q.notifiedAt!),
        'turnResponse': enumName(q.turnResponse),
        'earlyTurnWarned': q.earlyTurnWarned,
      });
    }
  }

  /// NC relay: the ESP32 blocks the START button only while someone is
  /// queued for the machine (and it isn't disabled). Empty queue -> the
  /// machine behaves like a normal, unrestricted one.
  void _syncRestrict(String machineId) {
    final m = _machines.where((x) => x.id == machineId).firstOrNull;
    final restrict = m != null &&
        m.status != MachineStatus.disabled &&
        queueFor(machineId).isNotEmpty;
    _rtdb.ref('restrict/$machineId').set(restrict);
  }

  void _refreshMachineStatus(String machineId) {
    _syncRestrict(machineId);
    final m = machine(machineId);
    if (m.status == MachineStatus.disabled) return;
    final list = queueFor(machineId);
    if (list.isEmpty && m.status != MachineStatus.inUse) {
      m.status = MachineStatus.available;
    }
  }

  void _persistMachineStatus(WriteBatch batch, String machineId) {
    final m = machine(machineId);
    // Never write "In Use" from here: that status is only written (with its
    // cycle fields) by the code that starts/ends a cycle. Re-writing it from
    // a possibly stale local copy could wipe the live status for everyone.
    if (m.status == MachineStatus.inUse) return;
    batch.update(_machinesCol.doc(machineId), {'status': enumName(m.status)});
  }

  // ---------------------------------------------------------------------
  // 7. Turn Notification & IoT Access Control — RLQ-013, RLQ-014
  // ---------------------------------------------------------------------

  /// RLQ-014: on successful scan, writes the unlock signal to the Firebase
  /// Realtime Database node the ESP32 firmware listens on, and closes the
  /// relay (simulated here by immediately marking the machine "In Use").
  bool scanQrAndUnlock(String entryId, String scannedQrCode) {
    final entry = _queues.firstWhere((q) => q.id == entryId);
    final m = machine(entry.machineId);
    if (scannedQrCode != m.qrCode) {
      queueError = 'QR code does not match this machine. Try again.';
      notifyListeners();
      return false;
    }
    entry.scannedAt = DateTime.now();
    entry.turnResponse = TurnResponse.yes;
    m.lastUnlockedAt = DateTime.now();
    if (simulateHardware) {
      // No hardware: pretend the machine started the moment it was unlocked.
      _startCycle(m, entry.selectedCycleSeconds);
    }
    entry.status = QueueStatus.active;
    _notify(
        entry.userId,
        simulateHardware
            ? 'Machine unlocked! ${m.label} started for ${formatCycle(entry.selectedCycleSeconds)}.'
            : 'Machine unlocked! Press START on ${m.label}.');
    _stopRingingFor(entry.userId); // they've acted — stop the "it's your turn" alarm
    notifyListeners();

    // Realtime Database write the ESP32 firmware would subscribe to, e.g.
    // ref("/unlock/{machineId}").onValue in the Arduino sketch.
    _rtdb.ref('unlock/${m.id}').set({
      'entryId': entryId,
      'unlockedAt': ServerValue.timestamp,
      'cycleSeconds': entry.selectedCycleSeconds,
      'cycleMinutes': (entry.selectedCycleSeconds / 60).ceil(), // legacy
    });
    _queuesCol.doc(entryId).update({
      'scannedAt': Timestamp.fromDate(entry.scannedAt!),
      'turnResponse': enumName(entry.turnResponse),
      'status': enumName(entry.status),
    });
    _machinesCol.doc(m.id).update({
      'lastUnlockedAt': Timestamp.fromDate(m.lastUnlockedAt!),
      if (simulateHardware) ...{
        'status': enumName(m.status),
        'cycleStartedAt': Timestamp.fromDate(m.cycleStartedAt!),
        'runningCycleMinutes': m.runningCycleMinutes,
      },
    });
    return true;
  }

  /// DEMO: stands in for the real START switch + current sensor, like the
  /// "simulate successful scan" button does for the QR code. Marks the machine
  /// In Use for everyone and lets the app's own timer end the cycle.
  bool demoStartMachine(String entryId) {
    final entry = _queues.firstWhere((q) => q.id == entryId);
    final m = machine(entry.machineId);
    if (entry.scannedAt == null ||
        m.status == MachineStatus.inUse ||
        m.status == MachineStatus.disabled) {
      return false;
    }
    _startCycle(m, entry.selectedCycleSeconds);
    m.demoCycle = true;
    _stopRingingFor(entry.userId);
    notifyListeners();
    _machinesCol.doc(m.id).update({
      'status': enumName(m.status),
      'cycleStartedAt': Timestamp.fromDate(m.cycleStartedAt!),
      'runningCycleMinutes': m.runningCycleMinutes,
      'demoCycle': true,
    });
    return true;
  }

  /// RLQ-015: ACS712 detects current above threshold -> "In Use" begins.
  void _startCycle(Machine m, int seconds) {
    m.status = MachineStatus.inUse;
    m.cycleStartedAt = DateTime.now();
    m.runningCycleMinutes = seconds / 60;
    _cycleEndWarned.remove(m.id);
  }

  /// RLQ-013: user responds "Yes" to the turn notification (Figure 33/34).
  void respondYes(String entryId, int cycleSeconds) {
    final entry = _queues.firstWhere((q) => q.id == entryId);
    entry.selectedCycleTime = cycleSeconds / 60;
    entry.turnResponse = TurnResponse.yes;
    _stopRingingFor(entry.userId); // they've acknowledged — stop the alarm
    notifyListeners();
    _queuesCol.doc(entryId).update({
      'selectedCycleTime': entry.selectedCycleTime,
      'turnResponse': enumName(entry.turnResponse),
    });
  }

  /// Promoted person presses Start Machine (after answering Yes): their
  /// 3-minute QR window starts. Calling it again doesn't extend the window.
  void pressStartMachine(String entryId, int cycleSeconds) {
    final entry = _queues.firstWhere((q) => q.id == entryId);
    entry.selectedCycleTime = (cycleSeconds < 1 ? 1 : cycleSeconds) / 60;
    entry.turnResponse = TurnResponse.yes;
    entry.startPressedAt ??= DateTime.now();
    _stopRingingFor(entry.userId); // they've acted — stop the alarm
    notifyListeners();
    _queuesCol.doc(entryId).update({
      'selectedCycleTime': entry.selectedCycleTime,
      'turnResponse': enumName(entry.turnResponse),
      'startPressedAt': Timestamp.fromDate(entry.startPressedAt!),
    });
  }

  /// RLQ-013: user responds "Skip" -> their turn is passed to the next person.
  void respondSkip(String entryId) {
    final entry = _queues.firstWhere((q) => q.id == entryId);
    _skipEntry(entry);
  }

  /// Passes a person's turn on: they go to the back of the queue if others
  /// are waiting, or leave the queue if they were alone. Used for the Skip
  /// button and for every stage time-out (answer / start / scan / flip START).
  void _skipEntry(QueueEntry q, {String? message}) {
    final machineId = q.machineId;
    _stopRingingFor(q.userId);
    if (message != null) _notify(q.userId, message);

    final queue = queueFor(machineId);
    if (queue.length <= 1) {
      _queues.removeWhere((e) => e.id == q.id);
      _refreshMachineStatus(machineId);
      notifyListeners();

      final batch = _db.batch();
      batch.delete(_queuesCol.doc(q.id));
      _persistMachineStatus(batch, machineId);
      batch.commit();
      return;
    }

    q.position = queue.last.position + 1;
    q.status = QueueStatus.waiting;
    q.notifiedAt = null;
    q.startPressedAt = null;
    q.scannedAt = null;
    q.instantAccess = false;
    q.turnResponse = TurnResponse.none;
    q.earlyTurnWarned = false; // fresh heads-up next time they approach
    _resequence(machineId);
    _refreshMachineStatus(machineId);
    _promoteFront(machineId);
    notifyListeners();

    final batch = _db.batch();
    batch.update(_queuesCol.doc(q.id), {
      'status': enumName(q.status),
      'notifiedAt': null,
      'startPressedAt': null,
      'scannedAt': null,
      'instantAccess': false,
      'turnResponse': enumName(q.turnResponse),
      'earlyTurnWarned': false,
    });
    _persistQueueOrder(batch, machineId);
    _persistMachineStatus(batch, machineId);
    batch.commit();
  }

  void _promoteFront(String machineId) {
    final queue = queueFor(machineId);
    if (queue.isEmpty) return;
    final front = queue.first;
    final m = machine(machineId);
    if (front.notifiedAt == null &&
        !front.instantAccess &&
        m.status != MachineStatus.inUse) {
      front.notifiedAt = DateTime.now();
      front.turnResponse = TurnResponse.none;
      m.status = MachineStatus.reserved; // held just for them
      _notify(front.userId,
          "It's your turn for ${m.label}! Are you coming? Reply within 2 min 30 s.");
      _ring(front.userId, "It's your turn for ${m.label}! Are you coming?");
      _queuesCol
          .doc(front.id)
          .update({'notifiedAt': Timestamp.fromDate(front.notifiedAt!)});
      _machinesCol.doc(m.id).update({'status': enumName(m.status)});
    }
  }

  /// The ESP32 re-locked the machine because the user scanned the QR code
  /// but never pressed START in time. Their turn is released.
  void _handleUnlockTimeout(Machine m) {
    // Clear the flag first so repeated RTDB events don't re-trigger this.
    _rtdb.ref('machines/${m.id}/unlockTimedOut').set(false);
    if (m.status == MachineStatus.inUse) return;
    final entry = _queues
        .where((q) =>
            q.machineId == m.id &&
            q.status == QueueStatus.active &&
            q.scannedAt != null)
        .firstOrNull;
    if (entry == null) return;

    _skipEntry(entry,
        message: 'You did not press START in time, so your turn was passed on.');
  }

  /// Runs whenever a machine's cycle is actually over — whether that was
  /// decided by [simulateHardware]'s countdown, or detected from a real
  /// ESP32 writing the machine's status to Firestore directly (see the
  /// machines snapshot listener in [_listenToCollections]). Either way,
  /// the queue-side bookkeeping (notify the finisher, dismiss their queue
  /// entry, promote the next person, let others know the queue moved) is
  /// identical, so both paths share this one method.
  void _cleanupFinishedCycle(Machine m) {
    final entry = _queues
        .where((q) => q.machineId == m.id && q.status == QueueStatus.active)
        .firstOrNull;
    if (entry == null) return; // nothing to clean up (already handled, or no one was using it)

    _notify(entry.userId, 'Your laundry in ${m.label} is done!');
    _ring(entry.userId, 'Your laundry in ${m.label} is done!', cycleEnd: true);
    _queues.removeWhere((q) => q.id == entry.id);

    final batch = _db.batch();
    batch.delete(_queuesCol.doc(entry.id));
    _resequence(m.id);
    _cycleEndWarned.remove(m.id);
    _refreshMachineStatus(m.id);
    _persistQueueOrder(batch, m.id);
    batch.commit();
    _promoteFront(m.id);

    // RLQ-022 ("Queue Progress Notification"): let everyone still waiting
    // behind know the queue moved up, if they've opted in.
    for (final q in queueFor(m.id)) {
      if (q.position > 1 && settingsFor(q.userId).queueProgressNotif) {
        _notify(q.userId,
            'Queue update: you are now position #${q.position} for ${m.label}.');
      }
    }
  }

  /// Simulated periodic tick — see the class-level doc comment about why
  /// this logic is client-side here instead of in a Cloud Function.
  void _tick() {
    if (!_ready) return;

    for (final m in List<Machine>.from(_machines)) {
      // Ends cycles the app times itself: simulateHardware mode, or a "demo
      // start" (no real sensor). Needs the cycle fields to be present, so a
      // half-loaded machine is never ended by mistake.
      if ((simulateHardware || m.demoCycle) &&
          m.status == MachineStatus.inUse &&
          m.cycleStartedAt != null &&
          m.runningCycleMinutes != null &&
          m.remainingSeconds <= 0) {
        m.status = MachineStatus.available;
        m.cycleStartedAt = null;
        m.runningCycleMinutes = null;
        m.demoCycle = false;
        _machinesCol.doc(m.id).update({
          'status': enumName(m.status),
          'cycleStartedAt': null,
          'runningCycleMinutes': null,
          'demoCycle': false,
        });
        _cleanupFinishedCycle(m);

        _rtdb.ref('lock/${m.id}').set(true);  // tell ESP32 to open relay
      }
    }

    final now = DateTime.now();
    for (final q in List<QueueEntry>.from(_queues)) {
      // It may already have been moved/removed earlier in this loop.
      if (!_queues.any((e) => e.id == q.id)) continue;

      if (q.scannedAt == null) {
        // Stage 3: pressed Start Machine but didn't scan the QR in time.
        if (q.startPressedAt != null &&
            now.difference(q.startPressedAt!) > scanWindow) {
          _skipEntry(q,
              message:
                  'You did not scan the QR code in time, so your turn was passed on.');
          continue;
        }
        // Stage 1 / 2: promoted from the queue, hasn't pressed Start Machine.
        if (q.startPressedAt == null &&
            q.notifiedAt != null &&
            !q.instantAccess) {
          final answered = q.turnResponse == TurnResponse.yes;
          final limit = answered ? turnResponseTimeout : answerWindow;
          if (now.difference(q.notifiedAt!) > limit) {
            _skipEntry(q,
                message: answered
                    ? 'You did not start the machine in time, so your turn was passed on.'
                    : 'You did not reply in time, so your turn was passed on.');
            continue;
          }
        }
      } else if (!simulateHardware &&
          q.status == QueueStatus.active &&
          machine(q.machineId).status != MachineStatus.inUse &&
          now.difference(q.scannedAt!) > startWindow) {
        // Stage 4: scanned but never flipped START. Re-lock the machine too.
        _rtdb.ref('lock/${q.machineId}').set(true);
        _skipEntry(q,
            message: 'You did not press START in time, so your turn was passed on.');
      }
    }

    // RLQ-021: "Turn Alarm" — a one-time heads-up when a waiting user is
    // getting close to the front, based on their own Settings threshold.
    for (final q in List<QueueEntry>.from(_queues)) {
      if (q.notifiedAt == null && !q.instantAccess && !q.earlyTurnWarned) {
        final wait = estimatedWaitMinutes(q);
        final threshold = settingsFor(q.userId).beforeTurnAlarm;
        if (wait <= threshold) {
          q.earlyTurnWarned = true;
          final msg =
              'Almost your turn for ${machine(q.machineId).label} — about $wait min left.';
          _notify(q.userId, msg);
          _ring(q.userId, msg);
          _queuesCol.doc(q.id).update({'earlyTurnWarned': true});
        }
      }
    }

    // RLQ-022: "Cycle Ending Alarm" — a one-time heads-up to the active
    // user before their own cycle finishes, based on their Settings
    // threshold.
    for (final m in _machines) {
      if (m.status == MachineStatus.inUse && !_cycleEndWarned.contains(m.id)) {
        final active = _queues
            .where((q) => q.machineId == m.id && q.status == QueueStatus.active)
            .firstOrNull;
        if (active == null) continue;
        final threshold = settingsFor(active.userId).cycleEndAlarm;
        if (m.remainingMinutes > 0 && m.remainingMinutes <= threshold) {
          _cycleEndWarned.add(m.id);
          final msg =
              'Your laundry in ${m.label} finishes in about ${m.remainingMinutes} min.';
          _notify(active.userId, msg);
          _ring(active.userId, msg, cycleEnd: true);
        }
      }
    }

    notifyListeners();
  }

  void _persistMachineStatusStandalone(String machineId) {
    final m = machine(machineId);
    if (m.status == MachineStatus.inUse) return; // see _persistMachineStatus
    _machinesCol.doc(machineId).update({'status': enumName(m.status)});
  }

  // ---------------------------------------------------------------------
  // 9. Community-Based Machine Fault Reporting — RLQ-018, RLQ-019
  // ---------------------------------------------------------------------
  List<FlagMachine> flagsFor(String machineId) =>
      _flags.where((f) => f.machineId == machineId).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  /// Whether the current user has already flagged this machine and it
  /// hasn't been reset by the manager yet — a user may only have one
  /// outstanding flag per machine at a time.
  bool hasFlagged(String machineId, String userId) =>
      _flags.any((f) => f.machineId == machineId && f.userId == userId);

  String? flagError;

  bool flagMachine(String machineId, String comment) {
    flagError = null;
    final user = currentUser!;
    if (hasFlagged(machineId, user.id)) {
      flagError =
          'You already flagged this machine. It will unlock again once the '
          'manager resolves the issue.';
      notifyListeners();
      return false;
    }
    final id = _newId(_flagsCol);
    final flag = FlagMachine(
      id: id,
      machineId: machineId,
      userId: user.id,
      userName: user.name,
      comment: comment,
    );
    _flags.add(flag);
    final m = machine(machineId);
    m.flagCount++;
    notifyListeners();

    final batch = _db.batch();
    batch.set(_flagsCol.doc(id), flag.toMap());
    batch.update(_machinesCol.doc(machineId), {'flagCount': m.flagCount});
    batch.commit();
    return true;
  }

  /// The current user's own machine reports at one laundromat.
  List<FlagMachine> myFlagsAt(String laundromatId, String userId) {
    final ids = _machines
        .where((m) => m.laundromatId == laundromatId)
        .map((m) => m.id)
        .toSet();
    return _flags
        .where((f) => f.userId == userId && ids.contains(f.machineId))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  /// A user clears (withdraws) their own machine report, so it doesn't sit
  /// there forever and they can report the machine again later.
  void withdrawFlag(String flagId) {
    final i = _flags.indexWhere((f) => f.id == flagId);
    if (i == -1) return;
    final f = _flags.removeAt(i);
    final m = _machines.where((x) => x.id == f.machineId).firstOrNull;
    if (m != null && m.flagCount > 0) m.flagCount--;
    notifyListeners();

    final batch = _db.batch();
    batch.delete(_flagsCol.doc(flagId));
    if (m != null) {
      batch.update(_machinesCol.doc(m.id), {'flagCount': m.flagCount});
    }
    batch.commit();
  }

  /// A Laundry Manager clears all outstanding flags/comments for a machine
  /// once the underlying issue has been fixed, so users can flag it again
  /// in future if it breaks again.
  void resetFlags(String machineId) {
    final toRemove = _flags.where((f) => f.machineId == machineId).toList();
    _flags.removeWhere((f) => f.machineId == machineId);
    final m = machine(machineId);
    m.flagCount = 0;
    notifyListeners();

    final batch = _db.batch();
    for (final f in toRemove) {
      batch.delete(_flagsCol.doc(f.id));
    }
    batch.update(_machinesCol.doc(machineId), {'flagCount': 0});
    batch.commit();
  }

  /// RLQ-019: Laundry Manager disables a machine -> queue is dissolved.
  void setMachineDisabled(String machineId, bool disabled) {
    final m = machine(machineId);
    m.status = disabled ? MachineStatus.disabled : MachineStatus.available;
    final batch = _db.batch();
    if (disabled) {
      final affected = queueFor(machineId);
      for (final q in affected) {
        _notify(q.userId,
            '${m.label} was disabled by the Laundry Manager. Your queue position was cancelled.');
        batch.delete(_queuesCol.doc(q.id));
      }
      _queues.removeWhere((q) => q.machineId == machineId);
      m.cycleStartedAt = null;
      m.runningCycleMinutes = null;
      m.demoCycle = false;
    }
    _syncRestrict(machineId);
    batch.update(_machinesCol.doc(machineId), {
      'status': enumName(m.status),
      'cycleStartedAt': null,
      'runningCycleMinutes': null,
      'demoCycle': false,
    });
    notifyListeners();
    batch.commit();
  }

  // ---------------------------------------------------------------------
  // 10. Discrepancy Reporting — RLQ-020
  // ---------------------------------------------------------------------
  List<DiscrepancyReport> get allReports => List.unmodifiable(_reports.reversed);

  List<DiscrepancyReport> reportsForLaundromat(String laundromatId) => _reports
      .where((r) => r.laundromatId == laundromatId)
      .toList()
      .reversed
      .toList();

  void submitDiscrepancy(String laundromatId, String description) {
    final user = currentUser!;
    final id = _newId(_reportsCol);
    final report = DiscrepancyReport(
      id: id,
      userId: user.id,
      userName: user.name,
      laundromatId: laundromatId,
      description: description,
    );
    _reports.add(report);
    notifyListeners();
    _reportsCol.doc(id).set(report.toMap());
  }

  /// A user clears one of their own finished (resolved/rejected) discrepancy
  /// reports from their list. Pending ones stay until the manager decides.
  void clearMyReport(String reportId) {
    final i = _reports.indexWhere((r) => r.id == reportId);
    if (i == -1) return;
    final r = _reports[i];
    if (r.userId != currentUser?.id || r.status == ReportStatus.pending) return;
    _reports.removeAt(i);
    notifyListeners();
    _reportsCol.doc(reportId).delete();
  }

  void decideDiscrepancy(String reportId, bool resolve) {
    final r = _reports.firstWhere((e) => e.id == reportId);
    r.status = resolve ? ReportStatus.resolved : ReportStatus.rejected;
    notifyListeners();
    _reportsCol.doc(reportId).update({'status': enumName(r.status)});
    _notify(r.userId,
        'Your discrepancy report was ${resolve ? 'resolved' : 'rejected'} by the manager.');
  }

  // ---------------------------------------------------------------------
  // 11. Notification Preferences — RLQ-021, RLQ-022
  // ---------------------------------------------------------------------
  UserSettings settingsFor(String userId) {
    final cached = _settings[userId];
    if (cached != null) return cached;
    final fresh = UserSettings(userId: userId);
    _settings[userId] = fresh;
    // Populate Firestore lazily the first time this user's settings are
    // touched; the snapshot listener will then keep it in sync.
    _settingsCol.doc(userId).set(fresh.toMap());
    return fresh;
  }

  void updateSettings(UserSettings s) {
    _settings[s.userId] = s;
    notifyListeners();
    _settingsCol.doc(s.userId).set(s.toMap());
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

class _UserNotif {
  final String userId;
  final String message;
  final DateTime createdAt;
  _UserNotif({required this.userId, required this.message, DateTime? createdAt})
      : createdAt = createdAt ?? DateTime.now();
}

/// A supporting document an administrator can view.
class SupportingDocumentFile {
  final String fileName;
  final String mimeType;
  final Uint8List bytes;
  SupportingDocumentFile(
      {required this.fileName, required this.mimeType, required this.bytes});

  bool get isPdf => mimeType == 'application/pdf';
}