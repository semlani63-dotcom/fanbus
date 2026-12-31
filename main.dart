import 'package:flutter/material.dart';
import 'data/backend.dart';
import 'screens/account_hub.dart';
import 'screens/trips_screen.dart';
import 'screens/bookings_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await FanbusBackend.initialize();
  runApp(const FanbusApp());
}

class FanbusApp extends StatelessWidget {
  const FanbusApp({super.key});

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF00C878);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'FANBUS',
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF090D0B),
        colorScheme: const ColorScheme.dark(
          primary: green,
          secondary: green,
          surface: Color(0xFF141B17),
        ),
        useMaterial3: true,
        fontFamily: 'Arial',
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int tab = 0;
  @override
  Widget build(BuildContext context) {
    final pages = [const LiveTripsScreen(), const PersonalBookingsScreen(), const AccountHub()];
    return Scaffold(
      appBar: AppBar(
        title: const Row(children: [
          Icon(Icons.directions_bus_filled, color: Color(0xFF00C878)),
          SizedBox(width: 9),
          Text('FANBUS', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 2)),
        ]),
      ),
      body: pages[tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (v) => setState(() => tab = v),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.search), label: 'الرحلات'),
          NavigationDestination(icon: Icon(Icons.confirmation_number_outlined), label: 'حجوزاتي'),
          NavigationDestination(icon: Icon(Icons.person_outline), label: 'حسابي'),
        ],
      ),
    );
  }
}


