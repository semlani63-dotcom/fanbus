import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Never render a previous user's personal snapshot after sign-out/account change.
class SessionGuard extends StatelessWidget {
  const SessionGuard({super.key, required this.client,
    required this.expectedUserId, required this.builder});
  final SupabaseClient client;
  final String? expectedUserId;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: client.auth.onAuthStateChange,
    builder: (context, snapshot) {
      final id = client.auth.currentUser?.id;
      if (id == null || expectedUserId == null || id != expectedUserId) {
        return const Center(child: Padding(padding: EdgeInsets.all(24),
          child: Text('انتهت الجلسة أو تغيّر الحساب. ارجع إلى حسابي وسجّل الدخول من جديد.')));
      }
      return builder(context);
    },
  );
}
