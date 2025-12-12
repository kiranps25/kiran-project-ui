import 'package:flutter/material.dart';
import 'package:flutter_libserialport/flutter_libserialport.dart';
import 'dart:typed_data';
import 'dart:async';
import 'dart:ui';

void main() {
  runApp(const LoRaChatApp());
}

class LoRaChatApp extends StatelessWidget {
  const LoRaChatApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LoRa Chat Master',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0A0E27),
        primaryColor: const Color(0xFF6C63FF),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF6C63FF),
          secondary: Color(0xFF00D9FF),
          surface: Color(0xFF1A1F3A),
        ),
        fontFamily: 'Roboto',
      ),
      home: const ChatScreen(),
    );
  }
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({Key? key}) : super(key: key);

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with TickerProviderStateMixin {
  SerialPort? _port;
  SerialPortReader? _reader;
  final TextEditingController _messageController = TextEditingController();
  final List<ChatMessage> _messages = [];
  final ScrollController _scrollController = ScrollController();
  
  String? _selectedPort;
  List<String> _availablePorts = [];
  bool _isConnected = false;
  StreamSubscription? _subscription;
  
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  // Buffer to handle partial serial data
  String _serialBuffer = '';

  @override
  void initState() {
    super.initState();
    _getAvailablePorts();
    
    // Pulse animation for connection indicator
    _pulseController = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    )..repeat(reverse: true);
    
    _pulseAnimation = Tween<double>(begin: 0.5, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  void _getAvailablePorts() {
    setState(() {
      _availablePorts = SerialPort.availablePorts;
      if (_availablePorts.isNotEmpty) {
        _selectedPort = _availablePorts.first;
      }
    });
  }

  void _connect() {
    if (_selectedPort == null) return;

    try {
      _port = SerialPort(_selectedPort!);
      
      if (!_port!.openReadWrite()) {
        print('Failed to open port: ${SerialPort.lastError}');
        return;
      }

      final config = SerialPortConfig();
      config.baudRate = 115200;
      config.bits = 8;
      config.stopBits = 1;
      config.parity = 0;
      _port!.config = config;

      _reader = SerialPortReader(_port!);
      _subscription = _reader!.stream.listen(
        (data) {
          // Add incoming data to buffer
          _serialBuffer += String.fromCharCodes(data);
          
          // Process complete lines
          _processSerialBuffer();
        },
        onError: (error) {
          print('Read error: $error');
        },
      );

      setState(() {
        _isConnected = true;
      });
      print('Connected to $_selectedPort');
    } catch (e) {
      print('Connection error: $e');
    }
  }

  void _disconnect() {
    _subscription?.cancel();
    _reader?.close();
    _port?.close();
    
    setState(() {
      _isConnected = false;
    });
    _serialBuffer = ''; // Clear buffer on disconnect
    print('Disconnected');
  }

  void _processSerialBuffer() {
    // Split buffer by newlines
    List<String> lines = _serialBuffer.split('\n');
    
    // Keep the last incomplete line in buffer
    _serialBuffer = lines.removeLast();
    
    // Process complete lines
    for (String line in lines) {
      String trimmedLine = line.trim();
      if (trimmedLine.isNotEmpty) {
        _handleReceivedData(trimmedLine);
      }
    }
  }

  void _handleReceivedData(String data) {
    print('Raw data received: $data'); // Debug print
    
    // Check if it contains [RECEIVED] tag
    if (data.contains('[RECEIVED]')) {
      final msg = data.replaceAll('[RECEIVED]', '').trim();
      if (msg.isNotEmpty) {
        _addMessage(msg, MessageType.received);
      }
    }
    // Ignore [SENT] confirmations
    else if (data.contains('[SENT]')) {
      print('Ignoring [SENT]: $data');
    }
    // Ignore system messages
    else if (data.contains('LoRa') || 
             data.contains('Ready') || 
             data.contains('ERROR') ||
             data.contains('Master') ||
             data.contains('Slave')) {
      print('Ignoring system: $data');
    }
    // Everything else is treated as SLAVE message
    else {
      _addMessage(data, MessageType.received);
      print('Added as slave message: $data');
    }
  }

  void _sendMessage() {
    if (!_isConnected || _messageController.text.trim().isEmpty) return;

    final message = _messageController.text.trim();
    
    try {
      final data = Uint8List.fromList('$message\n'.codeUnits);
      _port!.write(data);
      
      _addMessage(message, MessageType.sent);
      _messageController.clear();
    } catch (e) {
      print('Send error: $e');
    }
  }

  void _addMessage(String text, MessageType type) {
    setState(() {
      _messages.add(ChatMessage(text: text, type: type, time: DateTime.now()));
    });
    _scrollToBottom();
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _disconnect();
    _messageController.dispose();
    _scrollController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF0A0E27),
              Color(0xFF1A1F3A),
              Color(0xFF0A0E27),
            ],
          ),
        ),
        child: Column(
          children: [
            _buildGlassAppBar(),
            Expanded(
              child: ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.all(16),
                itemCount: _messages.length,
                itemBuilder: (context, index) {
                  return _buildMessageBubble(_messages[index], index);
                },
              ),
            ),
            _buildGlassInputArea(),
          ],
        ),
      ),
    );
  }

  Widget _buildGlassAppBar() {
    return ClipRRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: EdgeInsets.only(
            top: MediaQuery.of(context).padding.top + 8,
            bottom: 16,
            left: 16,
            right: 16,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withOpacity(0.1),
                Colors.white.withOpacity(0.05),
              ],
            ),
            border: Border(
              bottom: BorderSide(
                color: Colors.white.withOpacity(0.2),
                width: 1,
              ),
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [
                      const Color(0xFF6C63FF).withOpacity(0.3),
                      const Color(0xFF00D9FF).withOpacity(0.3),
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF6C63FF).withOpacity(0.5),
                      blurRadius: 20,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.wifi_tethering,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'LoRa Chat',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      'Master Station',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withOpacity(0.7),
                      ),
                    ),
                  ],
                ),
              ),
              _buildGlassDropdown(),
              const SizedBox(width: 8),
              AnimatedBuilder(
                animation: _pulseAnimation,
                builder: (context, child) {
                  return GestureDetector(
                    onTap: _isConnected ? _disconnect : _connect,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        gradient: LinearGradient(
                          colors: _isConnected
                              ? [
                                  const Color(0xFF00FF87).withOpacity(0.3),
                                  const Color(0xFF60EFFF).withOpacity(0.3),
                                ]
                              : [
                                  const Color(0xFFFF0080).withOpacity(0.3),
                                  const Color(0xFFFF8C00).withOpacity(0.3),
                                ],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: _isConnected
                                ? const Color(0xFF00FF87)
                                    .withOpacity(0.6 * _pulseAnimation.value)
                                : const Color(0xFFFF0080)
                                    .withOpacity(0.6 * _pulseAnimation.value),
                            blurRadius: 20 * _pulseAnimation.value,
                            spreadRadius: 2 * _pulseAnimation.value,
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _isConnected ? Icons.wifi : Icons.wifi_off,
                            color: Colors.white,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _isConnected ? 'ONLINE' : 'OFFLINE',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              IconButton(
                icon: const Icon(Icons.refresh, color: Colors.white),
                onPressed: _getAvailablePorts,
                tooltip: 'Refresh Ports',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGlassDropdown() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: Colors.white.withOpacity(0.2),
              width: 1,
            ),
          ),
          child: DropdownButton<String>(
            value: _selectedPort,
            dropdownColor: const Color(0xFF1A1F3A),
            style: const TextStyle(color: Colors.white, fontSize: 14),
            underline: Container(),
            icon: const Icon(Icons.arrow_drop_down, color: Colors.white),
            items: _availablePorts.map((port) {
              return DropdownMenuItem(value: port, child: Text(port));
            }).toList(),
            onChanged: _isConnected
                ? null
                : (value) {
                    setState(() {
                      _selectedPort = value;
                    });
                  },
          ),
        ),
      ),
    );
  }

  Widget _buildMessageBubble(ChatMessage message, int index) {
    Color bubbleColor;
    Color glowColor;
    Alignment alignment;
    String prefix;

    switch (message.type) {
      case MessageType.sent:
        bubbleColor = const Color(0xFF6C63FF);
        glowColor = const Color(0xFF6C63FF);
        alignment = Alignment.centerLeft;
        prefix = 'MASTER';
        break;
      case MessageType.received:
        bubbleColor = const Color(0xFF00D9FF);
        glowColor = const Color(0xFF00D9FF);
        alignment = Alignment.centerRight;
        prefix = 'SLAVE';
        break;
      case MessageType.system:
        bubbleColor = const Color(0xFF8B8B8B);
        glowColor = const Color(0xFF8B8B8B);
        alignment = Alignment.center;
        prefix = 'SYSTEM';
        break;
    }

    return TweenAnimationBuilder<double>(
      duration: const Duration(milliseconds: 500),
      tween: Tween(begin: 0.0, end: 1.0),
      builder: (context, value, child) {
        return Transform.scale(
          scale: value,
          child: Opacity(
            opacity: value,
            child: Align(
              alignment: alignment,
              child: Container(
                margin: const EdgeInsets.only(bottom: 12),
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.of(context).size.width * 0.75,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            bubbleColor.withOpacity(0.2),
                            bubbleColor.withOpacity(0.1),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: bubbleColor.withOpacity(0.4),
                          width: 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: glowColor.withOpacity(0.3),
                            blurRadius: 15,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            prefix,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: bubbleColor,
                              letterSpacing: 1.5,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            message.text,
                            style: const TextStyle(
                              fontSize: 15,
                              color: Colors.white,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _formatTime(message.time),
                            style: TextStyle(
                              fontSize: 10,
                              color: Colors.white.withOpacity(0.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildGlassInputArea() {
    return ClipRRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withOpacity(0.1),
                Colors.white.withOpacity(0.05),
              ],
            ),
            border: Border(
              top: BorderSide(
                color: Colors.white.withOpacity(0.2),
                width: 1,
              ),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.2),
                          width: 1,
                        ),
                      ),
                      child: TextField(
                        controller: _messageController,
                        enabled: _isConnected,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          hintText: 'Type your message...',
                          hintStyle: TextStyle(
                            color: Colors.white.withOpacity(0.4),
                          ),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 14,
                          ),
                        ),
                        onSubmitted: (_) => _sendMessage(),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              GestureDetector(
                onTap: _isConnected ? _sendMessage : null,
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: _isConnected
                          ? [
                              const Color(0xFF6C63FF),
                              const Color(0xFF00D9FF),
                            ]
                          : [
                              Colors.grey.withOpacity(0.3),
                              Colors.grey.withOpacity(0.2),
                            ],
                    ),
                    boxShadow: _isConnected
                        ? [
                            BoxShadow(
                              color: const Color(0xFF6C63FF).withOpacity(0.5),
                              blurRadius: 20,
                              spreadRadius: 2,
                            ),
                          ]
                        : [],
                  ),
                  child: const Icon(
                    Icons.send_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatTime(DateTime time) {
    return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }
}

enum MessageType { sent, received, system }

class ChatMessage {
  final String text;
  final MessageType type;
  final DateTime time;

  ChatMessage({required this.text, required this.type, required this.time});
}
