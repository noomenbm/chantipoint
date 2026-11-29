import 'package:flutter/material.dart';

import 'invitation_setup.dart';

class InvitationSetupApp extends StatefulWidget {
  const InvitationSetupApp({super.key, required this.setup});
  final InvitationSetup setup;
  @override
  State<InvitationSetupApp> createState() => _InvitationSetupAppState();
}

class _InvitationSetupAppState extends State<InvitationSetupApp> {
  final _password = TextEditingController(),
      _confirmation = TextEditingController();
  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    widget.setup.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    await widget.setup.submit(_password.text, _confirmation.text);
    if (mounted && (widget.setup.passwordSaved || widget.setup.done)) {
      _password.clear();
      _confirmation.clear();
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ChantiPoint — Activer mon compte',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorSchemeSeed: const Color(0xff17675d),
    ),
    home: Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: AnimatedBuilder(
              animation: widget.setup,
              builder: (context, _) {
                final setup = widget.setup;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Bienvenue dans ChantiPoint',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 20),
                    if (setup.done)
                      const Text(
                        'Votre compte est actif. Ouvrez l’application Android et connectez-vous avec votre courriel et votre mot de passe.',
                      )
                    else if (!setup.valid)
                      const Text(
                        'Ce lien est incomplet ou invalide. Demandez une nouvelle invitation à votre administrateur.',
                      )
                    else ...[
                      const Text(
                        'Définissez votre mot de passe pour activer votre compte employé.',
                      ),
                      const SizedBox(height: 20),
                      TextField(
                        controller: _password,
                        obscureText: true,
                        enabled: !setup.busy && !setup.passwordSaved,
                        autocorrect: false,
                        enableSuggestions: false,
                        autofillHints: const [AutofillHints.newPassword],
                        decoration: const InputDecoration(
                          labelText: 'Mot de passe (12 caractères minimum)',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _confirmation,
                        obscureText: true,
                        enabled: !setup.busy && !setup.passwordSaved,
                        autocorrect: false,
                        enableSuggestions: false,
                        onSubmitted: (_) => setup.busy ? null : _submit(),
                        decoration: const InputDecoration(
                          labelText: 'Confirmer le mot de passe',
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (setup.message != null)
                        Text(
                          setup.message!,
                          key: const ValueKey('invitation-message'),
                        ),
                      FilledButton(
                        onPressed: setup.busy ? null : _submit,
                        child: Text(
                          setup.busy
                              ? 'Configuration en cours…'
                              : setup.passwordSaved
                              ? 'Réessayer l’activation'
                              : 'Activer mon compte',
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}
