import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/backend.dart';
import '../data/location_tracking.dart';
import '../data/trip_booking.dart';
import 'fanbus_map.dart';
import 'session_guard.dart';

class TrackingScreen extends StatefulWidget {
  const TrackingScreen({super.key,required this.client,required this.tripId,this.driver=false});
  final SupabaseClient client;
  final String tripId;
  final bool driver;
  @override
  State<TrackingScreen> createState() => _TrackingScreenState();
}
class _TrackingScreenState extends State<TrackingScreen> {
  late final String? ownerId;
  late final repository=TrackingRepository(widget.client);
  late final Future<FanbusTrip> trip;
  late final Stream<LiveLocation?> updates;
  DriverLocationShare? share;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    ownerId=widget.client.auth.currentUser?.id;
    trip=repository.trip(widget.tripId); trip.ignore();
    updates=repository.watch(widget.tripId);
    if (widget.driver && ownerId != null) share=DriverLocationShare(widget.client,widget.tripId,ownerId!);
    timer=Timer.periodic(const Duration(seconds:5), (_) { if (mounted) setState(() {}); });
  }
  @override
  void dispose() { timer?.cancel(); share?.dispose(); super.dispose(); }
  Widget controls() {
    final controller=share;
    if (controller==null) return const SizedBox.shrink();
    return ListenableBuilder(listenable:controller,builder:(_,child)=> Column(children:[
      const Text('بدء المشاركة يرسل موقع هاتف السائق إلى الأدمن ومناصري هذه الرحلة الذين حجزوا. تتوقف عند مغادرة الشاشة أو انتقال التطبيق للخلفية. لا تطلب هذه الصفحة موقع هاتف المناصر.'),
      Wrap(spacing:8,children:[
        FilledButton(onPressed:controller.starting || controller.sharing ? null : controller.start,child:Text(controller.starting?'جارٍ طلب الإذن…':'بدء مشاركة موقع الحافلة')),
        OutlinedButton(onPressed:controller.starting || controller.sharing ? controller.stop : null,child:const Text('إيقاف المشاركة')),
      ]),
      if(controller.message!=null) Text(controller.message!),
    ]));
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('خريطة الرحلة وموقع الحافلة')),
    body:SessionGuard(client:widget.client,expectedUserId:ownerId,builder:(_)=>FutureBuilder<FanbusTrip>(future:trip,builder:(context,snapshot){
      if(snapshot.connectionState!=ConnectionState.done) return const Center(child:CircularProgressIndicator());
      if(snapshot.hasError) return Center(child:Padding(padding:const EdgeInsets.all(20),child:Text(friendlyError(snapshot.error!))));
      final route=snapshot.data!;
      return StreamBuilder<LiveLocation?>(stream:updates,builder:(context,position){
        final data=position.data;
        final recorded=data?.capturedAt;
        final age=recorded==null?null:DateTime.now().toUtc().difference(recorded.toUtc()).inSeconds;
        final point=data?.sharing==true?data?.point:null;
        String status;
        if(position.hasError) { status='تعذّر قراءة موقع الحافلة. لا نعرض موقعًا تجريبيًا أو نؤكد اتصالًا حيًا.'; }
        else if(data==null || !data.sharing) { status='مشاركة موقع الحافلة غير مفعلة، أو لا توجد قراءة متاحة لهذا الحساب.'; }
        else if(point==null || age==null) { status='بانتظار أول قراءة موقع تصل من السائق.'; }
        else if(age<0 || age>90) { status='آخر قراءة قديمة أو توقيتها غير متوافق؛ ليست موقعًا حيًا مؤكدًا. ${algeriaDate(recorded!)}'; }
        else { status='آخر قراءة منذ $age ثانية، بدقة تقريبية ${data.accuracy?.round() ?? 0} متر.'; }
        return Column(children:[
          Expanded(child:FanbusMap(origin:route.originPoint,destination:route.destinationPoint,bus:position.hasError?null:point)),
          Flexible(child:SingleChildScrollView(padding:const EdgeInsets.all(12),child:Column(children:[
            Text('${route.origin} ← ${route.destination}'),Text(status),
            const Text('أخضر: الانطلاق، برتقالي: الوجهة، أزرق: آخر موقع للحافلة. لا تمثل العلامات مسار قيادة محسوبًا.'),
            controls(),
          ]))),
        ]);
      });
    })),
  );
}
