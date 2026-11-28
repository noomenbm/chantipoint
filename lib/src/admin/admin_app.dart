import 'dart:async';

import 'package:flutter/material.dart';

import '../auth/auth_controller.dart';
import '../auth/authorized_user.dart';
import '../ui/access_check_screen.dart';
import '../ui/login_screen.dart';
import 'admin_dashboard.dart';
import 'admin_repository.dart';
import 'admin_preferences.dart';

typedef AdminRepositoryBuilder = AdminRepository Function(
  AuthorizedUser user,
  bool Function() isCurrent,
);

class AdminApp extends StatelessWidget {
  const AdminApp({
    super.key,
    required this.auth,
    required this.repositoryFactory,
    this.preferences,
  });
  final AuthController auth;
  final AdminRepositoryBuilder repositoryFactory;
  final AdminPreferences? preferences;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ChantiPoint — Administration',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff17675d)),
      scaffoldBackgroundColor: const Color(0xfff4f6f8),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xff152d3a),
        foregroundColor: Colors.white,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
      cardTheme: const CardThemeData(elevation: 0, margin: EdgeInsets.zero),
    ),
    home: _AdminGate(
      auth: auth,
      repositoryFactory: repositoryFactory,
      preferences: preferences,
    ),
  );
}

class _AdminGate extends StatefulWidget {
  const _AdminGate({
    required this.auth,
    required this.repositoryFactory,
    this.preferences,
  });
  final AuthController auth;
  final AdminRepositoryBuilder repositoryFactory;
  final AdminPreferences? preferences;
  @override
  State<_AdminGate> createState() => _AdminGateState();
}

class _AdminGateState extends State<_AdminGate> with WidgetsBindingObserver {
  int _revision = 0;
  late final AdminPreferences _preferences;
  @override
  void initState() {
    super.initState();
    _preferences = widget.preferences ?? AdminPreferences();
    widget.auth.addListener(_clearSignedOutPreferences);
    WidgetsBinding.instance.addObserver(this);
    unawaited(widget.auth.restoreSession());
  }

  void _clearSignedOutPreferences() {
    if (widget.auth.state.status == AuthStatus.signedOut ||
        widget.auth.state.status == AuthStatus.signingOut) {
      _preferences.clear();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _revision++;
      unawaited(widget.auth.revalidateOnResume());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.auth.removeListener(_clearSignedOutPreferences);
    widget.auth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.auth,
    builder: (context, _) {
      final state = widget.auth.state;
      switch (state.status) {
        case AuthStatus.checkingSession:
        case AuthStatus.signingOut:
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        case AuthStatus.signedOut:
        case AuthStatus.authenticating:
          return LoginScreen(
            isLoading: state.status == AuthStatus.authenticating,
            message: state.message,
            onSignIn: widget.auth.signIn,
          );
        case AuthStatus.accessBlocked:
          return AccessCheckScreen(
            message: state.message ?? 'Accès administrateur à vérifier.',
            onRetry: widget.auth.restoreSession,
            onSignOut: widget.auth.signOut,
          );
        case AuthStatus.authenticated:
          final user = state.user!;
          if (!user.roles.contains(AuthorizedRole.administrator)) {
            return AccessCheckScreen(
              message: 'Accès réservé aux administrateurs de votre entreprise.',
              onRetry: widget.auth.revalidateOnResume,
              onSignOut: widget.auth.signOut,
            );
          }
          return AdminDashboard(
            key: ValueKey((user.companyId, user.profileId, _revision, state)),
            user: user,
            preferences: _preferences,
            onSignOut: widget.auth.signOut,
            repository: widget.repositoryFactory(
              user,
              () =>
                  mounted &&
                  !widget.auth.isDisposed &&
                  identical(widget.auth.state, state),
            ),
          );
      }
    },
  );
}
