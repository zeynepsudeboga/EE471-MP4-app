import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart';

// Backend server 1 runs on my laptop. The phone and the laptop must be on the same network.
const String backend1 = 'http://192.168.1.9:5050';
// Backend server 2 runs in a Docker container on my Azure VM.
const String backend2 = 'http://9.205.88.220';

void main() => runApp(const DigiVincentApp());

class DigiVincentApp extends StatelessWidget {
  const DigiVincentApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Digi Vincent',
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final chatInput = TextEditingController();
  final promptInput = TextEditingController();
  final speech = SpeechToText();
  final List<Map<String, String>> messages = [];
  Uint8List? image;
  bool listening = false;
  bool waitingChat = false;
  bool waitingImage = false;
  Uint8List? grayImage;
  String resolution = '';
  bool waitingCloud = false;

  // Voice input button: the phone's speech service turns speech into text
  Future<void> toggleVoice() async {
    if (listening) {
      await speech.stop();
      setState(() => listening = false);
      return;
    }
    final ok = await speech.initialize();
    if (!ok) {
      showError('Speech recognition is not available');
      return;
    }
    setState(() => listening = true);
    await speech.listen(
      listenOptions: SpeechListenOptions(localeId: 'en_US'),
      onResult: (result) {
        setState(() {
          chatInput.text = result.recognizedWords;
          if (result.finalResult) listening = false;
        });
      },
    );
  }

  // Send button: the whole chat history goes to backend 1, the reply comes back
  Future<void> sendMessage() async {
    final text = chatInput.text.trim();
    if (text.isEmpty) return;
    setState(() {
      messages.add({'role': 'user', 'content': text});
      chatInput.clear();
      waitingChat = true;
    });
    try {
      final res = await http.post(
        Uri.parse('$backend1/api/chat'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'messages': messages}),
      );
      final data = jsonDecode(res.body);
      setState(() => messages.add({'role': 'assistant', 'content': '${data['reply'] ?? data['error']}'}));
    } catch (e) {
      showError('Backend 1 error: $e');
    } finally {
      setState(() => waitingChat = false);
    }
  }

  // Paint button: the prompt goes to backend 1, a PNG comes back as base64
  Future<void> paint() async {
    final prompt = promptInput.text.trim();
    if (prompt.isEmpty) return;
    setState(() => waitingImage = true);
    try {
      final res = await http.post(
        Uri.parse('$backend1/api/image'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'prompt': prompt}),
      );
      final data = jsonDecode(res.body);
      final b64 = (data['image'] as String).split(',').last;
      setState(() => image = base64Decode(b64));
    } catch (e) {
      showError('Backend 1 error: $e');
    } finally {
      setState(() => waitingImage = false);
    }
  }

  // Colorize button: the painted image goes to backend 2 in the cloud
  Future<void> colorize() async {
    if (image == null) {
      showError('Paint an image first');
      return;
    }
    setState(() => waitingCloud = true);
    final body = jsonEncode({'image': base64Encode(image!)});
    const headers = {'Content-Type': 'application/json'};
    try {
      final res1 = await http.post(Uri.parse('$backend2/get/resolution'), headers: headers, body: body);
      final size = jsonDecode(res1.body);
      final res2 = await http.post(Uri.parse('$backend2/convert/grayscale'), headers: headers, body: body);
      final gray = jsonDecode(res2.body);
      setState(() {
        resolution = 'Resolution: ${size['width']} x ${size['height']}';
        grayImage = base64Decode((gray['image'] as String).split(',').last);
      });
    } catch (e) {
      showError('Backend 2 error: $e');
    } finally {
      setState(() => waitingCloud = false);
    }
  }

  void showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  BoxDecoration box() => BoxDecoration(
        border: Border.all(color: Colors.grey),
        borderRadius: BorderRadius.circular(8),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Digi Vincent')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          // Chat output box
          Container(
            height: 230,
            padding: const EdgeInsets.all(8),
            decoration: box(),
            child: ListView(
              children: [
                for (final m in messages)
                  Align(
                    alignment: m['role'] == 'user' ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: m['role'] == 'user' ? Colors.indigo.shade100 : Colors.amber.shade100,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(m['content']!),
                    ),
                  ),
                if (waitingChat) const Text('Vincent is thinking...'),
              ],
            ),
          ),
          const SizedBox(height: 8),
          // Voice input button + chat input box + send message button
          Row(
            children: [
              IconButton(icon: Icon(listening ? Icons.stop : Icons.mic), onPressed: toggleVoice),
              Expanded(
                child: TextField(
                  controller: chatInput,
                  decoration: const InputDecoration(hintText: 'Chat input', border: OutlineInputBorder()),
                ),
              ),
              IconButton(icon: const Icon(Icons.send), onPressed: waitingChat ? null : sendMessage),
            ],
          ),
          const SizedBox(height: 20),
          // Prompt input box + paint button
          TextField(
            controller: promptInput,
            decoration: const InputDecoration(hintText: 'Prompt input', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: waitingImage ? null : paint,
            icon: const Icon(Icons.brush),
            label: const Text('Paint'),
          ),
          // Colorize button (backend 2, cloud)
          OutlinedButton.icon(
            onPressed: waitingCloud ? null : colorize,
            icon: const Icon(Icons.filter_b_and_w),
            label: const Text('Colorize'),
          ),
          const SizedBox(height: 8),
          // Image output box
          Container(
            height: 300,
            decoration: box(),
            child: waitingImage
                ? const Center(child: CircularProgressIndicator())
                : image == null
                    ? const Center(child: Text('Image output'))
                    : Image.memory(image!, fit: BoxFit.contain),
          ),
          const SizedBox(height: 8),
          if (waitingCloud) const Center(child: CircularProgressIndicator()),
          if (resolution.isNotEmpty) Text(resolution, textAlign: TextAlign.center),
          if (grayImage != null)
            Container(
              height: 300,
              decoration: box(),
              child: Image.memory(grayImage!, fit: BoxFit.contain),
            ),
        ],
      ),
    );
  }
}
