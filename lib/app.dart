import 'dart:convert';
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
      Permission.locationWhenInUse,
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
        onEndpointFound: (id, endpointName, serviceId) {
          found[id] = endpointName;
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
      onPayloadTransferUpdate: (id, update) {},
    );
  }

  void _onResult(String id, Status status) {
    if (status == Status.CONNECTED) {
      connected[id] = _names[id] ?? found[id] ?? id;
      found.remove(id);
      notifyListeners();
    }
  }

  void _onDisc(String id) {
    connected.remove(id);
    notifyListeners();
  }

  void _onPayload(String id, Payload payload) {
    if (payload.type == PayloadType.BYTES && payload.bytes != null) {
      final text = utf8.decode(payload.bytes!);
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

  Future<void> send(String id, String text) async {
    if (text.trim().isEmpty) return;

    await Nearby().sendBytesPayload(
      id,
      Uint8List.fromList(utf8.encode(text)),
    );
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
        theme: ThemeData(
          colorSchemeSeed: Colors.teal,
          useMaterial3: true,
        ),
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: child!,
        ),
        home: const Home(),
      );
}

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final nameController = TextEditingController();
  bool started = false;

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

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
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: nameController,
                      enabled: !started,
                      decoration: const InputDecoration(
                        labelText: 'اسمك',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: started
                        ? null
                        : () {
                            final name = nameController.text.trim();
                            if (name.isEmpty) return;
                            setState(() => started = true);
                            net.start(name);
                          },
                    child: const Text('ابدأ'),
                  ),
                ],
              ),
            ),
            Text(net.status),
            const Divider(),
            Expanded(
              child: ListView(
                children: [
                  if (net.connected.isNotEmpty)
                    const ListTile(title: Text('المتصلون')),
                  ...net.connected.entries.map(
                    (entry) => ListTile(
                      leading: const Icon(Icons.chat),
                      title: Text(entry.value),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ChatPage(
                            id: entry.key,
                            name: entry.value,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (net.found.isNotEmpty)
                    const ListTile(title: Text('أشخاص قريبون')),
                  ...net.found.entries.map(
                    (entry) => ListTile(
                      leading: const Icon(Icons.person_add),
                      title: Text(entry.value),
                      trailing: const Text('اتصال'),
                      onTap: () => net.connect(entry.key),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ChatPage extends StatefulWidget {
  final String id;
  final String name;

  const ChatPage({super.key, required this.id, required this.name});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final controller = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: ListenableBuilder(
        listenable: net,
        builder: (context, _) {
          final messages = net.chats[widget.id] ?? [];

          return Column(
            children: [
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final message = messages[index];
                    return Align(
                      alignment: message.mine
                          ? AlignmentDirectional.centerStart
                          : AlignmentDirectional.centerEnd,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: message.mine
                              ? Colors.teal.shade100
                              : Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(message.text),
                      ),
                    );
                  },
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: controller,
                          decoration: const InputDecoration(
                            hintText: 'اكتب رسالة...',
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: (text) {
                            net.send(widget.id, text);
                            controller.clear();
                          },
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.send),
                        onPressed: () {
                          net.send(widget.id, controller.text);
                          controller.clear();
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
