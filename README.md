name: Build APK
on:
  workflow_dispatch:
  push:
    branches: [main]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: '17'
      - uses: subosito/flutter-action@v2
        with:
          channel: stable
      - name: Generate Android project
        run: flutter create --platforms=android --org com.qareeb .
      - name: Patch permissions and minSdk
        run: |
          sed -i '/<manifest/a <uses-permission android:name="android.permission.ACCESS_WIFI_STATE"/><uses-permission android:name="android.permission.CHANGE_WIFI_STATE"/><uses-permission android:name="android.permission.BLUETOOTH"/><uses-permission android:name="android.permission.BLUETOOTH_ADMIN"/><uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/><uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/><uses-permission android:name="android.permission.BLUETOOTH_ADVERTISE"/><uses-permission android:name="android.permission.BLUETOOTH_CONNECT"/><uses-permission android:name="android.permission.BLUETOOTH_SCAN"/><uses-permission android:name="android.permission.NEARBY_WIFI_DEVICES"/>' android/app/src/main/AndroidManifest.xml
          sed -i 's/minSdk = flutter.minSdkVersion/minSdk = 23/; s/minSdkVersion flutter.minSdkVersion/minSdkVersion 23/' android/app/build.gradle* || true
      - run: flutter pub get
      - run: flutter build apk --release
      - uses: actions/upload-artifact@v4
        with:
          name: qareeb-apk
          path: build/app/outputs/flutter-apk/app-release.apkname: qareeb_app
description: Offline nearby chat
publish_to: 'none'
version: 1.0.0+1
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  flutter:
    sdk: flutter
  nearby_connections: ^4.0.0
  permission_handler: ^11.3.1
flutter:
  uses-material-design: trueimport 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:permission_handler/permission_handler.dart';

const serviceId = 'com.qareeb.chat';
const strategy = Strategy.P2P_CLUSTER;

class Msg {
  final String text;
  final bool mine;
  Msg(this.text, this.mine);
}

class Net extends ChangeNotifier {
  String myName = '';
  String status = 'متوقف';
  final Map<String, String> found = {};
  final Map<String, String> connected = {};
  final Map<String, String> _names = {};
  final Map<String, List<Msg>> chats = {};

  Future<void> start(String name) async {
    myName = name;
    await [
      Permission.location,
      Permission.bluetooth,
      Permission.bluetoothScan,
      Permission.bluetoothAdvertise,
      Permission.bluetoothConnect,
      Permission.nearbyWifiDevices,
    ].request();
    try {
      await Nearby().startAdvertising(
        name,
        strategy,
        onConnectionInitiated: _onInit,
        onConnectionResult: _onResult,
        onDisconnected: _onDisc,
        serviceId: serviceId,
      );
      await Nearby().startDiscovery(
        name,
        strategy,
        onEndpointFound: (id, n, s) {
          found[id] = n;
          notifyListeners();
        },
        onEndpointLost: (id) {
          found.remove(id);
          notifyListeners();
        },
        serviceId: serviceId,
      );
      status = 'يبحث عن أشخاص قريبين...';
    } catch (e) {
      status = 'خطأ: $e';
    }
    notifyListeners();
  }

  void _onInit(String id, ConnectionInfo info) {
    _names[id] = info.endpointName;
    Nearby().acceptConnection(
      id,
      onPayLoadRecieved: _onPayload,
      onPayloadTransferUpdate: (id, u) {},
    );
  }

  void _onResult(String id, Status s) {
    if (s == Status.CONNECTED) {
      connected[id] = _names[id] ?? found[id] ?? id;
      found.remove(id);
    }
    notifyListeners();
  }

  void _onDisc(String id) {
    connected.remove(id);
    notifyListeners();
  }

  void _onPayload(String id, Payload p) {
    if (p.type == PayloadType.BYTES && p.bytes != null) {
      final text = utf8.decode(p.bytes!);
      chats.putIfAbsent(id, () => []).add(Msg(text, false));
      notifyListeners();
    }
  }

  Future<void> connect(String id) async {
    try {
      await Nearby().requestConnection(
        myName,
        id,
        onConnectionInitiated: _onInit,
        onConnectionResult: _onResult,
        onDisconnected: _onDisc,
      );
    } catch (e) {
      status = 'تعذر الاتصال: $e';
      notifyListeners();
    }
  }

  void send(String id, String text) {
    if (text.trim().isEmpty) return;
    Nearby().sendBytesPayload(id, Uint8List.fromList(utf8.encode(text)));
    chats.putIfAbsent(id, () => []).add(Msg(text, true));
    notifyListeners();
  }
}

final net = Net();

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'قريب',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
        builder: (c, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        home: const Home(),
      );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final nameCtrl = TextEditingController();
  bool started = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('قريب')),
      body: ListenableBuilder(
        listenable: net,
        builder: (context, _) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: nameCtrl,
                    enabled: !started,
                    decoration: const InputDecoration(
                        labelText: 'اسمك', border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: started
                      ? null
                      : () {
                          final n = nameCtrl.text.trim();
                          if (n.isEmpty) return;
                          setState(() => started = true);
                          net.start(n);
                        },
                  child: const Text('ابدأ'),
                ),
              ]),
            ),
            Text(net.status),
            const Divider(),
            Expanded(
              child: ListView(children: [
                if (net.connected.isNotEmpty)
                  const ListTile(title: Text('المتصلون')),
                ...net.connected.entries.map((e) => ListTile(
                      leading: const Icon(Icons.chat),
                      title: Text(e.value),
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) =>
                                  ChatPage(id: e.key, name: e.value))),
                    )),
                if (net.found.isNotEmpty)
                  const ListTile(title: Text('أشخاص قريبون')),
                ...net.found.entries.map((e) => ListTile(
                      leading: const Icon(Icons.person_add),
                      title: Text(e.value),
                      trailing: const Text('اتصال'),
                      onTap: () => net.connect(e.key),
                    )),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class ChatPage extends StatelessWidget {
  final String id, name;
  ChatPage({super.key, required this.id, required this.name});
  final ctrl = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: ListenableBuilder(
        listenable: net,
        builder: (context, _) {
          final msgs = net.chats[id] ?? [];
          return Column(children: [
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: msgs.length,
                itemBuilder: (c, i) {
                  final m = msgs[i];
                  return Align(
                    alignment: m.mine
                        ? AlignmentDirectional.centerStart
                        : AlignmentDirectional.centerEnd,
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: m.mine
                            ? Colors.teal.shade100
                            : Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(m.text),
                    ),
                  );
                },
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: ctrl,
                      decoration: const InputDecoration(
                          hintText: 'اكتب رسالة...',
                          border: OutlineInputBorder()),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.send),
                    onPressed: () {
                      net.send(id, ctrl.text);
                      ctrl.clear();
                    },
                  ),
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }
}
# qareeb-app
تطبيق قريب للدردشة دون اتصال بين الأجهزة القريبة باستخدام Flutter وNearby Connections.
