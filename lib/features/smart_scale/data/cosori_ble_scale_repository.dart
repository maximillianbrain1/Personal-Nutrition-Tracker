import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';
import 'package:opennutritracker/features/smart_scale/data/cosori_crypto.dart';
import 'package:opennutritracker/features/smart_scale/data/cosori_food_codec.dart';
import 'package:opennutritracker/features/smart_scale/data/cosori_packet_decoder.dart';
import 'package:opennutritracker/features/smart_scale/data/generic_scale_packet_decoder.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_food_profile.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/smart_scale_device.dart';
import 'package:opennutritracker/features/smart_scale/domain/repository/scale_repository.dart';
import 'package:universal_ble/universal_ble.dart';

class CosoriBleScaleRepository implements ScaleRepository {
  static const _serviceUuid = '0000fff0-0000-1000-8000-00805f9b34fb';
  static const _notifyUuid = '0000fff1-0000-1000-8000-00805f9b34fb';
  static const _writeUuid = '0000fff2-0000-1000-8000-00805f9b34fb';
  static const _manufacturerUuid = '00002a29-0000-1000-8000-00805f9b34fb';
  static const _modelUuid = '00002a24-0000-1000-8000-00805f9b34fb';
  static const _batteryServiceUuid = '0000180f-0000-1000-8000-00805f9b34fb';
  static const _batteryUuid = '00002a19-0000-1000-8000-00805f9b34fb';
  static const _deviceInfoServiceUuid = '0000180a-0000-1000-8000-00805f9b34fb';
  static const _companyId = 0x06d0;
  static const _selectionKey = 'CosoriSmartScaleSelection';

  static const maxReconnectAttempts = 5;
  static const _reconnectDelaysSeconds = [2, 4, 8, 15, 30];

  final Duration idleDisconnectTimeout;
  final _log = Logger('CosoriBleScaleRepository');

  final _readingController = StreamController<ScaleReading>.broadcast();
  final _statusController = StreamController<ScaleConnectionStatus>.broadcast();
  final _devicesController =
      StreamController<List<SmartScaleDevice>>.broadcast();
  final _frameController = StreamController<CosoriFrame>.broadcast();
  CosoriFrameReassembler _reassembler = CosoriFrameReassembler();
  final _random = Random.secure();
  final Map<String, SmartScaleDevice> _devices = {};

  StreamSubscription<BleDevice>? _scanSubscription;
  StreamSubscription<Uint8List>? _notificationSubscription;
  StreamSubscription<bool>? _connectionSubscription;
  Timer? _scanTimer;
  Timer? _reconnectTimer;
  Timer? _idleDisconnectTimer;
  Uint8List? _sessionKey;
  Uint8List? _sessionIv;
  String? _connectedDeviceId;
  ScaleProtocol _connectedProtocol = ScaleProtocol.cosori;
  int _sequence = 0;
  int? _batteryPercent;
  bool? _tared;
  ScaleReading? _latestReading;
  ScaleConnectionStatus _status = ScaleConnectionStatus.idle;
  SmartScaleDevice? _selectedDevice;
  bool _shouldReconnect = false;
  int _reconnectAttempts = 0;
  int _activeSessionLeases = 0;
  ScaleFoodProfile? _foodProfile;
  ScaleReading? _pendingFoodReading;
  bool _foodWriteActive = false;
  bool _foodModeEnabled = false;
  int _foodRefreshCount = 0;

  CosoriBleScaleRepository({
    this.idleDisconnectTimeout = const Duration(minutes: 3),
  });

  @override
  Stream<ScaleReading> get readings => _readingController.stream;

  @override
  Stream<ScaleConnectionStatus> get connectionStatus =>
      _statusController.stream;

  @override
  Stream<List<SmartScaleDevice>> get discoveredDevices =>
      _devicesController.stream;

  @override
  ScaleConnectionStatus get currentStatus => _status;

  @override
  SmartScaleDevice? get selectedDevice => _selectedDevice;

  @override
  ScaleReading? get latestReading => _latestReading;

  int get activeSessionLeases => _activeSessionLeases;
  int get reconnectAttempts => _reconnectAttempts;

  void _setStatus(ScaleConnectionStatus value) {
    if (_status == value) return;
    _status = value;
    _statusController.add(value);
  }

  void _emitReading(ScaleReading reading) {
    _latestReading = reading;
    _readingController.add(reading);
  }

  @override
  void acquireSession() {
    _activeSessionLeases++;
    _idleDisconnectTimer?.cancel();
    _idleDisconnectTimer = null;
  }

  @override
  Future<void> releaseSession({bool clearFoodDisplay = true}) async {
    if (_activeSessionLeases > 0) {
      _activeSessionLeases--;
    }
    if (clearFoodDisplay) {
      await clearFoodProfile();
    }
    if (_activeSessionLeases == 0 &&
        (_status == ScaleConnectionStatus.connected ||
            _status == ScaleConnectionStatus.connecting)) {
      _idleDisconnectTimer?.cancel();
      _idleDisconnectTimer = Timer(idleDisconnectTimeout, () {
        if (_activeSessionLeases == 0) {
          unawaited(disconnect());
        }
      });
    }
  }

  @override
  Future<void> loadSelection() async {
    final encoded = await SecureAppStorageProvider.secureAppStorage.read(
      key: _selectionKey,
    );
    if (encoded == null) return;
    try {
      final json = jsonDecode(encoded) as Map<String, dynamic>;
      final address = base64Decode(json['address'] as String);
      final protocolName = json['protocol'] as String?;
      final protocol = ScaleProtocol.values.firstWhere(
        (p) => p.name == protocolName,
        orElse: () => ScaleProtocol.cosori,
      );
      if (protocol == ScaleProtocol.cosori && address.length != 6) return;
      _selectedDevice = SmartScaleDevice(
        id: json['id'] as String,
        name: json['name'] as String,
        addressBytes: address,
        protocol: protocol,
      );
    } on Object {
      await SecureAppStorageProvider.secureAppStorage.delete(
        key: _selectionKey,
      );
    }
  }

  @override
  Future<void> startScanning() async {
    _shouldReconnect = false;
    _reconnectAttempts = 0;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await stopScanning();
    _devices.clear();
    _devicesController.add(const []);
    try {
      await UniversalBle.requestPermissions();
      final availability = await UniversalBle.getBluetoothAvailabilityState();
      if (availability != AvailabilityState.poweredOn) {
        _setStatus(ScaleConnectionStatus.bluetoothOff);
        return;
      }
      _scanSubscription = UniversalBle.scanStream.listen(_handleScanResult);
      _setStatus(ScaleConnectionStatus.scanning);
      await UniversalBle.startScan();
      _scanTimer = Timer(
        const Duration(seconds: 15),
        () => unawaited(stopScanning()),
      );
    } on PlatformException catch (error, stackTrace) {
      _log.warning('BLE scan failed', error, stackTrace);
      _setStatus(
        _isPermissionError(error)
            ? ScaleConnectionStatus.permissionDenied
            : ScaleConnectionStatus.error,
      );
    } on Object catch (error, stackTrace) {
      _log.warning('BLE scan failed', error, stackTrace);
      _setStatus(ScaleConnectionStatus.error);
    }
  }

  bool _isPermissionError(PlatformException error) {
    final text = '${error.code} ${error.message}'.toLowerCase();
    return text.contains('permission') || text.contains('denied');
  }

  void _handleScanResult(BleDevice device) {
    final candidate = _classifyDiscoveredDevice(device);
    if (candidate == null) return;
    _devices[device.deviceId] = candidate;
    _devicesController.add(_devices.values.toList(growable: false));
  }

  SmartScaleDevice? _classifyDiscoveredDevice(BleDevice device) {
    final name = (device.name ?? '').trim();
    final lowerName = name.toLowerCase();
    final services = device.services.map((s) => s.toLowerCase()).toSet();

    // 1. COSORI Nutrition Scale (encrypted DH/AES protocol).
    final cosoriMfg = device.manufacturerDataList
        .where((data) => data.companyId == _companyId)
        .firstOrNull;
    if (cosoriMfg != null &&
        cosoriMfg.payload.length == 9 &&
        cosoriMfg.payload.first == 0x32 &&
        name == 'COSORI Nutrition Scale') {
      return SmartScaleDevice(
        id: device.deviceId,
        name: name,
        rssi: device.rssi,
        addressBytes: Uint8List.fromList(cosoriMfg.payload.sublist(1, 7)),
        protocol: ScaleProtocol.cosori,
      );
    }

    // 2. Standard Bluetooth GATT Weight Scale (`0x181D`).
    if (services.contains(GenericScalePacketDecoder.gattWeightServiceUuid) ||
        services.contains('181d')) {
      return SmartScaleDevice(
        id: device.deviceId,
        name: name.isEmpty ? 'Bluetooth Weight Scale' : name,
        rssi: device.rssi,
        addressBytes: Uint8List(6),
        protocol: ScaleProtocol.gattWeightScale,
      );
    }

    // 3. Decent Scale.
    if (lowerName.contains('decent scale') || lowerName == 'decent') {
      return SmartScaleDevice(
        id: device.deviceId,
        name: name,
        rssi: device.rssi,
        addressBytes: Uint8List(6),
        protocol: ScaleProtocol.decent,
      );
    }

    // 4. Acaia Scale (Lunar / Pearl / Pyxis).
    if (lowerName.contains('acaia') ||
        lowerName.contains('pyxis') ||
        lowerName.contains('lunar') ||
        services.contains(GenericScalePacketDecoder.acaiaServiceUuid)) {
      return SmartScaleDevice(
        id: device.deviceId,
        name: name.isEmpty ? 'Acaia Scale' : name,
        rssi: device.rssi,
        addressBytes: Uint8List(6),
        protocol: ScaleProtocol.acaia,
      );
    }

    // 5. Generic / Etekcity / Renpho BLE kitchen scales.
    if (name.isNotEmpty &&
        (lowerName.contains('kitchen scale') ||
            lowerName.contains('nutrition scale') ||
            lowerName.contains('etekcity') ||
            lowerName.contains('renpho') ||
            lowerName.contains('coffee scale') ||
            (lowerName.contains('scale') &&
                (services.contains('ffe0') ||
                    services.contains('fff0') ||
                    services.contains(
                      GenericScalePacketDecoder.genericBleServiceUuid,
                    ) ||
                    services.contains(_serviceUuid))))) {
      return SmartScaleDevice(
        id: device.deviceId,
        name: name,
        rssi: device.rssi,
        addressBytes: Uint8List(6),
        protocol: ScaleProtocol.genericBle,
      );
    }

    return null;
  }

  @override
  Future<void> stopScanning() async {
    _scanTimer?.cancel();
    _scanTimer = null;
    await _scanSubscription?.cancel();
    _scanSubscription = null;
    try {
      if (await UniversalBle.isScanning()) await UniversalBle.stopScan();
    } on Object {
      // A stopped adapter or a test platform can make the state query fail.
    }
    if (_status == ScaleConnectionStatus.scanning) {
      _setStatus(ScaleConnectionStatus.idle);
    }
  }

  @override
  Future<void> connectSelected() async {
    if (_status == ScaleConnectionStatus.connected ||
        _status == ScaleConnectionStatus.connecting) {
      return;
    }
    if (_selectedDevice == null) await loadSelection();
    final selected = _selectedDevice;
    if (selected == null) return;
    _reconnectAttempts = 0;
    _shouldReconnect = true;
    await connect(selected);
  }

  @override
  Future<void> connect(SmartScaleDevice device) async {
    if (_status == ScaleConnectionStatus.connected &&
        _connectedDeviceId == device.id) {
      return;
    }
    _idleDisconnectTimer?.cancel();
    _idleDisconnectTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await stopScanning();
    _devices.clear();
    _devicesController.add(const []);
    if (_connectedDeviceId != null && _connectedDeviceId != device.id) {
      await disconnect();
    }
    await _cleanupConnection();
    _shouldReconnect = true;
    _setStatus(ScaleConnectionStatus.connecting);
    _sequence = 0;
    _reassembler = CosoriFrameReassembler();
    _sessionKey = null;
    _sessionIv = null;
    _tared = null;
    try {
      await UniversalBle.connect(
        device.id,
        timeout: const Duration(seconds: 15),
      );
      _connectedDeviceId = device.id;
      _connectedProtocol = device.protocol;
      _connectionSubscription = UniversalBle.connectionStream(device.id).listen(
        (connected) {
          if (!connected && _connectedDeviceId == device.id) {
            _connectedDeviceId = null;
            _sessionKey = null;
            _sessionIv = null;
            _setStatus(ScaleConnectionStatus.disconnected);
            _scheduleReconnect();
          }
        },
      );
      final services = await UniversalBle.discoverServices(device.id);
      await _readBatteryIfAvailable(device.id);

      if (device.protocol == ScaleProtocol.cosori) {
        await _connectCosoriTransport(device, services);
      } else {
        await _connectGenericTransport(device, services);
      }

      _reconnectAttempts = 0;
      _selectedDevice = device;
      await SecureAppStorageProvider.secureAppStorage.write(
        key: _selectionKey,
        value: jsonEncode({
          'id': device.id,
          'name': device.name,
          'address': base64Encode(device.addressBytes),
          'protocol': device.protocol.name,
        }),
      );
      _setStatus(ScaleConnectionStatus.connected);
    } on PlatformException catch (error, stackTrace) {
      _log.warning('Scale connection failed', error, stackTrace);
      final denied = _isPermissionError(error);
      if (denied) _shouldReconnect = false;
      _setStatus(
        denied
            ? ScaleConnectionStatus.permissionDenied
            : ScaleConnectionStatus.error,
      );
      await _cleanupConnection();
      await _disconnectAfterFailedConnect(device.id);
      if (!denied) _scheduleReconnect();
      rethrow;
    } on Object catch (error, stackTrace) {
      _log.warning('Scale connection failed', error, stackTrace);
      _setStatus(ScaleConnectionStatus.error);
      await _cleanupConnection();
      await _disconnectAfterFailedConnect(device.id);
      _scheduleReconnect();
      rethrow;
    }
  }

  Future<void> _readBatteryIfAvailable(String deviceId) async {
    try {
      final battery = await UniversalBle.read(
        deviceId,
        _batteryServiceUuid,
        _batteryUuid,
      );
      if (battery.length == 1 && battery.first <= 100) {
        _batteryPercent = battery.first;
      }
    } on Object {
      _batteryPercent = null;
    }
  }

  Future<void> _connectCosoriTransport(
    SmartScaleDevice device,
    List<BleService> services,
  ) async {
    _verifyCosoriGattTopology(services);
    final manufacturer = utf8.decode(
      await UniversalBle.read(
        device.id,
        _deviceInfoServiceUuid,
        _manufacturerUuid,
      ),
    );
    final model = utf8.decode(
      await UniversalBle.read(device.id, _deviceInfoServiceUuid, _modelUuid),
    );
    if (manufacturer != 'lefu' || model != 'COSORI Nutrition Scale') {
      throw const FormatException(
        'Connected device is not a supported COSORI nutrition scale',
      );
    }
    _notificationSubscription =
        UniversalBle.characteristicValueStream(device.id, _notifyUuid).listen(
          _handleCosoriNotification,
          onError: (_) => _setStatus(ScaleConnectionStatus.error),
        );
    await UniversalBle.subscribeNotifications(
      device.id,
      _serviceUuid,
      _notifyUuid,
    );
    await _establishSession(device);
    if (_foodProfile != null) await _enterFoodMode();
  }

  Future<void> _connectGenericTransport(
    SmartScaleDevice device,
    List<BleService> services,
  ) async {
    (String serviceUuid, String charUuid)? target;

    if (device.protocol == ScaleProtocol.gattWeightScale) {
      target = _findNotifyPair(
        services,
        GenericScalePacketDecoder.gattWeightServiceUuid,
        GenericScalePacketDecoder.gattWeightCharUuid,
      );
    } else if (device.protocol == ScaleProtocol.decent) {
      target = _findNotifyPair(
        services,
        GenericScalePacketDecoder.decentServiceUuid,
        GenericScalePacketDecoder.decentNotifyUuid,
      );
    } else if (device.protocol == ScaleProtocol.acaia) {
      target = _findNotifyPair(
        services,
        GenericScalePacketDecoder.acaiaServiceUuid,
        GenericScalePacketDecoder.acaiaNotifyUuid,
      );
    }

    target ??=
        _findNotifyPair(
          services,
          GenericScalePacketDecoder.gattWeightServiceUuid,
          GenericScalePacketDecoder.gattWeightCharUuid,
        ) ??
        _findNotifyPair(
          services,
          GenericScalePacketDecoder.decentServiceUuid,
          GenericScalePacketDecoder.decentNotifyUuid,
        ) ??
        _findNotifyPair(
          services,
          GenericScalePacketDecoder.genericBleServiceUuid,
          GenericScalePacketDecoder.genericBleNotifyUuid,
        ) ??
        _findNotifyPair(services, _serviceUuid, _notifyUuid) ??
        _findFirstNotifiableCharacteristic(services);

    if (target == null) {
      throw const FormatException(
        'Scale did not expose a readable BLE weight notification characteristic',
      );
    }

    final (svc, chr) = target;
    _notificationSubscription =
        UniversalBle.characteristicValueStream(device.id, chr).listen(
          _handleGenericNotification,
          onError: (_) => _setStatus(ScaleConnectionStatus.error),
        );
    await UniversalBle.subscribeNotifications(device.id, svc, chr);
  }

  (String, String)? _findNotifyPair(
    List<BleService> services,
    String serviceUuid,
    String charUuid,
  ) {
    for (final svc in services) {
      if (svc.uuid.toLowerCase() == serviceUuid.toLowerCase()) {
        for (final c in svc.characteristics) {
          if (c.uuid.toLowerCase() == charUuid.toLowerCase()) {
            return (svc.uuid, c.uuid);
          }
        }
      }
    }
    return null;
  }

  (String, String)? _findFirstNotifiableCharacteristic(
    List<BleService> services,
  ) {
    for (final svc in services) {
      final lower = svc.uuid.toLowerCase();
      if (lower == _deviceInfoServiceUuid || lower == _batteryServiceUuid) {
        continue;
      }
      for (final c in svc.characteristics) {
        if (c.properties.contains(CharacteristicProperty.notify) ||
            c.properties.contains(CharacteristicProperty.indicate)) {
          return (svc.uuid, c.uuid);
        }
      }
    }
    return null;
  }

  Future<void> _disconnectAfterFailedConnect(String deviceId) async {
    try {
      await UniversalBle.disconnect(
        deviceId,
        timeout: const Duration(seconds: 5),
      );
    } on Object {
      // The transport may already be disconnected after a failed handshake.
    }
  }

  void _scheduleReconnect() {
    final selected = _selectedDevice;
    if (!_shouldReconnect || selected == null || _reconnectTimer != null) {
      return;
    }
    if (_reconnectAttempts >= maxReconnectAttempts) {
      _shouldReconnect = false;
      _setStatus(ScaleConnectionStatus.disconnected);
      return;
    }
    final delayIndex = min(
      _reconnectAttempts,
      _reconnectDelaysSeconds.length - 1,
    );
    final delaySeconds = _reconnectDelaysSeconds[delayIndex];
    _reconnectAttempts++;
    _reconnectTimer = Timer(Duration(seconds: delaySeconds), () async {
      _reconnectTimer = null;
      if (!_shouldReconnect) return;
      try {
        await connect(selected);
      } on Object {
        // connect schedules the next bounded attempt up to maxReconnectAttempts.
      }
    });
  }

  void _verifyCosoriGattTopology(List<BleService> services) {
    final service = services
        .where((item) => item.uuid == _serviceUuid)
        .firstOrNull;
    if (service == null ||
        !service.characteristics.any((item) => item.uuid == _notifyUuid) ||
        !service.characteristics.any((item) => item.uuid == _writeUuid)) {
      throw const FormatException(
        'Device does not expose the supported COSORI GATT transport',
      );
    }
  }

  void _handleCosoriNotification(Uint8List fragment) {
    try {
      for (final frame in _reassembler.add(fragment)) {
        _frameController.add(frame);
        final key = _sessionKey;
        final iv = _sessionIv;
        if (frame.channel != 1 || key == null || iv == null) continue;
        if (frame.opcode == 0xa186) {
          final state = decryptCosori(key, iv, frame.payload);
          if (state.length == 1 && (state.first == 0 || state.first == 1)) {
            _tared = state.first == 1;
          }
        } else if (frame.opcode == 0xa187) {
          final plain = decryptCosori(key, iv, frame.payload);
          final reading = decodeCosoriMeasurement(
            plain,
            batteryPercent: _batteryPercent,
            tared: _tared,
          );
          _emitReading(reading);
          _queueFoodDisplay(reading);
        }
      }
    } on Object catch (error, stackTrace) {
      _log.warning('Failed to decode COSORI frame', error, stackTrace);
      _setStatus(ScaleConnectionStatus.error);
    }
  }

  void _handleGenericNotification(Uint8List payload) {
    final reading = switch (_connectedProtocol) {
      ScaleProtocol.gattWeightScale =>
        GenericScalePacketDecoder.decodeGattWeightMeasurement(
          payload,
          batteryPercent: _batteryPercent,
        ),
      ScaleProtocol.decent => GenericScalePacketDecoder.decodeDecentFrame(
        payload,
        batteryPercent: _batteryPercent,
      ),
      ScaleProtocol.acaia => GenericScalePacketDecoder.decodeAcaiaFrame(
        payload,
        batteryPercent: _batteryPercent,
      ),
      _ => GenericScalePacketDecoder.decodeGenericKitchenFrame(
        payload,
        batteryPercent: _batteryPercent,
      ),
    };
    if (reading != null) {
      _emitReading(reading);
    }
  }

  Future<void> _establishSession(SmartScaleDevice device) async {
    const modulus = 40009;
    const base = 37;
    final secret = 5 + _random.nextInt(16);
    final public = modularPower(base, secret, modulus);
    final now = DateTime.now();
    final timestamp = now.millisecondsSinceEpoch ~/ 1000;
    final timezoneHalfHours = (now.timeZoneOffset.inMinutes ~/ 30) & 0xff;
    final exchange = ByteData(17)
      ..setUint32(0, timestamp, Endian.little)
      ..setUint8(4, timezoneHalfHours)
      ..setUint8(5, 6);
    exchange.buffer.asUint8List().setRange(6, 12, device.addressBytes);
    exchange
      ..setUint16(12, modulus, Endian.little)
      ..setUint8(14, base)
      ..setUint16(15, public, Endian.little);
    final exchangeResponse = _nextFrame(0x4201);
    await _send(0x4201, exchange.buffer.asUint8List(), channel: 0);
    final response = await exchangeResponse;
    if (response.channel != 0 ||
        response.payload.length != 10 ||
        response.payload[0] != 0 ||
        response.payload[1] != 6 ||
        !_bytesEqual(response.payload.sublist(2, 8), device.addressBytes)) {
      throw const FormatException('COSORI key exchange was rejected');
    }
    final peer = response.payload[8] | (response.payload[9] << 8);
    if (peer <= 1 || peer >= modulus) {
      throw const FormatException('Invalid COSORI public value');
    }
    final key = deriveCosoriKey(
      modularPower(peer, secret, modulus),
      device.addressBytes,
    );
    final iv = Uint8List.fromList(
      List<int>.generate(16, (_) => _random.nextInt(256)),
    );
    final verificationPlain = Uint8List.fromList([
      6,
      ...device.addressBytes,
      16,
      ...iv,
    ]);
    final verificationResponse = _nextFrame(0x4202);
    await _send(
      0x4202,
      encryptCosori(key, Uint8List(16), verificationPlain),
      channel: 1,
    );
    final verification = await verificationResponse;
    if (verification.channel != 1 ||
        !_bytesEqual(decryptCosori(key, iv, verification.payload), [
          0,
          6,
          ...device.addressBytes,
        ])) {
      throw const FormatException('COSORI session verification failed');
    }
    _sessionKey = key;
    _sessionIv = iv;
  }

  Future<CosoriFrame> _nextFrame(int opcode) => _frameController.stream
      .firstWhere((frame) => frame.opcode == opcode)
      .timeout(const Duration(seconds: 15));

  Future<void> _send(
    int opcode,
    Uint8List payload, {
    required int channel,
    int flags = 0x23,
  }) async {
    final deviceId = _connectedDeviceId;
    if (deviceId == null) throw StateError('Scale is not connected');
    final raw = buildCosoriFrame(
      sequence: _sequence++,
      opcode: opcode,
      payload: payload,
      channel: channel,
      flags: flags,
    );
    for (var offset = 0; offset < raw.length; offset += 20) {
      await UniversalBle.write(
        deviceId,
        _serviceUuid,
        _writeUuid,
        Uint8List.fromList(raw.sublist(offset, min(offset + 20, raw.length))),
        withoutResponse: true,
      );
    }
  }

  Future<void> _sendEncrypted(
    int opcode,
    Uint8List plaintext, {
    int flags = 0x23,
  }) async {
    final key = _sessionKey;
    final iv = _sessionIv;
    if (key == null || iv == null) throw StateError('No COSORI session');
    await _send(
      opcode,
      encryptCosori(key, iv, plaintext),
      channel: 1,
      flags: flags,
    );
  }

  Future<void> _enterFoodMode() async {
    if (_connectedProtocol != ScaleProtocol.cosori) return;
    await _sendEncrypted(0x444c, Uint8List.fromList([1]));
    _foodModeEnabled = true;
    _foodRefreshCount = 0;
  }

  @override
  Future<void> setFoodProfile(ScaleFoodProfile profile) async {
    if (_foodProfile == profile && _foodModeEnabled) return;
    _foodProfile = profile;
    _foodRefreshCount = 0;
    if (_status == ScaleConnectionStatus.connected &&
        _connectedProtocol == ScaleProtocol.cosori) {
      await _enterFoodMode();
    }
  }

  @override
  Future<void> clearFoodProfile() async {
    _foodProfile = null;
    _pendingFoodReading = null;
    if (_foodModeEnabled && _sessionKey != null && _sessionIv != null) {
      try {
        await _sendEncrypted(0x444c, Uint8List.fromList([0]));
      } on Object {
        // Disconnection may race the best-effort display-mode cleanup.
      }
    }
    _foodModeEnabled = false;
  }

  void _queueFoodDisplay(ScaleReading reading) {
    if (_foodProfile == null ||
        reading.unit != ScaleUnit.grams ||
        !_foodModeEnabled ||
        _connectedProtocol != ScaleProtocol.cosori) {
      return;
    }
    _pendingFoodReading = reading;
    if (_foodWriteActive) return;
    _foodWriteActive = true;
    unawaited(_drainFoodDisplayWrites());
  }

  Future<void> _drainFoodDisplayWrites() async {
    try {
      while (true) {
        final reading = _pendingFoodReading;
        if (reading == null) break;
        _pendingFoodReading = null;
        final profile = _foodProfile;
        if (profile == null || !_foodModeEnabled) break;
        await _sendEncrypted(
          0x4444,
          encodeCosoriFoodDisplay(profile, reading.value),
          flags: 0x03,
        );
        _foodRefreshCount++;
        // Periodic keepalive every 7 updates so long plating sessions never
        // fall out of custom-food display mode on COSORI firmware.
        if (_foodRefreshCount % 7 == 0) {
          await _sendEncrypted(0x444c, Uint8List.fromList([1]));
        }
      }
    } on Object catch (error, stackTrace) {
      _log.warning('COSORI food display write failed', error, stackTrace);
      _setStatus(ScaleConnectionStatus.error);
    } finally {
      _foodWriteActive = false;
      if (_pendingFoodReading != null) _queueFoodDisplay(_pendingFoodReading!);
    }
  }

  bool _bytesEqual(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  @override
  Future<void> disconnect() async {
    _shouldReconnect = false;
    _reconnectAttempts = 0;
    _idleDisconnectTimer?.cancel();
    _idleDisconnectTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await clearFoodProfile();
    final id = _connectedDeviceId;
    await _cleanupConnection();
    if (id != null) {
      await UniversalBle.disconnect(id, timeout: const Duration(seconds: 5));
    }
    _setStatus(ScaleConnectionStatus.disconnected);
  }

  Future<void> _cleanupConnection() async {
    await _notificationSubscription?.cancel();
    _notificationSubscription = null;
    await _connectionSubscription?.cancel();
    _connectionSubscription = null;
    _connectedDeviceId = null;
    _sessionKey = null;
    _sessionIv = null;
    _foodModeEnabled = false;
    _pendingFoodReading = null;
  }

  @override
  Future<void> forget() async {
    _activeSessionLeases = 0;
    await disconnect();
    _selectedDevice = null;
    _latestReading = null;
    await SecureAppStorageProvider.secureAppStorage.delete(key: _selectionKey);
    _setStatus(ScaleConnectionStatus.idle);
  }
}
