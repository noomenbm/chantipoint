import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'employee_management_repository.dart' show employeeUuid;

/// Credential-bearing object: never serialize, log or persist this ticket.
final class InvitationTicket {
  const InvitationTicket(
    this.invitationId,
    this.issuanceId,
    this.tokenHash,
    this.type,
  );
  final String invitationId, issuanceId, tokenHash, type;
  static InvitationTicket? parse(String fragment) {
    try {
      final q = Uri(query: fragment).queryParametersAll;
      if (q.length != 5 ||
          q.values.any((v) => v.length != 1) ||
          q['invitation']?.single != '1') {
        return null;
      }
      final invitation = q['invitation_id']!.single,
          issuance = q['issuance_id']!.single;
      final hash = q['token_hash']!.single, type = q['type']!.single;
      if (!employeeUuid.hasMatch(invitation) ||
          !employeeUuid.hasMatch(issuance) ||
          !RegExp(r'^[A-Za-z0-9_-]{32,256}$').hasMatch(hash) ||
          !const {'invite', 'recovery'}.contains(type)) {
        return null;
      }
      return InvitationTicket(invitation, issuance, hash, type);
    } catch (_) {
      return null;
    }
  }
}

abstract interface class InvitationBackend {
  Future<void> verify(InvitationTicket ticket);
  Future<bool> isActive(InvitationTicket ticket);
  Future<void> password(String password);
  Future<void> complete(InvitationTicket ticket);
  Future<void> close();
}

/// A separate CORE SupabaseClient has in-memory auth only. It never installs a
/// SupabaseFlutter local-storage adapter or replaces the administrator's session.
final class SupabaseInvitationBackend implements InvitationBackend {
  SupabaseInvitationBackend(this.client);
  final SupabaseClient client;
  String? _identity;
  @override
  Future<void> verify(InvitationTicket ticket) async {
    final response = await client.auth.verifyOTP(
      tokenHash: ticket.tokenHash,
      type: ticket.type == 'invite' ? OtpType.invite : OtpType.recovery,
    );
    if (response.session == null || response.user == null) {
      throw const FormatException();
    }
    _identity = response.user!.id;
  }

  void _check() {
    if (_identity == null || client.auth.currentUser?.id != _identity) {
      throw const FormatException();
    }
  }

  Future<String> _call(String action, InvitationTicket ticket) async {
    _check();
    final response = await client.functions.invoke(
      'employee-management',
      body: {
        'action': action,
        'invitation_id': ticket.invitationId,
        'issuance_id': ticket.issuanceId,
      },
    );
    _check();
    if (response.status != 200 ||
        response.data is! Map ||
        !const {'invited', 'active'}.contains(response.data['status'])) {
      throw const FormatException();
    }
    return response.data['status'] as String;
  }

  @override
  Future<bool> isActive(InvitationTicket ticket) async =>
      await _call('check_invitation', ticket) == 'active';
  @override
  Future<void> password(String password) async {
    _check();
    final result = await client.auth.updateUser(
      UserAttributes(password: password),
    );
    _check();
    if (result.user?.id != _identity) throw const FormatException();
  }

  @override
  Future<void> complete(InvitationTicket ticket) async {
    if (await _call('complete_invitation', ticket) != 'active') {
      throw const FormatException();
    }
  }

  @override
  Future<void> close() async {
    _identity = null;
    await client.dispose();
  }
}

final class InvitationSetup extends ChangeNotifier {
  InvitationSetup(this.ticket, this.backend);
  InvitationTicket? ticket;
  final InvitationBackend backend;
  bool busy = false,
      done = false,
      _verified = false,
      passwordSaved = false,
      _closed = false;
  String? message;
  Future<void>? _closing;
  Future<void> _close() => _closing ??= backend.close();
  bool get valid => ticket != null;
  Future<void> submit(String password, String confirmation) async {
    if (_closed || busy || done || ticket == null) return;
    if (!passwordSaved &&
        (password.runes.length < 12 || password != confirmation)) {
      message = 'Choisissez au moins 12 caractères et confirmez le même mot de passe.';
      notifyListeners();
      return;
    }
    busy = true;
    message = null;
    notifyListeners();
    try {
      if (!_verified) {
        await backend.verify(ticket!);
        _verified = true;
      }
      if (_closed) return;
      // Prove the exact Auth/company/ticket binding BEFORE changing a password.
      final active = await backend.isActive(ticket!);
      if (_closed) return;
      if (!active) {
        if (!passwordSaved) {
          await backend.password(password);
          passwordSaved = true;
        }
        if (_closed) return;
        await backend.complete(ticket!);
      }
      if (_closed) return;
      done = true;
      ticket = null;
      await _close();
    } catch (_) {
      if (!_closed) {
        message = _verified
            ? 'Configuration non confirmée. Réessayez ici. Si le lien a été remplacé ou expiré, demandez une nouvelle invitation.'
            : 'Lien invalide, expiré ou déjà utilisé. Demandez une nouvelle invitation à votre administrateur.';
      }
    } finally {
      if (!_closed) {
        busy = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    ticket = null;
    unawaited(_close().catchError((Object _) {}));
    super.dispose();
  }
}
