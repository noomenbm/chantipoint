import 'dart:async';

import 'package:flutter/material.dart';

import '../auth/auth_controller.dart';
import '../auth/authorized_user.dart';
import '../ui/access_check_screen.dart';
import '../ui/login_screen.dart';
import '../employees/employee_management_repository.dart';
import 'admin_dashboard.dart';
import 'admin_repository.dart';
import 'admin_preferences.dart';

typedef AdminRepositoryBuilder = AdminRepository Function(
  AuthorizedUser user,
  bool Function() isCurrent,
);
typedef EmployeeRepositoryBuilder = EmployeeManagementRepository Function(
  AuthorizedUser user,
  bool Function() isCurrent,
);

class AdminApp extends StatelessWidget {
  const AdminApp({
    super.key,
    required this.auth,
    required this.repositoryFactory,
    this.preferences,
    this.employeeRepositoryFactory,
  });
  final AuthController auth;
  final AdminRepositoryBuilder repositoryFactory;
  final AdminPreferences? preferences;
  final EmployeeRepositoryBuilder? employeeRepositoryFactory;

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
      employeeRepositoryFactory: employeeRepositoryFactory,
    ),
  );
}

class _AdminGate extends StatefulWidget {
  const _AdminGate({
    required this.auth,
    required this.repositoryFactory,
    this.preferences,
    this.employeeRepositoryFactory,
  });
  final AuthController auth;
  final AdminRepositoryBuilder repositoryFactory;
  final AdminPreferences? preferences;
  final EmployeeRepositoryBuilder? employeeRepositoryFactory;
  @override
  State<_AdminGate> createState() => _AdminGateState();
}

class _AdminGateState extends State<_AdminGate> with WidgetsBindingObserver {
  AdminDashboard? _dashboard;
  AuthViewState? _dashboardAuthorization;
  int _scopeRevision = 0;
  late final AdminPreferences _preferences;
  @override
  void initState() {
    super.initState();
    _preferences = widget.preferences ?? AdminPreferences();
    widget.auth.addListener(_observeAuthorization);
    WidgetsBinding.instance.addObserver(this);
    unawaited(widget.auth.restoreSession());
  }

  void _observeAuthorization() {
    final state = widget.auth.state;
    final previous = _dashboardAuthorization?.user;
    if (state.status == AuthStatus.authenticated &&
        previous != null &&
        !_sameScope(previous, state.user!)) {
      ++_scopeRevision;
      _dashboard = null;
      _dashboardAuthorization = null;
    }
    if (state.status != AuthStatus.checkingSession &&
        !(state.status == AuthStatus.authenticated &&
            state.user!.roles.contains(AuthorizedRole.administrator))) {
      if (_dashboard != null) ++_scopeRevision;
      _dashboard = null;
      _dashboardAuthorization = null;
    }
    if (widget.auth.state.status == AuthStatus.signedOut ||
        widget.auth.state.status == AuthStatus.signingOut) {
      _preferences.clear();
    }
  }

  bool _sameScope(AuthorizedUser a, AuthorizedUser b) =>
      a.companyId == b.companyId &&
      a.profileId == b.profileId &&
      a.roles.length == b.roles.length &&
      a.roles.containsAll(b.roles);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.auth.revalidateOnResume(preserveView: true));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.auth.removeListener(_observeAuthorization);
    widget.auth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.auth,
    builder: (context, _) {
      final state = widget.auth.state;
      Widget? barrier;
      final retainingView =
          state.status == AuthStatus.checkingSession &&
          _dashboard != null &&
          state.previousUser != null &&
          _sameScope(_dashboardAuthorization!.user!, state.previousUser!);
      // A lifecycle check may display cached data, but grants no interaction or
      // repository access. Auth events without continuity still conceal it.
      if (state.status != AuthStatus.checkingSession &&
          state.status != AuthStatus.authenticated) {
        _dashboard = null;
        _dashboardAuthorization = null;
      }
      switch (state.status) {
        case AuthStatus.checkingSession:
          if (retainingView) break;
          barrier = const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        case AuthStatus.signingOut:
          barrier = const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        case AuthStatus.signedOut:
        case AuthStatus.authenticating:
          barrier = LoginScreen(
            isLoading: state.status == AuthStatus.authenticating,
            message: state.message,
            onSignIn: widget.auth.signIn,
          );
        case AuthStatus.accessBlocked:
          barrier = AccessCheckScreen(
            message: state.message ?? 'Accès administrateur à vérifier.',
            onRetry: widget.auth.restoreSession,
            onSignOut: widget.auth.signOut,
          );
        case AuthStatus.authenticated:
          final user = state.user!;
          if (!user.roles.contains(AuthorizedRole.administrator)) {
            _dashboard = null;
            _dashboardAuthorization = null;
            barrier = AccessCheckScreen(
              message: 'Accès réservé aux administrateurs de votre entreprise.',
              onRetry: widget.auth.revalidateOnResume,
              onSignOut: widget.auth.signOut,
            );
            break;
          }
          if (identical(_dashboardAuthorization, state)) break;
          _dashboardAuthorization = state;
          _dashboard = AdminDashboard(
            // Reauthorization of this same scope must not discard navigation,
            // detail state or already loaded monthly data.
            key: ValueKey((
              user.companyId,
              user.profileId,
              user.roles.contains(AuthorizedRole.employee),
              user.roles.contains(AuthorizedRole.administrator),
              _scopeRevision,
            )),
            user: user,
            preferences: _preferences,
            employeeRepository: widget.employeeRepositoryFactory?.call(
              user,
              () =>
                  mounted &&
                  !widget.auth.isDisposed &&
                  identical(widget.auth.state, state),
            ),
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
      return Stack(
        children: [
          Offstage(
            offstage: barrier != null,
            child: ExcludeFocus(
              excluding: barrier != null || retainingView,
              child: ExcludeSemantics(
                excluding: retainingView,
                child: AbsorbPointer(
                  absorbing: retainingView,
                  child: _dashboard ?? const SizedBox.shrink(),
                ),
              ),
            ),
          ),
          if (retainingView)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(
                semanticsLabel: 'Vérification de l’accès',
              ),
            ),
          ?barrier,
        ],
      );
    },
  );
}
