import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:provider/provider.dart';

import 'firebase_options.dart';
import 'models/models.dart';
import 'services/data_service.dart';
import 'theme/app_theme.dart';
import 'screens/landing_screen.dart';
import 'screens/admin/admin_home_screen.dart';
import 'screens/user/user_home_screen.dart';
import 'screens/manager/manager_home_screen.dart';

// This app is wired up to a real Firebase backend (Firestore + Realtime
// Database + Firebase Auth) via lib/services/data_service.dart — see that
// file's doc comment for the full architecture. Before `flutter run` will
// work you need to have completed the one-time setup in README.md:
//   1. Create a Firebase project and enable Authentication (Email/
//      Password), Firestore, and Realtime Database.
//   2. Run `flutterfire configure` from the project root — this replaces
//      lib/firebase_options.dart (currently a placeholder that throws) with
//      your project's real, generated config.
// If you'd rather demo the UI without any of that, lib/services/
// data_service_mock.dart is a drop-in, zero-setup in-memory version with
// the exact same API — see README.md for how to swap it back in.
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const LaundryQApp());
}

class LaundryQApp extends StatelessWidget {
  const LaundryQApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => DataService(),
      child: MaterialApp(
        title: 'LaundryQ',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        home: const AuthGate(),
      ),
    );
  }
}

/// Watches DataService.currentUser and routes to the correct dashboard by
/// role, matching "Users will be directed to the dashboard according to
/// the role stored in the database." (Figure 15 description).
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final data = context.watch<DataService>();
    final user = data.currentUser;

    if (user == null) return const LandingScreen();

    switch (user.role) {
      case UserRole.administrator:
        return const AdminHomeScreen();
      case UserRole.laundryManager:
        return const ManagerHomeScreen();
      case UserRole.user:
        return const UserHomeScreen();
    }
  }
}
