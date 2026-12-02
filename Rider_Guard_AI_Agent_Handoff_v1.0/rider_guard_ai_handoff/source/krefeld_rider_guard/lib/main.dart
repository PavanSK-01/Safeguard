import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:geolocator/geolocator.dart';
import 'package:vibration/vibration.dart';

void main() => runApp(const RiderGuardApp());

class RiderGuardApp extends StatelessWidget {
  const RiderGuardApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Krefeld Rider Guard', debugShowCheckedModeBanner: false,
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff146b54)), useMaterial3: true),
    home: const GuardHome(),
  );
}

class Zone {
  final String id, name, description, type, geometryType;
  final List<List<double>> paths;
  final double lengthM;
  Zone({required this.id, required this.name, required this.description, required this.type, required this.geometryType, required this.paths, this.lengthM = 0});
  factory Zone.fromFeature(Map<String, dynamic> f) {
    final p = Map<String, dynamic>.from(f['properties'] ?? {});
    final g = Map<String, dynamic>.from(f['geometry'] ?? {});
    final raw = g['coordinates'];
    List<List<double>> paths = [];
    if (g['type'] == 'LineString' && raw is List) {
      paths.add(raw.map<List<double>>((c) => [ (c[0] as num).toDouble(), (c[1] as num).toDouble() ]).toList());
    } else if (g['type'] == 'MultiLineString' && raw is List) {
      for (final line in raw) { paths.add((line as List).map<List<double>>((c) => [(c[0] as num).toDouble(), (c[1] as num).toDouble()]).toList()); }
    } else if (g['type'] == 'Polygon' && raw is List && raw.isNotEmpty) {
      paths.add((raw[0] as List).map<List<double>>((c) => [(c[0] as num).toDouble(), (c[1] as num).toDouble()]).toList());
    }
    return Zone(id: '${p['id'] ?? f['id'] ?? ''}', name: '${p['name'] ?? 'Unnamed zone'}', description: '${p['description'] ?? ''}', type: '${p['type'] ?? 'restricted'}', geometryType: '${g['type'] ?? ''}', paths: paths, lengthM: (p['length_m'] as num?)?.toDouble() ?? 0);
  }
}

class ZoneEngine {
  static const restricted = <String>[
    'Hochstraße — St.-Anton-Straße to Mittelstraße', 'Dionysiusplatz',
    'Rheinstraße — Dionysiusplatz to Königstraße', 'Angerhausenstraße — Hochstraße to Mennoniten-Kirch-Straße',
    'Mennoniten-Kirch-Straße — Angerhausenstraße to Rheinstraße', 'Mennoniten-Kirch-Straße — Marktstraße to Ev.-Kirch-Straße',
    'Marktstraße — Königstraße to Breite Straße', 'Schwanenmarkt',
    'Evertsstraße — Wiedenhofstraße to Schwanenmarkt', 'Neumarkt',
    'Neusser Straße — Hansastraße to Südwall', 'Gladbacher Straße — Lewerentzstraße to Neusser Straße',
  ];
  static const alwaysAllowed = <String>[
    'Von-der-Leyen-Platz', 'Luth.-Kirch-Straße — St.-Anton-Straße to Gartenstraße',
    'Carl-Wilhelm-Straße — Klosterstraße to Luth.-Kirch-Straße',
    'Hansastraße — Gladbacher Straße to Petersstraße',
    'Mühlenstraße — Stephanstraße to Dreikönigenstraße', 'Anne-Frank-Platz access road',
  ];
  // Local German time. Permission window: 19:00–09:00; Thursday starts 21:00.
  static bool cyclingPermitted(DateTime local) {
    final t = local.hour * 60 + local.minute;
    if (t < 9 * 60) return true; // previous evening's opening applies until 09:00
    final start = local.weekday == DateTime.thursday ? 21 * 60 : 19 * 60;
    return t >= start;
  }
  static String nextOpening(DateTime local) => local.weekday == DateTime.thursday ? '21:00' : '19:00';

  static double distanceToZoneMeters(double lat, double lon, Zone z) {
    var best = double.infinity;
    for (final path in z.paths) {
      if (path.length < 2) continue;
      if (z.geometryType == 'Polygon' || z.geometryType == 'MultiPolygon') {
        if (_insidePolygon(lon, lat, path)) return 0;
      }
      for (var i = 0; i < path.length - 1; i++) {
        final d = _pointSegmentMeters(lat, lon, path[i][1], path[i][0], path[i+1][1], path[i+1][0]);
        if (d < best) best = d;
      }
    }
    return best;
  }
  static double _pointSegmentMeters(double lat, double lon, double lat1, double lon1, double lat2, double lon2) {
    const r = 6371000.0;
    final cos = math.cos(lat * math.pi / 180);
    double x(double lo) => (lo - lon) * math.pi / 180 * r * cos;
    double y(double la) => (la - lat) * math.pi / 180 * r;
    final ax=x(lon1), ay=y(lat1), bx=x(lon2), by=y(lat2);
    final dx=bx-ax, dy=by-ay;
    final denom=dx*dx+dy*dy;
    final t=denom == 0 ? 0.0 : ((-ax)*dx+(-ay)*dy)/denom;
    final u=t.clamp(0.0,1.0);
    return math.sqrt(math.pow(ax+u*dx,2)+math.pow(ay+u*dy,2));
  }
  static bool _insidePolygon(double lon, double lat, List<List<double>> ring) {
    var inside=false;
    for (int i=0,j=ring.length-1; i<ring.length; j=i++) {
      final xi=ring[i][0], yi=ring[i][1], xj=ring[j][0], yj=ring[j][1];
      final cross=((yi>lat)!=(yj>lat)) && (lon < (xj-xi)*(lat-yi)/(yj-yi+1e-15)+xi);
      if (cross) inside=!inside;
    }
    return inside;
  }
}

class GuardHome extends StatefulWidget { const GuardHome({super.key}); @override State<GuardHome> createState()=>_GuardHomeState(); }
class _GuardHomeState extends State<GuardHome> {
  final notifications=FlutterLocalNotificationsPlugin();
  final tts=FlutterTts();
  StreamSubscription<Position>? sub;
  List<Zone> zones=[];
  bool running=false, geometryLoaded=false, voice=true, vibration=true;
  String status='Not monitoring';
  String lastAlert='';
  Position? position;
  final Map<String,DateTime> lastSent={};

  @override void initState(){super.initState(); _init();}
  Future<void> _init() async {
    const android=AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios=DarwinInitializationSettings();
    await notifications.initialize(const InitializationSettings(android: android, iOS: ios));
    await notifications.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.requestPermissions(alert: true, badge: false, sound: true);
    await notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    await tts.setLanguage('en-US');
    try {
      final raw=await rootBundle.loadString('assets/krefeld_zones.geojson');
      final json=jsonDecode(raw) as Map<String,dynamic>;
      zones=(json['features'] as List).map((f)=>Zone.fromFeature(Map<String,dynamic>.from(f))).toList();
      geometryLoaded=zones.isNotEmpty;
    } catch (_) { geometryLoaded=false; }
    if(mounted) setState((){});
  }
  Future<bool> _permissions() async {
    if(!await Geolocator.isLocationServiceEnabled()){setState(()=>status='Enable Location Services');return false;}
    var p=await Geolocator.checkPermission();
    if(p==LocationPermission.denied) p=await Geolocator.requestPermission();
    if(p==LocationPermission.denied || p==LocationPermission.deniedForever){setState(()=>status='Location permission required');return false;}
    if(p!=LocationPermission.always){setState(()=>status='For background alerts, set location permission to Always / Allow all the time in Settings.');}
    return true;
  }
  Future<void> toggle() async {
    if(running){await sub?.cancel();sub=null;setState(() { running=false; status='Monitoring stopped'; });return;}
    if(!await _permissions()) return;
    final ok=await Geolocator.isLocationServiceEnabled(); if(!ok)return;
    final LocationSettings settings = defaultTargetPlatform == TargetPlatform.android
      ? AndroidSettings(accuracy: LocationAccuracy.high, distanceFilter: 8, intervalDuration: const Duration(seconds: 3), foregroundNotificationConfig: const ForegroundNotificationConfig(notificationTitle: 'Krefeld Rider Guard active', notificationText: 'Monitoring nearby pedestrian-zone restrictions', enableWakeLock: true, setOngoing: true))
      : AppleSettings(accuracy: LocationAccuracy.high, distanceFilter: 8, activityType: ActivityType.fitness, pauseLocationUpdatesAutomatically: false, showBackgroundLocationIndicator: true);
    sub=Geolocator.getPositionStream(locationSettings:settings).listen((p){position=p;_evaluate(p);if(mounted)setState(()=>status='Monitoring location');},onError:(e){if(mounted)setState(()=>status='Location error: $e');});
    setState(() { running=true; status='Monitoring active'; });
  }
  Future<void> _evaluate(Position p) async {
    if(!geometryLoaded) return;
    final now=DateTime.now();
    for(final z in zones.where((z)=>z.type=='restricted')){
      final d=ZoneEngine.distanceToZoneMeters(p.latitude,p.longitude,z);
      if(d>500 || ZoneEngine.cyclingPermitted(now)) continue;
      final level = d <= 50 ? 50.0 : d <= 200 ? 200.0 : 500.0;
      final key='${z.id}-$level';
      final prev=lastSent[key];
      if(prev!=null && now.difference(prev).inMinutes<5) continue;
      lastSent[key]=now;
      final msg='Pedestrian zone ahead. ${z.name}. Cycling is currently prohibited. Please use another route.';
      await _notify('PEDESTRIAN ZONE AHEAD', '${z.name} · ${d.round()} m away. Cycling prohibited now.');
      if(vibration && (await Vibration.hasVibrator() ?? false)) await Vibration.vibrate(duration:350);
      if(voice){await tts.speak(msg);}
      lastAlert='${z.name} · ${d.round()} m';
      break;
    }
  }
  Future<void> _notify(String title,String body) async {
    const details=NotificationDetails(android:AndroidNotificationDetails('rider_guard_alerts','Rider Guard alerts',channelDescription:'Pedestrian-zone safety warnings',importance:Importance.max,priority:Priority.high,playSound:true),iOS:DarwinNotificationDetails(presentAlert:true,presentBadge:false,presentSound:true));
    await notifications.show(101,title,body,details);
  }
  @override void dispose(){sub?.cancel();tts.stop();super.dispose();}
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Krefeld Rider Guard'),centerTitle:false),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      Card(color:running?Colors.green.shade50:Colors.orange.shade50,child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[Icon(running?Icons.gps_fixed:Icons.gps_off,color:running?Colors.green:Colors.orange),const SizedBox(width:8),Text(running?'MONITORING ACTIVE':'MONITORING OFF',style:const TextStyle(fontWeight:FontWeight.bold))]),
        const SizedBox(height:8),Text(status),
        if(position!=null) Text('GPS accuracy: ${position!.accuracy.round()} m · ${position!.latitude.toStringAsFixed(5)}, ${position!.longitude.toStringAsFixed(5)}',style:Theme.of(context).textTheme.bodySmall),
        if(lastAlert.isNotEmpty) Text('Last alert: $lastAlert'),
        const SizedBox(height:12),SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:toggle,icon:Icon(running?Icons.stop:Icons.play_arrow),label:Text(running?'Stop monitoring':'Start monitoring'))),
      ]))),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('IMPORTANT — MAP DATA NOT INSTALLED',style:TextStyle(fontWeight:FontWeight.bold,color:Colors.deepOrange)),
        const SizedBox(height:8),const Text('This build contains the rule engine, GPS monitoring and alert interface, but no verified street geometry yet. It will not issue zone alerts until a reviewed GeoJSON dataset is installed. Do not rely on this prototype for legal or road-safety decisions.'),
        const SizedBox(height:8),Text('Geometry status: ${geometryLoaded?'Loaded (${zones.length} features)':'Pending verification'}'),
      ]))),
      const SizedBox(height:8),Text('Cycling permission schedule',style:Theme.of(context).textTheme.titleLarge),
      const ListTile(leading:Icon(Icons.schedule),title:Text('Monday, Tuesday, Wednesday, Friday, Saturday, Sunday'),subtitle:Text('Permitted 19:00–09:00; restricted 09:00–19:00')),
      const ListTile(leading:Icon(Icons.schedule),title:Text('Thursday'),subtitle:Text('Permitted 21:00–09:00; restricted 09:00–21:00')),
      const ListTile(leading:Icon(Icons.check_circle,color:Colors.green),title:Text('6 always-permitted areas'),subtitle:Text('Still obey walking-speed and pedestrian-priority rules')),
      SwitchListTile(value:voice,onChanged:(v)=>setState(()=>voice=v),title:const Text('Voice warnings')),
      SwitchListTile(value:vibration,onChanged:(v)=>setState(()=>vibration=v),title:const Text('Vibration warnings')),
      const SizedBox(height:8),const Text('Background operation requires location permission set to Always on iOS or Allow all the time on Android. Android may show a persistent foreground-service notification. Battery optimisation can affect reliability.'),
    ]),
  );
}
