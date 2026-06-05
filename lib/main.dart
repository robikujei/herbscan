import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:io';
import 'package:image/image.dart' as img;

List<CameraDescription> cameras = [];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  cameras = await availableCameras();
  runApp(const HerbScanApp());
}

class HerbScanApp extends StatelessWidget {
  const HerbScanApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HerbScan',
      theme: ThemeData(primarySwatch: Colors.green),
      home: cameras.isNotEmpty
          ? HerbScanScreen(camera: cameras.first)
          : const Scaffold(body: Center(child: Text("No camera found"))),
      debugShowCheckedModeBanner: false,
    );
  }
}

class HerbScanScreen extends StatefulWidget {
  final CameraDescription camera;
  const HerbScanScreen({super.key, required this.camera});

  @override
  State<HerbScanScreen> createState() => _HerbScanScreenState();
}

class _HerbScanScreenState extends State<HerbScanScreen> {
  late CameraController _controller;
  late Future<void> _initializeControllerFuture;
  Interpreter? _interpreter;
  List<String> _labels = [];
  bool _isModelReady = false;
  bool _isProcessing = false;
  String _result = '';
  double _confidence = 0;

  @override
  void initState() {
    super.initState();
    _initCamera();
    _loadModel();
  }

  void _initCamera() {
    _controller = CameraController(
      widget.camera,
      ResolutionPreset.medium,
    );
    _initializeControllerFuture = _controller.initialize();
  }

  Future<void> _loadModel() async {
    try {
      _interpreter = await Interpreter.fromAsset('assets/model.tflite');
      
      final labelString = await DefaultAssetBundle.of(context)
          .loadString('assets/labels.txt');
      _labels = labelString.split('\n');
      _labels = _labels.where((l) => l.trim().isNotEmpty).toList();
      
      setState(() {
        _isModelReady = true;
        _result = 'Ready to scan';
      });
      print('✅ Model ready - ${_labels.length} plants');
    } catch (e) {
      print('❌ Error: $e');
      setState(() {
        _result = 'Model load failed';
      });
    }
  }

  Future<void> _pickImageFromGallery() async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(source: ImageSource.gallery);
    if (pickedFile != null) await _classifyImage(File(pickedFile.path));
  }

  Future<void> _takePicture() async {
    try {
      await _initializeControllerFuture;
      final XFile picture = await _controller.takePicture();
      await _classifyImage(File(picture.path));
    } catch (e) {
      print(e);
    }
  }

  Future<void> _classifyImage(File imageFile) async {
    if (_interpreter == null || !_isModelReady) {
      setState(() => _result = 'Model not ready');
      return;
    }

    setState(() {
      _isProcessing = true;
      _result = 'Analyzing...';
    });

    try {
      final bytes = await imageFile.readAsBytes();
      final image = img.decodeImage(bytes);
      if (image == null) return;

      final resized = img.copyResize(image, width: 224, height: 224);
      
      final input = List.generate(1, (i) => List.generate(224, (j) => List.generate(224, (k) => List.filled(3, 0.0))));
      
      for (int y = 0; y < 224; y++) {
        for (int x = 0; x < 224; x++) {
          final pixel = resized.getPixel(x, y);
          input[0][y][x][0] = (pixel.r.toDouble() / 127.5) - 1.0;
          input[0][y][x][1] = (pixel.g.toDouble() / 127.5) - 1.0;
          input[0][y][x][2] = (pixel.b.toDouble() / 127.5) - 1.0;
        }
      }
      
      final output = List.generate(1, (i) => List.filled(_labels.length, 0.0));
      _interpreter!.run(input, output);
      
      int maxIndex = 0;
      double maxConfidence = output[0][0];
      for (int i = 1; i < output[0].length; i++) {
        if (output[0][i] > maxConfidence) {
          maxConfidence = output[0][i];
          maxIndex = i;
        }
      }

      setState(() {
        _result = _labels[maxIndex];
        _confidence = maxConfidence * 100;
        _isProcessing = false;
      });
      
    } catch (e) {
      print('Error: $e');
      setState(() {
        _result = 'Error';
        _isProcessing = false;
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _interpreter?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('HerbScan', style: TextStyle(color: Colors.white)),
        backgroundColor: Colors.green,
        centerTitle: true,
        elevation: 0,
      ),
      body: Stack(
        children: [
          // Camera preview (fills entire screen except app bar)
          FutureBuilder<void>(
            future: _initializeControllerFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.done) {
                return CameraPreview(_controller);
              } else {
                return const Center(child: CircularProgressIndicator());
              }
            },
          ),
          
          // Semi-transparent overlay for results
          Align(
            alignment: Alignment.topCenter,
            child: Container(
              margin: const EdgeInsets.only(top: 20, left: 20, right: 20),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.7),
                borderRadius: BorderRadius.circular(20),
              ),
              child: _isProcessing
                  ? const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        ),
                        SizedBox(width: 10),
                        Text(
                          'Analyzing leaf...',
                          style: TextStyle(color: Colors.white, fontSize: 14),
                        ),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _result,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        if (_confidence > 0)
                          const SizedBox(height: 4),
                        if (_confidence > 0)
                          Text(
                            '${_confidence.toStringAsFixed(1)}% confidence',
                            style: const TextStyle(color: Colors.white70, fontSize: 12),
                          ),
                      ],
                    ),
            ),
          ),
          
          // Bottom buttons
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              margin: const EdgeInsets.only(bottom: 30),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  FloatingActionButton(
                    onPressed: _pickImageFromGallery,
                    heroTag: 'gallery',
                    backgroundColor: Colors.white,
                    child: const Icon(Icons.photo_library, color: Colors.green, size: 28),
                  ),
                  FloatingActionButton(
                    onPressed: _takePicture,
                    heroTag: 'camera',
                    backgroundColor: Colors.white,
                    child: const Icon(Icons.camera_alt, color: Colors.green, size: 28),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}