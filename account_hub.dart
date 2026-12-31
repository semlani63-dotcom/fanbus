import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/backend.dart';
import 'driver_screen.dart';
import 'phone_login.dart';
import '../data/location_tracking.dart';

class AccountHub extends StatelessWidget {
  const AccountHub({super.key});

  @override
  Widget build(BuildContext context) {
    final client = FanbusBackend.client;
    if (client == null) {
      return Center(child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(FanbusBackend.setupError ?? 'الاتصال غير مهيأ بعد.',
          textAlign: TextAlign.center),
      ));
    }
    return StreamBuilder<AuthState>(
      stream: client.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final user = client.auth.currentUser;
        if (user == null) return PhoneLogin(client: client);
        return ListView(padding: const EdgeInsets.all(20), children: [
          const Text('حساب FANBUS', style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          Text(user.phone ?? user.email ?? 'حساب مسجل', textDirection: TextDirection.ltr),
          const SizedBox(height: 16),
          Card(child: ListTile(
            leading: const Icon(Icons.directions_bus_outlined),
            title: const Text('ملف صاحب الحافلة والاشتراك'),
            subtitle: const Text('التسجيل، حالة المراجعة، وأسعار الاشتراك'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => DriverScreen(client: client),
            )),
          )),
          const SizedBox(height: 12),
          const Text('المناصر يحجز داخل التطبيق ويدفع للسائق نقدًا. اشتراك صاحب الحافلة منفصل عن أجرة الرحلة.'),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            icon: const Icon(Icons.logout),
            label: const Text('تسجيل الخروج'),
            onPressed: () async {
              try {
                await DriverLocationShare.stopBeforeLogout(client);
                await client.auth.signOut(scope: SignOutScope.local);
              } catch (error) {
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(friendlyError(error))),
                );
              }
            },
          ),
        ]);
      },
    );
  }
}

